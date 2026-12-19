import SwiftUI
import MedicionCore

/// Paso del asistente de ajuste: las pupilas o la montura de una foto.
struct PasoAjuste: Hashable {
    enum Tipo: Hashable { case pupilas, montura }
    let foto: TipoFoto
    let tipo: Tipo
}

/// Petición de abrir el asistente para unas fotos (tras una captura, al repetir una foto o desde «Ajustar»).
struct SolicitudAjuste: Identifiable {
    let id = UUID()
    let fotos: [TipoFoto]

    /// Por cada foto, primero las pupilas y después la montura.
    var pasos: [PasoAjuste] {
        fotos.flatMap { [PasoAjuste(foto: $0, tipo: .pupilas), PasoAjuste(foto: $0, tipo: .montura)] }
    }
}

/// Asistente a pantalla completa para corregir las marcas paso a paso: pupilas y recuadros de los aros de cada foto.
/// Los cambios se aplican a la sesión en vivo; «Cancelar» devuelve las marcas a como estaban al abrirlo.
struct AjusteMarcasView: View {
    let sesion: SesionMedicion
    let pasos: [PasoAjuste]
    let alTerminar: () -> Void

    @AppStorage(Marca.claveAlmacen) private var marca: Marca = .predeterminada
    @State private var indice = 0
    @State private var original: RegistroMedicion

