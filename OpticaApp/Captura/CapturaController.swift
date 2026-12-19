import ARKit
import AVFoundation
import CoreMotion
import Observation
import SceneKit
import UIKit
import MedicionCore

/// Datos copiados de un ARFrame en el momento de la captura, listos para procesar.
struct CapturaCruda {
    let camara: CamaraCaptura
    let imagen: CVPixelBuffer
    /// Profundidad en metros (DepthFloat32), en la orientación del sensor: TrueDepth o LiDAR.
    let profundidad: CVPixelBuffer?
    /// Confianza del LiDAR por píxel (`ARConfidenceLevel`, un byte), del mismo tamaño que `profundidad`. nil con TrueDepth.
    let confianzaProfundidad: CVPixelBuffer?
    /// Coordenadas normalizadas del sensor → coordenadas normalizadas de la imagen mostrada (vertical y sin espejo).
    let transformacion: CGAffineTransform
    let tamanoSalida: CGSize
    let focalPx: Double
    /// Distancia a los centros de los ojos según ARKit. nil con la cámara trasera (no hay seguimiento facial).
    let profundidadOjosMM: ParOjos?
    let pitchCamaraGrados: Double
    /// Giro de la cabeza según ARKit. nil con la cámara trasera: se estima con Vision al procesar.
    let yawCabezaGrados: Double?
}

enum ErrorCaptura: LocalizedError {
    case noCompatible
    case sinImagen
    case sinCara
    case sinPupilas
    case procesamiento
    case sesion(String)

    var errorDescription: String? {
        switch self {
        case .noCompatible: return "Este dispositivo no tiene una cámara compatible con ARKit para esta foto."
        case .sinImagen: return "Todavía no hay imagen de la cámara."
        case .sinCara: return "No se detecta la cara del cliente."
        case .sinPupilas: return "No se encontraron las pupilas en la foto."
        case .procesamiento: return "No se pudo procesar la imagen."
        case .sesion(let detalle): return "La cámara se detuvo: \(detalle)"
        }
    }
}

/// Geometría de la cabeza respecto a la cámara frontal, a partir de ARKit.
struct GeometriaCabeza {
    let distanciaMM: Double
    /// Giro alrededor del eje vertical. Validado en el iPad el 08-12-2026: sale positivo cuando el cliente gira
    /// la cabeza hacia su derecha, que es el convenio de `Geometria.proyectarConRotacion`.
    let yawGrados: Double
    let pitchGrados: Double
    let profundidadOjosMM: ParOjos

    init(cara: ARFaceAnchor, camara: ARCamera) {
        // Posición de la cámara en el sistema de la cara (x: derecha del observador, y: arriba, z: sale de la cara).
        let c = simd_mul(simd_inverse(cara.transform), camara.transform.columns.3)
        distanciaMM = Double(simd_length(SIMD3<Float>(c.x, c.y, c.z))) * 1000
        yawGrados = -Geometria.grados(Double(atan2(c.x, c.z)))
        pitchGrados = Geometria.grados(Double(atan2(c.y, c.z)))

        let mundoACamara = simd_inverse(camara.transform)
        func profundidad(_ ojo: simd_float4x4) -> Double {
            let enMundo = simd_mul(cara.transform, ojo).columns.3
            let enCamara = simd_mul(mundoACamara, enMundo)
            return Double(-enCamara.z) * 1000   // la cámara mira hacia -z
        }
        profundidadOjosMM = ParOjos(derecho: profundidad(cara.rightEyeTransform),
                                    izquierdo: profundidad(cara.leftEyeTransform))
    }
}

/// Sesión de cámara para la captura.
/// - Frontal (TrueDepth): `ARFaceTrackingConfiguration`; ARKit da la pose de la cabeza y los centros de los ojos.
/// - Trasera (LiDAR): `ARWorldTrackingConfiguration` con `sceneDepth`, a 4K si se puede. ARKit no sigue caras con
///   esta cámara, así que la cara, los ojos y la pose se detectan con Vision unas diez veces por segundo.
@Observable
final class CapturaController: NSObject, ARSessionDelegate {
    /// Clave de `@AppStorage` con la cámara elegida para la foto de lejos.
    static let claveCamaraLejos = "camaraLejos"

