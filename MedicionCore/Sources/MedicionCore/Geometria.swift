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
    /// `yawGrados` es positivo cuando el cliente gira la cabeza hacia su derecha (`DatosSensor.yawCabezaGrados`).
    /// `profundidadPupilaMM` es la distancia del plano de la montura al punto que se ve como pupila. Como el
    /// cliente sigue mirando la cámara al girar la cabeza, la pupila, su centro de rotación y la cámara quedan
    /// alineados: hay que usar la distancia montura→centro de rotación.
    /// Al girar hacia su derecha, la montura (más cerca de la cámara) se desplaza en la imagen hacia el ojo
    /// derecho: la DNP derecha se acorta y la izquierda se alarga. Validado en el iPad el 08-12-2026.
    public static func proyectarConRotacion(dnp: ParOjos, yawGrados: Double, profundidadPupilaMM p: Double) -> ParOjos {
        let t = radianes(yawGrados)
        return ParOjos(derecho: dnp.derecho * cos(t) - p * sin(t),
                       izquierdo: dnp.izquierdo * cos(t) + p * sin(t))
    }

    /// Inversa de `proyectarConRotacion`: recupera las DNP reales a partir de las medidas en la foto.
    public static func corregirRotacion(dnpProyectada d: ParOjos, yawGrados: Double, profundidadPupilaMM p: Double) -> ParOjos {
        let t = radianes(yawGrados)
        let c = cos(t)
        guard abs(c) > 0.5 else { return d }   // giro absurdo (> 60°): no corregir
        return ParOjos(derecho: (d.derecho + p * sin(t)) / c,
                       izquierdo: (d.izquierdo - p * sin(t)) / c)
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

    /// Factor que convierte una distancia al eje de la cámara medida en el plano de la montura (píxeles × mmPorPx)
    /// en la posición de la pupila mirando al infinito, en la foto de lejos.
    /// - planoPupila: la pupila está `vértice + córnea→pupila` detrás de la montura; a esa profundidad, el mismo
    ///   píxel equivale a más milímetros (factor zPupila / zMontura).
    /// - convergencia: el cliente mira la cámara, a distancia D del centro de rotación, así que cada pupila se
    ///   desplaza hacia el eje r·x/D (r: centro de rotación→pupila). Mirando al infinito estaría alineada con el
    ///   centro de rotación: x_infinito = x_medida · D / (D − r).
    public static func factorPupilaLejos(profundidadPlanoMM z: Double, verticeMM v: Double,
                                         planoPupila: Bool, convergencia: Bool) -> Double {
        guard z > 0 else { return 1 }
        let zPupila = z + v + ConstantesOpticas.corneaAPupilaMM
        let dCentroRotacion = z + v + ConstantesOpticas.corneaACentroRotacionMM
        let r = ConstantesOpticas.corneaACentroRotacionMM - ConstantesOpticas.corneaAPupilaMM
        var factor = 1.0
        if planoPupila { factor *= zPupila / z }
        if convergencia { factor *= dCentroRotacion / (dCentroRotacion - r) }
        return factor
    }

    /// Percentil `p` (0–1) con interpolación lineal. nil si no hay valores.
    public static func percentil(_ valores: [Double], _ p: Double) -> Double? {
        guard !valores.isEmpty else { return nil }
        let o = valores.sorted()
        let posicion = min(max(p, 0), 1) * Double(o.count - 1)
        let i = Int(posicion.rounded(.down))
        let j = min(i + 1, o.count - 1)
        return o[i] + (o[j] - o[i]) * (posicion - Double(i))
    }

    public static func mediana(_ valores: [Double]) -> Double? {
        guard !valores.isEmpty else { return nil }
        let o = valores.sorted()
        let m = o.count / 2
        return o.count % 2 == 0 ? (o[m - 1] + o[m]) / 2 : o[m]
    }
}
