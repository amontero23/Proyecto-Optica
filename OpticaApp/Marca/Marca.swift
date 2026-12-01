import SwiftUI
import UIKit

/// Marcas de Grupo Ópticas GLD. La marca activa se elige en Ajustes y define el logo, el color y el icono de la app.
///
/// Para poner los datos reales de cada marca basta con editar este archivo y sustituir las imágenes de
/// `Assets.xcassets` (`Logo-<marca>` y `AppIcon-<marca>`), manteniendo los nombres.
enum Marca: String, CaseIterable, Identifiable {
    case marca1
    case marca2
    case marca3

    /// Clave de `UserDefaults` donde se guarda la marca elegida (se usa con `@AppStorage`).
    static let claveAlmacen = "marcaSeleccionada"
    static let predeterminada: Marca = .marca1
    static let nombreGrupo = "Grupo Ópticas GLD"

    var id: String { rawValue }

    // ⚠️ Nombres y colores provisionales: sustituir por los reales.
    var nombre: String {
        switch self {
        case .marca1: return "Marca 1"
        case .marca2: return "Marca 2"
        case .marca3: return "Marca 3"
        }
    }

    /// Color principal de la marca, en hexadecimal (RRGGBB).
    var colorHex: UInt32 {
        switch self {
        case .marca1: return 0x1F5AA6
        case .marca2: return 0x8E2C48
        case .marca3: return 0x1E7F6E
        }
    }

    var color: Color { Color(hex: colorHex) }

    /// Nombre de la imagen del logo en `Assets.xcassets`.
    var logo: String { "Logo-\(rawValue)" }

    /// Nombre del icono alternativo en `Assets.xcassets` (debe figurar en
    /// `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` de project.yml).
    var icono: String { "AppIcon-\(rawValue)" }

    /// Cambia el icono de la pantalla de inicio al de esta marca. iOS muestra un aviso al usuario.
    @MainActor
    func aplicarIcono() async {
        let aplicacion = UIApplication.shared
        guard aplicacion.supportsAlternateIcons, aplicacion.alternateIconName != icono else { return }
        do {
            try await aplicacion.setAlternateIconName(icono)
        } catch {
            // No es crítico: la app sigue funcionando con el icono anterior.
            print("No se pudo cambiar el icono: \(error.localizedDescription)")
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Logo de una marca a la altura indicada.
struct LogoMarca: View {
    let marca: Marca
    var altura: CGFloat = 60

    var body: some View {
        Image(marca.logo)
            .resizable()
            .scaledToFit()
            .frame(height: altura)
            .accessibilityLabel(marca.nombre)
    }
}
