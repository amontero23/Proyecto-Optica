import SwiftUI
import SwiftData

@main
struct OpticaApp: App {
    var body: some Scene {
        WindowGroup {
            InicioView()
                // Siempre en claro, aunque el iPad esté en modo oscuro.
                .preferredColorScheme(.light)
        }
        .modelContainer(for: [MedicionGuardada.self, AdjuntoMedicion.self])
    }
}
