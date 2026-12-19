import Foundation
import SwiftData
import UIKit

/// Foto o imagen adjunta a una medición guardada (receta, montura, ticket del pupilómetro…), en JPEG.
@Model
final class AdjuntoMedicion {
    var fecha: Date = Date.now
    @Attribute(.externalStorage) var jpeg: Data = Data()
    var medicion: MedicionGuardada?

    init(jpeg: Data) {
        self.jpeg = jpeg
    }
}

/// Adjunto mientras se edita la sesión. Los nuevos no se guardan hasta pulsar «Guardar».
struct AdjuntoSesion: Identifiable {
    let id = UUID()
    let jpeg: Data
    let miniatura: UIImage
    /// Adjunto ya guardado; nil si se añadió en esta sesión.
    var guardado: AdjuntoMedicion?

    init?(jpeg: Data, guardado: AdjuntoMedicion? = nil) {
        guard let imagen = UIImage(data: jpeg) else { return nil }
        self.jpeg = jpeg
        self.miniatura = imagen.preparingThumbnail(of: CGSize(width: 300, height: 300)) ?? imagen
        self.guardado = guardado
    }

    var imagen: UIImage? { UIImage(data: jpeg) }

    /// Reduce la imagen a `ladoMaximo` px por su lado largo (orientada) y la pasa a JPEG, para no llenar el iPad.
    static let ladoMaximo: CGFloat = 2048

    static func jpeg(de imagen: UIImage) -> Data? {
        let lado = max(imagen.size.width, imagen.size.height)
        guard lado > 0 else { return nil }
        let escala = min(1, ladoMaximo / lado)
        let tamano = CGSize(width: (imagen.size.width * escala).rounded(), height: (imagen.size.height * escala).rounded())
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        let reducida = UIGraphicsImageRenderer(size: tamano, format: formato).image { _ in
            imagen.draw(in: CGRect(origin: .zero, size: tamano))
        }
        return reducida.jpegData(compressionQuality: 0.8)
    }
}
