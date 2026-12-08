import ARKit
import CoreMotion
import Observation
import SceneKit
import UIKit
import MedicionCore

/// Datos copiados de un ARFrame en el momento de la captura, listos para procesar.
struct CapturaCruda {
    let imagen: CVPixelBuffer
    /// Profundidad en metros (DepthFloat32), en la orientación del sensor.
    let profundidad: CVPixelBuffer?
    /// Coordenadas normalizadas del sensor → coordenadas normalizadas de la imagen mostrada (vertical y sin espejo).
    let transformacion: CGAffineTransform
    let tamanoSalida: CGSize
    let focalPx: Double
    let profundidadOjosMM: ParOjos
    let pitchCamaraGrados: Double
    let yawCabezaGrados: Double
}

enum ErrorCaptura: LocalizedError {
    case noCompatible
    case sinImagen
    case sinCara
    case sinPupilas
    case procesamiento

    var errorDescription: String? {
        switch self {
        case .noCompatible: return "Este dispositivo no tiene cámara TrueDepth compatible con ARKit."
        case .sinImagen: return "Todavía no hay imagen de la cámara."
        case .sinCara: return "No se detecta la cara del cliente."
        case .sinPupilas: return "No se encontraron las pupilas en la foto."
        case .procesamiento: return "No se pudo procesar la imagen."
        }
    }
}

/// Geometría de la cabeza respecto a la cámara, a partir de ARKit.
struct GeometriaCabeza {
    let distanciaMM: Double
    /// Giro alrededor del eje vertical, con el signo del modelo de `Geometria.proyectarConRotacion`.
    /// ⚠️ Validar el signo en el dispositivo: girar la cabeza y comprobar que la corrección reduce el error.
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

@Observable
final class CapturaController: NSObject, ARSessionDelegate {
    let sesionAR = ARSession()
    private let movimiento = CMMotionManager()
    @ObservationIgnored private var ultimoFrameConProfundidad: ARFrame?
    @ObservationIgnored private var contadorFrames = 0

    /// Foto que se está tomando; cambia los límites de validación.
    var foto: TipoFoto = .lejos

    private(set) var avisos: [AvisoCaptura] = [.sinCara]
    private(set) var distanciaMM: Double?
    private(set) var error: ErrorCaptura?
    /// Centros de los ojos en coordenadas de la vista AR (pantalla completa), para la guía de encuadre.
    private(set) var ojosEnPantalla: [CGPoint] = []

    /// Vista que muestra la sesión; se usa para proyectar los ojos tal como se ven en pantalla.
    @ObservationIgnored weak var vista: ARSCNView?

    var caraDetectada: Bool { !avisos.contains(.sinCara) }

    func iniciar() {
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
        sesionAR.delegate = self
        sesionAR.run(config, options: [.resetTracking, .removeExistingAnchors])

        if movimiento.isDeviceMotionAvailable {
            movimiento.deviceMotionUpdateInterval = 1.0 / 30
            movimiento.startDeviceMotionUpdates()
        }
    }

    func detener() {
        sesionAR.pause()
        movimiento.stopDeviceMotionUpdates()
        ultimoFrameConProfundidad = nil
    }

    // MARK: ARSessionDelegate (se llama en el hilo principal)

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        if frame.capturedDepthData != nil { ultimoFrameConProfundidad = frame }
        contadorFrames += 1
        guard contadorFrames % 6 == 0 else { return }   // ~10 validaciones por segundo

        guard let cara = cara(en: frame) else {
            avisos = [.sinCara]
            distanciaMM = nil
            ojosEnPantalla = []
            return
        }
        let g = GeometriaCabeza(cara: cara, camara: frame.camera)
        distanciaMM = g.distanciaMM
        if let vista {
            ojosEnPantalla = [cara.rightEyeTransform, cara.leftEyeTransform].map { ojo in
                let p = simd_mul(cara.transform, ojo).columns.3
                let s = vista.projectPoint(SCNVector3(p.x, p.y, p.z))
                return CGPoint(x: CGFloat(s.x), y: CGFloat(s.y))
            }
        }
        avisos = ValidadorCaptura.validar(EstadoCaptura(
            distanciaMM: g.distanciaMM, yawGrados: g.yawGrados, pitchGrados: g.pitchGrados,
            intensidadLuz: frame.lightEstimate.map { Double($0.ambientIntensity) }), foto: foto)
    }

    private func cara(en frame: ARFrame) -> ARFaceAnchor? {
        frame.anchors.lazy.compactMap { $0 as? ARFaceAnchor }.first { $0.isTracked }
    }

    // MARK: Captura

    func capturar() throws -> CapturaCruda {
        guard let frame = ultimoFrameConProfundidad ?? sesionAR.currentFrame else { throw ErrorCaptura.sinImagen }
        guard let cara = cara(en: frame) ?? sesionAR.currentFrame.flatMap(cara(en:)) else { throw ErrorCaptura.sinCara }

        let imagen = frame.capturedImage
        let ancho = CGFloat(CVPixelBufferGetWidth(imagen))
        let alto = CGFloat(CVPixelBufferGetHeight(imagen))

        let interfaz = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
            .first ?? .landscapeRight
        let grande = max(ancho, alto), pequeno = min(ancho, alto)
        let salida = interfaz.isLandscape ? CGSize(width: grande, height: pequeno) : CGSize(width: pequeno, height: grande)

        // displayTransform pone la imagen vertical para la orientación actual, pero con la cámara frontal el
        // resultado queda en espejo. Validado en el iPad el 08-12-2026: sin este reflejo, un texto se leía al
        // revés y la mano que tapaba el ojo derecho salía a la derecha de la imagen. Se refleja (si el determinante
        // es positivo, es decir, si displayTransform no lo hizo ya) para que el ojo derecho del cliente quede
        // a la izquierda, como al mirarlo de frente.
        var t = frame.displayTransform(for: interfaz, viewportSize: salida)
        if t.a * t.d - t.b * t.c > 0 {
            t = t.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1, ty: 0))
        }

        let profundidad = frame.capturedDepthData?
            .converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
            .depthDataMap

        let k = frame.camera.intrinsics
        let focal = Double(k[0][0] + k[1][1]) / 2
        let geometria = GeometriaCabeza(cara: cara, camara: frame.camera)

        // Ángulo del eje de la cámara frontal (eje +z del dispositivo) sobre la horizontal.
        var pitchCamara = 0.0
        if let g = movimiento.deviceMotion?.gravity {
            pitchCamara = Geometria.grados(asin(max(-1, min(1, -g.z))))
        }

        return CapturaCruda(imagen: imagen, profundidad: profundidad, transformacion: t, tamanoSalida: salida,
                            focalPx: focal, profundidadOjosMM: geometria.profundidadOjosMM,
                            pitchCamaraGrados: pitchCamara, yawCabezaGrados: geometria.yawGrados)
    }
}
