import XCTest
@testable import MedicionCore

final class CalculadoraMedicionTests: XCTestCase {

    /// Escala de prueba: 500 mm de profundidad / 1000 px de focal = 0,5 mm por píxel.
    let k = 0.5

    /// Construye marcas con DNP, alturas y montura dadas en mm, a escala `escala`.
    func marcas(dnp: ParOjos, altura: ParOjos, a: Double = 53.7, b: Double = 37.2, puente: Double = 17.6,
                escala: Double) -> MarcasImagen {
        let px = { (mm: Double) in mm / escala }
        let centro = 1000.0
        let yPupila = 500.0
        let nasalD = centro - px(puente) / 2
        let nasalI = centro + px(puente) / 2
        let inferiorD = yPupila + px(altura.derecho)
        let inferiorI = yPupila + px(altura.izquierdo)
        return MarcasImagen(
            pupilaDerecha: Punto(x: centro - px(dnp.derecho), y: yPupila),
            pupilaIzquierda: Punto(x: centro + px(dnp.izquierdo), y: yPupila),
            aroDerecho: Aro(nasalX: nasalD, temporalX: nasalD - px(a), superiorY: inferiorD - px(b), inferiorY: inferiorD),
            aroIzquierdo: Aro(nasalX: nasalI, temporalX: nasalI + px(a), superiorY: inferiorI - px(b), inferiorY: inferiorI))
    }

    /// Foto de lejos que reproduce la captura IMG_2383 de la app actual.
    func fotoLejos() -> EntradaFoto {
        EntradaFoto(marcas: marcas(dnp: ParOjos(derecho: 29.4, izquierdo: 30.9),
                                   altura: ParOjos(derecho: 22.9, izquierdo: 23.3), escala: k),
                    sensor: DatosSensor(mmPorPx: k, profundidadPlanoMM: 500))
    }

    /// Foto de cerca de la misma captura: DNP de cerca 28,3 / 29,4, altura 17,6, lectura a 36,5 cm.
    func fotoCerca() -> EntradaFoto {
        let escala = 365.0 / 1000
        return EntradaFoto(marcas: marcas(dnp: ParOjos(derecho: 28.3, izquierdo: 29.4),
                                          altura: ParOjos(ambos: 17.6), escala: escala),
                           sensor: DatosSensor(mmPorPx: escala, profundidadPlanoMM: 365))
    }

    func sinRotacion() -> ParametrosMedicion {
        var p = ParametrosMedicion()
        p.corregirRotacionCabeza = false
        return p
    }

