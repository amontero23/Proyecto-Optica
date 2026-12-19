import CoreGraphics
import Foundation
import MedicionCore

/// Datos de entrada de una sesión: tipo, parámetros y las capturas de lejos y/o cerca.
/// Los resultados no se guardan; siempre se recalculan desde aquí.
struct RegistroMedicion: Codable {
    var cliente: String = ""
    /// Documento de identidad del cliente. Opcional para que las mediciones guardadas antes sigan abriéndose
    /// (el `Decodable` sintetizado solo tolera la falta de una clave si la propiedad es opcional).
    var identificacion: String?
    /// Observaciones libres del óptico (en la interfaz, «Observaciones»; antes «Notas»).
    var notas: String?
    /// Lectura del pupilómetro, para compararla con la medición. nil si no se anotó (y en los registros antiguos).
    var pupilometro: LecturaPupilometro?
    var tipoSesion: TipoSesion
    var parametros: ParametrosMedicion
    var lejos: CapturaMedicion?
    var cerca: CapturaMedicion?

    init(tipoSesion: TipoSesion, lejos: CapturaMedicion?, cerca: CapturaMedicion?) {
        self.tipoSesion = tipoSesion
        var parametros = ParametrosMedicion()
        parametros.tipoLente = tipoSesion.tipoLentePorDefecto
        self.parametros = parametros
        self.lejos = lejos
        self.cerca = cerca
    }

    func captura(_ foto: TipoFoto) -> CapturaMedicion? {
        foto == .lejos ? lejos : cerca
    }

    mutating func fijarCaptura(_ captura: CapturaMedicion, _ foto: TipoFoto) {
        if foto == .lejos { lejos = captura } else { cerca = captura }
    }

    var fotosDisponibles: [TipoFoto] { TipoFoto.allCases.filter { captura($0) != nil } }
}

/// Una foto: marcas editables y datos de los sensores en el momento de la captura.
struct CapturaMedicion: Codable {
    var marcas: MarcasImagen
    /// Tamaño en píxeles de la imagen orientada.
    var anchoImagen: Double
    var altoImagen: Double
    /// Focal de la cámara en píxeles (promedio de fx y fy).
    var focalPx: Double
    /// Distancia de la cámara al centro de cada globo ocular según ARKit. nil con la cámara trasera.
    var profundidadOjosMM: ParOjos?
    var pitchCamaraGrados: Double
    var yawCabezaGrados: Double
    /// Zona de la foto que se muestra (alrededor de los ojos).
    var recorte: Recorte
    var profundidad: MapaProfundidad?
    /// Si al procesar la foto se encontró el borde inferior de los dos aros. nil en mediciones anteriores.
    var monturaDetectada: Bool? = nil
    /// Confianza del clasificador de Vision de que hay gafas (0–1); nil si no se calculó.
    var confianzaGafas: Double? = nil
    /// Cámara con la que se tomó. nil en mediciones anteriores (todas con la frontal).
    var camara: CamaraCaptura? = nil
}

extension CapturaMedicion {
    var tamanoImagen: CGSize { CGSize(width: anchoImagen, height: altoImagen) }

    func profundidad(en p: Punto) -> Double? {
        profundidad?.profundidad(en: p, anchoImagen: anchoImagen, altoImagen: altoImagen)
    }

    /// Percentil de las muestras de profundidad que se toma como el aro (ver `profundidadBorde`).
    /// Se probó el percentil 20 (lo más cercano) y atrapaba la nariz y las cejas: el centro de rotación salía
    /// 38–47 mm. Con la mediana sale en torno a 27, lo esperable (vértice 12 + 13,5).
    static let percentilAro = 0.5

