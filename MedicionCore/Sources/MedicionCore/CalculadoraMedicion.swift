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

    /// Datos de sensor de los que sale el centro de rotación (y con él la distancia de vértice): los de la foto de
    /// lejos si lo midió; si no, los de la de cerca. Con la cámara trasera la foto de lejos no tiene seguimiento
    /// facial, pero en progresivos la de cerca (frontal) sí lo mide.
    public static func sensorCentroRotacion(lejos: EntradaFoto?, cerca: EntradaFoto?) -> DatosSensor? {
        let fotos = [lejos, cerca].compactMap { $0 }
        return (fotos.first { $0.sensor.ercMedidoMM != nil } ?? fotos.first)?.sensor
    }

    /// Escala de una foto calibrada con el ancho de aro conocido (`ParametrosMedicion.anchoAroConocidoMM`), que
    /// viene impreso en la patilla. Sustituye a la escala por profundidad (profundidad / focal), cuyo error relativo
    /// pasa tal cual a todas las medidas: con el LiDAR, unos milímetros de error a 50 cm son un 1–2 %.
    /// La profundidad del plano se recalcula con la misma focal, para que la corrección de lejos y la distancia de
    /// lectura sean coherentes con la nueva escala. Sin ancho conocido, o sin recuadros, devuelve la foto igual.
    public static func calibrar(_ e: EntradaFoto, parametros: ParametrosMedicion) -> EntradaFoto {
        guard let a = parametros.anchoAroConocidoMM, a > 0 else { return e }
        let anchoPx = (e.marcas.aroDerecho.anchoPx + e.marcas.aroIzquierdo.anchoPx) / 2
        guard anchoPx > 0 else { return e }
        // `medir` divide el ancho entre el coseno del giro: se compensa aquí para que el A resultante sea el conocido.
        var coseno = 1.0
        if parametros.corregirRotacionCabeza {
            let c = cos(Geometria.radianes(e.sensor.yawCabezaGrados))
            if abs(c) > 0.5 { coseno = c }
        }
        let k = a * coseno / anchoPx
        var calibrada = e
        if let z = e.sensor.profundidadPlanoMM, e.sensor.mmPorPx > 0 {
            calibrada.sensor.profundidadPlanoMM = z / e.sensor.mmPorPx * k   // focal = z / mmPorPx
        }
        calibrada.sensor.mmPorPx = k
        return calibrada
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
    public static func calcular(lejos lejosSinCalibrar: EntradaFoto?, cerca cercaSinCalibrar: EntradaFoto?,
                                parametros: ParametrosMedicion) -> ResultadoMedicion? {
        let lejos = lejosSinCalibrar.map { calibrar($0, parametros: parametros) }
        let cerca = cercaSinCalibrar.map { calibrar($0, parametros: parametros) }
        guard let principal = lejos ?? cerca,
              let sensorERC = sensorCentroRotacion(lejos: lejos, cerca: cerca) else { return nil }

        let vertice = distanciaVertice(sensor: sensorERC, parametros: parametros)
        let erc = parametros.distanciaVerticeManualMM == nil
            ? (sensorERC.ercMedidoMM ?? ParOjos(ambos: vertice + ConstantesOpticas.corneaACentroRotacionMM))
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

    /// Centro de la zona de cerca del progresivo con la longitud de pasillo elegida, dibujado sobre la foto de
    /// lejos: `corredorMM` por debajo de la pupila (cruz de montaje) y desplazado el inset hacia nasal. El óptico
    /// elige el pasillo que deja el punto de cerca (`puntoCerca`) dentro de este círculo. nil si no hay inset.
    public static func puntoPasillo(_ ojo: Ojo, marcasLejos marcas: MarcasImagen, resultado: ResultadoMedicion,
                                    parametros: ParametrosMedicion, mmPorPx k: Double) -> Punto? {
        guard let inset = resultado.inset else { return nil }
        let r = marcas.referencia(ojo, usarReflejo: parametros.usarReflejoCorneal)
        let haciaNasal: Double = marcas.centroPuenteX >= r.x ? 1 : -1
        return Punto(x: r.x + haciaNasal * inset[ojo] / k, y: r.y + parametros.corredorMM / k)
    }

    /// Longitud de pasillo que lleva la zona de cerca al punto de cerca medido: la diferencia media entre la altura
    /// de lejos y la de cerca, redondeada a la longitud disponible más próxima. nil si la cerca no se midió.
    public static func pasilloSugerido(_ resultado: ResultadoMedicion) -> Double? {
        guard resultado.cercaMedida, let lejos = resultado.alturaLejos, let cerca = resultado.alturaCerca else { return nil }
        let ideal = (lejos.derecho - cerca.derecho + lejos.izquierdo - cerca.izquierdo) / 2
        return ConstantesOpticas.longitudesPasilloMM.min { abs($0 - ideal) < abs($1 - ideal) }
    }
}
