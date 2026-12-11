import Foundation

/// Punto en píxeles de la imagen ya orientada (origen arriba a la izquierda, y hacia abajo).
public struct Punto: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distancia(a otro: Punto) -> Double {
        hypot(x - otro.x, y - otro.y)
    }
}

/// Ojo del paciente (no del observador). En una imagen sin espejo, el ojo derecho aparece a la izquierda.
public enum Ojo: String, Codable, CaseIterable, Sendable {
    case derecho
    case izquierdo

    public var abreviatura: String { self == .derecho ? "D" : "I" }
}

/// Un valor por cada ojo.
public struct ParOjos: Codable, Equatable, Sendable {
    public var derecho: Double
    public var izquierdo: Double

    public init(derecho: Double, izquierdo: Double) {
        self.derecho = derecho
        self.izquierdo = izquierdo
    }

    public init(ambos valor: Double) {
        self.init(derecho: valor, izquierdo: valor)
    }

    public subscript(ojo: Ojo) -> Double {
        get { ojo == .derecho ? derecho : izquierdo }
        set {
            if ojo == .derecho { derecho = newValue } else { izquierdo = newValue }
        }
    }

    public var suma: Double { derecho + izquierdo }
    public var promedio: Double { suma / 2 }

    public func mapear(_ f: (Ojo, Double) -> Double) -> ParOjos {
        ParOjos(derecho: f(.derecho, derecho), izquierdo: f(.izquierdo, izquierdo))
    }
}

public enum BordeAro: String, Codable, CaseIterable, Sendable {
    case nasal, temporal, superior, inferior

    public var esVertical: Bool { self == .nasal || self == .temporal }
}

/// Rectángulo del sistema boxing de un aro, en píxeles de imagen.
public struct Aro: Codable, Equatable, Sendable {
    public var nasalX: Double
    public var temporalX: Double
    public var superiorY: Double
    public var inferiorY: Double

    public init(nasalX: Double, temporalX: Double, superiorY: Double, inferiorY: Double) {
        self.nasalX = nasalX
        self.temporalX = temporalX
        self.superiorY = superiorY
        self.inferiorY = inferiorY
    }

    public var anchoPx: Double { abs(temporalX - nasalX) }
    public var altoPx: Double { abs(inferiorY - superiorY) }
    public var centro: Punto { Punto(x: (nasalX + temporalX) / 2, y: (superiorY + inferiorY) / 2) }

    public subscript(borde: BordeAro) -> Double {
        get {
            switch borde {
            case .nasal: return nasalX
            case .temporal: return temporalX
            case .superior: return superiorY
            case .inferior: return inferiorY
            }
        }
        set {
            switch borde {
            case .nasal: nasalX = newValue
            case .temporal: temporalX = newValue
            case .superior: superiorY = newValue
            case .inferior: inferiorY = newValue
            }
        }
    }

    /// Punto medio de un borde (donde se dibuja el asa para arrastrarlo y se muestrea la profundidad).
    public func puntoMedio(_ borde: BordeAro) -> Punto {
        let c = centro
        switch borde {
        case .nasal: return Punto(x: nasalX, y: c.y)
        case .temporal: return Punto(x: temporalX, y: c.y)
        case .superior: return Punto(x: c.x, y: superiorY)
        case .inferior: return Punto(x: c.x, y: inferiorY)
        }
    }
}

/// Marcas colocadas sobre la foto: pupilas, reflejos corneales y aros de la montura.
public struct MarcasImagen: Codable, Equatable, Sendable {
    public var pupilaDerecha: Punto
    public var pupilaIzquierda: Punto
    public var reflejoDerecho: Punto?
    public var reflejoIzquierdo: Punto?
    public var aroDerecho: Aro
    public var aroIzquierdo: Aro
    /// Altura (y en píxeles) del borde del párpado inferior de cada ojo. Es solo una guía visual, que ayuda a
    /// situar el segmento de los bifocales; no interviene en ninguna medida. nil en mediciones anteriores.
    public var parpadoDerechoY: Double?
    public var parpadoIzquierdoY: Double?