    func testReproduceLosValoresDeLejos() throws {
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: nil, parametros: sinRotacion()))
        XCTAssertEqual(try XCTUnwrap(r.dnpLejos).derecho, 29.4, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.dnpLejos).izquierdo, 30.9, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.distanciaTotal), 60.3, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.alturaLejos).derecho, 22.9, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.alturaLejos).izquierdo, 23.3, accuracy: 1e-9)
        XCTAssertEqual(r.montura.a, 53.7, accuracy: 1e-9)
        XCTAssertEqual(r.montura.b, 37.2, accuracy: 1e-9)
        XCTAssertEqual(r.montura.puente, 17.6, accuracy: 1e-9)
        XCTAssertEqual(r.montura.ed, hypot(53.7, 37.2), accuracy: 1e-9)
    }

    func testProgresivoConFotoDeCercaReproduceLaCaptura() throws {
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: fotoCerca(), parametros: sinRotacion()))
        XCTAssertTrue(r.cercaMedida)
        XCTAssertEqual(try XCTUnwrap(r.dnpCerca).derecho, 28.3, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.dnpCerca).izquierdo, 29.4, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.inset).derecho, 1.1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.inset).izquierdo, 1.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.alturaCerca).derecho, 17.6, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.distanciaLecturaCM), 36.5, accuracy: 1e-9)
        // La montura sale de la foto de lejos.
        XCTAssertEqual(r.montura.a, 53.7, accuracy: 1e-9)
    }

    func testSoloCercaNoTieneValoresDeLejosNiInset() throws {
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: nil, cerca: fotoCerca(), parametros: sinRotacion()))
        XCTAssertNil(r.dnpLejos)
        XCTAssertNil(r.distanciaTotal)
        XCTAssertNil(r.inset)
        XCTAssertNil(r.anguloPantoscopico)
        XCTAssertEqual(try XCTUnwrap(r.dnpCerca).derecho, 28.3, accuracy: 1e-9)
        XCTAssertEqual(r.montura.a, 53.7, accuracy: 1e-9)
    }

    /// Escena sintética de lejos con una cámara estenopeica: focal 1000 px, centro óptico (960, 720), montura a
    /// 400 mm y vértice 12 mm (el de por defecto). El puente está 5 mm a la derecha del eje y los centros de
    /// rotación a 31 y 29 mm de él (DNP reales), 3 mm por encima del eje; el borde inferior del aro, 20 mm por
    /// debajo (altura real 23). Las pupilas, delante de los centros de rotación, miran a la cámara.
    func escenaLejos() -> EntradaFoto {
        let f = 1000.0, c = Punto(x: 960, y: 720), z = 400.0, v = ConstantesOpticas.verticePorDefectoMM
        let dCRO = z + v + ConstantesOpticas.corneaACentroRotacionMM
        let r = ConstantesOpticas.corneaACentroRotacionMM - ConstantesOpticas.corneaAPupilaMM
        func pupila(x: Double, y: Double) -> Punto {
            let n = (x * x + y * y + dCRO * dCRO).squareRoot()
            let px = x - r * x / n, py = y - r * y / n, pz = dCRO - r * dCRO / n
            return Punto(x: c.x + f * px / pz, y: c.y + f * py / pz)
        }
        func enMontura(_ mm: Double) -> Double { f * mm / z }
        let xPuente = 5.0
        func aro(nasal: Double, temporal: Double) -> Aro {
            Aro(nasalX: c.x + enMontura(nasal), temporalX: c.x + enMontura(temporal),
                superiorY: c.y + enMontura(-15), inferiorY: c.y + enMontura(20))
        }
        let marcas = MarcasImagen(pupilaDerecha: pupila(x: xPuente - 31, y: -3),
                                  pupilaIzquierda: pupila(x: xPuente + 29, y: -3),
                                  aroDerecho: aro(nasal: xPuente - 9, temporal: xPuente - 59),
                                  aroIzquierdo: aro(nasal: xPuente + 9, temporal: xPuente + 59))
        return EntradaFoto(marcas: marcas, sensor: DatosSensor(mmPorPx: z / f, profundidadPlanoMM: z, centroOptico: c))
    }

    func testLejosCorrigePlanoDePupilaYConvergencia() throws {
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: escenaLejos(), cerca: nil, parametros: sinRotacion()))
        let dnp = try XCTUnwrap(r.dnpLejos), altura = try XCTUnwrap(r.alturaLejos)
        XCTAssertEqual(dnp.derecho, 31, accuracy: 0.05)
        XCTAssertEqual(dnp.izquierdo, 29, accuracy: 0.05)
        XCTAssertEqual(altura.derecho, 23, accuracy: 0.05)
        XCTAssertEqual(altura.izquierdo, 23, accuracy: 0.05)
        // La montura está en su plano: no se corrige.
        XCTAssertEqual(r.montura.puente, 18, accuracy: 1e-9)
        XCTAssertEqual(r.montura.a, 50, accuracy: 1e-9)
    }

    func testSinCorreccionesDeLejosLaDistanciaSaleCorta() throws {
        var p = sinRotacion()
        p.escalaPlanoPupila = false
        p.compensarConvergencia = false
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: escenaLejos(), cerca: nil, parametros: p))
        // A 40 cm, sin las correcciones la distancia pupilar sale un 6 % más corta.
        XCTAssertEqual(try XCTUnwrap(r.distanciaTotal), 60 * 0.94, accuracy: 0.3)
    }

    func testFactorPupilaLejos() {
        let f = { (p: Bool, c: Bool) in
            Geometria.factorPupilaLejos(profundidadPlanoMM: 400, verticeMM: 12, planoPupila: p, convergencia: c)
        }
        XCTAssertEqual(f(false, false), 1)
        XCTAssertEqual(f(true, false), 415.0 / 400, accuracy: 1e-12)
        XCTAssertEqual(f(false, true), 425.5 / 415, accuracy: 1e-12)
        XCTAssertEqual(f(true, true), 415.0 / 400 * 425.5 / 415, accuracy: 1e-12)
    }

    func testPercentil() {
        XCTAssertNil(Geometria.percentil([], 0.5))
        XCTAssertEqual(Geometria.percentil([5, 1, 3], 0.5), 3)
        XCTAssertEqual(try XCTUnwrap(Geometria.percentil([10, 20, 30, 40, 50], 0.2)), 18, accuracy: 1e-12)
        XCTAssertEqual(Geometria.percentil([10, 20], 1), 20)
    }

    func testParametrosAntiguosSinCamposNuevosSeLeen() throws {
        let json = #"{"tipoLente":"monofocal","tipoMontura":"pasta","biselMM":0.7,"distanciaLecturaCM":38,"corredorMM":12,"usarReflejoCorneal":true,"corregirRotacionCabeza":false}"#
        let p = try JSONDecoder().decode(ParametrosMedicion.self, from: Data(json.utf8))
        XCTAssertEqual(p.tipoLente, .monofocal)
        XCTAssertEqual(p.distanciaLecturaCM, 38)
        XCTAssertFalse(p.corregirRotacionCabeza)
        XCTAssertTrue(p.escalaPlanoPupila)
        XCTAssertTrue(p.compensarConvergencia)
        XCTAssertNil(p.anchoAroConocidoMM)
        XCTAssertEqual(try JSONDecoder().decode(ParametrosMedicion.self, from: JSONEncoder().encode(p)), p)
    }

    func testSinFotosDevuelveNil() {
        XCTAssertNil(CalculadoraMedicion.calcular(lejos: nil, cerca: nil, parametros: ParametrosMedicion()))
    }

    func testCercaEstimadaSinFotoDeCerca() throws {
        let p = ParametrosMedicion()   // progresivo por defecto
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: nil, parametros: p))
        XCTAssertFalse(r.cercaMedida)
        let dnp = try XCTUnwrap(r.dnpLejos), inset = try XCTUnwrap(r.inset), cerca = try XCTUnwrap(r.dnpCerca)
        for ojo in Ojo.allCases {
            XCTAssertEqual(cerca[ojo], dnp[ojo] - inset[ojo], accuracy: 1e-9)
            XCTAssertGreaterThan(inset[ojo], 0)
        }
        XCTAssertEqual(try XCTUnwrap(r.alturaCerca).derecho, 22.9 - p.corredorMM, accuracy: 1e-9)
        XCTAssertEqual(r.distanciaLecturaCM, p.distanciaLecturaCM)
    }

    func testMonofocalSinFotoDeCercaNoEstimaCerca() throws {
        var p = sinRotacion()
        p.tipoLente = .monofocal
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: nil, parametros: p))
        XCTAssertNil(r.dnpCerca)
        XCTAssertNil(r.inset)
    }

    func testFormulaInset() {
        XCTAssertEqual(Geometria.inset(dnp: 30, distanciaCRO: 25, distanciaLecturaMM: 400), 30 * 25 / 425.0, accuracy: 1e-12)
        XCTAssertEqual(Geometria.inset(dnp: 30, distanciaCRO: 0, distanciaLecturaMM: 0), 0)
    }

    func testCorreccionDeRotacionInvierteLaProyeccion() {
        let real = ParOjos(derecho: 31.2, izquierdo: 29.8)
        let vista = Geometria.proyectarConRotacion(dnp: real, yawGrados: 4, profundidadPupilaMM: 15)
        let corregida = Geometria.corregirRotacion(dnpProyectada: vista, yawGrados: 4, profundidadPupilaMM: 15)
        XCTAssertEqual(corregida.derecho, real.derecho, accuracy: 1e-9)
        XCTAssertEqual(corregida.izquierdo, real.izquierdo, accuracy: 1e-9)
        // La distancia total solo se acorta por el coseno; el desplazamiento de las pupilas se compensa.
        XCTAssertEqual(vista.suma, real.suma * cos(Geometria.radianes(4)), accuracy: 1e-9)
    }

    /// Prueba en el iPad (08-12-2026): cabeza girada 4,4° hacia la derecha del cliente; sin corregir salía
    /// D 27,2 / I 30,2, y con la cabeza recta D ≈ I. La corrección tiene que alargar la D y acortar la I.
    func testGiroHaciaLaDerechaAlargaLaDNPDerecha() {
        let p = ConstantesOpticas.verticePorDefectoMM + ConstantesOpticas.corneaACentroRotacionMM
        let c = Geometria.corregirRotacion(dnpProyectada: ParOjos(derecho: 27.2, izquierdo: 30.2),
                                           yawGrados: 4.4, profundidadPupilaMM: p)
        XCTAssertEqual(c.derecho, 29.2, accuracy: 0.1)
        XCTAssertEqual(c.izquierdo, 28.3, accuracy: 0.1)
    }

    func testEnCercaLaRotacionSoloCorrigeElEscorzo() throws {
        var cerca = fotoCerca()
        cerca.sensor.yawCabezaGrados = 10
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: nil, cerca: cerca, parametros: ParametrosMedicion()))
        let c = cos(Geometria.radianes(10))
        XCTAssertEqual(try XCTUnwrap(r.dnpCerca).derecho, 28.3 / c, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.dnpCerca).izquierdo, 29.4 / c, accuracy: 1e-9)
    }

    func testAnguloPantoscopico() {
        let inclinacion = Geometria.inclinacion(profundidadInicioMM: 500, profundidadFinMM: 505, separacionMM: 36)
        XCTAssertEqual(inclinacion, Geometria.grados(atan2(5, 36)), accuracy: 1e-9)
        // Marco vertical visto por una cámara que mira 5° hacia arriba: la inclinación medida es -5°.
        XCTAssertEqual(Geometria.anguloPantoscopico(inclinacionMarcoGrados: -5, pitchCamaraGrados: 5), 0, accuracy: 1e-9)
    }

    func testCurvaEInclinacionImposiblesSeDescartan() throws {
        var lejos = fotoLejos()
        lejos.sensor.curvaMedidaGrados = 36.7
        lejos.sensor.inclinacionMarcoGrados = 25
        let descartadas = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: sinRotacion()))
        XCTAssertNil(descartadas.curva)
        XCTAssertNil(descartadas.anguloPantoscopico)

        lejos.sensor.curvaMedidaGrados = 6
        lejos.sensor.inclinacionMarcoGrados = 9
        lejos.sensor.pitchCamaraGrados = 4
        let validas = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: sinRotacion()))
        XCTAssertEqual(validas.curva, 6)
        XCTAssertEqual(try XCTUnwrap(validas.anguloPantoscopico), 13, accuracy: 1e-9)
    }

    func testVerticeDesdeCentroDeRotacion() {
        let sensor = DatosSensor(mmPorPx: k, ercMedidoMM: ParOjos(ambos: 23.5))
        XCTAssertEqual(CalculadoraMedicion.distanciaVertice(sensor: sensor, parametros: ParametrosMedicion()), 10, accuracy: 1e-9)
        var manual = ParametrosMedicion()
        manual.distanciaVerticeManualMM = 14
        XCTAssertEqual(CalculadoraMedicion.distanciaVertice(sensor: sensor, parametros: manual), 14)
        XCTAssertEqual(CalculadoraMedicion.distanciaVertice(sensor: DatosSensor(mmPorPx: k), parametros: ParametrosMedicion()),
                       ConstantesOpticas.verticePorDefectoMM)
    }

    /// LiDAR con un 4 % de error de escala: sin calibrar, todas las medidas salen un 4 % largas; con el ancho de
    /// aro de la patilla se recuperan las reales.
    func testAnchoDeAroConocidoCorrigeLaEscala() throws {
        var lejos = fotoLejos()
        lejos.sensor.mmPorPx = k * 1.04
        lejos.sensor.profundidadPlanoMM = 520
        var p = sinRotacion()
        let sinCalibrar = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: p))
        XCTAssertEqual(try XCTUnwrap(sinCalibrar.dnpLejos).derecho, 29.4 * 1.04, accuracy: 1e-9)

        p.anchoAroConocidoMM = 53.7
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: p))
        XCTAssertEqual(try XCTUnwrap(r.dnpLejos).derecho, 29.4, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.dnpLejos).izquierdo, 30.9, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(r.alturaLejos).derecho, 22.9, accuracy: 1e-9)
        XCTAssertEqual(r.montura.a, 53.7, accuracy: 1e-9)
        XCTAssertEqual(r.montura.puente, 17.6, accuracy: 1e-9)
        // La profundidad del plano se recalcula con la misma focal: 520 / 1,04.
        let calibrada = CalculadoraMedicion.calibrar(lejos, parametros: p)
        XCTAssertEqual(try XCTUnwrap(calibrada.sensor.profundidadPlanoMM), 500, accuracy: 1e-9)
    }

    func testAnchoDeAroConocidoConGiroDeCabeza() throws {
        var lejos = fotoLejos()
        lejos.sensor.yawCabezaGrados = 8
        var p = ParametrosMedicion()
        p.tipoLente = .monofocal
        p.anchoAroConocidoMM = 52
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: p))
        XCTAssertEqual(r.montura.a, 52, accuracy: 1e-9)
    }

    func testSinRecuadrosLaCalibracionNoCambiaNada() {
        var lejos = fotoLejos()
        lejos.marcas.aroDerecho.temporalX = lejos.marcas.aroDerecho.nasalX
        lejos.marcas.aroIzquierdo.temporalX = lejos.marcas.aroIzquierdo.nasalX
        var p = sinRotacion()
        p.anchoAroConocidoMM = 52
        XCTAssertEqual(CalculadoraMedicion.calibrar(lejos, parametros: p), lejos)
    }

    /// Cámara trasera en lejos: sin seguimiento facial no hay centro de rotación; se toma el de la foto de cerca.
    func testCentroDeRotacionDeLaFotoDeCercaSiLejosNoLoMide() throws {
        var cerca = fotoCerca()
        cerca.sensor.ercMedidoMM = ParOjos(derecho: 23.5, izquierdo: 24.5)
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: cerca, parametros: sinRotacion()))
        XCTAssertEqual(r.centroRotacion, ParOjos(derecho: 23.5, izquierdo: 24.5))
        XCTAssertEqual(r.distanciaVertice, 24 - ConstantesOpticas.corneaACentroRotacionMM, accuracy: 1e-9)

        // Si la de lejos lo mide, manda la de lejos.
        var lejos = fotoLejos()
        lejos.sensor.ercMedidoMM = ParOjos(ambos: 26)
        let r2 = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: cerca, parametros: sinRotacion()))
        XCTAssertEqual(r2.centroRotacion, ParOjos(ambos: 26))
    }

    func testReflejoCornealSeUsaSoloSiSePide() throws {
        var lejos = fotoLejos()
        lejos.marcas.reflejoDerecho = Punto(x: lejos.marcas.pupilaDerecha.x, y: lejos.marcas.pupilaDerecha.y - 2)
        var p = sinRotacion()
        let sin = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: p))
        p.usarReflejoCorneal = true
        let con = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: nil, parametros: p))
        XCTAssertEqual(try XCTUnwrap(con.alturaLejos).derecho - (try XCTUnwrap(sin.alturaLejos).derecho), 2 * k, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(con.alturaLejos).izquierdo, try XCTUnwrap(sin.alturaLejos).izquierdo, accuracy: 1e-9)
    }

    func testEstimacionInicialCentraElPuente() {
        let m = MarcasImagen.estimacionInicial(pupilaDerecha: Punto(x: 900, y: 500),
                                               pupilaIzquierda: Punto(x: 1020, y: 500), mmPorPx: k)
        XCTAssertEqual(m.centroPuenteX, 960, accuracy: 1e-9)
        XCTAssertEqual(abs(m.aroIzquierdo.nasalX - m.aroDerecho.nasalX) * k, 18, accuracy: 1e-9)
        XCTAssertLessThan(m.aroDerecho.temporalX, m.aroDerecho.nasalX)
        XCTAssertGreaterThan(m.aroIzquierdo.temporalX, m.aroIzquierdo.nasalX)
    }

    func testIntercambiarOjos() {
        var m = fotoLejos().marcas
        let original = m
        m.intercambiarOjos()
        XCTAssertEqual(m.pupilaDerecha, original.pupilaIzquierda)
        XCTAssertEqual(m.aroIzquierdo, original.aroDerecho)
    }

    func testPuntoCercaSobreLaFotoDeLejos() throws {
        let lejos = fotoLejos()
        let p = sinRotacion()
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: fotoCerca(), parametros: p))
        let punto = try XCTUnwrap(CalculadoraMedicion.puntoCerca(.derecho, marcasLejos: lejos.marcas, resultado: r,
                                                                  parametros: p, mmPorPx: k))
        // El ojo derecho está a la izquierda de la imagen: nasal = +x.
        XCTAssertEqual(punto.x - lejos.marcas.pupilaDerecha.x, 1.1 / k, accuracy: 1e-9)
        XCTAssertEqual(lejos.marcas.aroDerecho.inferiorY - punto.y, 17.6 / k, accuracy: 1e-9)
    }

    func testPuntoDelPasilloBajoLaPupila() throws {
        let lejos = fotoLejos()
        var p = sinRotacion()
        p.corredorMM = 16
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: fotoCerca(), parametros: p))
        let punto = try XCTUnwrap(CalculadoraMedicion.puntoPasillo(.derecho, marcasLejos: lejos.marcas, resultado: r,
                                                                   parametros: p, mmPorPx: k))
        XCTAssertEqual(punto.x - lejos.marcas.pupilaDerecha.x, 1.1 / k, accuracy: 1e-9)
        XCTAssertEqual(punto.y - lejos.marcas.pupilaDerecha.y, 16 / k, accuracy: 1e-9)
    }

    func testPasilloSugerido() throws {
        // Lejos 22,9 / 23,3 y cerca 17,6 / 17,6: diferencia media 5,5 → la más próxima disponible es 10.
        let r = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: fotoCerca(), parametros: sinRotacion()))
        XCTAssertEqual(CalculadoraMedicion.pasilloSugerido(r), 10)

        var lejos = fotoLejos()
        lejos.marcas = marcas(dnp: ParOjos(derecho: 29.4, izquierdo: 30.9), altura: ParOjos(ambos: 33.4), escala: k)
        let r2 = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: lejos, cerca: fotoCerca(), parametros: sinRotacion()))
        XCTAssertEqual(CalculadoraMedicion.pasilloSugerido(r2), 16)   // 33,4 − 17,6 = 15,8

        // Sin foto de cerca no hay nada que sugerir.
        let estimada = try XCTUnwrap(CalculadoraMedicion.calcular(lejos: fotoLejos(), cerca: nil, parametros: ParametrosMedicion()))
        XCTAssertNil(CalculadoraMedicion.pasilloSugerido(estimada))
    }

    func testMarcasAntiguasSinParpadoSeLeen() throws {
        var m = fotoLejos().marcas
        m.parpadoDerechoY = 540
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as! [String: Any]
        XCTAssertNotNil(json["parpadoDerechoY"])
        json.removeValue(forKey: "parpadoDerechoY")
        let leidas = try JSONDecoder().decode(MarcasImagen.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(leidas.parpadoDerechoY)

        m.parpadoIzquierdoY = 545
        m.intercambiarOjos()
        XCTAssertEqual(m.parpadoDerechoY, 545)
        XCTAssertEqual(m.parpadoIzquierdoY, 540)
    }

    func testTiposDeSesion() {
        XCTAssertEqual(TipoSesion.progresivo.fotos, [.lejos, .cerca])
        XCTAssertEqual(TipoSesion.cerca.fotos, [.cerca])
        XCTAssertEqual(TipoSesion.progresivo.tipoLentePorDefecto, .progresivo)
    }
}

