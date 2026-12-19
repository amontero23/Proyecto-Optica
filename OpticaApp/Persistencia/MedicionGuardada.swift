import Foundation
import SwiftData
import MedicionCore

/// Medición guardada en el iPad. Los datos de la medición van como JSON (`RegistroMedicion`).
@Model
final class MedicionGuardada {
    var fecha: Date
    var cliente: String
    /// Copias de `RegistroMedicion.identificacion` y `notas` (las observaciones), para filtrar la lista sin
    /// decodificar el JSON.
    /// Con valor por defecto para que SwiftData migre solo los datos guardados antes de añadirlas.
    var identificacion: String = ""
    var notas: String = ""
    /// `TipoSesion.rawValue`, para mostrarlo en la lista sin decodificar el JSON.
    var tipoSesion: String
    @Attribute(.externalStorage) var imagenLejosJPEG: Data?
    @Attribute(.externalStorage) var imagenCercaJPEG: Data?
    @Attribute(.externalStorage) var datos: Data
    /// Fotos adjuntas; se borran con la medición. Opcional y con valor por defecto para que SwiftData migre solo.
    @Relationship(deleteRule: .cascade, inverse: \AdjuntoMedicion.medicion) var adjuntos: [AdjuntoMedicion]? = []

    init(fecha: Date, cliente: String, tipoSesion: TipoSesion,
         imagenLejosJPEG: Data?, imagenCercaJPEG: Data?, datos: Data) {
        self.fecha = fecha
        self.cliente = cliente
        self.tipoSesion = tipoSesion.rawValue
        self.imagenLejosJPEG = imagenLejosJPEG
        self.imagenCercaJPEG = imagenCercaJPEG
        self.datos = datos
    }

    var nombreTipoSesion: String { TipoSesion(rawValue: tipoSesion)?.nombre ?? tipoSesion }
}
