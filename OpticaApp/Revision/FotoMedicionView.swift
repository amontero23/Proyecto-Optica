import SwiftUI
import MedicionCore

/// Conversión entre píxeles de la imagen y puntos de la vista (recorte + escala).
struct MapaVista {
    let recorte: CGRect
    let escala: CGFloat

    func aVista(_ p: Punto) -> CGPoint {
        CGPoint(x: (CGFloat(p.x) - recorte.minX) * escala, y: (CGFloat(p.y) - recorte.minY) * escala)
    }

    func aImagen(_ p: CGPoint) -> Punto {
        Punto(x: Double(p.x / escala + recorte.minX), y: Double(p.y / escala + recorte.minY))
    }
}

/// Foto recortada alrededor de los ojos con las marcas de medición. En modo edición se pueden arrastrar.
struct FotoMedicionView: View {
    @Bindable var sesion: SesionMedicion
    let foto: TipoFoto
    let editando: Bool

    var body: some View {
        if let captura = sesion.registro.captura(foto), let imagen = sesion.imagenes[foto] {
            let recorte = captura.recorte.rect
            GeometryReader { geo in
                let mapa = MapaVista(recorte: recorte, escala: geo.size.width / recorte.width)
                ZStack {
                    Canvas { ctx, _ in
                        DibujoMedicion(sesion: sesion, foto: foto, captura: captura, imagen: imagen, mapa: mapa)
                            .dibujar(en: ctx)
                    }
                    if editando {
                        ForEach(Asa.todas) { asa in
                            if let posicion = sesion.posicion(asa, en: foto) {
                                Circle()
                                    .fill(.white.opacity(0.85))
                                    .overlay(Circle().stroke(.blue, lineWidth: 2))
                                    .frame(width: 26, height: 26)
                                    .position(mapa.aVista(posicion))
                                    .gesture(
                                        DragGesture(minimumDistance: 0, coordinateSpace: .named("foto"))
                                            .onChanged { valor in sesion.mover(asa, en: foto, a: mapa.aImagen(valor.location)) }
                                    )
                            }
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .coordinateSpace(name: "foto")
            }
            .aspectRatio(recorte.width / recorte.height, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 16))
        } else {
            ContentUnavailableView("Sin foto de \(foto.nombre.lowercased())", systemImage: "photo")
        }
    }
}

/// Dibuja la foto y la superposición: aros (boxing), pupilas, puntos de cerca y cotas en mm.
struct DibujoMedicion {
    let sesion: SesionMedicion
    let foto: TipoFoto
    let captura: CapturaMedicion
    let imagen: UIImage
    let mapa: MapaVista

    func dibujar(en ctx: GraphicsContext) {
        let marcas = captura.marcas
        let parametros = sesion.registro.parametros
        let resultado = sesion.resultado
        let k = captura.mmPorPx
        let mmAVista = { (mm: Double) in CGFloat(mm / k) * mapa.escala }

        // Valores que se acotan sobre esta foto.
        let dnp = foto == .lejos ? resultado?.dnpLejos : resultado?.dnpCerca
        let altura = foto == .lejos ? resultado?.alturaLejos : resultado?.alturaCerca

        // Foto
        let origen = mapa.aVista(Punto(x: 0, y: 0))
        ctx.draw(Image(uiImage: imagen),
                 in: CGRect(x: origen.x, y: origen.y,
                            width: CGFloat(captura.anchoImagen) * mapa.escala,
                            height: CGFloat(captura.altoImagen) * mapa.escala))

        let blanco = GraphicsContext.Shading.color(.white)
        let amarillo = GraphicsContext.Shading.color(.yellow)
        let rojo = GraphicsContext.Shading.color(.red)

        // Centro del puente
        let puenteArriba = mapa.aVista(Punto(x: marcas.centroPuenteX, y: min(marcas.aroDerecho.superiorY, marcas.aroIzquierdo.superiorY)))
        linea(ctx, puenteArriba, CGPoint(x: puenteArriba.x, y: puenteArriba.y - mmAVista(10)), blanco)

        for ojo in Ojo.allCases {
            let aro = marcas.aro(ojo)
            let esquina1 = mapa.aVista(Punto(x: aro.nasalX, y: aro.superiorY))
            let esquina2 = mapa.aVista(Punto(x: aro.temporalX, y: aro.inferiorY))
            ctx.stroke(Path(CGRect(x: min(esquina1.x, esquina2.x), y: min(esquina1.y, esquina2.y),
                                   width: abs(esquina2.x - esquina1.x), height: abs(esquina2.y - esquina1.y))),
                       with: blanco, lineWidth: 1.5)

            // Pupila (o reflejo corneal)
            let ref = mapa.aVista(marcas.referencia(ojo, usarReflejo: parametros.usarReflejoCorneal))
            circulo(ctx, ref, radio: mmAVista(5), amarillo)
            cruz(ctx, ref, tamano: 8, amarillo)

            // Punto de cerca sobre la foto de lejos
            if foto == .lejos, let resultado, let p = sesion.puntoCerca(ojo, resultado: resultado) {
                let cerca = mapa.aVista(p)
                cruz(ctx, cerca, tamano: 7, rojo)
                circulo(ctx, cerca, radio: mmAVista(3), amarillo)
            }

            // Cota DNP (encima) y altura (al lado del aro)
            let yCota = min(esquina1.y, esquina2.y) - mmAVista(6)
            let xPuente = mapa.aVista(Punto(x: marcas.centroPuenteX, y: 0)).x
            linea(ctx, CGPoint(x: ref.x, y: yCota), CGPoint(x: xPuente, y: yCota), blanco)
            linea(ctx, CGPoint(x: ref.x, y: yCota), ref, blanco)
            if let dnp { texto(ctx, dnp[ojo], en: CGPoint(x: (ref.x + xPuente) / 2, y: yCota - 14)) }

            let xTemporal = mapa.aVista(Punto(x: aro.temporalX, y: 0)).x
            let yInferior = mapa.aVista(Punto(x: 0, y: aro.inferiorY)).y
            linea(ctx, CGPoint(x: xTemporal, y: ref.y), CGPoint(x: xTemporal, y: yInferior), blanco)
            let haciaFuera: CGFloat = xTemporal < xPuente ? -28 : 28
            if let altura { texto(ctx, altura[ojo], en: CGPoint(x: xTemporal + haciaFuera, y: (ref.y + yInferior) / 2)) }
        }

        // Puente (P)
        let nasalD = mapa.aVista(Punto(x: marcas.aroDerecho.nasalX, y: marcas.aroDerecho.inferiorY))
        let nasalI = mapa.aVista(Punto(x: marcas.aroIzquierdo.nasalX, y: marcas.aroIzquierdo.inferiorY))
        let yPuente = max(nasalD.y, nasalI.y) - mmAVista(4)
        linea(ctx, CGPoint(x: nasalD.x, y: yPuente), CGPoint(x: nasalI.x, y: yPuente), blanco)
        texto(ctx, abs(marcas.aroIzquierdo.nasalX - marcas.aroDerecho.nasalX) * k,
              en: CGPoint(x: (nasalD.x + nasalI.x) / 2, y: yPuente - 14))
    }

    private func linea(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: GraphicsContext.Shading) {
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        ctx.stroke(p, with: color, lineWidth: 1.2)
    }

    private func circulo(_ ctx: GraphicsContext, _ c: CGPoint, radio: CGFloat, _ color: GraphicsContext.Shading) {
        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - radio, y: c.y - radio, width: radio * 2, height: radio * 2)),
                   with: color, lineWidth: 2)
    }

    private func cruz(_ ctx: GraphicsContext, _ c: CGPoint, tamano: CGFloat, _ color: GraphicsContext.Shading) {
        var p = Path()
        p.move(to: CGPoint(x: c.x - tamano, y: c.y))
        p.addLine(to: CGPoint(x: c.x + tamano, y: c.y))
        p.move(to: CGPoint(x: c.x, y: c.y - tamano))
        p.addLine(to: CGPoint(x: c.x, y: c.y + tamano))
        ctx.stroke(p, with: color, lineWidth: 1.5)
    }

    private func texto(_ ctx: GraphicsContext, _ valor: Double, en punto: CGPoint) {
        let t = Text(String(format: "%.1f", valor))
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(.white)
        ctx.draw(t, at: punto)
    }
}