final class ValidadorCapturaTests: XCTestCase {
    func testCapturaCorrecta() {
        XCTAssertEqual(ValidadorCaptura.validar(EstadoCaptura(distanciaMM: 500, yawGrados: 1, pitchGrados: 2, intensidadLuz: 1000)), [])
    }

    func testAvisos() {
        let avisos = ValidadorCaptura.validar(EstadoCaptura(distanciaMM: 300, yawGrados: 8, pitchGrados: 0, intensidadLuz: 200))
        XCTAssertEqual(avisos, [.muyCerca(300), .cabezaGirada(8), .pocaLuz])
    }

    func testCercaToleraMenosDistanciaYMasInclinacion() {
        let estado = EstadoCaptura(distanciaMM: 450, yawGrados: 0, pitchGrados: 20, intensidadLuz: 1000)
        XCTAssertEqual(ValidadorCaptura.validar(estado, foto: .cerca), [])
        XCTAssertEqual(ValidadorCaptura.validar(estado, foto: .lejos), [.cabezaInclinada(20)])
        // La foto de cerca se toma a 40–50 cm.
        let cerca = EstadoCaptura(distanciaMM: 320, yawGrados: 0, pitchGrados: 0, intensidadLuz: 1000)
        XCTAssertEqual(ValidadorCaptura.validar(cerca, foto: .cerca), [.muyCerca(320)])
    }
}

