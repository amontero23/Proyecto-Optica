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
        let mapa = c.profundidad.map { profundidadOrientada($0, transformacion: c.transformacion, salida: c.tamanoSalida) }
        let ancho = Double(cg.width), alto = Double(cg.height)

        guard let pupilas = try detectarPupilas(en: cg) else { throw ErrorCaptura.sinPupilas }
        var pupilaD = pupilas.0
        var pupilaI = pupilas.1

        // Escala aproximada: el plano de la montura queda unos 25 mm delante del centro de los ojos.
        let kEstimada = max(c.profundidadOjosMM.promedio - 25, 150) / c.focalPx
        let radio = 3 / kEstimada   // 3 mm en píxeles

        let gris = luminancia(cg)
        pupilaD = AnalisisLuminancia.refinarPupila(en: gris, cerca: pupilaD, radio: radio)
        pupilaI = AnalisisLuminancia.refinarPupila(en: gris, cerca: pupilaI, radio: radio)

        var marcas = MarcasImagen.estimacionInicial(pupilaDerecha: pupilaD, pupilaIzquierda: pupilaI, mmPorPx: kEstimada)
        marcas.reflejoDerecho = AnalisisLuminancia.reflejoCorneal(en: gris, cerca: pupilaD, radio: radio)
        marcas.reflejoIzquierdo = AnalisisLuminancia.reflejoCorneal(en: gris, cerca: pupilaI, radio: radio)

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
            yawCabezaGrados: c.yawCabezaGrados,
            recorte: recorte,
            profundidad: mapa,
            monturaDetectada: bordes != nil || (gafas ?? 0) >= umbralGafas,
            confianzaGafas: gafas)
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

    /// Reorienta el mapa de profundidad con la misma transformación, píxel a píxel (vecino más cercano).
    static func profundidadOrientada(_ pb: CVPixelBuffer, transformacion t: CGAffineTransform, salida: CGSize) -> MapaProfundidad {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }

        let dw = CVPixelBufferGetWidth(pb), dh = CVPixelBufferGetHeight(pb)
        let bytesPorFila = CVPixelBufferGetBytesPerRow(pb)
        let escala = Double(max(dw, dh)) / Double(max(salida.width, salida.height))
        let anchoSalida = Int((Double(salida.width) * escala).rounded())
        let altoSalida = Int((Double(salida.height) * escala).rounded())
        var valores = [Float](repeating: .nan, count: anchoSalida * altoSalida)

        guard let base = CVPixelBufferGetBaseAddress(pb) else {
            return MapaProfundidad(ancho: anchoSalida, alto: altoSalida, valoresMM: valores)
        }
        let inversa = t.inverted()
        for y in 0..<altoSalida {
            for x in 0..<anchoSalida {
                let n = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(anchoSalida),
                                y: (CGFloat(y) + 0.5) / CGFloat(altoSalida)).applying(inversa)
                let sx = Int(n.x * CGFloat(dw)), sy = Int(n.y * CGFloat(dh))
                guard sx >= 0, sx < dw, sy >= 0, sy < dh else { continue }
                let metros = base.advanced(by: sy * bytesPorFila).assumingMemoryBound(to: Float32.self)[sx]
                if metros.isFinite, metros > 0 { valores[y * anchoSalida + x] = metros * 1000 }
            }
        }
        return MapaProfundidad(ancho: anchoSalida, alto: altoSalida, valoresMM: valores)
    }

    // MARK: Detección

    /// Pupilas con Vision, ordenadas por x: la primera es la del ojo derecho del cliente (imagen sin espejo).
    static func detectarPupilas(en imagen: CGImage) throws -> (Punto, Punto)? {
        let solicitud = VNDetectFaceLandmarksRequest()
        try VNImageRequestHandler(cgImage: imagen, orientation: .up).perform([solicitud])
        guard let cara = solicitud.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return nil }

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
        return (arriba[0], arriba[1])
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