    public init(pupilaDerecha: Punto, pupilaIzquierda: Punto,
                reflejoDerecho: Punto? = nil, reflejoIzquierdo: Punto? = nil,
                aroDerecho: Aro, aroIzquierdo: Aro,
                parpadoDerechoY: Double? = nil, parpadoIzquierdoY: Double? = nil) {
        self.pupilaDerecha = pupilaDerecha
        self.pupilaIzquierda = pupilaIzquierda
        self.reflejoDerecho = reflejoDerecho
        self.reflejoIzquierdo = reflejoIzquierdo
        self.aroDerecho = aroDerecho
        self.aroIzquierdo = aroIzquierdo
        self.parpadoDerechoY = parpadoDerechoY
        self.parpadoIzquierdoY = parpadoIzquierdoY
    }

    public func parpadoY(_ ojo: Ojo) -> Double? { ojo == .derecho ? parpadoDerechoY : parpadoIzquierdoY }

    public mutating func fijarParpadoY(_ ojo: Ojo, _ y: Double?) {
        if ojo == .derecho { parpadoDerechoY = y } else { parpadoIzquierdoY = y }
    }

    public func pupila(_ ojo: Ojo) -> Punto { ojo == .derecho ? pupilaDerecha : pupilaIzquierda }

    public mutating func fijarPupila(_ ojo: Ojo, _ p: Punto) {
        if ojo == .derecho { pupilaDerecha = p } else { pupilaIzquierda = p }
    }

    public func reflejo(_ ojo: Ojo) -> Punto? { ojo == .derecho ? reflejoDerecho : reflejoIzquierdo }

    public mutating func fijarReflejo(_ ojo: Ojo, _ p: Punto?) {
        if ojo == .derecho { reflejoDerecho = p } else { reflejoIzquierdo = p }
    }

    public func aro(_ ojo: Ojo) -> Aro { ojo == .derecho ? aroDerecho : aroIzquierdo }

    public mutating func fijarAro(_ ojo: Ojo, _ aro: Aro) {
        if ojo == .derecho { aroDerecho = aro } else { aroIzquierdo = aro }
    }

    /// Punto de referencia del ojo: el reflejo corneal si se pide y existe; si no, la pupila.
    public func referencia(_ ojo: Ojo, usarReflejo: Bool) -> Punto {
        if usarReflejo, let r = reflejo(ojo) { return r }
        return pupila(ojo)
    }

    /// Centro del puente: punto medio entre los bordes nasales de los dos aros.
    public var centroPuenteX: Double { (aroDerecho.nasalX + aroIzquierdo.nasalX) / 2 }

    /// Intercambia derecho e izquierdo (por si la imagen salió en espejo).
    public mutating func intercambiarOjos() {
        swap(&pupilaDerecha, &pupilaIzquierda)
        swap(&reflejoDerecho, &reflejoIzquierdo)
        swap(&aroDerecho, &aroIzquierdo)
        swap(&parpadoDerechoY, &parpadoIzquierdoY)
    }

    /// Aros iniciales a partir de las pupilas, con medidas típicas de montura
    /// (puente 18 mm, aro 50 × 37 mm). El usuario los ajusta después.
    public static func estimacionInicial(pupilaDerecha d: Punto, pupilaIzquierda i: Punto,
                                         mmPorPx k: Double) -> MarcasImagen {
        let px = { (mm: Double) in mm / k }
        let direccion: Double = i.x >= d.x ? 1 : -1   // hacia dónde queda el ojo izquierdo en la imagen
        let centroX = (d.x + i.x) / 2
        let yMedia = (d.y + i.y) / 2

        func aro(lado: Double) -> Aro {
            let nasal = centroX + lado * direccion * px(9)
            let temporal = nasal + lado * direccion * px(50)
            return Aro(nasalX: nasal, temporalX: temporal,
                       superiorY: yMedia - px(16), inferiorY: yMedia + px(21))
        }

        return MarcasImagen(pupilaDerecha: d, pupilaIzquierda: i,
                            aroDerecho: aro(lado: -1), aroIzquierdo: aro(lado: 1))
    }
}

