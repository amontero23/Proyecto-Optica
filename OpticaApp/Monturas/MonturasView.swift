import SwiftUI

/// Fotos del cliente con aros superpuestos. De momento es una pantalla provisional.
struct MonturasView: View {
    var body: some View {
        SeccionProximamenteView(
            seccion: .monturas,
            detalle: "Aquí se tomarán hasta 4 fotos del cliente para mostrar cómo le quedan distintos aros."
        )
    }
}