    /// La trasera necesita el LiDAR (profundidad de escena) para conocer la escala.
    static var traseraDisponible: Bool {
        ARWorldTrackingConfiguration.isSupported && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }

    /// La foto de cerca siempre es con la frontal: el cliente sostiene el iPad y mira la cámara.
    static func camara(para foto: TipoFoto, preferenciaLejos: CamaraCaptura) -> CamaraCaptura {
        foto == .lejos && preferenciaLejos == .trasera && traseraDisponible ? .trasera : .frontal
    }

    let sesionAR = ARSession()
    private let movimiento = CMMotionManager()
    @ObservationIgnored private var ultimoFrameConProfundidad: ARFrame?
    @ObservationIgnored private var contadorFrames = 0
    @ObservationIgnored private var activa = false
    /// Si la sesión 4K falla, se vuelve a lanzar con el formato por defecto.
    @ObservationIgnored private var usar4K = true
    @ObservationIgnored private var analizando = false
    private let colaVision = DispatchQueue(label: "captura.vision", qos: .userInitiated)

    /// Foto que se está tomando; cambia los límites de validación.
    private(set) var foto: TipoFoto = .lejos
    private(set) var camara: CamaraCaptura = .frontal

    private(set) var avisos: [AvisoCaptura] = [.sinCara]
    private(set) var distanciaMM: Double?
    private(set) var error: ErrorCaptura?
    /// Centros de los ojos en coordenadas de la vista AR (pantalla completa), para la guía de encuadre.
    private(set) var ojosEnPantalla: [CGPoint] = []
    /// Escala de la vista previa: puntos de pantalla que ocupa 1 mm de la cara a 1 mm de distancia (focal en puntos).
    /// Los puntos que ocupa un objeto son su tamaño en mm × esta escala / su distancia en mm. Sale de la separación
    /// de los ojos en pantalla y en 3D (solo con la frontal), suavizada. nil hasta que se ve una cara.
    private(set) var escalaPantalla: Double?

    /// Vista que muestra la sesión; se usa para proyectar los ojos tal como se ven en pantalla.
    @ObservationIgnored weak var vista: ARSCNView?

    var caraDetectada: Bool { !avisos.contains(.sinCara) }

    /// Prepara la sesión para una foto. Si cambia la cámara (progresivo: lejos con la trasera y cerca con la
    /// frontal), reinicia la sesión con la configuración que toca.
    func preparar(foto: TipoFoto, preferenciaLejos: CamaraCaptura) {
        self.foto = foto
        let nueva = Self.camara(para: foto, preferenciaLejos: preferenciaLejos)
        guard nueva != camara || !activa else { return }
        if camara == .trasera { linterna(false) }
        camara = nueva
        iniciar()
    }

    private func iniciar() {
        avisos = [.sinCara]
        distanciaMM = nil
        ojosEnPantalla = []
        escalaPantalla = nil
        error = nil
        ultimoFrameConProfundidad = nil
        sesionAR.delegate = self

        switch camara {
        case .frontal:
            guard ARFaceTrackingConfiguration.isSupported else {
                error = .noCompatible
                return
            }
            let config = ARFaceTrackingConfiguration()
            config.isLightEstimationEnabled = true
            // Formato de vídeo de mayor resolución disponible.
            if let formato = ARFaceTrackingConfiguration.supportedVideoFormats.max(by: {
                $0.imageResolution.width * $0.imageResolution.height < $1.imageResolution.width * $1.imageResolution.height
            }) {
                config.videoFormat = formato
            }
            sesionAR.run(config, options: [.resetTracking, .removeExistingAnchors])

        case .trasera:
            guard Self.traseraDisponible else {
                error = .noCompatible
                return
            }
            let config = ARWorldTrackingConfiguration()
            config.isLightEstimationEnabled = true
            config.isAutoFocusEnabled = true
            // Profundidad suavizada (promedio de varios frames, menos ruido con el cliente quieto) y la normal
            // como respaldo.
            var semantica: ARConfiguration.FrameSemantics = [.sceneDepth]
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
                semantica.insert(.smoothedSceneDepth)
            }
            config.frameSemantics = semantica
            // 4K (3840 × 2880) da unas tres veces más píxeles por milímetro que la frontal: pupilas y bordes del
            // aro se colocan con más precisión.
            if usar4K, let formato = ARWorldTrackingConfiguration.recommendedVideoFormatFor4KResolution {
                config.videoFormat = formato
            }
            sesionAR.run(config, options: [.resetTracking, .removeExistingAnchors])
        }
        activa = true

