import Foundation

public enum CalculadoraMedicion {

    /// Distancia de vértice: la manual si existe; si no, la deducida del centro de rotación medido; si no, la de por defecto.
    public static func distanciaVertice(sensor: DatosSensor, parametros: ParametrosMedicion) -> Double {
        if let manual = parametros.distanciaVerticeManualMM { return manual }
        if let erc = sensor.ercMedidoMM {
            let v = erc.promedio - ConstantesOpticas.corneaACentroRotacionMM
            let r = ConstantesOpticas.rangoVerticeMM
            return min(max(v, r.lowerBound), r.upperBound)
        }
        return ConstantesOpticas.verticePorDefectoMM
    }

    /// Ángulo pantoscópico medido en una foto de lejos, o nil si no hay medida o la inclinación del aro es
    /// imposible (más de `maxInclinacionMarcoGrados`).
    public static func anguloPantoscopicoMedido(sensor: DatosSensor) -> Double? {
        guard let i = sensor.inclinacionMarcoGrados, abs(i) <= ConstantesOpticas.maxInclinacionMarcoGrados else { return nil }
        return Geometria.anguloPantoscopico(inclinacionMarcoGrados: i, pitchCamaraGrados: sensor.pitchCamaraGrados)
    }

    /// Curva medida, o nil si no hay medida o es imposible (más de `maxCurvaMedidaGrados`).
    public static func curvaMedida(sensor: DatosSensor) -> Double? {
        guard let c = sensor.curvaMedidaGrados, abs(c) <= ConstantesOpticas.maxCurvaMedidaGrados else { return nil }
        return c
    }

    /// Medidas en milímetros de una sola foto.
    struct MedidasFoto {
        var dnp: ParOjos
        var altura: ParOjos
        var anchoAro: ParOjos
        var altoAro: Double
        var puente: Double
    }

    /// - Parameter corregirParalaje: en la foto de lejos las pupilas están detrás del plano de la montura y se
    ///   desplazan al girar la cabeza. En la de cerca el cliente mira a la cámara, así que pupila, punto de cruce
    ///   en la lente y cámara están alineados: solo se corrige el escorzo (coseno).
    static func medir(_ e: EntradaFoto, parametros: ParametrosMedicion, vertice: Double, corregirParalaje: Bool) -> MedidasFoto {
        let m = e.marcas
        let k = e.sensor.mmPorPx
        let puenteX = m.centroPuenteX
        func ref(_ o: Ojo) -> Punto { m.referencia(o, usarReflejo: parametros.usarReflejoCorneal) }

        var dnp = ParOjos(derecho: abs(puenteX - ref(.derecho).x) * k,
                          izquierdo: abs(ref(.izquierdo).x - puenteX) * k)
        var altura = ParOjos(derecho: (m.aroDerecho.inferiorY - ref(.derecho).y) * k,
                             izquierdo: (m.aroIzquierdo.inferiorY - ref(.izquierdo).y) * k)

        // Foto de lejos: la montura se mide en su plano, pero las pupilas con su profundidad y como si miraran al
        // infinito. Todo se mide respecto al eje de la cámara, porque el factor solo afecta a las pupilas.
        if corregirParalaje, let c = e.sensor.centroOptico, let z = e.sensor.profundidadPlanoMM {
            let f = Geometria.factorPupilaLejos(profundidadPlanoMM: z, verticeMM: vertice,
                                                planoPupila: parametros.escalaPlanoPupila,
                                                convergencia: parametros.compensarConvergencia)
            let xPuente = (puenteX - c.x) * k
            dnp = ParOjos(derecho: abs(xPuente - (ref(.derecho).x - c.x) * k * f),
                          izquierdo: abs((ref(.izquierdo).x - c.x) * k * f - xPuente))
            altura = ParOjos(derecho: (m.aroDerecho.inferiorY - c.y) * k - (ref(.derecho).y - c.y) * k * f,
                             izquierdo: (m.aroIzquierdo.inferiorY - c.y) * k - (ref(.izquierdo).y - c.y) * k * f)
        }

        var anchoAro = ParOjos(derecho: m.aroDerecho.anchoPx * k, izquierdo: m.aroIzquierdo.anchoPx * k)
        var puente = abs(m.aroIzquierdo.nasalX - m.aroDerecho.nasalX) * k

        let yaw = e.sensor.yawCabezaGrados
        let c = cos(Geometria.radianes(yaw))
        if parametros.corregirRotacionCabeza, yaw != 0, abs(c) > 0.5 {
            if corregirParalaje {
                // El cliente mira la cámara: la pupila se ve donde su centro de rotación (ver corregirRotacion).
                dnp = Geometria.corregirRotacion(dnpProyectada: dnp, yawGrados: yaw,
                                                 profundidadPupilaMM: vertice + ConstantesOpticas.corneaACentroRotacionMM)
            } else {
                dnp = dnp.mapear { _, v in v / c }
            }
            anchoAro = anchoAro.mapear { _, v in v / c }
            puente /= c
        }

        return MedidasFoto(dnp: dnp, altura: altura, anchoAro: anchoAro,
                           altoAro: (m.aroDerecho.altoPx + m.aroIzquierdo.altoPx) / 2 * k, puente: puente)
    }

