import Foundation
import Observation
import SwiftData
import UIKit
import MedicionCore

/// Elemento que se puede arrastrar sobre la foto.
enum Asa: Hashable, Identifiable {
    case pupila(Ojo)
    case borde(Ojo, BordeAro)

    var id: String {
        switch self {
        case .pupila(let o): return "pupila-\(o.rawValue)"
        case .borde(let o, let b): return "borde-\(o.rawValue)-\(b.rawValue)"
        }
    }

    static var todas: [Asa] {
        Ojo.allCases.flatMap { ojo -> [Asa] in
            [Asa.pupila(ojo)] + BordeAro.allCases.map { Asa.borde(ojo, $0) }
        }
    }
}

/// Foto ya procesada, lista para añadirse a una sesión.
struct FotoProcesada {
    let imagen: UIImage
    let captura: CapturaMedicion
}

/// Estado de una medición abierta: las fotos, las marcas editables y los resultados calculados.
@Observable
final class SesionMedicion: Identifiable {
    private(set) var imagenes: [TipoFoto: UIImage]
    var registro: RegistroMedicion
    @ObservationIgnored var guardada: MedicionGuardada?

    init(tipoSesion: TipoSesion, fotos: [TipoFoto: FotoProcesada]) {
        imagenes = fotos.mapValues(\.imagen)
        registro = RegistroMedicion(tipoSesion: tipoSesion, lejos: fotos[.lejos]?.captura, cerca: fotos[.cerca]?.captura)
    }

    init(guardada: MedicionGuardada) throws {
        registro = try JSONDecoder().decode(RegistroMedicion.self, from: guardada.datos)
        var imagenes: [TipoFoto: UIImage] = [:]
        for (foto, datos) in [(TipoFoto.lejos, guardada.imagenLejosJPEG), (.cerca, guardada.imagenCercaJPEG)] {
            guard let datos else { continue }
            guard let imagen = UIImage(data: datos) else { throw ErrorMedicion.imagenDanada }
            imagenes[foto] = imagen
        }
        self.imagenes = imagenes
        self.guardada = guardada
    }

    // MARK: Resultados

    var resultado: ResultadoMedicion? {
        CalculadoraMedicion.calcular(lejos: registro.lejos?.entrada, cerca: registro.cerca?.entrada,
                                     parametros: registro.parametros)
    }

    /// Punto de cerca sobre la foto de lejos.
    func puntoCerca(_ ojo: Ojo, resultado: ResultadoMedicion) -> Punto? {
        guard let lejos = registro.lejos else { return nil }
        return CalculadoraMedicion.puntoCerca(ojo, marcasLejos: lejos.marcas, resultado: resultado,
                                              parametros: registro.parametros, mmPorPx: lejos.mmPorPx)
    }

    // MARK: Edición

    func posicion(_ asa: Asa, en foto: TipoFoto) -> Punto? {
        guard let captura = registro.captura(foto) else { return nil }
        switch asa {
        case .pupila(let ojo):
            return captura.marcas.referencia(ojo, usarReflejo: registro.parametros.usarReflejoCorneal)
        case .borde(let ojo, let borde):
            return captura.marcas.aro(ojo).puntoMedio(borde)
        }
    }

    func mover(_ asa: Asa, en foto: TipoFoto, a p: Punto) {
        guard var captura = registro.captura(foto) else { return }
        let x = min(max(p.x, 0), captura.anchoImagen)
        let y = min(max(p.y, 0), captura.altoImagen)
        switch asa {
        case .pupila(let ojo):
            if registro.parametros.usarReflejoCorneal {
                captura.marcas.fijarReflejo(ojo, Punto(x: x, y: y))
            } else {
                captura.marcas.fijarPupila(ojo, Punto(x: x, y: y))
            }
        case .borde(let ojo, let borde):
            var aro = captura.marcas.aro(ojo)
            aro[borde] = borde.esVertical ? x : y
            captura.marcas.fijarAro(ojo, aro)
            captura.monturaDetectada = nil   // el óptico ya colocó el aro a mano: el aviso deja de aplicar
        }
        registro.fijarCaptura(captura, foto)
    }

    func intercambiarOjos(en foto: TipoFoto) {
        guard var captura = registro.captura(foto) else { return }
        captura.marcas.intercambiarOjos()
        registro.fijarCaptura(captura, foto)
    }

    // MARK: Guardado

    func guardar(en contexto: ModelContext) throws {
        let datos = try JSONEncoder().encode(registro)
        if let g = guardada {
            g.cliente = registro.cliente
            g.datos = datos
        } else {
            let jpeg = { (foto: TipoFoto) -> Data? in self.imagenes[foto]?.jpegData(compressionQuality: 0.92) }
            let g = MedicionGuardada(fecha: .now, cliente: registro.cliente, tipoSesion: registro.tipoSesion,
                                     imagenLejosJPEG: jpeg(.lejos), imagenCercaJPEG: jpeg(.cerca), datos: datos)
            contexto.insert(g)
            guardada = g
        }
        try contexto.save()
    }
}

enum ErrorMedicion: LocalizedError {
    case imagenDanada

    var errorDescription: String? {
        switch self {
        case .imagenDanada: return "No se pudo leer la imagen de la medición."
        }
    }
}