    init(sesion: SesionMedicion, solicitud: SolicitudAjuste, alTerminar: @escaping () -> Void) {
        self.sesion = sesion
        self.pasos = solicitud.pasos.filter { sesion.registro.captura($0.foto) != nil }
        self.alTerminar = alTerminar
        _original = State(initialValue: sesion.registro)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if pasos.indices.contains(indice) {
                    let paso = pasos[indice]
                    Text(instruccion(paso))
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)

                    ForEach(avisos(paso), id: \.self) {
                        Label($0, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                    }

                    LienzoAjuste(sesion: sesion, paso: paso)
                        .id(paso)   // el encuadre se calcula una vez por paso
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    medidas(paso)
                        .font(.headline.monospacedDigit())
                }
                barraInferior
            }
            .padding()
            .background(Color(.systemGroupedBackground))
            .navigationTitle(pasos.indices.contains(indice) ? "Foto de \(pasos[indice].foto.nombre.lowercased())" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        sesion.registro = original
                        alTerminar()
                    }
                }
            }
        }
        .tint(marca.color)
    }

    // MARK: Textos

    private func instruccion(_ paso: PasoAjuste) -> String {
        switch paso.tipo {
        case .pupilas:
            let objetivo = sesion.registro.parametros.usarReflejoCorneal ? "el reflejo corneal" : "el centro de la pupila"
            return "Coloque el centro de cada retícula sobre \(objetivo) y cada línea amarilla en el borde del párpado "
                + "inferior. Arrastre desde cualquier parte de la retícula."
        case .montura:
            return "Ajuste cada recuadro al borde de la lente: arriba, abajo, lado nasal y lado temporal."
        }
    }

    private func avisos(_ paso: PasoAjuste) -> [String] {
        guard let captura = sesion.registro.captura(paso.foto) else { return [] }
        switch paso.tipo {
        case .pupilas:
            return [captura.avisoInclinacionLateral].compactMap { $0 }
        case .montura:
            var lista = [captura.avisoSinMontura].compactMap { $0 }
            // El pantoscópico solo se mide en la foto de lejos, con los bordes superior e inferior del recuadro.
            if paso.foto == .lejos, sesion.registro.parametros.anguloPantoscopicoManualGrados == nil {
                let sensor = captura.datosSensor
                if sensor.inclinacionMarcoGrados != nil {
                    let panto = CalculadoraMedicion.anguloPantoscopicoMedido(sensor: sensor)
                    if panto.map({ !Self.rangoPantoscopicoHabitual.contains($0) }) ?? true {
                        lista.append("El ángulo pantoscópico \(panto.map { String(format: "(%.1f°) ", $0) } ?? "")parece inusual: revise los bordes superior e inferior de los recuadros.")
                    }
                }
            }
            return lista
        }
    }

    /// Fuera de este rango se avisa de que el pantoscópico medido parece raro.
    private static let rangoPantoscopicoHabitual = 0.0...20.0

    // MARK: Medidas en vivo

    @ViewBuilder
    private func medidas(_ paso: PasoAjuste) -> some View {
        if paso.tipo == .montura, let captura = sesion.registro.captura(paso.foto) {
            let k = sesion.mmPorPx(paso.foto) ?? captura.mmPorPx
            let m = captura.marcas
            let resultado = sesion.resultado
            let dnp = paso.foto == .lejos ? resultado?.dnpLejos : resultado?.dnpCerca
            let altura = paso.foto == .lejos ? resultado?.alturaLejos : resultado?.alturaCerca
            VStack(spacing: 4) {
                Text("A \(Self.mm(m.aroDerecho.anchoPx * k)) / \(Self.mm(m.aroIzquierdo.anchoPx * k))   ·   B \(Self.mm(m.aroDerecho.altoPx * k)) / \(Self.mm(m.aroIzquierdo.altoPx * k))   ·   P \(Self.mm(abs(m.aroIzquierdo.nasalX - m.aroDerecho.nasalX) * k))")
                if let dnp, let altura {
                    Text("DNP D \(Self.mm(dnp.derecho)) / I \(Self.mm(dnp.izquierdo))   ·   Altura D \(Self.mm(altura.derecho)) / I \(Self.mm(altura.izquierdo))")
                }
            }
        }
    }

    private static func mm(_ valor: Double) -> String { String(format: "%.1f", valor) }

    // MARK: Navegación

    private var barraInferior: some View {
        HStack {
            Button("Atrás") { indice -= 1 }
                .disabled(indice == 0)
            Spacer()
            HStack(spacing: 8) {
                ForEach(pasos.indices, id: \.self) { i in
                    Circle()
                        .fill(Color.primary.opacity(i == indice ? 1 : 0.25))
                        .frame(width: 8, height: 8)
                }
            }
            Spacer()
            if indice < pasos.count - 1 {
                Button("Siguiente") { indice += 1 }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Listo") { alTerminar() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .font(.headline)
    }
}

// MARK: - Lienzo

/// Elemento que se arrastra en el asistente. Las esquinas mueven dos bordes a la vez.
private enum Manejador: Hashable {
    case pupila(Ojo)
    case borde(Ojo, BordeAro)
    case esquina(Ojo, vertical: BordeAro, horizontal: BordeAro)
    /// Línea del párpado inferior: se ajusta en el mismo paso que las pupilas, que es el de más zoom sobre los ojos.
    case parpado(Ojo)

    static func de(_ tipo: PasoAjuste.Tipo) -> [Manejador] {
        switch tipo {
        case .pupilas:
            return Ojo.allCases.map { .parpado($0) } + Ojo.allCases.map { .pupila($0) }
        case .montura:
            return Ojo.allCases.flatMap { ojo -> [Manejador] in
                let bordes = BordeAro.allCases.map { Manejador.borde(ojo, $0) }
                let esquinas = [BordeAro.nasal, .temporal].flatMap { v in
                    [BordeAro.superior, .inferior].map { h in Manejador.esquina(ojo, vertical: v, horizontal: h) }
                }
                return bordes + esquinas
            }
        }
    }

    func posicion(en sesion: SesionMedicion, foto: TipoFoto) -> Punto? {
        switch self {
        case .pupila(let ojo):
            return sesion.posicion(.pupila(ojo), en: foto)
        case .borde(let ojo, let borde):
            return sesion.posicion(.borde(ojo, borde), en: foto)
        case .esquina(let ojo, let v, let h):
            guard let aro = sesion.registro.captura(foto)?.marcas.aro(ojo) else { return nil }
            return Punto(x: aro[v], y: aro[h])
        case .parpado(let ojo):
            // El asa va en el extremo temporal de la línea, para no tapar la pupila.
            guard let p = sesion.posicion(.parpado(ojo), en: foto),
                  let marcas = sesion.registro.captura(foto)?.marcas,
                  let k = sesion.mmPorPx(foto) else { return nil }
            let haciaTemporal: Double = p.x < marcas.centroPuenteX ? -1 : 1
            return Punto(x: p.x + haciaTemporal * Self.medioLargoParpadoMM / k, y: p.y)
        }
    }

    /// Mitad del largo de la línea del párpado, a cada lado de la pupila.
    static let medioLargoParpadoMM = 12.0

    func mover(en sesion: SesionMedicion, foto: TipoFoto, a p: Punto) {
        switch self {
        case .pupila(let ojo):
            sesion.mover(.pupila(ojo), en: foto, a: p)
        case .borde(let ojo, let borde):
            sesion.mover(.borde(ojo, borde), en: foto, a: p)
        case .esquina(let ojo, let v, let h):
            sesion.mover(.borde(ojo, v), en: foto, a: p)
            sesion.mover(.borde(ojo, h), en: foto, a: p)
        case .parpado(let ojo):
            sesion.mover(.parpado(ojo), en: foto, a: p)   // solo cuenta la y
        }
    }

    var esPupila: Bool {
        if case .pupila = self { return true }
        return false
    }

    /// Relación entre el movimiento del dedo y el de la marca: las pupilas van a media velocidad para afinar.
    var factor: Double {
        if case .pupila = self { return 0.5 }
        return 1
    }
}

/// Foto ampliada con las marcas del paso. El arrastre es relativo (la marca se desplaza lo que se mueve el dedo,
/// no salta bajo él), así que se puede agarrar por el borde sin tapar el punto que se está colocando.
private struct LienzoAjuste: View {
    let sesion: SesionMedicion
    let paso: PasoAjuste
    /// Zona de la imagen que se muestra, fija durante el paso para que la foto no cambie de escala al arrastrar.
    @State private var encuadre: CGRect
    /// Arrastre en curso: la marca, su posición al empezar y dónde empezó el dedo. El punto del dedo identifica el
    /// gesto: si un gesto se cancela (otro dedo en la pantalla), `onEnded` no llega, y sin él el siguiente arrastre
    /// de esa marca partía de la posición antigua y la marca saltaba (vídeo del 19-12-2026).
    @State private var arrastre: (manejador: Manejador, inicio: Punto, dedo: CGPoint)?

    init(sesion: SesionMedicion, paso: PasoAjuste) {
        self.sesion = sesion
        self.paso = paso
        let rect = sesion.registro.captura(paso.foto).map {
            Self.encuadre(paso.tipo, $0, usarReflejo: sesion.registro.parametros.usarReflejoCorneal)
        } ?? .zero
        _encuadre = State(initialValue: rect)
    }

    var body: some View {
        if let captura = sesion.registro.captura(paso.foto), let imagen = sesion.imagenes[paso.foto],
           encuadre.width > 0, encuadre.height > 0 {
            GeometryReader { geo in
                let mapa = MapaVista(recorte: encuadre, escala: geo.size.width / encuadre.width)
                ZStack {
                    Canvas { ctx, _ in dibujar(ctx, captura: captura, imagen: imagen, mapa: mapa) }
                    ForEach(Manejador.de(paso.tipo), id: \.self) { m in
                        if let p = m.posicion(en: sesion, foto: paso.foto) {
                            vista(m)
                                .position(mapa.aVista(p))
                                .gesture(gesto(m, desde: p, mapa: mapa))
                        }
                    }
                    // Lupa mientras se arrastra una pupila, para afinar su centro.
                    if let a = arrastre, a.manejador.esPupila, let p = a.manejador.posicion(en: sesion, foto: paso.foto) {
                        Lupa(imagen: imagen,
                             tamanoImagen: CGSize(width: captura.anchoImagen, height: captura.altoImagen),
                             centro: p, escala: mapa.escala * Lupa.aumento)
                            .position(Self.posicionLupa(junto: mapa.aVista(p), en: geo.size))
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .coordinateSpace(name: "ajuste")
            }
            .aspectRatio(encuadre.width / encuadre.height, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            ContentUnavailableView("Sin foto de \(paso.foto.nombre.lowercased())", systemImage: "photo")
        }
    }

    private func gesto(_ m: Manejador, desde p: Punto, mapa: MapaVista) -> some Gesture {
        // Espacio de coordenadas fijo: el asa se mueve bajo el dedo y su espacio local cambiaría.
        DragGesture(minimumDistance: 0, coordinateSpace: .named("ajuste"))
            .onChanged { valor in
                let inicio: Punto
                if let a = arrastre, a.manejador == m, a.dedo == valor.startLocation {
                    inicio = a.inicio
                } else {
                    inicio = p
                    arrastre = (m, p, valor.startLocation)
                }
                let escala = Double(mapa.escala) / m.factor
                m.mover(en: sesion, foto: paso.foto,
                        a: Punto(x: inicio.x + Double(valor.translation.width) / escala,
                                 y: inicio.y + Double(valor.translation.height) / escala))
            }
            .onEnded { _ in arrastre = nil }
    }

    /// Sitio de la lupa: arriba a la izquierda de la retícula (el dedo la agarra por abajo a la derecha); si no cabe,
    /// arriba a la derecha, luego a la izquierda o a la derecha, y si nada cabe, lo más cerca posible.
    static func posicionLupa(junto v: CGPoint, en tamano: CGSize) -> CGPoint {
        let r = Lupa.diametro / 2, d = Lupa.diametro * 0.8
        let candidatos = [CGPoint(x: v.x - d, y: v.y - d), CGPoint(x: v.x + d, y: v.y - d),
                          CGPoint(x: v.x - d * 1.3, y: v.y), CGPoint(x: v.x + d * 1.3, y: v.y)]
        let dentro = { (c: CGPoint) in
            c.x - r >= 0 && c.y - r >= 0 && c.x + r <= tamano.width && c.y + r <= tamano.height
        }
        let elegido = candidatos.first(where: dentro) ?? candidatos[0]
        return CGPoint(x: min(max(elegido.x, r), max(tamano.width - r, r)),
                       y: min(max(elegido.y, r), max(tamano.height - r, r)))
    }

    @ViewBuilder
    private func vista(_ m: Manejador) -> some View {
        switch m {
        case .pupila: Reticula()
        case .borde(_, let borde): AsaBorde(vertical: borde.esVertical)
        case .esquina: AsaEsquina()
        case .parpado: AsaBorde(vertical: false, color: .yellow)
        }
    }

    private func dibujar(_ ctx: GraphicsContext, captura: CapturaMedicion, imagen: UIImage, mapa: MapaVista) {
        let origen = mapa.aVista(Punto(x: 0, y: 0))
        ctx.draw(Image(uiImage: imagen),
                 in: CGRect(x: origen.x, y: origen.y,
                            width: CGFloat(captura.anchoImagen) * mapa.escala,
                            height: CGFloat(captura.altoImagen) * mapa.escala))
        guard paso.tipo == .montura else {
            // Paso de pupilas: líneas del párpado inferior.
            let k = sesion.mmPorPx(paso.foto) ?? captura.mmPorPx
            for ojo in Ojo.allCases {
                guard let p = sesion.posicion(.parpado(ojo), en: paso.foto) else { continue }
                let medio = Manejador.medioLargoParpadoMM / k
                let a = mapa.aVista(Punto(x: p.x - medio, y: p.y)), b = mapa.aVista(Punto(x: p.x + medio, y: p.y))
                var linea = Path()
                linea.move(to: a)
                linea.addLine(to: b)
                ctx.stroke(linea, with: .color(.yellow), lineWidth: 2)
            }
            return
        }

        let marcas = captura.marcas
        for ojo in Ojo.allCases {
            let aro = marcas.aro(ojo)
            let a = mapa.aVista(Punto(x: aro.nasalX, y: aro.superiorY))
            let b = mapa.aVista(Punto(x: aro.temporalX, y: aro.inferiorY))
            ctx.stroke(Path(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))),
                       with: .color(.red), lineWidth: 2)

            // Pupila como referencia (no se mueve en este paso)
            let r = mapa.aVista(marcas.referencia(ojo, usarReflejo: sesion.registro.parametros.usarReflejoCorneal))
            var cruz = Path()
            cruz.move(to: CGPoint(x: r.x - 7, y: r.y))
            cruz.addLine(to: CGPoint(x: r.x + 7, y: r.y))
            cruz.move(to: CGPoint(x: r.x, y: r.y - 7))
            cruz.addLine(to: CGPoint(x: r.x, y: r.y + 7))
            ctx.stroke(cruz, with: .color(.yellow), lineWidth: 1.5)
        }

        // Centro del puente
        let arriba = mapa.aVista(Punto(x: marcas.centroPuenteX, y: min(marcas.aroDerecho.superiorY, marcas.aroIzquierdo.superiorY)))
        let abajo = mapa.aVista(Punto(x: marcas.centroPuenteX, y: max(marcas.aroDerecho.inferiorY, marcas.aroIzquierdo.inferiorY)))
        var puente = Path()
        puente.move(to: arriba)
        puente.addLine(to: abajo)
        ctx.stroke(puente, with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
    }

    /// Zona que se muestra: ajustada a las pupilas (más zoom) o a los aros con margen.
    static func encuadre(_ tipo: PasoAjuste.Tipo, _ c: CapturaMedicion, usarReflejo: Bool) -> CGRect {
        let m = c.marcas
        let d = m.referencia(.derecho, usarReflejo: usarReflejo)
        let i = m.referencia(.izquierdo, usarReflejo: usarReflejo)
        let distancia = max(abs(i.x - d.x), 50)
        let rect: CGRect
        switch tipo {
        case .pupilas:
            let ancho = distancia * 2.2, alto = ancho / 1.6
            rect = CGRect(x: (d.x + i.x) / 2 - ancho / 2, y: (d.y + i.y) / 2 - alto / 2, width: ancho, height: alto)
        case .montura:
            let aros = [m.aroDerecho, m.aroIzquierdo]
            let xs = aros.flatMap { [$0.nasalX, $0.temporalX] } + [d.x, i.x]
            let ys = aros.flatMap { [$0.superiorY, $0.inferiorY] } + [d.y, i.y]
            let margen = distancia * 0.35
            let x0 = xs.min()! - margen, x1 = xs.max()! + margen
            let y0 = ys.min()! - margen, y1 = ys.max()! + margen
            rect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }
        return rect.intersection(CGRect(x: 0, y: 0, width: c.anchoImagen, height: c.altoImagen))
    }
}

// MARK: - Lupa

/// Zona de la foto alrededor de un punto, ampliada, con una cruz en el centro.
private struct Lupa: View {
    /// Con 170 pt el aumento apenas se notaba; con ×4 era demasiado (pruebas del 19-12-2026).
    static let diametro: CGFloat = 260
    /// Aumento respecto al lienzo del asistente.
    static let aumento: CGFloat = 3

    let imagen: UIImage
    let tamanoImagen: CGSize
    let centro: Punto
    /// Puntos de pantalla por píxel de la imagen dentro de la lupa.
    let escala: CGFloat

    var body: some View {
        Canvas { ctx, tamano in
            let mitad = tamano.width / 2
            let mapa = MapaVista(recorte: CGRect(x: CGFloat(centro.x) - mitad / escala,
                                                 y: CGFloat(centro.y) - mitad / escala,
                                                 width: tamano.width / escala, height: tamano.height / escala),
                                 escala: escala)
            let origen = mapa.aVista(Punto(x: 0, y: 0))
            ctx.draw(Image(uiImage: imagen),
                     in: CGRect(x: origen.x, y: origen.y,
                                width: tamanoImagen.width * escala, height: tamanoImagen.height * escala))
            // Cruz abierta en el centro, para ver la pupila.
            var cruz = Path()
            for (a, b) in [(mitad - 60, mitad - 8), (mitad + 8, mitad + 60)] {
                cruz.move(to: CGPoint(x: a, y: mitad)); cruz.addLine(to: CGPoint(x: b, y: mitad))
                cruz.move(to: CGPoint(x: mitad, y: a)); cruz.addLine(to: CGPoint(x: mitad, y: b))
            }
            ctx.stroke(cruz, with: .color(.black.opacity(0.6)), lineWidth: 3)
            ctx.stroke(cruz, with: .color(.white), lineWidth: 1.5)
            let anillo = Path(ellipseIn: CGRect(x: mitad - 5, y: mitad - 5, width: 10, height: 10))
            ctx.stroke(anillo, with: .color(.yellow), lineWidth: 1.5)
        }
        .frame(width: Self.diametro, height: Self.diametro)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white, lineWidth: 3))
        .shadow(color: .black.opacity(0.5), radius: 6)
    }
}

// MARK: - Asas

/// Retícula de pupila: anillo con cruz abierta en el centro (para ver la pupila) y un punto de agarre abajo a la derecha.
private struct Reticula: View {
    var body: some View {
        ZStack {
            Circle().stroke(.white, lineWidth: 2).frame(width: 46, height: 46)
            Circle().stroke(.white, lineWidth: 1.5).frame(width: 14, height: 14)
            Path { p in
                for (a, b) in [(0.0, 23.0), (37.0, 60.0)] {
                    p.move(to: CGPoint(x: a, y: 30)); p.addLine(to: CGPoint(x: b, y: 30))
                    p.move(to: CGPoint(x: 30, y: a)); p.addLine(to: CGPoint(x: 30, y: b))
                }
            }
            .stroke(.white, lineWidth: 1)
            .frame(width: 60, height: 60)
            Circle()
                .fill(.yellow)
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .frame(width: 12, height: 12)
                .offset(x: 21, y: 21)
        }
        .shadow(color: .black.opacity(0.7), radius: 1.5)
        .frame(width: 84, height: 84)
        .contentShape(Rectangle())
    }
}

/// Asa en el centro de un borde: flechas en la dirección en que se mueve.
private struct AsaBorde: View {
    let vertical: Bool
    var color: Color = .white

    var body: some View {
        Image(systemName: vertical ? "arrow.left.and.right" : "arrow.up.and.down")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 24, height: 24)
            .background(color, in: Circle())
            .shadow(color: .black.opacity(0.6), radius: 1.5)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// Asa de esquina: mueve el borde vertical y el horizontal a la vez.
private struct AsaEsquina: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(.white)
            .frame(width: 18, height: 18)
            .shadow(color: .black.opacity(0.6), radius: 1.5)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}
