import SwiftUI

/// Prueba virtual de monturas en tiempo real (fase 5). De momento es una pantalla provisional.
struct TryOnView: View {
    var body: some View {
        SeccionProximamenteView(
            seccion: .tryOn,
            detalle: "Aquí el cliente podrá probarse distintos modelos de montura sobre su cara con la cámara frontal."
        )
    }
}
