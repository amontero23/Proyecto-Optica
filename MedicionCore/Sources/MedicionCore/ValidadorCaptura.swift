import Foundation

public struct EstadoCaptura: Equatable, Sendable {
    public var distanciaMM: Double
    public var yawGrados: Double
    public var pitchGrados: Double
    /// Intensidad de luz ambiente de ARKit (≈1000 = iluminación neutra). nil si no hay estimación.
    public var intensidadLuz: Double?

    public init(distanciaMM: Double, yawGrados: Double, pitchGrados: Double, intensidadLuz: Double?) {
        self.distanciaMM = distanciaMM
        self.yawGrados = yawGrados
        self.pitchGrados = pitchGrados
        self.intensidadLuz = intensidadLuz
    }
}

public enum AvisoCaptura: Hashable, Sendable {
    case sinCara
    case muyCerca(Double)
    case muyLejos(Double)
    case cabezaGirada(Double)
    case cabezaInclinada(Double)
    case pocaLuz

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
        case .pocaLuz:
            return "Hay poca luz."
        }
    }
}

public enum ValidadorCaptura {
    public static let maxYawGrados = 5.0
    public static let minIntensidadLuz = 500.0

    /// Lejos: el iPad está a unos 40–70 cm. Cerca: a distancia de lectura (25–50 cm).
    public static func rangoDistanciaMM(_ foto: TipoFoto) -> ClosedRange<Double> {
        foto == .lejos ? 350...700 : 250...500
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
        if let luz = e.intensidadLuz, luz < minIntensidadLuz { avisos.append(.pocaLuz) }
        return avisos
    }
}
