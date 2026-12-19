import Foundation
import Observation
import SwiftData
import UIKit
import MedicionCore

/// Elemento que se puede arrastrar sobre la foto.
enum Asa: Hashable, Identifiable {
    case pupila(Ojo)
    case borde(Ojo, BordeAro)
    /// Línea del borde del párpado inferior (solo se mueve en vertical).
    case parpado(Ojo)

    var id: String {
        switch self {
        case .pupila(let o): return "pupila-\(o.rawValue)"
        case .borde(let o, let b): return "borde-\(o.rawValue)-\(b.rawValue)"
        case .parpado(let o): return "parpado-\(o.rawValue)"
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
    /// Fotos adjuntas. Se sincronizan con `MedicionGuardada.adjuntos` al guardar.
    var adjuntos: [AdjuntoSesion] = []
    @ObservationIgnored var guardada: MedicionGuardada?
    /// Fotos repetidas desde que se abrió la medición: al guardar hay que reescribir su JPEG.
    @ObservationIgnored private var fotosRepetidas: Set<TipoFoto> = []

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
        adjuntos = (guardada.adjuntos ?? [])
            .sorted { $0.fecha < $1.fecha }
            .compactMap { AdjuntoSesion(jpeg: $0.jpeg, guardado: $0) }
    }

    // MARK: Resultados

    var resultado: ResultadoMedicion? {
        CalculadoraMedicion.calcular(lejos: registro.lejos?.entrada, cerca: registro.cerca?.entrada,
                                     parametros: registro.parametros)
    }

    /// Escala de una foto, calibrada con el ancho de aro conocido si se indicó (la misma que usa el cálculo).
    func mmPorPx(_ foto: TipoFoto) -> Double? {
        guard let captura = registro.captura(foto) else { return nil }
        return CalculadoraMedicion.calibrar(captura.entrada, parametros: registro.parametros).sensor.mmPorPx
    }

    /// Punto de cerca sobre la foto de lejos.
    func puntoCerca(_ ojo: Ojo, resultado: ResultadoMedicion) -> Punto? {
        guard let lejos = registro.lejos, let k = mmPorPx(.lejos) else { return nil }
        return CalculadoraMedicion.puntoCerca(ojo, marcasLejos: lejos.marcas, resultado: resultado,
                                              parametros: registro.parametros, mmPorPx: k)
    }

    /// Centro de la zona de cerca con la longitud de pasillo elegida, sobre la foto de lejos.
    func puntoPasillo(_ ojo: Ojo, resultado: ResultadoMedicion) -> Punto? {
        guard let lejos = registro.lejos, let k = mmPorPx(.lejos) else { return nil }
        return CalculadoraMedicion.puntoPasillo(ojo, marcasLejos: lejos.marcas, resultado: resultado,
                                                parametros: registro.parametros, mmPorPx: k)
    }

    /// Borde del párpado inferior: el marcado o, en mediciones anteriores, 5 mm bajo la pupila como punto de partida.
    func parpadoY(_ ojo: Ojo, en foto: TipoFoto) -> Double? {
        guard let captura = registro.captura(foto) else { return nil }
        if let y = captura.marcas.parpadoY(ojo) { return y }
        return captura.marcas.pupila(ojo).y + 5 / (mmPorPx(foto) ?? captura.mmPorPx)
    }

    // MARK: Edición

    func posicion(_ asa: Asa, en foto: TipoFoto) -> Punto? {
        guard let captura = registro.captura(foto) else { return nil }
        switch asa {
        case .pupila(let ojo):
            return captura.marcas.referencia(ojo, usarReflejo: registro.parametros.usarReflejoCorneal)
        case .borde(let ojo, let borde):
            return captura.marcas.aro(ojo).puntoMedio(borde)
        case .parpado(let ojo):
            return parpadoY(ojo, en: foto).map { Punto(x: captura.marcas.pupila(ojo).x, y: $0) }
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
        case .parpado(let ojo):
            captura.marcas.fijarParpadoY(ojo, y)
        }
        registro.fijarCaptura(captura, foto)
    }

    func intercambiarOjos(en foto: TipoFoto) {
        guard var captura = registro.captura(foto) else { return }
        captura.marcas.intercambiarOjos()
        registro.fijarCaptura(captura, foto)
    }

    /// Sustituye una foto por otra recién tomada. Se pierden los ajustes manuales de esa foto; la otra foto
    /// y los parámetros se conservan.
    func repetirFoto(_ foto: TipoFoto, con nueva: FotoProcesada) {
        imagenes[foto] = nueva.imagen
        registro.fijarCaptura(nueva.captura, foto)
        fotosRepetidas.insert(foto)
    }

    // MARK: Guardado

    func guardar(en contexto: ModelContext) throws {
        let datos = try JSONEncoder().encode(registro)
        let jpeg = { (foto: TipoFoto) -> Data? in self.imagenes[foto]?.jpegData(compressionQuality: 0.92) }
        if let g = guardada {
            g.cliente = registro.cliente
            g.identificacion = registro.identificacion ?? ""
            g.notas = registro.notas ?? ""
            g.datos = datos
            if fotosRepetidas.contains(.lejos) { g.imagenLejosJPEG = jpeg(.lejos) }
            if fotosRepetidas.contains(.cerca) { g.imagenCercaJPEG = jpeg(.cerca) }
            fotosRepetidas = []
        } else {
            let g = MedicionGuardada(fecha: .now, cliente: registro.cliente, tipoSesion: registro.tipoSesion,
                                     imagenLejosJPEG: jpeg(.lejos), imagenCercaJPEG: jpeg(.cerca), datos: datos)
            g.identificacion = registro.identificacion ?? ""
            g.notas = registro.notas ?? ""
            contexto.insert(g)
            guardada = g
        }
        if let g = guardada { sincronizarAdjuntos(con: g, en: contexto) }
        try contexto.save()
    }

    /// Borra los adjuntos quitados en la sesión y guarda los nuevos.
    private func sincronizarAdjuntos(con g: MedicionGuardada, en contexto: ModelContext) {
        let conservados = Set(adjuntos.compactMap { $0.guardado?.persistentModelID })
        for adjunto in g.adjuntos ?? [] where !conservados.contains(adjunto.persistentModelID) {
            contexto.delete(adjunto)
        }
        for i in adjuntos.indices where adjuntos[i].guardado == nil {
            let nuevo = AdjuntoMedicion(jpeg: adjuntos[i].jpeg)
            contexto.insert(nuevo)
            nuevo.medicion = g
            adjuntos[i].guardado = nuevo
        }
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
