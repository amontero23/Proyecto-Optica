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
}