final class InclinacionYGuiaVozTests: XCTestCase {
    func testInclinacionLateralNoDependeDelOrden() {
        let a = Punto(x: 100, y: 100), b = Punto(x: 200, y: 110)
        XCTAssertEqual(ValidadorCaptura.inclinacionLateralGrados(a, b), 5.71, accuracy: 0.01)
        XCTAssertEqual(ValidadorCaptura.inclinacionLateralGrados(b, a), 5.71, accuracy: 0.01)
    }

    func testCabezaLadeadaBloqueaYElGiroNo() {
        let estado = EstadoCaptura(distanciaMM: 500, yawGrados: 8, pitchGrados: 0, intensidadLuz: 1000, rollGrados: -4)
        let avisos = ValidadorCaptura.validar(estado)
        XCTAssertEqual(avisos, [.cabezaGirada(8), .cabezaLadeada(-4)])
        XCTAssertEqual(avisos.map(\.bloqueaCaptura), [false, true])
        XCTAssertTrue(AvisoCaptura.cabezaInclinada(12).bloqueaCaptura)
        XCTAssertEqual(ValidadorCaptura.validar(EstadoCaptura(distanciaMM: 500, yawGrados: 0, pitchGrados: 0,
                                                               intensidadLuz: 1000, rollGrados: 2.5)), [])
    }

