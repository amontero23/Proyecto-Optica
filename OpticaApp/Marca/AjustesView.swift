import SwiftUI
import MedicionCore

/// Ajustes de la app: la marca con la que trabaja este iPad y la cámara de la foto de lejos.
struct AjustesView: View {
    @AppStorage(Marca.claveAlmacen) private var marcaSeleccionada: Marca = .predeterminada
    @AppStorage(CapturaController.claveCamaraLejos) private var camaraLejos: CamaraCaptura = .trasera
    @AppStorage(VozAsistente.claveActiva) private var vozActiva = true
    @State private var voz = VozAsistente()
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Marca.allCases) { marca in
                        Button {
                            marcaSeleccionada = marca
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
                    Text("Define el logo y los colores de la app en este iPad.")
                }

                Section {
                    Picker("Cámara para la foto de lejos", selection: $camaraLejos) {
                        ForEach(CamaraCaptura.allCases, id: \.self) { Text($0.nombre).tag($0) }
                    }
                    Toggle("Indicaciones por voz", isOn: $vozActiva)
                    Button("Probar la voz") {
                        voz.decir("Así sonarán las indicaciones al cliente. Mantenga la cabeza recta.")
                    }
                } header: {
                    Text("Medición")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("La voz avisa al cliente si inclina la cabeza y, en la foto de cerca, le guía la distancia y "
                             + "el encuadre en el óvalo. Con la cabeza inclinada la foto no se puede tomar, aunque la voz "
                             + "esté desactivada.")
                        if CapturaController.traseraDisponible {
                            Text("Trasera: más resolución y más cómoda con niños; la escala sale del LiDAR. Para afinarla, "
                                 + "escribe el ancho de aro (A) de la patilla en la medición. La foto de cerca siempre "
                                 + "se toma con la frontal.")
                        } else {
                            Text("Este iPad no tiene LiDAR: la foto de lejos se toma con la frontal.")
                        }
                    }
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
