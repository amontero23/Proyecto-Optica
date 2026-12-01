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

    /// Las secciones aún no implementadas muestran una pantalla provisional.
    var disponible: Bool { self == .medicion }
}

/// Menú principal de la app, con el logo de la marca activa.
struct InicioView: View {
    @AppStorage(Marca.claveAlmacen) private var marca: Marca = .predeterminada
    @State private var mostrandoAjustes = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let horizontal = geo.size.width > geo.size.height
                let disposicion = horizontal
                    ? AnyLayout(HStackLayout(spacing: 24))
                    : AnyLayout(VStackLayout(spacing: 20))

                VStack(spacing: horizontal ? 28 : 36) {
                    cabecera

                    disposicion {
                        ForEach(SeccionInicio.allCases) { seccion in
                            NavigationLink(value: seccion) {
                                TarjetaSeccion(seccion: seccion, marca: marca)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: horizontal ? 1100 : 600,
                           maxHeight: horizontal ? 380 : CGFloat.infinity)

                    Text(Marca.nombreGrupo)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(fondo)
            .navigationTitle("Inicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Ajustes", systemImage: "gearshape") { mostrandoAjustes = true }
                }
            }
            .navigationDestination(for: SeccionInicio.self) { seccion in
                switch seccion {
                case .medicion: MedicionesView()
                case .tryOn: TryOnView()
                case .monturas: MonturasView()
                }
            }
            .sheet(isPresented: $mostrandoAjustes) { AjustesView() }
        }
        .tint(marca.color)
    }

    private var cabecera: some View {
        VStack(spacing: 10) {
            LogoMarca(marca: marca, altura: 96)
            Text("¿Qué quieres hacer hoy?")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    /// Fondo neutro con un ligero degradado del color de la marca en la parte superior.
    private var fondo: some View {
        ZStack {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [marca.colorSecundario.opacity(0.22), .clear],
                           startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }
}

/// Botón grande del menú principal.
private struct TarjetaSeccion: View {
    let seccion: SeccionInicio
    let marca: Marca

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: seccion.icono)
                .font(.system(size: 50, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 104, height: 104)
                .background(marca.degradado.opacity(seccion.disponible ? 1 : 0.55),
                            in: RoundedRectangle(cornerRadius: 26))
                .shadow(color: marca.color.opacity(0.3), radius: 10, y: 5)

            Text(seccion.titulo)
                .font(.title.bold())

            Text(seccion.descripcion)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if seccion.disponible {
                Label("Abrir", systemImage: "arrow.right.circle.fill")
                    .font(.callout.bold())
                    .foregroundStyle(marca.color)
            } else {
                Text("Próximamente")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: Capsule())
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(marca.color.opacity(seccion.disponible ? 0.35 : 0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.06), radius: 12, y: 6)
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
    @AppStorage(Marca.claveAlmacen) private var marca: Marca = .predeterminada

    var body: some View {
        ContentUnavailableView {
            Label(seccion.titulo, systemImage: seccion.icono)
        } description: {
            Text(detalle)
        } actions: {
            Text("Disponible en una próxima fase")
                .font(.callout.bold())
                .foregroundStyle(marca.color)
        }
        .navigationTitle(seccion.titulo)
    }
}