    func testIndicacionPorPrioridad() {
        let ladeadaYCerca: [AvisoCaptura] = [.muyCerca(200), .cabezaLadeada(5)]
        XCTAssertEqual(GuiaVoz.indicacion(avisos: ladeadaYCerca, foto: .cerca, desalineado: true), .ladeada)
        XCTAssertEqual(GuiaVoz.indicacion(avisos: [.muyLejos(600)], foto: .cerca, desalineado: true), .acerque)
        XCTAssertEqual(GuiaVoz.indicacion(avisos: [.cabezaGirada(7)], foto: .cerca, desalineado: true), .centre)
        XCTAssertEqual(GuiaVoz.indicacion(avisos: [], foto: .cerca, desalineado: false), .correcto)
        XCTAssertNil(GuiaVoz.indicacion(avisos: [.sinCara], foto: .cerca, desalineado: true))
        // En la de lejos solo se guía la inclinación.
        XCTAssertEqual(GuiaVoz.indicacion(avisos: [.muyLejos(800)], foto: .lejos, desalineado: true), .correcto)
        XCTAssertEqual(GuiaVoz.indicacion(avisos: [.cabezaInclinada(15)], foto: .lejos, desalineado: false), .inclinada)
    }

    func testGuiaVozEsperaRepiteYConfirma() {
        var guia = GuiaVoz(retardo: 0.8, intervaloRepeticion: 4)
        XCTAssertNil(guia.actualizar(.correcto, en: 0))     // al empezar no felicita
        XCTAssertNil(guia.actualizar(.correcto, en: 2))
        XCTAssertNil(guia.actualizar(.ladeada, en: 3))      // aún no se ha mantenido
        XCTAssertEqual(guia.actualizar(.ladeada, en: 3.9), .ladeada)
        XCTAssertNil(guia.actualizar(.ladeada, en: 5))      // no repite antes de tiempo
        XCTAssertEqual(guia.actualizar(.ladeada, en: 8), .ladeada)
        XCTAssertNil(guia.actualizar(.correcto, en: 8.5))
        XCTAssertEqual(guia.actualizar(.correcto, en: 9.4), .correcto)
        XCTAssertNil(guia.actualizar(.correcto, en: 20))     // «correcto» una sola vez
        XCTAssertNil(guia.actualizar(nil, en: 21))
    }