        if movimiento.isDeviceMotionAvailable, !movimiento.isDeviceMotionActive {
            movimiento.deviceMotionUpdateInterval = 1.0 / 30
            movimiento.startDeviceMotionUpdates()
        }
    }

    /// Flash de la cámara trasera: ARKit no dispara el flash, así que se enciende la linterna (el mismo LED) un
    /// momento antes de capturar. El reflejo que deja en la córnea queda junto al objetivo, como el de la frontal.
    func linterna(_ encendida: Bool) {
        guard camara == .trasera || !encendida,
              let dispositivo = ARWorldTrackingConfiguration.configurableCaptureDeviceForPrimaryCamera,
              dispositivo.hasTorch else { return }
        do {
            try dispositivo.lockForConfiguration()
            if encendida {
                try dispositivo.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else if dispositivo.torchMode != .off {
                dispositivo.torchMode = .off
            }
            dispositivo.unlockForConfiguration()
        } catch {
            // Sin linterna la foto se toma igual.
        }
    }

    func detener() {
        if camara == .trasera { linterna(false) }
        sesionAR.pause()
        movimiento.stopDeviceMotionUpdates()
        ultimoFrameConProfundidad = nil
        activa = false
    }

    // MARK: ARSessionDelegate (se llama en el hilo principal)

    func session(_ session: ARSession, didFailWithError error: Error) {
        if camara == .trasera, usar4K {
            usar4K = false   // reintento con el formato por defecto
            iniciar()
            return
        }
        self.error = .sesion(error.localizedDescription)
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        switch camara {
        case .frontal:
            if frame.capturedDepthData != nil { ultimoFrameConProfundidad = frame }
        case .trasera:
            if frame.smoothedSceneDepth != nil || frame.sceneDepth != nil { ultimoFrameConProfundidad = frame }
        }
        contadorFrames += 1
        guard contadorFrames % 6 == 0 else { return }   // ~10 validaciones por segundo
        switch camara {
        case .frontal: validarFrontal(frame)
        case .trasera: analizarTrasera(frame)
        }
    }

    private func validarFrontal(_ frame: ARFrame) {
        guard let cara = cara(en: frame) else {
            avisos = [.sinCara]
            distanciaMM = nil
            ojosEnPantalla = []
            return
        }
        let g = GeometriaCabeza(cara: cara, camara: frame.camera)
        distanciaMM = g.distanciaMM
        if let vista {
            let ojos3D = [cara.rightEyeTransform, cara.leftEyeTransform].map { simd_mul(cara.transform, $0).columns.3 }
            ojosEnPantalla = ojos3D.map { p in
                let s = vista.projectPoint(SCNVector3(p.x, p.y, p.z))
                return CGPoint(x: CGFloat(s.x), y: CGFloat(s.y))
            }
            let separacionMM = Double(simd_distance(SIMD3(ojos3D[0].x, ojos3D[0].y, ojos3D[0].z),
                                                    SIMD3(ojos3D[1].x, ojos3D[1].y, ojos3D[1].z))) * 1000
            let separacionPt = Double(hypot(ojosEnPantalla[1].x - ojosEnPantalla[0].x,
                                            ojosEnPantalla[1].y - ojosEnPantalla[0].y))
            let profundidad = (g.profundidadOjosMM.derecho + g.profundidadOjosMM.izquierdo) / 2
            if separacionMM > 40, separacionPt > 0, profundidad > 0 {
                let escala = separacionPt * profundidad / separacionMM
                escalaPantalla = escalaPantalla.map { 0.9 * $0 + 0.1 * escala } ?? escala
            }
        }
        avisos = ValidadorCaptura.validar(EstadoCaptura(
            distanciaMM: g.distanciaMM, yawGrados: g.yawGrados, pitchGrados: g.pitchGrados,
            intensidadLuz: frame.lightEstimate.map { Double($0.ambientIntensity) },
            rollGrados: Self.inclinacionLateral(ojosEnPantalla)), foto: foto)
    }

    /// Cámara trasera: detecta la cara con Vision sobre la imagen tal como se ve en pantalla (reducida), en una cola
    /// aparte para no frenar la vista previa. Si el análisis anterior no ha terminado, se salta este frame.
    private func analizarTrasera(_ frame: ARFrame) {
        guard !analizando, let vista else { return }
        let tamano = vista.bounds.size
        guard tamano.width > 0, tamano.height > 0 else { return }
        analizando = true
        let t = frame.displayTransform(for: Self.orientacionInterfaz(), viewportSize: tamano)
        let imagen = frame.capturedImage
        let profundidad = (frame.smoothedSceneDepth ?? frame.sceneDepth)?.depthMap
        let luz = frame.lightEstimate.map { Double($0.ambientIntensity) }
        let foto = self.foto

        colaVision.async { [weak self] in
            let analisis = AnalisisVistaPrevia.analizar(imagen: imagen, transformacion: t, tamanoVista: tamano,
                                                        profundidad: profundidad)
            DispatchQueue.main.async {
                guard let self else { return }
                self.analizando = false
                guard self.camara == .trasera else { return }
                guard let analisis else {
                    self.avisos = [.sinCara]
                    self.distanciaMM = nil
                    self.ojosEnPantalla = []
                    return
                }
                self.ojosEnPantalla = analisis.ojos
                self.distanciaMM = analisis.distanciaMM
                // Sin profundidad en los ojos no se puede avisar de la distancia: se da por buena.
                let rango = ValidadorCaptura.rangoDistanciaMM(foto)
                self.avisos = ValidadorCaptura.validar(EstadoCaptura(
                    distanciaMM: analisis.distanciaMM ?? (rango.lowerBound + rango.upperBound) / 2,
                    yawGrados: analisis.yawGrados, pitchGrados: analisis.pitchGrados, intensidadLuz: luz,
                    rollGrados: Self.inclinacionLateral(analisis.ojos)), foto: foto)
            }
        }
    }

    /// Inclinación lateral de la cabeza según los ojos en pantalla, que se ven como en la foto. nil sin dos ojos.
    private static func inclinacionLateral(_ ojos: [CGPoint]) -> Double? {
        guard ojos.count == 2 else { return nil }
        let p = ojos.map { Punto(x: Double($0.x), y: Double($0.y)) }
        return ValidadorCaptura.inclinacionLateralGrados(p[0], p[1])
    }

    private func cara(en frame: ARFrame) -> ARFaceAnchor? {
        frame.anchors.lazy.compactMap { $0 as? ARFaceAnchor }.first { $0.isTracked }
    }

    static func orientacionInterfaz() -> UIInterfaceOrientation {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
            .first ?? .landscapeRight
    }

    // MARK: Captura

    func capturar() throws -> CapturaCruda {
        guard let frame = ultimoFrameConProfundidad ?? sesionAR.currentFrame else { throw ErrorCaptura.sinImagen }

        let imagen = frame.capturedImage
        let ancho = CGFloat(CVPixelBufferGetWidth(imagen))
        let alto = CGFloat(CVPixelBufferGetHeight(imagen))

        let interfaz = Self.orientacionInterfaz()
        let grande = max(ancho, alto), pequeno = min(ancho, alto)
        let salida = interfaz.isLandscape ? CGSize(width: grande, height: pequeno) : CGSize(width: pequeno, height: grande)
        var t = frame.displayTransform(for: interfaz, viewportSize: salida)

        let k = frame.camera.intrinsics
        let focal = Double(k[0][0] + k[1][1]) / 2
        let gravedad = movimiento.deviceMotion?.gravity

        switch camara {
        case .frontal:
            guard let cara = cara(en: frame) ?? sesionAR.currentFrame.flatMap(cara(en:)) else { throw ErrorCaptura.sinCara }
            // displayTransform pone la imagen vertical para la orientación actual, pero con la cámara frontal el
            // resultado queda en espejo. Validado en el iPad el 08-12-2026: sin este reflejo, un texto se leía al
            // revés y la mano que tapaba el ojo derecho salía a la derecha de la imagen. Se refleja (si el
            // determinante es positivo, es decir, si displayTransform no lo hizo ya) para que el ojo derecho del
            // cliente quede a la izquierda, como al mirarlo de frente.
            if t.a * t.d - t.b * t.c > 0 {
                t = t.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1, ty: 0))
            }
            let profundidad = frame.capturedDepthData?
                .converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
                .depthDataMap
            let geometria = GeometriaCabeza(cara: cara, camara: frame.camera)
            // Ángulo del eje de la cámara frontal (eje +z del dispositivo) sobre la horizontal.
            let pitch = gravedad.map { Geometria.grados(asin(max(-1, min(1, -$0.z)))) } ?? 0
            return CapturaCruda(camara: .frontal, imagen: imagen, profundidad: profundidad, confianzaProfundidad: nil,
                                transformacion: t, tamanoSalida: salida, focalPx: focal,
                                profundidadOjosMM: geometria.profundidadOjosMM,
                                pitchCamaraGrados: pitch, yawCabezaGrados: geometria.yawGrados)

        case .trasera:
            guard caraDetectada else { throw ErrorCaptura.sinCara }
            // La cámara trasera ve al cliente de frente y sin espejo: displayTransform ya deja su ojo derecho a la
            // izquierda de la imagen, como en la vista previa.
            let datos = frame.smoothedSceneDepth ?? frame.sceneDepth
            // El eje de la cámara trasera es el -z del dispositivo.
            let pitch = gravedad.map { Geometria.grados(asin(max(-1, min(1, $0.z)))) } ?? 0
            return CapturaCruda(camara: .trasera, imagen: imagen, profundidad: datos?.depthMap,
                                confianzaProfundidad: datos?.confidenceMap,
                                transformacion: t, tamanoSalida: salida, focalPx: focal,
                                profundidadOjosMM: nil, pitchCamaraGrados: pitch, yawCabezaGrados: nil)
        }
    }
}

