import Foundation

public enum Geometria {
    public static func radianes(_ grados: Double) -> Double { grados * .pi / 180 }
    public static func grados(_ radianes: Double) -> Double { radianes * 180 / .pi }

    /// Inset (descentramiento nasal para cerca) por convergencia simple:
    /// el ojo gira alrededor de su centro de rotación, situado `distanciaCRO` detrás del plano de la lente,
    /// para mirar un punto en la línea media a `distanciaLecturaMM` delante de ese plano.
    /// Es la fórmula geométrica estándar; hay que validarla con el optometrista contra la app actual.
    public static func inset(dnp: Double, distanciaCRO: Double, distanciaLecturaMM: Double) -> Double {
        let total = distanciaLecturaMM + distanciaCRO
        guard total > 0 else { return 0 }
        return dnp * distanciaCRO / total
    }

    /// Modelo directo del giro de cabeza (proyección ortográfica).
    /// Ejes de la cabeza: x hacia la derecha de la imagen, z hacia la cámara, origen en el centro del puente.
    /// La pupila derecha está en x = -DNP_D y la izquierda en x = +DNP_I, ambas a `profundidadPupilaMM`
    /// detrás del plano de la montura. Un giro θ alrededor del eje vertical da x' = x·cosθ + z·sinθ.
    public static func proyectarConRotacion(dnp: ParOjos, yawGrados: Double, profundidadPupilaMM p: Double) -> ParOjos {
        let t = radianes(yawGrados)
        return ParOjos(derecho: dnp.derecho * cos(t) + p * sin(t),
                       izquierdo: dnp.izquierdo * cos(t) - p * sin(t))
    }

    /// Inversa de `proyectarConRotacion`: recupera las DNP reales a partir de las medidas en la foto.
    public static func corregirRotacion(dnpProyectada d: ParOjos, yawGrados: Double, profundidadPupilaMM p: Double) -> ParOjos {
        let t = radianes(yawGrados)
        let c = cos(t)
        guard abs(c) > 0.5 else { return d }   // giro absurdo (> 60°): no corregir
        return ParOjos(derecho: (d.derecho - p * sin(t)) / c,
                       izquierdo: (d.izquierdo + p * sin(t)) / c)
    }

    /// Ángulo de un segmento respecto al plano de la imagen, a partir de la profundidad de sus extremos.
    /// Positivo cuando el extremo final está más lejos de la cámara que el inicial.
    public static func inclinacion(profundidadInicioMM: Double, profundidadFinMM: Double, separacionMM: Double) -> Double {
        grados(atan2(profundidadFinMM - profundidadInicioMM, separacionMM))
    }

    /// Ángulo pantoscópico respecto a la vertical: inclinación medida en la cámara más el ángulo
    /// con que la cámara mira hacia arriba (si la cámara mira hacia arriba, un marco vertical parece inclinado hacia atrás).
    public static func anguloPantoscopico(inclinacionMarcoGrados: Double, pitchCamaraGrados: Double) -> Double {
        inclinacionMarcoGrados + pitchCamaraGrados
    }

    /// Diámetro efectivo aproximado: diagonal del rectángulo boxing.
    public static func diametroEfectivo(ancho: Double, alto: Double) -> Double {
        hypot(ancho, alto)
    }

    public static func mediana(_ valores: [Double]) -> Double? {
        guard !valores.isEmpty else { return nil }
        let o = valores.sorted()
        let m = o.count / 2
        return o.count % 2 == 0 ? (o[m - 1] + o[m]) / 2 : o[m]
    }
}
