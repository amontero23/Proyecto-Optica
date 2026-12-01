import SwiftUI

/// Marcas de Grupo Ópticas GLD. La marca activa se elige en Ajustes y define el logo y los colores de la app.
/// El icono de la pantalla de inicio es el mismo para todas (GLD).
///
/// Para cambiar los datos de una marca basta con editar este archivo y sustituir su logo en
/// `Assets.xcassets` (`Logo-<rawValue>`), manteniendo el nombre.
/// A futuro estos datos vendrán de la base de datos compartida con el sistema principal.
enum Marca: String, CaseIterable, Identifiable {
    case drMax = "drmax"
    case comboOptica = "combooptica"
    case marca3 = "marca3"

    /// Clave de `UserDefaults` donde se guarda la marca elegida (se usa con `@AppStorage`).
    static let claveAlmacen = "marcaSeleccionada"
    static let predeterminada: Marca = .drMax
    static let nombreGrupo = "Grupo Ópticas GLD"

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .drMax: return "Ópticas Dr. Max"
        case .comboOptica: return "Combo Óptica"
        case .marca3: return "Marca 3"   // ⚠️ Provisional: falta el nombre de la tercera marca.
        }
    }

    /// Color principal (RRGGBB): botones, enlaces y elementos activos. Debe contrastar con el texto blanco.
    var colorHex: UInt32 {
        switch self {
        case .drMax: return 0x2C5F56        // verde oscuro de los botones del sitio
        case .comboOptica: return 0x5B2D90  // morado
        case .marca3: return 0x1F5AA6
        }
    }

    /// Color secundario (RRGGBB): degradados y detalles.
    var colorSecundarioHex: UInt32 {
        switch self {
        case .drMax: return 0x00BFB3        // turquesa
        case .comboOptica: return 0xE9426E  // rosa
        case .marca3: return 0x4A8FD9
        }
    }

    var color: Color { Color(hex: colorHex) }
    var colorSecundario: Color { Color(hex: colorSecundarioHex) }

    /// Degradado de la marca, del color principal al secundario.
    var degradado: LinearGradient {
        LinearGradient(colors: [color, colorSecundario], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Nombre de la imagen del logo en `Assets.xcassets`.
    var logo: String { "Logo-\(rawValue)" }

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
