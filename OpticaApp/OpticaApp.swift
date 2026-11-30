import SwiftUI
import SwiftData

@main
struct OpticaApp: App {
    var body: some Scene {
        WindowGroup {
            InicioView()
        }
        .modelContainer(for: MedicionGuardada.self)
    }
}