    func testUnParpadeoDeLaDeteccionNoSeDice() {
        var guia = GuiaVoz(retardo: 0.8, intervaloRepeticion: 4)
        XCTAssertNil(guia.actualizar(.aleje, en: 0))
        XCTAssertNil(guia.actualizar(.correcto, en: 0.3))
        XCTAssertNil(guia.actualizar(.aleje, en: 0.6))
        XCTAssertNil(guia.actualizar(.aleje, en: 1.2))
        XCTAssertEqual(guia.actualizar(.aleje, en: 1.5), .aleje)
    }
}

final class PupilometroTests: XCTestCase {
    func testTotalesYVacia() {
        var lectura = LecturaPupilometro()
        XCTAssertTrue(lectura.vacia)
        lectura.dnpLejos[.derecho] = 32
        XCTAssertFalse(lectura.vacia)
        XCTAssertNil(lectura.dnpLejos.total)   // falta el izquierdo
        lectura.dnpLejos[.izquierdo] = 33.5
        XCTAssertEqual(lectura.dnpLejos.total, 65.5)
        XCTAssertEqual(LecturaPupilometro.diferencia(app: 32.3, pupilometro: 32) ?? 0, 0.3, accuracy: 1e-9)
        XCTAssertNil(LecturaPupilometro.diferencia(app: nil, pupilometro: 32))
    }

