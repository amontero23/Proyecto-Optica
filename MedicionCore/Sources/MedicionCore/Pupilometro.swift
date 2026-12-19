import Foundation

/// Un valor por ojo que puede faltar (lo anota el óptico a mano).
public struct ParOjosOpcional: Codable, Equatable, Sendable {
    public var derecho: Double?
    public var izquierdo: Double?

    public init(derecho: Double? = nil, izquierdo: Double? = nil) {
        self.derecho = derecho
        self.izquierdo = izquierdo
    }

    public subscript(ojo: Ojo) -> Double? {
        get { ojo == .derecho ? derecho : izquierdo }
        set { if ojo == .derecho { derecho = newValue } else { izquierdo = newValue } }
    }

    /// Suma de los dos ojos, solo si están los dos (distancia pupilar total en las DNP).
    public var total: Double? {
        guard let derecho, let izquierdo else { return nil }
        return derecho + izquierdo
    }

    public var vacio: Bool { derecho == nil && izquierdo == nil }
}

/// Lectura del pupilómetro que anota el óptico, para guardarla con la medición y compararla con la de la app.
public struct LecturaPupilometro: Codable, Equatable, Sendable {
    public var dnpLejos = ParOjosOpcional()
    public var dnpCerca = ParOjosOpcional()
    public var alturaLejos = ParOjosOpcional()
    public var alturaCerca = ParOjosOpcional()

    public init() {}

    public var vacia: Bool { dnpLejos.vacio && dnpCerca.vacio && alturaLejos.vacio && alturaCerca.vacio }

    /// Diferencia app − pupilómetro, si están los dos valores.
    public static func diferencia(app: Double?, pupilometro: Double?) -> Double? {
        guard let app, let pupilometro else { return nil }
        return app - pupilometro
    }
}
