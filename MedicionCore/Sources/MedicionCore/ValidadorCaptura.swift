import Foundation

public struct EstadoCaptura: Equatable, Sendable {
    public var distanciaMM: Double
    public var yawGrados: Double
    public var pitchGrados: Double
    /// Intensidad de luz ambiente de ARKit (≈1000 = iluminación neutra). nil si no hay estimación.
    public var intensidadLuz: Double?
    /// Inclinación lateral de la cabeza (línea entre los ojos respecto a la horizontal de la imagen). nil si no se
    /// conocen los ojos.
    public var rollGrados: Double?

    public init(distanciaMM: Double, yawGrados: Double, pitchGrados: Double, intensidadLuz: Double?,
                rollGrados: Double? = nil) {
        self.distanciaMM = distanciaMM
        self.yawGrados = yawGrados
        self.pitchGrados = pitchGrados
        self.intensidadLuz = intensidadLuz
        self.rollGrados = rollGrados
    }
}

public enum AvisoCaptura: Hashable, Sendable {
    case sinCara
    case muyCerca(Double)
    case muyLejos(Double)
    case cabezaGirada(Double)
    case cabezaInclinada(Double)
    case cabezaLadeada(Double)
    case pocaLuz

    /// Con la cabeza inclinada (arriba/abajo o hacia un lado) las alturas no son fiables: no se deja tomar la foto.
    /// El giro sí se corrige en el cálculo y la distancia solo afecta a la resolución, así que solo avisan.
    public var bloqueaCaptura: Bool {
        switch self {
        case .cabezaInclinada, .cabezaLadeada: return true
        default: return false
        }
    }

    public var mensaje: String {
        switch self {
        case .sinCara:
            return "No se detecta la cara."
        case .muyCerca(let d):
            return "Demasiado cerca (\(Int(d.rounded())) mm). Aléjate un poco."
        case .muyLejos(let d):
            return "Demasiado lejos (\(Int(d.rounded())) mm). Acércate un poco."
        case .cabezaGirada(let g):
            return "La cabeza está girada \(Int(abs(g).rounded()))°. Debe mirar de frente."
        case .cabezaInclinada(let g):
            return "La cabeza está inclinada \(Int(abs(g).rounded()))° hacia arriba o abajo."
        case .cabezaLadeada(let g):
            return "La cabeza está ladeada \(Int(abs(g).rounded()))°. Debe estar derecha."
        case .pocaLuz:
            return "Hay poca luz."
        }
    }
}

public enum ValidadorCaptura {
    public static let maxYawGrados = 5.0
    public static let minIntensidadLuz = 500.0
    /// Inclinación lateral máxima; la misma que el aviso posterior a la foto.
    public static let maxRollGrados = 3.0

    /// Ángulo de la línea entre dos puntos (los ojos) respecto a la horizontal, en grados, sin importar su orden.
    public static func inclinacionLateralGrados(_ a: Punto, _ b: Punto) -> Double {
        let (izq, der) = a.x <= b.x ? (a, b) : (b, a)
        return Geometria.grados(atan2(der.y - izq.y, der.x - izq.x))
    }

    /// Lejos: el iPad está a unos 40–70 cm. Cerca: a distancia de lectura, 40–50 cm (antes 25–50: dejaba tomar la
    /// foto demasiado cerca; cambiado el 19-12-2026).
    public static func rangoDistanciaMM(_ foto: TipoFoto) -> ClosedRange<Double> {
        foto == .lejos ? 350...700 : 400...500
    }

    /// En la foto de cerca el cliente baja la cabeza para leer, así que se tolera más inclinación.
    public static func maxPitchGrados(_ foto: TipoFoto) -> Double {
        foto == .lejos ? 10 : 30
    }

    public static func validar(_ e: EstadoCaptura, foto: TipoFoto = .lejos) -> [AvisoCaptura] {
        var avisos: [AvisoCaptura] = []
        let rango = rangoDistanciaMM(foto)
        if e.distanciaMM < rango.lowerBound { avisos.append(.muyCerca(e.distanciaMM)) }
        if e.distanciaMM > rango.upperBound { avisos.append(.muyLejos(e.distanciaMM)) }
        if abs(e.yawGrados) > maxYawGrados { avisos.append(.cabezaGirada(e.yawGrados)) }
        if abs(e.pitchGrados) > maxPitchGrados(foto) { avisos.append(.cabezaInclinada(e.pitchGrados)) }
        if let roll = e.rollGrados, abs(roll) > maxRollGrados { avisos.append(.cabezaLadeada(roll)) }
        if let luz = e.intensidadLuz, luz < minIntensidadLuz { avisos.append(.pocaLuz) }
        return avisos
    }
}