/// Cada foto de una sesión.
public enum TipoFoto: String, Codable, CaseIterable, Identifiable, Sendable {
    /// iPad a la altura de los ojos, en horizontal o en vertical; el cliente mira al frente.
    case lejos
    /// El cliente sostiene el iPad en vertical en posición de lectura y mira a la cámara.
    case cerca

    public var id: String { rawValue }

    public var nombre: String { self == .lejos ? "Lejos" : "Cerca" }
}

/// Cámara con la que se tomó una foto.
/// - frontal: TrueDepth con seguimiento facial de ARKit (centros de los ojos y pose de la cabeza).
/// - trasera: cámara principal con LiDAR. Tiene más resolución, pero ARKit no sigue la cara: el giro de la cabeza
///   sale de Vision y no se mide el centro de rotación.
public enum CamaraCaptura: String, Codable, CaseIterable, Sendable {
    case frontal
    case trasera

    public var nombre: String { self == .frontal ? "Frontal" : "Trasera" }
}

/// Tipo de sesión: qué fotos hay que tomar.
public enum TipoSesion: String, Codable, CaseIterable, Identifiable, Sendable {
    case lejos
    case cerca
    case progresivo

    public var id: String { rawValue }

    public var nombre: String {
        switch self {
        case .lejos: return "Visión de lejos"
        case .cerca: return "Visión de cerca"
        case .progresivo: return "Progresivos (lejos + cerca)"
        }
    }

    public var fotos: [TipoFoto] {
        switch self {
        case .lejos: return [.lejos]
        case .cerca: return [.cerca]
        case .progresivo: return [.lejos, .cerca]
        }
    }

    public var tipoLentePorDefecto: TipoLente {
        switch self {
        case .lejos, .cerca: return .monofocal
        case .progresivo: return .progresivo
        }
    }
}

public enum TipoLente: String, Codable, CaseIterable, Sendable {
    case monofocal, bifocal, progresivo

    public var nombre: String {
        switch self {
        case .monofocal: return "Monofocal"
        case .bifocal: return "Bifocal"
        case .progresivo: return "Progresivo"
        }
    }
}

public enum TipoMontura: String, Codable, CaseIterable, Sendable {
    case metal, pasta, ranurada, alAire

    public var nombre: String {
        switch self {
        case .metal: return "Metal"
        case .pasta: return "Pasta"
        case .ranurada: return "Ranurada"
        case .alAire: return "Al aire"
        }
    }
}