    func testLosRegistrosAntiguosSinPupilometroSeLeen() throws {
        struct Contenedor: Codable { var pupilometro: LecturaPupilometro? }
        XCTAssertNil(try JSONDecoder().decode(Contenedor.self, from: Data("{}".utf8)).pupilometro)
        var lectura = LecturaPupilometro()
        lectura.alturaCerca = ParOjosOpcional(derecho: 19, izquierdo: nil)
        let datos = try JSONEncoder().encode(Contenedor(pupilometro: lectura))
        XCTAssertEqual(try JSONDecoder().decode(Contenedor.self, from: datos).pupilometro, lectura)
    }
}

final class AnalisisLuminanciaTests: XCTestCase {
    /// Imagen gris (150) con una pupila oscura centrada en (50, 40) y un reflejo brillante en (53, 37).
    func imagenOjo() -> ImagenGris {
        let ancho = 100, alto = 80
        var px = [UInt8](repeating: 150, count: ancho * alto)
        for y in 0..<alto {
            for x in 0..<ancho {
                if hypot(Double(x - 50), Double(y - 40)) <= 6 { px[y * ancho + x] = 20 }
                if hypot(Double(x - 53), Double(y - 37)) <= 1 { px[y * ancho + x] = 255 }
            }
        }
        return ImagenGris(ancho: ancho, alto: alto, pixeles: px)
    }

