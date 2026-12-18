import Foundation

/// Indicación que el asistente de captura dice en voz alta al cliente.
public enum IndicacionVoz: Equatable, Sendable {
    case ladeada, inclinada, aleje, acerque, centre, correcto

    /// Frase que se dice (de usted: va dirigida al cliente).
    public var frase: String {
        switch self {
        case .ladeada: return "Mantenga la cabeza derecha, sin ladearla."
        case .inclinada: return "Mantenga la cabeza recta, sin subir ni bajar la barbilla."
        case .aleje: return "Aleje un poco el iPad."
        case .acerque: return "Acerque un poco el iPad."
        case .centre: return "Coloque su cara dentro del óvalo."
        case .correcto: return "Muy bien, no se mueva."
        }
    }
}

/// Decide qué decir y cuándo, a partir de los avisos de la captura.
/// - En todas las fotos avisa de la cabeza inclinada o ladeada (bloquean la foto).
/// - En la de cerca, además, guía la distancia y el encuadre en el óvalo.
/// Una indicación solo se dice si se mantiene `retardo` segundos (la detección parpadea), se repite cada
/// `intervaloRepeticion` mientras siga y, al corregirse, se dice «correcto» una vez.
public struct GuiaVoz: Sendable {
    public var retardo: Double
    public var intervaloRepeticion: Double

    private var candidata: IndicacionVoz?
    private var candidataDesde: Double = 0
    private var ultimaDicha: IndicacionVoz?
    private var ultimaDichaEn: Double = -.infinity

    public init(retardo: Double = 0.8, intervaloRepeticion: Double = 4) {
        self.retardo = retardo
        self.intervaloRepeticion = intervaloRepeticion
    }

    /// La indicación más importante para el estado actual, o nil si no hay nada que guiar (por ejemplo, sin cara).
    public static func indicacion(avisos: [AvisoCaptura], foto: TipoFoto, desalineado: Bool) -> IndicacionVoz? {
        if avisos.contains(.sinCara) { return nil }
        if avisos.contains(where: { if case .cabezaLadeada = $0 { return true } else { return false } }) {
            return .ladeada
        }
        if avisos.contains(where: { if case .cabezaInclinada = $0 { return true } else { return false } }) {
            return .inclinada
        }
        guard foto == .cerca else { return .correcto }
        if avisos.contains(where: { if case .muyCerca = $0 { return true } else { return false } }) { return .aleje }
        if avisos.contains(where: { if case .muyLejos = $0 { return true } else { return false } }) { return .acerque }
        if desalineado { return .centre }
        return .correcto
    }

    /// Recibe la indicación actual en el instante `t` (segundos) y devuelve la que hay que decir ahora, si alguna.
    public mutating func actualizar(_ indicacion: IndicacionVoz?, en t: Double) -> IndicacionVoz? {
        if indicacion != candidata {
            candidata = indicacion
            candidataDesde = t
        }
        guard let indicacion, t - candidataDesde >= retardo else { return nil }
        if indicacion == .correcto {
            // Solo tras haber corregido algo: no se felicita al empezar.
            guard let ultima = ultimaDicha, ultima != .correcto else { return nil }
        } else if indicacion == ultimaDicha && t - ultimaDichaEn < intervaloRepeticion {
            return nil
        }
        ultimaDicha = indicacion
        ultimaDichaEn = t
        return indicacion
    }

    /// Olvida lo dicho (al empezar otra foto).
    public mutating func reiniciar() {
        self = GuiaVoz(retardo: retardo, intervaloRepeticion: intervaloRepeticion)
    }
}