/// Parámetros que elige o corrige el usuario.
public struct ParametrosMedicion: Codable, Equatable, Sendable {
    public var tipoLente: TipoLente = .progresivo
    public var tipoMontura: TipoMontura = .metal
    public var biselMM: Double = 0.4
    /// Solo se usa para estimar la cerca cuando no hay foto de cerca.
    public var distanciaLecturaCM: Double = 40
    /// Longitud del pasillo del progresivo: de la cruz de montaje (pupila de lejos) a la zona de cerca. El óptico
    /// elige la que deja el punto de cerca medido dentro del círculo de cerca (`CalculadoraMedicion.puntoPasillo`).
    /// Sin foto de cerca, además, estima la altura de cerca.
    public var corredorMM: Double = 16
    /// Si es nil se usa la medida con el sensor (o el valor por defecto).
    public var distanciaVerticeManualMM: Double?
    public var anguloPantoscopicoManualGrados: Double?
    public var curvaManualGrados: Double?
    public var usarReflejoCorneal: Bool = false
    public var corregirRotacionCabeza: Bool = true
    /// Foto de lejos: las pupilas están ~15 mm detrás de la montura, así que se escalan con su propia profundidad.
    public var escalaPlanoPupila: Bool = true
    /// Foto de lejos: el cliente mira la cámara (a unos 40 cm), no el infinito; se compensa esa convergencia.
    public var compensarConvergencia: Bool = true
    /// Ancho del aro (A) impreso en la patilla. Si se indica, fija la escala de cada foto con el ancho de los
    /// recuadros de los aros en lugar de con la profundidad del sensor (ver `CalculadoraMedicion.calibrar`).
    public var anchoAroConocidoMM: Double?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case tipoLente, tipoMontura, biselMM, distanciaLecturaCM, corredorMM, distanciaVerticeManualMM
        case anguloPantoscopicoManualGrados, curvaManualGrados, usarReflejoCorneal, corregirRotacionCabeza
        case escalaPlanoPupila, compensarConvergencia, anchoAroConocidoMM
    }

    /// Cada campo es opcional al leer, para que las mediciones guardadas antes de añadir uno sigan abriéndose.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ParametrosMedicion()
        tipoLente = try c.decodeIfPresent(TipoLente.self, forKey: .tipoLente) ?? d.tipoLente
        tipoMontura = try c.decodeIfPresent(TipoMontura.self, forKey: .tipoMontura) ?? d.tipoMontura
        biselMM = try c.decodeIfPresent(Double.self, forKey: .biselMM) ?? d.biselMM
        distanciaLecturaCM = try c.decodeIfPresent(Double.self, forKey: .distanciaLecturaCM) ?? d.distanciaLecturaCM
        corredorMM = try c.decodeIfPresent(Double.self, forKey: .corredorMM) ?? d.corredorMM
        distanciaVerticeManualMM = try c.decodeIfPresent(Double.self, forKey: .distanciaVerticeManualMM)
        anguloPantoscopicoManualGrados = try c.decodeIfPresent(Double.self, forKey: .anguloPantoscopicoManualGrados)
        curvaManualGrados = try c.decodeIfPresent(Double.self, forKey: .curvaManualGrados)
        usarReflejoCorneal = try c.decodeIfPresent(Bool.self, forKey: .usarReflejoCorneal) ?? d.usarReflejoCorneal
        corregirRotacionCabeza = try c.decodeIfPresent(Bool.self, forKey: .corregirRotacionCabeza) ?? d.corregirRotacionCabeza
        escalaPlanoPupila = try c.decodeIfPresent(Bool.self, forKey: .escalaPlanoPupila) ?? d.escalaPlanoPupila
        compensarConvergencia = try c.decodeIfPresent(Bool.self, forKey: .compensarConvergencia) ?? d.compensarConvergencia
        anchoAroConocidoMM = try c.decodeIfPresent(Double.self, forKey: .anchoAroConocidoMM)
    }
}

/// Datos obtenidos de los sensores en el momento de la captura.
public struct DatosSensor: Codable, Equatable, Sendable {
    /// Milímetros por píxel en el plano de la montura (profundidad / focal).
    public var mmPorPx: Double
    /// Distancia de la cámara al plano de la montura. En la foto de cerca es la distancia de lectura.
    public var profundidadPlanoMM: Double?
    /// Distancia del plano de la montura al centro de rotación de cada ojo, si se pudo medir.
    public var ercMedidoMM: ParOjos?
    /// Inclinación del plano de la montura respecto a la cámara (positivo: borde inferior más lejos).
    public var inclinacionMarcoGrados: Double?
    /// Ángulo del eje de la cámara sobre la horizontal (positivo: mira hacia arriba).
    public var pitchCamaraGrados: Double
    /// Curva (galbo) medida con profundidad: positivo si el borde temporal queda más lejos que el nasal.
    public var curvaMedidaGrados: Double?
    /// Giro de la cabeza alrededor del eje vertical: positivo hacia la derecha del cliente
    /// (ver `Geometria.proyectarConRotacion`).
    public var yawCabezaGrados: Double
    /// Punto de la imagen por donde pasa el eje de la cámara (centro óptico), en píxeles. Hace falta para
    /// corregir la escala de lejos, que depende de la distancia a ese eje. nil: no se corrige.
    public var centroOptico: Punto?