    /// Profundidad del aro en uno de sus bordes: mediana de las muestras a lo largo del tramo central del borde
    /// (cinco puntos), más estable que un solo punto. Con monturas metálicas finas el aro es más estrecho que la
    /// resolución de TrueDepth, así que la curva y la inclinación medidas pueden no ser fiables (se filtran en
    /// `CalculadoraMedicion`).
    func profundidadBorde(_ aro: Aro, _ borde: BordeAro) -> Double? {
        guard let mapa = profundidad else { return nil }
        let puntos = stride(from: 0.25, through: 0.75, by: 0.125).map { t in
            borde.esVertical
                ? Punto(x: aro[borde], y: aro.superiorY + (aro.inferiorY - aro.superiorY) * t)
                : Punto(x: aro.nasalX + (aro.temporalX - aro.nasalX) * t, y: aro[borde])
        }
        let muestras = puntos.flatMap { mapa.muestras(en: $0, anchoImagen: anchoImagen, altoImagen: altoImagen, radio: 4) }
        return Geometria.percentil(muestras, Self.percentilAro)
    }

    /// Distancia de la cámara al plano de la montura: mediana de la profundidad de los ocho bordes de los aros.
    /// Si no hay mapa de profundidad, se estima a partir de los centros de los ojos de ARKit.
    var profundidadPlanoMM: Double {
        let bordes = Ojo.allCases.flatMap { ojo in BordeAro.allCases.compactMap { profundidadBorde(marcas.aro(ojo), $0) } }
        if let z = Geometria.mediana(bordes) { return z }
        if let ojos = profundidadOjosMM { return ojos.promedio - 25 }
        return 450
    }

    var mmPorPx: Double { profundidadPlanoMM / focalPx }

    /// Profundidad del plano de un solo aro: mediana de sus cuatro bordes, o `porDefecto` si no hay muestras.
    private func profundidadAro(_ ojo: Ojo, porDefecto: Double) -> Double {
        let bordes = BordeAro.allCases.compactMap { profundidadBorde(marcas.aro(ojo), $0) }
        return Geometria.mediana(bordes) ?? porDefecto
    }

    /// Centro del globo ocular (ARKit) menos el plano del aro delante de ese ojo, sin filtrar (para diagnóstico).
    /// Se usa la profundidad del aro de cada ojo: con la cabeza girada un ojo queda más cerca que el otro, y
    /// restar a los dos el mismo plano reparte esa diferencia entre ellos.
    var centroRotacionSinFiltrar: ParOjos? {
        guard let ojos = profundidadOjosMM else { return nil }
        let z = profundidadPlanoMM
        return ParOjos(derecho: ojos.derecho - profundidadAro(.derecho, porDefecto: z),
                       izquierdo: ojos.izquierdo - profundidadAro(.izquierdo, porDefecto: z))
    }

    var datosSensor: DatosSensor {
        let z = profundidadPlanoMM
        let k = z / focalPx

        var erc: ParOjos?
        if let valor = centroRotacionSinFiltrar,
           (15...35).contains(valor.derecho), (15...35).contains(valor.izquierdo) { erc = valor }

        var inclinaciones: [Double] = []
        var curvas: [Double] = []
        for ojo in Ojo.allCases {
            let aro = marcas.aro(ojo)
            if let sup = profundidadBorde(aro, .superior), let inf = profundidadBorde(aro, .inferior) {
                inclinaciones.append(Geometria.inclinacion(profundidadInicioMM: sup, profundidadFinMM: inf,
                                                           separacionMM: aro.altoPx * k))
            }
            if let nas = profundidadBorde(aro, .nasal), let tem = profundidadBorde(aro, .temporal) {
                curvas.append(Geometria.inclinacion(profundidadInicioMM: nas, profundidadFinMM: tem,
                                                    separacionMM: aro.anchoPx * k))
            }
        }
        let promedio = { (v: [Double]) -> Double? in v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }

        return DatosSensor(mmPorPx: k,
                           profundidadPlanoMM: z,
                           ercMedidoMM: erc,
                           inclinacionMarcoGrados: promedio(inclinaciones),
                           pitchCamaraGrados: pitchCamaraGrados,
                           curvaMedidaGrados: promedio(curvas),
                           yawCabezaGrados: yawCabezaGrados,
                           // El centro óptico real se desvía del centro de la imagen solo unos píxeles.
                           centroOptico: Punto(x: anchoImagen / 2, y: altoImagen / 2))
    }

    var entrada: EntradaFoto { EntradaFoto(marcas: marcas, sensor: datosSensor) }