/// Cara detectada en la vista previa de la cámara trasera.
struct AnalisisVistaPrevia {
    /// Pupilas en coordenadas de la vista.
    let ojos: [CGPoint]
    let yawGrados: Double
    let pitchGrados: Double
    /// Distancia de la cámara a la zona de los ojos según el LiDAR.
    let distanciaMM: Double?

    /// Se trabaja sobre la imagen recortada y orientada como en pantalla (displayTransform para el tamaño de la
    /// vista), reducida a 640 px: las pupilas salen ya en coordenadas de la vista.
    static func analizar(imagen: CVPixelBuffer, transformacion t: CGAffineTransform, tamanoVista: CGSize,
                         profundidad: CVPixelBuffer?) -> AnalisisVistaPrevia? {
        let escala = min(1, 640 / max(tamanoVista.width, tamanoVista.height))
        let salida = CGSize(width: (tamanoVista.width * escala).rounded(), height: (tamanoVista.height * escala).rounded())
        guard let cg = ProcesadorCaptura.imagenOrientada(imagen, transformacion: t, salida: salida),
              let cara = try? ProcesadorCaptura.detectarCara(en: cg) else { return nil }

        let ojos = [cara.pupilaDerecha, cara.pupilaIzquierda].map {
            CGPoint(x: $0.x / Double(escala), y: $0.y / Double(escala))
        }
        var distancia: Double?
        if let profundidad {
            let inversa = t.inverted()
            let valores = ojos.compactMap { p -> Double? in
                let n = CGPoint(x: p.x / tamanoVista.width, y: p.y / tamanoVista.height).applying(inversa)
                return ProcesadorCaptura.profundidadMM(en: profundidad, normalizado: n, radio: 2)
            }
            distancia = Geometria.mediana(valores)
        }
        return AnalisisVistaPrevia(ojos: ojos, yawGrados: cara.yawGrados ?? 0, pitchGrados: cara.pitchGrados ?? 0,
                                   distanciaMM: distancia)
    }
}
