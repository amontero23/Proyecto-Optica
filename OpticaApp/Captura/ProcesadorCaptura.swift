import CoreImage
import UIKit
import Vision
import MedicionCore

/// Convierte una captura cruda en la foto orientada y las marcas iniciales.
enum ProcesadorCaptura {
    private static let contexto = CIContext()

    static func procesar(_ c: CapturaCruda) throws -> FotoProcesada {
        guard let cg = imagenOrientada(c.imagen, transformacion: c.transformacion, salida: c.tamanoSalida) else {
            throw ErrorCaptura.procesamiento
        }
        let mapa = c.profundidad.map {
            profundidadOrientada($0, confianza: c.confianzaProfundidad, transformacion: c.transformacion, salida: c.tamanoSalida)
        }
        let ancho = Double(cg.width), alto = Double(cg.height)

        guard let cara = try detectarCara(en: cg) else { throw ErrorCaptura.sinPupilas }
        var pupilaD = cara.pupilaDerecha
        var pupilaI = cara.pupilaIzquierda

        // Escala aproximada para colocar las marcas iniciales (la definitiva sale de los bordes de los aros).
        // Frontal: el plano de la montura queda unos 25 mm delante del centro de los ojos. Trasera: el LiDAR ve
        // la zona de los ojos (párpados o lentes), unos 12 mm detrás de la montura.
        let distanciaPlano: Double
        if let ojos = c.profundidadOjosMM {
            distanciaPlano = ojos.promedio - 25
        } else if let mapa, let z = Geometria.mediana([pupilaD, pupilaI].compactMap {
            mapa.profundidad(en: $0, anchoImagen: ancho, altoImagen: alto)
        }) {
            distanciaPlano = z - 12
        } else {
            distanciaPlano = 450
        }
        let kEstimada = max(distanciaPlano, 150) / c.focalPx
        let radio = 3 / kEstimada   // 3 mm en píxeles

        let gris = luminancia(cg)
        pupilaD = AnalisisLuminancia.refinarPupila(en: gris, cerca: pupilaD, radio: radio)
        pupilaI = AnalisisLuminancia.refinarPupila(en: gris, cerca: pupilaI, radio: radio)

        var marcas = MarcasImagen.estimacionInicial(pupilaDerecha: pupilaD, pupilaIzquierda: pupilaI, mmPorPx: kEstimada)
        marcas.reflejoDerecho = AnalisisLuminancia.reflejoCorneal(en: gris, cerca: pupilaD, radio: radio)
        marcas.reflejoIzquierdo = AnalisisLuminancia.reflejoCorneal(en: gris, cerca: pupilaI, radio: radio)
        // Párpado inferior: el de Vision, o 5 mm bajo la pupila si no lo encontró.
        marcas.parpadoDerechoY = cara.parpadoDerechoY ?? pupilaD.y + 5 / kEstimada
        marcas.parpadoIzquierdoY = cara.parpadoIzquierdoY ?? pupilaI.y + 5 / kEstimada

        // Si se ve el borde inferior de los aros, se usa como punto de partida de la altura.
        let bordes = AnalisisLuminancia.bordesInferioresAros(en: gris, pupilaDerecha: pupilaD,
                                                             pupilaIzquierda: pupilaI, mmPorPx: kEstimada)
        if let bordes {
            marcas.aroDerecho.inferiorY = bordes.derecho
            marcas.aroIzquierdo.inferiorY = bordes.izquierdo
        }

        // Montura: el borde inferior solo se ve en monturas con aro completo. El clasificador de Vision reconoce
        // las gafas por su aspecto general (aro superior, puente, patillas), así que cubre ranuradas y otras.
        let recorte = Recorte.alrededorDeOjos(pupilaD, pupilaI, anchoImagen: ancho, altoImagen: alto)
        let gafas = confianzaGafas(en: cg, zona: recorte.rect)

        let captura = CapturaMedicion(
            marcas: marcas,
            anchoImagen: ancho,
            altoImagen: alto,
            focalPx: c.focalPx,
            profundidadOjosMM: c.profundidadOjosMM,
            pitchCamaraGrados: c.pitchCamaraGrados,
            // Trasera: sin ARKit, el giro sale de Vision sobre la foto a resolución completa.
            yawCabezaGrados: c.yawCabezaGrados ?? cara.yawGrados ?? 0,
            recorte: recorte,
            profundidad: mapa,
            monturaDetectada: bordes != nil || (gafas ?? 0) >= umbralGafas,
            confianzaGafas: gafas,
            camara: c.camara)
        return FotoProcesada(imagen: UIImage(cgImage: cg), captura: captura)
    }