    /// Calcula los resultados a partir de la foto de lejos, la de cerca o ambas. Devuelve nil si no hay ninguna.
    /// - Con foto de cerca, la DNP y la altura de cerca se miden en ella, y el inset es DNP lejos − DNP cerca.
    /// - Sin foto de cerca, se estiman desde la de lejos (inset geométrico y corredor), salvo en monofocales.
    public static func calcular(lejos: EntradaFoto?, cerca: EntradaFoto?, parametros: ParametrosMedicion) -> ResultadoMedicion? {
        guard let principal = lejos ?? cerca else { return nil }

        let vertice = distanciaVertice(sensor: principal.sensor, parametros: parametros)
        let erc = parametros.distanciaVerticeManualMM == nil
            ? (principal.sensor.ercMedidoMM ?? ParOjos(ambos: vertice + ConstantesOpticas.corneaACentroRotacionMM))
            : ParOjos(ambos: vertice + ConstantesOpticas.corneaACentroRotacionMM)

        let mLejos = lejos.map { medir($0, parametros: parametros, vertice: vertice, corregirParalaje: true) }
        let mCerca = cerca.map { medir($0, parametros: parametros, vertice: vertice, corregirParalaje: false) }

        var dnpCerca: ParOjos?
        var alturaCerca: ParOjos?
        var inset: ParOjos?
        var lecturaCM: Double?

        if let mc = mCerca {
            dnpCerca = mc.dnp
            alturaCerca = mc.altura
            inset = mLejos.map { ml in ml.dnp.mapear { o, v in v - mc.dnp[o] } }
            lecturaCM = cerca?.sensor.profundidadPlanoMM.map { $0 / 10 }
        } else if let ml = mLejos, parametros.tipoLente != .monofocal {
            let lecturaMM = parametros.distanciaLecturaCM * 10
            let i = ml.dnp.mapear { o, v in Geometria.inset(dnp: v, distanciaCRO: erc[o], distanciaLecturaMM: lecturaMM) }
            inset = i
            dnpCerca = ml.dnp.mapear { o, v in v - i[o] }
            alturaCerca = ml.altura.mapear { _, v in v - parametros.corredorMM }
            lecturaCM = parametros.distanciaLecturaCM
        }

        // La montura se mide preferentemente en la foto de lejos.
        let mMontura = mLejos ?? mCerca!
        let a = mMontura.anchoAro.promedio
        let b = mMontura.altoAro
        let montura = MedidasMontura(a: a, b: b, puente: mMontura.puente, ed: Geometria.diametroEfectivo(ancho: a, alto: b))

        // El pantoscópico solo tiene sentido con la cabeza en posición natural (foto de lejos).
        let panto = parametros.anguloPantoscopicoManualGrados ?? lejos.flatMap { anguloPantoscopicoMedido(sensor: $0.sensor) }
        let curvaSensor = curvaMedida(sensor: principal.sensor)

        return ResultadoMedicion(
            dnpLejos: mLejos?.dnp,
            alturaLejos: mLejos?.altura,
            distanciaTotal: mLejos?.dnp.suma,
            centroRotacion: erc,
            inset: inset,
            dnpCerca: dnpCerca,
            alturaCerca: alturaCerca,
            distanciaLecturaCM: lecturaCM,
            cercaMedida: mCerca != nil,
            montura: montura,
            anguloPantoscopico: panto,
            distanciaVertice: vertice,
            curva: parametros.curvaManualGrados ?? curvaSensor
        )
    }

    /// Punto de cerca de un ojo dibujado sobre la foto de lejos: desplazado hacia nasal por el inset
    /// y a la altura de cerca sobre el borde inferior del aro. nil si no hay valores de cerca.
    public static func puntoCerca(_ ojo: Ojo, marcasLejos marcas: MarcasImagen, resultado: ResultadoMedicion,
                                  parametros: ParametrosMedicion, mmPorPx k: Double) -> Punto? {
        guard let inset = resultado.inset, let alturaCerca = resultado.alturaCerca else { return nil }
        let r = marcas.referencia(ojo, usarReflejo: parametros.usarReflejoCorneal)
        let haciaNasal: Double = marcas.centroPuenteX >= r.x ? 1 : -1
        return Punto(x: r.x + haciaNasal * inset[ojo] / k,
                     y: marcas.aro(ojo).inferiorY - alturaCerca[ojo] / k)
    }
}