    public init(mmPorPx: Double, profundidadPlanoMM: Double? = nil, ercMedidoMM: ParOjos? = nil,
                inclinacionMarcoGrados: Double? = nil, pitchCamaraGrados: Double = 0,
                curvaMedidaGrados: Double? = nil, yawCabezaGrados: Double = 0, centroOptico: Punto? = nil) {
        self.mmPorPx = mmPorPx
        self.profundidadPlanoMM = profundidadPlanoMM
        self.ercMedidoMM = ercMedidoMM
        self.inclinacionMarcoGrados = inclinacionMarcoGrados
        self.pitchCamaraGrados = pitchCamaraGrados
        self.curvaMedidaGrados = curvaMedidaGrados
        self.yawCabezaGrados = yawCabezaGrados
        self.centroOptico = centroOptico
    }
}

public struct MedidasMontura: Codable, Equatable, Sendable {
    /// Ancho del aro (A).
    public var a: Double
    /// Alto del aro (B).
    public var b: Double
    /// Puente (P / DBL).
    public var puente: Double
    /// Diámetro efectivo estimado (ED).
    public var ed: Double
}

/// Marcas y datos de sensor de una foto.
public struct EntradaFoto: Equatable, Sendable {
    public var marcas: MarcasImagen
    public var sensor: DatosSensor

    public init(marcas: MarcasImagen, sensor: DatosSensor) {
        self.marcas = marcas
        self.sensor = sensor
    }
}

/// Resultados. Los campos de lejos son nil si no hay foto de lejos; los de cerca, si no hay foto de cerca
/// ni se pudieron estimar (lente monofocal).
public struct ResultadoMedicion: Codable, Equatable, Sendable {
    public var dnpLejos: ParOjos?
    public var alturaLejos: ParOjos?
    public var distanciaTotal: Double?
    public var centroRotacion: ParOjos
    public var inset: ParOjos?
    public var dnpCerca: ParOjos?
    public var alturaCerca: ParOjos?
    /// Distancia de lectura en cm: medida en la foto de cerca o la del parámetro si se estimó.
    public var distanciaLecturaCM: Double?
    /// true si los valores de cerca salen de una foto de cerca; false si se estimaron desde la de lejos.
    public var cercaMedida: Bool
    public var montura: MedidasMontura
    public var anguloPantoscopico: Double?
    public var distanciaVertice: Double
    public var curva: Double?
}

public enum ConstantesOpticas {
    /// Distancia aproximada del vértice corneal al centro de rotación del ojo.
    public static let corneaACentroRotacionMM = 13.5
    /// Distancia aproximada de la córnea a la pupila de entrada.
    public static let corneaAPupilaMM = 3.0
    /// Distancia de vértice que se usa si no hay medida ni valor manual.
    public static let verticePorDefectoMM = 12.0
    public static let rangoVerticeMM = 5.0...25.0
    /// Valores medidos con profundidad por encima de estos límites se descartan (las monturas oftálmicas tienen
    /// curvas de 0–15° y ángulos pantoscópicos de 0–15°): suelen salir de medir lo que hay detrás del aro.
    public static let maxCurvaMedidaGrados = 20.0
    public static let maxInclinacionMarcoGrados = 20.0
    /// Radio del círculo que representa la zona de cerca del progresivo sobre la foto.
    public static let radioZonaCercaMM = 3.0
    /// Longitudes de pasillo que se ofrecen para los progresivos.
    public static let longitudesPasilloMM: [Double] = Array(stride(from: 10.0, through: 20.0, by: 1.0))
}