    func testRefinarPupila() {
        let p = AnalisisLuminancia.refinarPupila(en: imagenOjo(), cerca: Punto(x: 47, y: 43), radio: 10)
        XCTAssertEqual(p.x, 50, accuracy: 1)
        XCTAssertEqual(p.y, 40, accuracy: 1)
    }

    func testReflejoCorneal() {
        let r = AnalisisLuminancia.reflejoCorneal(en: imagenOjo(), cerca: Punto(x: 50, y: 40), radio: 10)
        XCTAssertNotNil(r)
        XCTAssertEqual(r?.x ?? 0, 53, accuracy: 0.5)
        XCTAssertEqual(r?.y ?? 0, 37, accuracy: 0.5)
    }

    func testSinReflejoDevuelveNil() {
        let plana = ImagenGris(ancho: 20, alto: 20, pixeles: [UInt8](repeating: 100, count: 400))
        XCTAssertNil(AnalisisLuminancia.reflejoCorneal(en: plana, cerca: Punto(x: 10, y: 10), radio: 5))
    }

    func testPuntoFueraDeLaImagenNoFalla() {
        let plana = ImagenGris(ancho: 20, alto: 20, pixeles: [UInt8](repeating: 100, count: 400))
        let p = Punto(x: 500, y: 500)
        XCTAssertEqual(AnalisisLuminancia.refinarPupila(en: plana, cerca: p, radio: 5), p)
    }

    // MARK: Montura (escala 0,5 mm/px, pupilas en y = 60)

    let k = 0.5
    let pupilaD = Punto(x: 60, y: 60)
    let pupilaI = Punto(x: 190, y: 60)

    /// Piel uniforme (150) con un aro oscuro (40) de 3 mm de grosor a `altoAroMM` por debajo de las pupilas,
    /// y una ojera opcional: oscurecimiento gradual de 40 niveles a lo largo de 8 mm, entre 8 y 16 mm.
    func imagenCara(altoAroMM: [Double]?, ojera: Bool = false) -> ImagenGris {
        let ancho = 250, alto = 200
        var px = [UInt8](repeating: 150, count: ancho * alto)
        for y in 0..<alto {
            for x in 0..<ancho {
                var v = 150.0
                let mm = Double(y - 60) * k
                if ojera, mm > 8, mm < 16 { v -= 40 * sin((mm - 8) / 8 * .pi) }
                if let altos = altoAroMM {
                    let alto = x < ancho / 2 ? altos[0] : altos[1]
                    if mm >= alto, mm < alto + 3 { v = 40 }
                }
                px[y * ancho + x] = UInt8(v)
            }
        }
        return ImagenGris(ancho: ancho, alto: alto, pixeles: px)
    }

    func testDetectaElBordeSuperiorDelAro() throws {
        let bordes = try XCTUnwrap(AnalisisLuminancia.bordesInferioresAros(
            en: imagenCara(altoAroMM: [20, 22]), pupilaDerecha: pupilaD, pupilaIzquierda: pupilaI, mmPorPx: k))
        XCTAssertEqual((bordes.derecho - 60) * k, 20, accuracy: 1)
        XCTAssertEqual((bordes.izquierdo - 60) * k, 22, accuracy: 1)
    }

    func testSinMonturaNoDetectaAro() {
        for ojera in [false, true] {
            XCTAssertNil(AnalisisLuminancia.bordesInferioresAros(
                en: imagenCara(altoAroMM: nil, ojera: ojera), pupilaDerecha: pupilaD, pupilaIzquierda: pupilaI,
                mmPorPx: k), "ojera: \(ojera)")
        }
    }

    func testAroConOjeraSigueDetectandose() {
        XCTAssertNotNil(AnalisisLuminancia.bordesInferioresAros(
            en: imagenCara(altoAroMM: [24, 24], ojera: true), pupilaDerecha: pupilaD, pupilaIzquierda: pupilaI,
            mmPorPx: k))
    }

    func testAlturasMuyDistintasNoSonUnaMontura() {
        XCTAssertNil(AnalisisLuminancia.bordesInferioresAros(
            en: imagenCara(altoAroMM: [14, 28]), pupilaDerecha: pupilaD, pupilaIzquierda: pupilaI, mmPorPx: k))
    }
}