    /// Aviso si la línea entre pupilas no está horizontal (cabeza ladeada).
    var avisoInclinacionLateral: String? {
        let grados = abs(ValidadorCaptura.inclinacionLateralGrados(marcas.pupilaDerecha, marcas.pupilaIzquierda))
        return grados > ValidadorCaptura.maxRollGrados ? "La cabeza está ladeada \(Int(grados.rounded()))°; las alturas pueden no ser fiables." : nil
    }

    static let mensajeSinMontura = "No se detectó la montura. Comprueba que el cliente la lleva puesta y ajusta los aros "
        + "en «Ajustar marcas»: sin montura, la altura y las medidas del aro no son válidas."

    var avisoSinMontura: String? { monturaDetectada == false ? Self.mensajeSinMontura : nil }
}

struct Recorte: Codable {
    var x: Double
    var y: Double
    var ancho: Double
    var alto: Double

    var rect: CGRect { CGRect(x: x, y: y, width: ancho, height: alto) }

    /// Recorte panorámico (2,6:1) con los ojos a media altura. Mide 3,2 veces la distancia entre pupilas de ancho,
    /// así que deja unas 0,6 veces esa distancia (≈ 38 mm) por encima de las pupilas: caben el aro, que empieza
    /// unos 16 mm por encima, y las cotas de DNP y del puente dibujadas sobre él. Por debajo llega a la nariz.
    static func alrededorDeOjos(_ d: Punto, _ i: Punto, anchoImagen: Double, altoImagen: Double) -> Recorte {
        let distancia = max(abs(i.x - d.x), 1)
        let ancho = min(distancia * 3.2, anchoImagen)
        let alto = min(ancho / 2.6, altoImagen)
        let cx = (d.x + i.x) / 2
        let cy = (d.y + i.y) / 2
        let x = min(max(cx - ancho / 2, 0), anchoImagen - ancho)
        let y = min(max(cy - alto / 2, 0), altoImagen - alto)
        return Recorte(x: x, y: y, ancho: ancho, alto: alto)
    }
}

/// Mapa de profundidad (TrueDepth o LiDAR) ya orientado igual que la imagen, en milímetros.
struct MapaProfundidad: Codable {
    let ancho: Int
    let alto: Int
    var valoresMM: [Float]

    init(ancho: Int, alto: Int, valoresMM: [Float]) {
        self.ancho = ancho
        self.alto = alto
        self.valoresMM = valoresMM
    }

    private enum CodingKeys: String, CodingKey { case ancho, alto, datos }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ancho = try c.decode(Int.self, forKey: .ancho)
        alto = try c.decode(Int.self, forKey: .alto)
        let datos = try c.decode(Data.self, forKey: .datos)
        var valores = [Float](repeating: .nan, count: datos.count / MemoryLayout<Float>.size)
        _ = valores.withUnsafeMutableBytes { datos.copyBytes(to: $0) }
        valoresMM = valores
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ancho, forKey: .ancho)
        try c.encode(alto, forKey: .alto)
        try c.encode(valoresMM.withUnsafeBufferPointer { Data(buffer: $0) }, forKey: .datos)
    }

    /// Mediana de la profundidad válida alrededor de un punto de la imagen.
    func profundidad(en p: Punto, anchoImagen: Double, altoImagen: Double, radio: Int = 3) -> Double? {
        Geometria.mediana(muestras(en: p, anchoImagen: anchoImagen, altoImagen: altoImagen, radio: radio))
    }

    /// Profundidades válidas (mm) en un cuadrado de lado 2·radio+1 alrededor de un punto de la imagen.
    func muestras(en p: Punto, anchoImagen: Double, altoImagen: Double, radio: Int) -> [Double] {
        guard p.x.isFinite, p.y.isFinite, anchoImagen > 0, altoImagen > 0 else { return [] }
        let x = Int(p.x / anchoImagen * Double(ancho))
        let y = Int(p.y / altoImagen * Double(alto))
        var muestras: [Double] = []
        for dy in -radio...radio {
            for dx in -radio...radio {
                let xx = x + dx, yy = y + dy
                guard xx >= 0, xx < ancho, yy >= 0, yy < alto else { continue }
                let v = valoresMM[yy * ancho + xx]
                if v.isFinite, v > 100, v < 2000 { muestras.append(Double(v)) }
            }
        }
        return muestras
    }
}
