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

/// Foto recortada alrededor de los ojos con las marcas de medición. Las marcas se corrigen en `AjusteMarcasView`.
struct FotoMedicionView: View {
    let sesion: SesionMedicion
    let foto: TipoFoto

    var body: some View {
        if let captura = sesion.registro.captura(foto), let imagen = sesion.imagenes[foto] {
            let recorte = captura.recorte.rect
            GeometryReader { geo in
                let mapa = MapaVista(recorte: recorte, escala: geo.size.width / recorte.width)
                Canvas { ctx, _ in
                    DibujoMedicion(sesion: sesion, foto: foto, captura: captura, imagen: imagen, mapa: mapa)
                        .dibujar(en: ctx)
                }
                .frame(width: geo.size.width, height: geo.size.height)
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
        let k = sesion.mmPorPx(foto) ?? captura.mmPorPx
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

        // Las guías llevan una sombra suave para que se lean sobre la piel clara y sobre el fondo.
        var ctx = ctx
        ctx.addFilter(.shadow(color: .black.opacity(0.75), radius: 1.5))

        let blanco = GraphicsContext.Shading.color(.white)
        let amarillo = GraphicsContext.Shading.color(.yellow)
        let rojo = GraphicsContext.Shading.color(.red)
        let tope = mmAVista(1.5)   // medio largo de los topes de las cotas

        let superior = min(marcas.aroDerecho.superiorY, marcas.aroIzquierdo.superiorY)
        let inferior = max(marcas.aroDerecho.inferiorY, marcas.aroIzquierdo.inferiorY)
        let xPuente = mapa.aVista(Punto(x: marcas.centroPuenteX, y: 0)).x
        let yArriba = mapa.aVista(Punto(x: 0, y: superior)).y
        let yAbajo = mapa.aVista(Punto(x: 0, y: inferior)).y
        let yCotaDNP = yArriba - mmAVista(7)
        let yCotaPuente = yAbajo + mmAVista(5)

        // Eje del puente: de la cota de DNP a la del puente.
        linea(ctx, CGPoint(x: xPuente, y: yCotaDNP - tope), CGPoint(x: xPuente, y: yCotaPuente), blanco)

        for ojo in Ojo.allCases {
            let aro = marcas.aro(ojo)
            let esquina1 = mapa.aVista(Punto(x: aro.nasalX, y: aro.superiorY))
            let esquina2 = mapa.aVista(Punto(x: aro.temporalX, y: aro.inferiorY))
            let caja = CGRect(x: min(esquina1.x, esquina2.x), y: min(esquina1.y, esquina2.y),
                              width: abs(esquina2.x - esquina1.x), height: abs(esquina2.y - esquina1.y))
            ctx.stroke(Path(caja), with: blanco, lineWidth: 1.5)

            let ref = mapa.aVista(marcas.referencia(ojo, usarReflejo: parametros.usarReflejoCorneal))
            let xTemporal = mapa.aVista(Punto(x: aro.temporalX, y: 0)).x
            let xNasal = mapa.aVista(Punto(x: aro.nasalX, y: 0)).x
            let yInferior = mapa.aVista(Punto(x: 0, y: aro.inferiorY)).y
            let haciaFuera: CGFloat = xTemporal < xPuente ? -1 : 1

            // Borde del párpado inferior, con una cruz en cada extremo. No da medidas; ayuda con los bifocales.
            if let yParpado = sesion.parpadoY(ojo, en: foto) {
                let p = mapa.aVista(Punto(x: marcas.pupila(ojo).x, y: yParpado))
                let medio = mmAVista(12)
                let a = CGPoint(x: p.x - medio, y: p.y), b = CGPoint(x: p.x + medio, y: p.y)
                linea(ctx, a, b, amarillo)
                cruz(ctx, a, tamano: 5, amarillo)
                cruz(ctx, b, tamano: 5, amarillo)
            }

            // Cruz de la pupila: horizontal del borde temporal al eje del puente; vertical de la cota de DNP al
            // borde inferior del aro.
            linea(ctx, CGPoint(x: xTemporal, y: ref.y), CGPoint(x: xPuente, y: ref.y), blanco)
            linea(ctx, CGPoint(x: ref.x, y: yCotaDNP - tope), CGPoint(x: ref.x, y: yInferior), blanco)

            // Pupila (o reflejo corneal)
            circulo(ctx, ref, radio: mmAVista(4), amarillo)
            cruz(ctx, ref, tamano: 8, amarillo)

            // Sobre la foto de lejos: punto de cerca (cruz roja) y, en progresivos, la zona de cerca con la longitud
            // de pasillo elegida (círculo amarillo). El óptico elige el pasillo que deja la cruz dentro del círculo.
            if foto == .lejos, let resultado {
                if parametros.tipoLente == .progresivo, let p = sesion.puntoPasillo(ojo, resultado: resultado) {
                    circulo(ctx, mapa.aVista(p), radio: mmAVista(ConstantesOpticas.radioZonaCercaMM), amarillo)
                }
                if let p = sesion.puntoCerca(ojo, resultado: resultado) {
                    cruz(ctx, mapa.aVista(p), tamano: 7, rojo)
                }
            }

            // Cota DNP: del eje del puente a la pupila, por encima de los aros.
            linea(ctx, CGPoint(x: ref.x, y: yCotaDNP), CGPoint(x: xPuente, y: yCotaDNP), blanco)
            if let dnp { texto(ctx, dnp[ojo], en: CGPoint(x: (ref.x + xPuente) / 2, y: yCotaDNP - 14)) }

            // Cota de altura: por fuera del lado temporal, de la pupila al borde inferior, con topes.
            let xAltura = xTemporal + haciaFuera * mmAVista(3)
            linea(ctx, CGPoint(x: xAltura, y: ref.y), CGPoint(x: xAltura, y: yInferior), blanco)
            for y in [ref.y, yInferior] {
                linea(ctx, CGPoint(x: xAltura - tope * 2, y: y), CGPoint(x: xAltura + tope * 2, y: y), blanco)
            }
            if let altura {
                texto(ctx, altura[ojo], en: CGPoint(x: xAltura + haciaFuera * 30, y: (ref.y + yInferior) / 2))
            }

            // Línea vertical del borde nasal hasta la cota del puente.
            linea(ctx, CGPoint(x: xNasal, y: yInferior), CGPoint(x: xNasal, y: yCotaPuente + tope), blanco)
        }

        // Cota del puente (P), por debajo de los aros.
        let xNasalD = mapa.aVista(Punto(x: marcas.aroDerecho.nasalX, y: 0)).x
        let xNasalI = mapa.aVista(Punto(x: marcas.aroIzquierdo.nasalX, y: 0)).x
        linea(ctx, CGPoint(x: xNasalD, y: yCotaPuente), CGPoint(x: xNasalI, y: yCotaPuente), blanco)
        texto(ctx, abs(marcas.aroIzquierdo.nasalX - marcas.aroDerecho.nasalX) * k,
              en: CGPoint(x: (xNasalD + xNasalI) / 2, y: yCotaPuente + 16))
    }

    private func linea(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: GraphicsContext.Shading) {
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        ctx.stroke(p, with: color, lineWidth: 1.4)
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
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white)
        ctx.draw(t, at: punto)
    }
}