    // MARK: Orientación

    /// Aplica la transformación normalizada (origen arriba a la izquierda) a la imagen de la cámara.
    /// Core Image usa origen abajo a la izquierda, por eso se invierte la y antes y después.
    static func imagenOrientada(_ pb: CVPixelBuffer, transformacion t: CGAffineTransform, salida: CGSize) -> CGImage? {
        let w = CGFloat(CVPixelBufferGetWidth(pb)), h = CGFloat(CVPixelBufferGetHeight(pb))
        let m = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
            .concatenating(CGAffineTransform(scaleX: 1 / w, y: 1 / h))
            .concatenating(t)
            .concatenating(CGAffineTransform(scaleX: salida.width, y: salida.height))
            .concatenating(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: salida.height))
        let imagen = CIImage(cvPixelBuffer: pb).transformed(by: m)
        return contexto.createCGImage(imagen, from: CGRect(origin: .zero, size: salida))
    }

    /// Confianza mínima del LiDAR para usar un píxel de profundidad (`ARConfidenceLevel.medium`).
    static let confianzaMinimaLiDAR: UInt8 = 1

    /// Reorienta el mapa de profundidad con la misma transformación, píxel a píxel (vecino más cercano).
    /// Con el LiDAR se descartan los píxeles de confianza baja (bordes de objetos, superficies brillantes).
    static func profundidadOrientada(_ pb: CVPixelBuffer, confianza: CVPixelBuffer? = nil,
                                     transformacion t: CGAffineTransform, salida: CGSize) -> MapaProfundidad {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        if let confianza { CVPixelBufferLockBaseAddress(confianza, .readOnly) }
        defer { if let confianza { CVPixelBufferUnlockBaseAddress(confianza, .readOnly) } }

        let dw = CVPixelBufferGetWidth(pb), dh = CVPixelBufferGetHeight(pb)
        let bytesPorFila = CVPixelBufferGetBytesPerRow(pb)
        let escala = Double(max(dw, dh)) / Double(max(salida.width, salida.height))
        let anchoSalida = Int((Double(salida.width) * escala).rounded())
        let altoSalida = Int((Double(salida.height) * escala).rounded())
        var valores = [Float](repeating: .nan, count: anchoSalida * altoSalida)

        guard let base = CVPixelBufferGetBaseAddress(pb) else {
            return MapaProfundidad(ancho: anchoSalida, alto: altoSalida, valoresMM: valores)
        }
        // La confianza solo se usa si tiene el mismo tamaño que la profundidad (así es en ARKit).
        var baseConfianza: UnsafeMutableRawPointer?
        var bytesPorFilaConfianza = 0
        if let confianza, CVPixelBufferGetWidth(confianza) == dw, CVPixelBufferGetHeight(confianza) == dh {
            baseConfianza = CVPixelBufferGetBaseAddress(confianza)
            bytesPorFilaConfianza = CVPixelBufferGetBytesPerRow(confianza)
        }
        let inversa = t.inverted()
        for y in 0..<altoSalida {
            for x in 0..<anchoSalida {
                let n = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(anchoSalida),
                                y: (CGFloat(y) + 0.5) / CGFloat(altoSalida)).applying(inversa)
                let sx = Int(n.x * CGFloat(dw)), sy = Int(n.y * CGFloat(dh))
                guard sx >= 0, sx < dw, sy >= 0, sy < dh else { continue }
                if let baseConfianza,
                   baseConfianza.advanced(by: sy * bytesPorFilaConfianza).assumingMemoryBound(to: UInt8.self)[sx]
                    < confianzaMinimaLiDAR { continue }
                let metros = base.advanced(by: sy * bytesPorFila).assumingMemoryBound(to: Float32.self)[sx]
                if metros.isFinite, metros > 0 { valores[y * anchoSalida + x] = metros * 1000 }
            }
        }
        return MapaProfundidad(ancho: anchoSalida, alto: altoSalida, valoresMM: valores)
    }

    /// Mediana de la profundidad (mm) alrededor de un punto en coordenadas normalizadas del sensor, directamente
    /// sobre el mapa sin reorientar (para la vista previa).
    static func profundidadMM(en pb: CVPixelBuffer, normalizado n: CGPoint, radio: Int) -> Double? {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb), n.x.isFinite, n.y.isFinite else { return nil }
        let dw = CVPixelBufferGetWidth(pb), dh = CVPixelBufferGetHeight(pb)
        let bytesPorFila = CVPixelBufferGetBytesPerRow(pb)
        let cx = Int(n.x * CGFloat(dw)), cy = Int(n.y * CGFloat(dh))
        var muestras: [Double] = []
        for y in (cy - radio)...(cy + radio) where y >= 0 && y < dh {
            for x in (cx - radio)...(cx + radio) where x >= 0 && x < dw {
                let metros = base.advanced(by: y * bytesPorFila).assumingMemoryBound(to: Float32.self)[x]
                if metros.isFinite, metros > 0.1, metros < 2 { muestras.append(Double(metros) * 1000) }
            }
        }
        return Geometria.mediana(muestras)
    }

    // MARK: Detección

    /// Cara encontrada por Vision en una imagen ya orientada (sin espejo).
    struct CaraDetectada {
        /// La pupila de menor x: el ojo derecho del cliente.
        let pupilaDerecha: Punto
        let pupilaIzquierda: Punto
        /// Giro de la cabeza con el convenio de `DatosSensor.yawCabezaGrados` (positivo hacia la derecha del
        /// cliente), o nil si no se pudo estimar. Ver `yawConSigno`.
        let yawGrados: Double?
        let pitchGrados: Double?
        /// Punto más bajo del contorno de cada ojo según Vision: el borde del párpado inferior.
        let parpadoDerechoY: Double?
        let parpadoIzquierdoY: Double?
    }

    /// Pupilas con Vision, ordenadas por x (la primera es la del ojo derecho del cliente), y la pose de la cabeza.
    static func detectarCara(en imagen: CGImage) throws -> CaraDetectada? {
        let landmarks = VNDetectFaceLandmarksRequest()
        // La revisión 3 da el giro y la inclinación como valores continuos (las anteriores, en saltos de 45°).
        let rectangulos = VNDetectFaceRectanglesRequest()
        rectangulos.revision = VNDetectFaceRectanglesRequestRevision3
        try VNImageRequestHandler(cgImage: imagen, orientation: .up).perform([landmarks, rectangulos])
        guard let cara = landmarks.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }

        let tamano = CGSize(width: imagen.width, height: imagen.height)
        var puntos: [CGPoint] = []
        if let p = cara.landmarks?.leftPupil?.pointsInImage(imageSize: tamano).first { puntos.append(p) }
        if let p = cara.landmarks?.rightPupil?.pointsInImage(imageSize: tamano).first { puntos.append(p) }
        if puntos.count < 2 {
            // Sin pupilas: posición típica de los ojos dentro del recuadro de la cara.
            let r = VNImageRectForNormalizedRect(cara.boundingBox, imagen.width, imagen.height)
            puntos = [CGPoint(x: r.minX + r.width * 0.3, y: r.minY + r.height * 0.62),
                      CGPoint(x: r.minX + r.width * 0.7, y: r.minY + r.height * 0.62)]
        }
        // Vision usa origen abajo a la izquierda.
        let arriba = puntos
            .map { Punto(x: Double($0.x), y: Double(tamano.height - $0.y)) }
            .sorted { $0.x < $1.x }
        let d = arriba[0], i = arriba[1]

        // Pose: del rectángulo de la cara que más se solapa con la de los landmarks.
        let solape = { (o: VNFaceObservation) -> CGFloat in
            let r = o.boundingBox.intersection(cara.boundingBox)
            return r.isNull ? 0 : r.width * r.height
        }
        let pose = rectangulos.results?.max { solape($0) < solape($1) }
        let nariz = cara.landmarks?.nose?.pointsInImage(imageSize: tamano)
        let narizX: Double? = nariz.flatMap { puntos -> Double? in
            puntos.isEmpty ? nil : Double(puntos.map(\.x).reduce(0, +)) / Double(puntos.count)
        }
        let yaw = (pose?.yaw ?? cara.yaw).flatMap { v in
            yawConSigno(magnitudGrados: abs(Geometria.grados(v.doubleValue)), narizX: narizX, pupilaDerecha: d, pupilaIzquierda: i)
        }
        let pitch = (pose?.pitch ?? cara.pitch).map { Geometria.grados($0.doubleValue) }

        // Párpados: contorno de cada ojo, asignado por cercanía a cada pupila (los nombres de Vision no aclaran
        // si «left» es el del cliente o el del observador).
        let contornos = [cara.landmarks?.leftEye, cara.landmarks?.rightEye].compactMap { region -> [Punto]? in
            guard let puntos = region?.pointsInImage(imageSize: tamano), !puntos.isEmpty else { return nil }
            return puntos.map { Punto(x: Double($0.x), y: Double(tamano.height - $0.y)) }
        }
        func parpado(_ pupila: Punto) -> Double? {
            let contorno = contornos.min { a, b in
                abs(a.map(\.x).reduce(0, +) / Double(a.count) - pupila.x)
                    < abs(b.map(\.x).reduce(0, +) / Double(b.count) - pupila.x)
            }
            // Debe quedar por debajo de la pupila; si no, el contorno no es fiable.
            return contorno?.map(\.y).max().flatMap { $0 > pupila.y ? $0 : nil }
        }
        return CaraDetectada(pupilaDerecha: d, pupilaIzquierda: i, yawGrados: yaw, pitchGrados: pitch,
                             parpadoDerechoY: parpado(d), parpadoIzquierdoY: parpado(i))
    }

    /// Por debajo de esta fracción de la distancia entre pupilas, el desplazamiento de la nariz no indica el lado
    /// del giro (las caras no son perfectamente simétricas).
    static let desplazamientoNarizMinimo = 0.015

    /// Signo del giro a partir de la nariz, que sobresale de la cara: al girar el cliente la cabeza hacia su
    /// derecha, la nariz se desplaza en la imagen hacia su ojo derecho (igual que la montura; convenio validado en
    /// el iPad el 08-12-2026). La documentación de Vision no fija el signo de su `yaw`, así que de Vision se toma
    /// solo la magnitud. Si la nariz está prácticamente centrada, el giro es pequeño y se devuelve 0.
    static func yawConSigno(magnitudGrados: Double, narizX: Double?, pupilaDerecha d: Punto, pupilaIzquierda i: Punto) -> Double? {
        guard let narizX else { return nil }
        let medio = (d.x + i.x) / 2
        let distancia = abs(i.x - d.x)
        guard distancia > 0 else { return nil }
        let haciaDerecho = (narizX - medio) * (d.x < medio ? -1 : 1) / distancia   // > 0: hacia el ojo derecho
        guard abs(haciaDerecho) >= desplazamientoNarizMinimo else { return 0 }
        return haciaDerecho > 0 ? magnitudGrados : -magnitudGrados
    }

    /// Confianza mínima del clasificador para dar la montura por detectada. Provisional: ajustar con la confianza
    /// que se muestra en las opciones de la medición, con y sin gafas.
    static let umbralGafas = 0.3

    /// Confianza (0–1) de que haya gafas en la zona de los ojos, según el clasificador general de Vision.
    /// Las etiquetas cambian entre versiones de iOS, así que se buscan por nombre. nil si no hay ninguna de gafas.
    static func confianzaGafas(en imagen: CGImage, zona: CGRect) -> Double? {
        guard let recorte = imagen.cropping(to: zona.integral) else { return nil }
        let solicitud = VNClassifyImageRequest()
        guard (try? VNImageRequestHandler(cgImage: recorte, orientation: .up).perform([solicitud])) != nil,
              let resultados = solicitud.results else { return nil }
        let confianzas = resultados.filter { esEtiquetaDeGafas($0.identifier) }.map { Double($0.confidence) }
        return confianzas.max()
    }

    static func esEtiquetaDeGafas(_ identificador: String) -> Bool {
        let s = identificador.lowercased()
        return s.contains("eyeglass") || s.contains("sunglass") || s.contains("spectacle") || s == "glasses"
    }

    static func luminancia(_ imagen: CGImage) -> ImagenGris {
        let w = imagen.width, h = imagen.height
        var pixeles = [UInt8](repeating: 0, count: w * h)
        pixeles.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.draw(imagen, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return ImagenGris(ancho: w, alto: h, pixeles: pixeles)
    }
}
