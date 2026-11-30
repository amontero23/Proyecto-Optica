import SwiftData
import SwiftUI
import MedicionCore

/// Lista de mediciones guardadas y acceso a una nueva sesión.
struct InicioView: View {
    @Environment(\.modelContext) private var contexto
    @Query(sort: \MedicionGuardada.fecha, order: .reverse) private var mediciones: [MedicionGuardada]

    @State private var eligiendoTipo = false
    @State private var tipoCaptura: TipoSesion?
    @State private var sesionPendiente: SesionMedicion?
    @State private var sesionAbierta: SesionMedicion?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                ForEach(mediciones) { medicion in
                    Button { abrir(medicion) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(medicion.cliente.isEmpty ? "Sin nombre" : medicion.cliente)
                                    .font(.headline)
                                Text(medicion.nombreTipoSesion)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(medicion.fecha.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete(perform: borrar)
            }
            .overlay {
                if mediciones.isEmpty {
                    ContentUnavailableView("Sin mediciones", systemImage: "eyeglasses",
                                           description: Text("Pulsa «Nueva sesión» para empezar."))
                }
            }
            .navigationTitle("Mediciones")
            .toolbar {
                Button("Nueva sesión", systemImage: "camera") { eligiendoTipo = true }
            }
            .confirmationDialog("Tipo de sesión", isPresented: $eligiendoTipo, titleVisibility: .visible) {
                ForEach(TipoSesion.allCases, id: \.self) { tipo in
                    Button(tipo.nombre) { tipoCaptura = tipo }
                }
            }
        }
        .fullScreenCover(item: $tipoCaptura, onDismiss: {
            sesionAbierta = sesionPendiente
            sesionPendiente = nil
        }) { tipo in
            CapturaView(tipoSesion: tipo) { sesion in
                sesionPendiente = sesion
                tipoCaptura = nil
            }
        }
        .fullScreenCover(item: $sesionAbierta) { sesion in
            MedicionView(sesion: sesion)
        }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func abrir(_ medicion: MedicionGuardada) {
        do {
            sesionAbierta = try SesionMedicion(guardada: medicion)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrar(_ indices: IndexSet) {
        for i in indices { contexto.delete(mediciones[i]) }
        try? contexto.save()
    }
}

extension TipoSesion: Identifiable {
    public var id: String { rawValue }
}
