import SwiftUI

/// Secciones a las que se accede desde el menú principal.
enum SeccionInicio: String, CaseIterable, Hashable, Identifiable {
    case medicion
    case tryOn
    case monturas

    var id: String { rawValue }

    var titulo: String {
        switch self {
        case .medicion: return "Medición"
        case .tryOn: return "Try On"
        case .monturas: return "Monturas"
        }
    }

    var descripcion: String {
        switch self {
        case .medicion: return "DNP, altura, inset y parámetros de montaje con la cámara TrueDepth."
        case .tryOn: return "El cliente se prueba distintos modelos de montura en tiempo real."
        case .monturas: return "Hasta 4 fotos del cliente para ver cómo le quedan los aros."
        }
    }

    var icono: String {
        switch self {
        case .medicion: return "ruler"
        case .tryOn: return "eyeglasses"
        case .monturas: return "photo.stack"
        }
    }

    var color: Color {
        switch self {
        case .medicion: return .blue
        case .tryOn: return .purple
        case .monturas: return .teal
        }
    }

    /// Las secciones aún no implementadas muestran una pantalla provisional.
    var disponible: Bool { self == .medicion }
}

/// Menú principal de la app.
struct InicioView: View {
    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let horizontal = geo.size.width > geo.size.height
                let disposicion = horizontal
                    ? AnyLayout(HStackLayout(spacing: 24))
                    : AnyLayout(VStackLayout(spacing: 24))

                disposicion {
                    ForEach(SeccionInicio.allCases) { seccion in
                        NavigationLink(value: seccion) {
                            TarjetaSeccion(seccion: seccion)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: horizontal ? .infinity : 600)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Medición Óptica")
            .navigationDestination(for: SeccionInicio.self) { seccion in
                switch seccion {
                case .medicion: MedicionesView()
                case .tryOn: TryOnView()
                case .monturas: MonturasView()
                }
            }
        }
    }
}

/// Botón grande del menú principal.
private struct TarjetaSeccion: View {
    let seccion: SeccionInicio

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: seccion.icono)
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 112, height: 112)
                .background(seccion.color.gradient, in: RoundedRectangle(cornerRadius: 28))

            Text(seccion.titulo)
                .font(.title.bold())

            Text(seccion.descripcion)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !seccion.disponible {
                Text("Próximamente")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .hoverEffect(.lift)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Pantalla provisional para las secciones que se desarrollarán en otra fase.
struct SeccionProximamenteView: View {
    let seccion: SeccionInicio
    let detalle: String

    var body: some View {
        ContentUnavailableView {
            Label(seccion.titulo, systemImage: seccion.icono)
        } description: {
            Text(detalle)
        } actions: {
            Text("Disponible en una próxima fase")
                .font(.callout.bold())
                .foregroundStyle(seccion.color)
        }
        .navigationTitle(seccion.titulo)
    }
}
