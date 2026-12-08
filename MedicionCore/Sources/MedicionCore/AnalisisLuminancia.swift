import Foundation

/// Imagen en escala de grises, fila 0 arriba.
public struct ImagenGris: Sendable {
    public let ancho: Int
    public let alto: Int
    public let pixeles: [UInt8]

    public init(ancho: Int, alto: Int, pixeles: [UInt8]) {
        precondition(pixeles.count == ancho * alto, "Tamaño de buffer incorrecto")
        self.ancho = ancho
        self.alto = alto
        self.pixeles = pixeles
    }

    public subscript(x: Int, y: Int) -> UInt8 { pixeles[y * ancho + x] }

    /// Recorre los píxeles dentro de un círculo alrededor de `centro`.
    func recorrer(centro: Punto, radio: Double, _ cuerpo: (Int, Int, UInt8) -> Void) {
        let r = max(1, Int(radio.rounded()))
        guard centro.x.isFinite, centro.y.isFinite else { return }
        let cx = Int(centro.x.rounded()), cy = Int(centro.y.rounded())
        let x0 = max(0, cx - r), x1 = min(ancho - 1, cx + r)
        let y0 = max(0, cy - r), y1 = min(alto - 1, cy + r)
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 {
            for x in x0...x1 {
                let dx = Double(x - cx), dy = Double(y - cy)
                if dx * dx + dy * dy <= Double(r * r) { cuerpo(x, y, self[x, y]) }
            }
        }
    }
}

public enum AnalisisLuminancia {

    /// Ajusta la posición de una pupila al centroide de la zona más oscura cercana.
    /// Es conservador: si el resultado se aleja más del 60 % del radio, devuelve el punto original
    /// (suele significar que capturó pestañas o el aro de la montura).
    public static func refinarPupila(en imagen: ImagenGris, cerca p: Punto, radio: Double) -> Punto {
        guard imagen.ancho > 0, imagen.alto > 0 else { return p }
        var minimo = UInt8.max, maximo = UInt8.min
        imagen.recorrer(centro: p, radio: radio) { _, _, v in
            minimo = min(minimo, v)
            maximo = max(maximo, v)
        }
        guard maximo > minimo else { return p }
        let umbral = Double(minimo) + Double(maximo - minimo) * 0.15
        var sx = 0.0, sy = 0.0, n = 0.0
        imagen.recorrer(centro: p, radio: radio) { x, y, v in
            if Double(v) <= umbral { sx += Double(x); sy += Double(y); n += 1 }
        }
        guard n > 0 else { return p }
        let nuevo = Punto(x: sx / n, y: sy / n)
        return nuevo.distancia(a: p) <= radio * 0.6 ? nuevo : p
    }

    /// Busca el reflejo corneal: centroide de los píxeles más brillantes cerca de la pupila.
    /// Devuelve nil si no hay un punto claramente brillante.
    public static func reflejoCorneal(en imagen: ImagenGris, cerca p: Punto, radio: Double) -> Punto? {
        guard imagen.ancho > 0, imagen.alto > 0 else { return nil }
        var maximo = UInt8.min
        var suma = 0.0, cuenta = 0.0
        imagen.recorrer(centro: p, radio: radio) { _, _, v in
            maximo = max(maximo, v)
            suma += Double(v)
            cuenta += 1
        }
        guard cuenta > 0, Double(maximo) > suma / cuenta + 60 else { return nil }
        let umbral = Double(maximo) - 8
        var sx = 0.0, sy = 0.0, n = 0.0
        imagen.recorrer(centro: p, radio: radio) { x, y, v in
            if Double(v) >= umbral { sx += Double(x); sy += Double(y); n += 1 }
        }
        return n > 0 ? Punto(x: sx / n, y: sy / n) : nil
    }

    // MARK: Montura

    /// Busca el borde inferior del aro debajo de una pupila, entre 10 y 32 mm por debajo de ella.
    /// Para cada fila mide el cambio de luminancia vertical, promediado en una franja de ±8 mm alrededor de la
    /// pupila. El aro produce un salto nítido y continuo a lo ancho. La piel (párpado, ojeras) cambia de forma
    /// gradual, así que no da un pico claro. Devuelve el borde superior del aro (donde termina la lente), que es
    /// la referencia de la altura en el sistema boxing, o nil si no hay un pico claro.
    public static func bordeInferiorAro(en imagen: ImagenGris, pupila p: Punto, mmPorPx k: Double) -> Double? {
        guard k > 0, p.x.isFinite, p.y.isFinite else { return nil }
        let px = { (mm: Double) in mm / k }
        let paso = max(1, Int(px(0.6).rounded()))   // media separación para el gradiente
        let x0 = max(0, Int(p.x - px(8))), x1 = min(imagen.ancho - 1, Int(p.x + px(8)))
        let y0 = max(paso, Int(p.y + px(10))), y1 = min(imagen.alto - 1 - paso, Int(p.y + px(32)))
        guard x1 - x0 >= 4, y1 - y0 >= 4 else { return nil }

        var perfil: [(y: Int, valor: Double)] = []
        for y in y0...y1 {
            var suma = 0.0
            for x in x0...x1 { suma += abs(Double(imagen[x, y + paso]) - Double(imagen[x, y - paso])) }
            perfil.append((y, suma / Double(x1 - x0 + 1)))
        }
        guard let pico = perfil.max(by: { $0.valor < $1.valor }),
              let mediana = Geometria.mediana(perfil.map(\.valor)),
              pico.valor >= minSaltoAro, pico.valor >= 3 * max(mediana, 1) else { return nil }

        // Un aro grueso da dos saltos (lente→aro y aro→piel): se toma el primero, hasta 6 mm por encima del pico.
        let desde = Double(pico.y) - px(6)
        let borde = perfil.first { Double($0.y) >= desde && $0.valor >= pico.valor * 0.5 } ?? pico
        return Double(borde.y)
    }

    /// Salto medio mínimo de luminancia (0–255) para considerar que una fila es el borde de un aro.
    /// Una ojera marcada da saltos de unos 15; un aro oscuro sobre la piel, de 60 a 100.
    public static let minSaltoAro = 25.0

    /// Bordes inferiores de los dos aros, o nil si no se detecta la montura.
    /// Exige que aparezcan en los dos ojos y que las alturas resultantes no difieran más de 5 mm.
    public static func bordesInferioresAros(en imagen: ImagenGris, pupilaDerecha d: Punto, pupilaIzquierda i: Punto,
                                            mmPorPx k: Double) -> ParOjos? {
        guard let bd = bordeInferiorAro(en: imagen, pupila: d, mmPorPx: k),
              let bi = bordeInferiorAro(en: imagen, pupila: i, mmPorPx: k),
              abs((bd - d.y) - (bi - i.y)) * k <= 5 else { return nil }
        return ParOjos(derecho: bd, izquierdo: bi)
    }
}
