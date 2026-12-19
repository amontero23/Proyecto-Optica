import Foundation
import MedicionCore

/// Exporta mediciones guardadas a CSV para analizarlas fuera del iPad (pruebas comparativas con pupilómetro o
/// con otra app). Los resultados se recalculan con los parámetros guardados de cada medición, igual que en
/// pantalla. Formato para Excel en español: separador «;», coma decimal y UTF-8 con BOM.
enum ExportacionCSV {
    static let separador = ";"

    /// Escribe el CSV en un archivo temporal y devuelve su URL, para compartirlo.
    static func archivo(_ mediciones: [MedicionGuardada]) throws -> URL {
        let formato = DateFormatter()
        formato.locale = Locale(identifier: "en_US_POSIX")
        formato.dateFormat = "yyyy-MM-dd_HHmm"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mediciones_\(formato.string(from: .now)).csv")
        var datos = Data([0xEF, 0xBB, 0xBF])   // BOM: sin él Excel lee mal las tildes
        datos.append(Data(texto(mediciones).utf8))
        try datos.write(to: url, options: .atomic)
        return url
    }

    static func texto(_ mediciones: [MedicionGuardada]) -> String {
        var filas = [columnas.map(\.titulo)]
        for guardada in mediciones {
            let registro = try? JSONDecoder().decode(RegistroMedicion.self, from: guardada.datos)
            let resultado: ResultadoMedicion? = registro.flatMap {
                CalculadoraMedicion.calcular(lejos: $0.lejos?.entrada, cerca: $0.cerca?.entrada,
                                             parametros: $0.parametros)
            }
            let fila = Fila(guardada: guardada, registro: registro, resultado: resultado)
            filas.append(columnas.map { $0.valor(fila) })
        }
        return filas.map { $0.map(escapar).joined(separator: separador) }.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: Columnas

    private struct Fila {
        let guardada: MedicionGuardada
        let registro: RegistroMedicion?
        let resultado: ResultadoMedicion?
    }

    private struct Columna {
        let titulo: String
        let valor: (Fila) -> String

        init(_ titulo: String, _ valor: @escaping (Fila) -> String) {
            self.titulo = titulo
            self.valor = valor
        }
    }

    private static let columnas: [Columna] = {
        var c: [Columna] = [
            Columna("Fecha") { fecha($0.guardada.fecha) },
            Columna("Nombre") { $0.guardada.cliente },
            Columna("Identificación") { $0.guardada.identificacion },
            Columna("Tipo de sesión") { $0.guardada.nombreTipoSesion },
            Columna("Tipo de lente") { $0.registro?.parametros.tipoLente.nombre ?? "" },
            Columna("Observaciones") { $0.guardada.notas },
        ]
        c += par("DNP lejos") { $0.dnpLejos }
        c.append(Columna("Distancia pupilar total") { num($0.resultado?.distanciaTotal) })
        c += par("Altura lejos") { $0.alturaLejos }
        c += par("DNP cerca") { $0.dnpCerca }
        c += par("Altura cerca") { $0.alturaCerca }
        c += par("Inset") { $0.inset }
        c += [
            Columna("Cerca medida") { f in f.resultado.map { $0.cercaMedida ? "sí" : "no (estimada)" } ?? "" },
            Columna("Distancia de lectura (cm)") { num($0.resultado?.distanciaLecturaCM) },
            Columna("A") { num($0.resultado?.montura.a) },
            Columna("B") { num($0.resultado?.montura.b) },
            Columna("Puente") { num($0.resultado?.montura.puente) },
            Columna("ED") { num($0.resultado?.montura.ed) },
            Columna("Distancia de vértice") { num($0.resultado?.distanciaVertice) },
            Columna("Ángulo pantoscópico (°)") { num($0.resultado?.anguloPantoscopico) },
            Columna("Curva (°)") { num($0.resultado?.curva) },
        ]
        c += par("Centro de rotación") { $0.centroRotacion }
        c += pupilometro("DNP lejos", \.dnpLejos, total: true)
        c += pupilometro("DNP cerca", \.dnpCerca, total: true)
        c += pupilometro("Altura lejos", \.alturaLejos, total: false)
        c += pupilometro("Altura cerca", \.alturaCerca, total: false)
        c.append(Columna("Fotos adjuntas") { "\($0.guardada.adjuntos?.count ?? 0)" })
        for foto in TipoFoto.allCases { c += diagnostico(foto) }
        c += [
            Columna("Tipo de montura") { $0.registro?.parametros.tipoMontura.nombre ?? "" },
            Columna("Altura del reflejo corneal") { siNo($0.registro?.parametros.usarReflejoCorneal) },
            Columna("Corrección de rotación") { siNo($0.registro?.parametros.corregirRotacionCabeza) },
            Columna("Lejos: escala plano pupila") { siNo($0.registro?.parametros.escalaPlanoPupila) },
            Columna("Lejos: compensar convergencia") { siNo($0.registro?.parametros.compensarConvergencia) },
            Columna("A de la patilla") { num($0.registro?.parametros.anchoAroConocidoMM) },
            Columna("Error") { $0.registro == nil ? "No se pudo leer la medición" : "" },
        ]
        return c
    }()

    /// Lectura del pupilómetro: D, I y, en las DNP, el total.
    private static func pupilometro(_ titulo: String, _ ruta: KeyPath<LecturaPupilometro, ParOjosOpcional>,
                                    total: Bool) -> [Columna] {
        let par = { (f: Fila) in f.registro?.pupilometro?[keyPath: ruta] }
        var c = [Columna("Pupilómetro \(titulo) D") { num(par($0)?.derecho) },
                 Columna("Pupilómetro \(titulo) I") { num(par($0)?.izquierdo) }]
        if total { c.append(Columna("Pupilómetro \(titulo) total") { num(par($0)?.total) }) }
        return c
    }

    /// Dos columnas (D e I) para un valor por ojo.
    private static func par(_ titulo: String, _ valor: @escaping (ResultadoMedicion) -> ParOjos?) -> [Columna] {
        [Columna("\(titulo) D") { num($0.resultado.flatMap(valor)?.derecho) },
         Columna("\(titulo) I") { num($0.resultado.flatMap(valor)?.izquierdo) }]
    }

    /// Datos de los sensores de una foto, para buscar la causa de las diferencias.
    private static func diagnostico(_ foto: TipoFoto) -> [Columna] {
        let p = foto.nombre
        let captura = { (f: Fila) -> CapturaMedicion? in f.registro?.captura(foto) }
        return [
            Columna("\(p): cámara") { f in captura(f).map { ($0.camara ?? .frontal).nombre.lowercased() } ?? "" },
            Columna("\(p): giro de cabeza (°)") { num(captura($0)?.yawCabezaGrados) },
            Columna("\(p): distancia a la montura (mm)") { num(captura($0)?.profundidadPlanoMM, 0) },
            Columna("\(p): mm por px") { num(captura($0)?.mmPorPx, 4) },
            Columna("\(p): inclinación del iPad (°)") { num(captura($0)?.pitchCamaraGrados) },
            Columna("\(p): inclinación del aro (°)") { num(captura($0)?.datosSensor.inclinacionMarcoGrados) },
            Columna("\(p): centro de rotación sin filtrar D") { num(captura($0)?.centroRotacionSinFiltrar?.derecho) },
            Columna("\(p): centro de rotación sin filtrar I") { num(captura($0)?.centroRotacionSinFiltrar?.izquierdo) },
            Columna("\(p): confianza gafas") { num(captura($0)?.confianzaGafas, 2) },
            Columna("\(p): montura detectada") { siNo(captura($0)?.monturaDetectada) },
        ]
    }

    // MARK: Formato

    private static func num(_ valor: Double?, _ decimales: Int = 1) -> String {
        guard let valor, valor.isFinite else { return "" }
        return String(format: "%.\(decimales)f", valor).replacingOccurrences(of: ".", with: ",")
    }

    private static func siNo(_ valor: Bool?) -> String {
        valor.map { $0 ? "sí" : "no" } ?? ""
    }

    private static func fecha(_ fecha: Date) -> String {
        let formato = DateFormatter()
        formato.locale = Locale(identifier: "es_ES")
        formato.dateFormat = "dd/MM/yyyy HH:mm"
        return formato.string(from: fecha)
    }

    /// Entre comillas si el texto lleva separador, comillas o saltos de línea (las notas pueden tenerlos).
    private static func escapar(_ campo: String) -> String {
        guard campo.contains(where: { $0 == ";" || $0 == "\"" || $0.isNewline }) else { return campo }
        return "\"" + campo.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
