import SwiftUI

/// Ajustes de la app. De momento, la marca con la que trabaja este iPad.
struct AjustesView: View {
    @AppStorage(Marca.claveAlmacen) private var marcaSeleccionada: Marca = .predeterminada
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Marca.allCases) { marca in
                        Button {
                            marcaSeleccionada = marca
                            Task { await marca.aplicarIcono() }
                        } label: {
                            HStack(spacing: 16) {
                                LogoMarca(marca: marca, altura: 44)
                                    .frame(width: 140, alignment: .leading)
                                Text(marca.nombre)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if marca == marcaSeleccionada {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(marca.color)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                } header: {
                    Text("Marca")
                } footer: {
                    Text("Define el logo, los colores y el icono de la app en este iPad. Al cambiarla, iOS avisa de que el icono ha cambiado.")
                }

                Section("Acerca de") {
                    LabeledContent("Empresa", value: Marca.nombreGrupo)
                    LabeledContent("Versión", value: versionApp)
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { cerrar() }
                }
            }
        }
        .tint(marcaSeleccionada.color)
    }

    private var versionApp: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}
