import SwiftData
import SwiftUI
import UIKit
import MedicionCore

/// Lista de mediciones guardadas, agrupadas por día, con búsqueda por nombre o identificación, filtro de fechas
/// y exportación a CSV de lo que se ve. Se abre desde el menú principal (`InicioView`).
struct MedicionesView: View {
    @Environment(\.modelContext) private var contexto
    @Query(sort: \MedicionGuardada.fecha, order: .reverse) private var mediciones: [MedicionGuardada]

    @State private var eligiendoTipo = false
    @State private var tipoCaptura: TipoSesion?
    @State private var sesionPendiente: SesionMedicion?
    @State private var sesionAbierta: SesionMedicion?
    @State private var error: String?

    // Filtros
    @State private var busqueda = ""
    @State private var campo: CampoBusqueda = .todos
    @State private var filtroFecha: FiltroFecha = .todas
    @State private var desde = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
    @State private var hasta = Date.now

    @State private var exportado: ArchivoExportado?

    var body: some View {
        // Sin NavigationStack propio: se muestra dentro del de InicioView.
        let filtradas = mediciones.filter { cumpleFecha($0.fecha) && cumpleBusqueda($0) }

        List {
            Section {
                barraFiltros(total: filtradas.count)
            }

            ForEach(Self.agruparPorDia(filtradas), id: \.dia) { grupo in
                Section {
                    ForEach(grupo.mediciones) { medicion in
                        Button { abrir(medicion) } label: { FilaMedicion(medicion: medicion) }
                    }
                    .onDelete { indices in borrar(indices.map { grupo.mediciones[$0] }) }
                } header: {
                    HStack {
                        Text(grupo.dia.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).capitalized)
                        Spacer()
                        Text(grupo.mediciones.count == 1 ? "1 sesión" : "\(grupo.mediciones.count) sesiones")
                    }
                }
            }
        }
        .overlay {
            if mediciones.isEmpty {
                ContentUnavailableView("Sin mediciones", systemImage: "eyeglasses",
                                       description: Text("Pulsa «Nueva sesión» para empezar."))
            } else if filtradas.isEmpty {
                ContentUnavailableView("Sin resultados", systemImage: "magnifyingglass",
                                       description: Text("Ninguna sesión cumple los filtros."))
            }
        }
        .searchable(text: $busqueda, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: campo.indicacion)
        .searchScopes($campo) {
            ForEach(CampoBusqueda.allCases) { Text($0.nombre).tag($0) }
        }
        .navigationTitle("Mediciones")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Exportar CSV", systemImage: "square.and.arrow.up") { exportar(filtradas) }
                    .labelStyle(.titleAndIcon)
                    .disabled(filtradas.isEmpty)
                Button("Nueva sesión", systemImage: "camera") { eligiendoTipo = true }
                    .labelStyle(.titleAndIcon)
            }
        }
        .confirmationDialog("Tipo de sesión", isPresented: $eligiendoTipo, titleVisibility: .visible) {
            ForEach(TipoSesion.allCases, id: \.self) { tipo in
                Button(tipo.nombre) { tipoCaptura = tipo }
            }
        }
        .fullScreenCover(item: $tipoCaptura, onDismiss: {
            sesionAbierta = sesionPendiente
            sesionPendiente = nil
        }) { tipo in
            CapturaView(tipoSesion: tipo) { fotos in
                sesionPendiente = fotos.map { SesionMedicion(tipoSesion: tipo, fotos: $0) }
                tipoCaptura = nil
            }
        }
        .fullScreenCover(item: $sesionAbierta) { sesion in
            MedicionView(sesion: sesion)
        }
        .sheet(item: $exportado) { archivo in
            HojaCompartir(elementos: [archivo.url])
        }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Filtros

    @ViewBuilder
    private func barraFiltros(total: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Fecha", selection: $filtroFecha) {
                ForEach(FiltroFecha.allCases) { Text($0.nombre).tag($0) }
            }
            .pickerStyle(.segmented)

            if filtroFecha == .rango {
                HStack(spacing: 24) {
                    DatePicker("Desde", selection: $desde, in: ...hasta, displayedComponents: .date)
                        .fixedSize()
                    DatePicker("Hasta", selection: $hasta, in: desde..., displayedComponents: .date)
                        .fixedSize()
                    Spacer()
                }
            }

            Text(total == 1 ? "1 sesión" : "\(total) sesiones")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func cumpleFecha(_ fecha: Date) -> Bool {
        let cal = Calendar.current
        switch filtroFecha {
        case .todas:
            return true
        case .hoy:
            return cal.isDateInToday(fecha)
        case .semana:
            guard let inicio = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: .now)) else { return true }
            return fecha >= inicio
        case .mes:
            return cal.isDate(fecha, equalTo: .now, toGranularity: .month)
        case .rango:
            let inicio = cal.startOfDay(for: min(desde, hasta))
            guard let fin = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: max(desde, hasta))) else {
                return true
            }
            return fecha >= inicio && fecha < fin
        }
    }

    private func cumpleBusqueda(_ medicion: MedicionGuardada) -> Bool {
        let texto = busqueda.trimmingCharacters(in: .whitespaces)
        guard !texto.isEmpty else { return true }
        let enNombre = medicion.cliente.localizedStandardContains(texto)
        // En la identificación se ignoran puntos, guiones y espacios («1.234.567-8» = «12345678»).
        let clave = Self.soloAlfanumericos(texto)
        let enIdentificacion = !clave.isEmpty
            && Self.soloAlfanumericos(medicion.identificacion).localizedStandardContains(clave)
        switch campo {
        case .todos: return enNombre || enIdentificacion
        case .nombre: return enNombre
        case .identificacion: return enIdentificacion
        }
    }

    private static func soloAlfanumericos(_ s: String) -> String {
        String(s.filter { $0.isLetter || $0.isNumber })
    }

    /// Grupos por día, del más reciente al más antiguo; dentro de cada día se conserva el orden (más reciente
    /// primero).
    private static func agruparPorDia(_ mediciones: [MedicionGuardada]) -> [GrupoDia] {
        let cal = Calendar.current
        let grupos = Dictionary(grouping: mediciones) { cal.startOfDay(for: $0.fecha) }
        return grupos.keys.sorted(by: >).map { GrupoDia(dia: $0, mediciones: grupos[$0] ?? []) }
    }

    // MARK: Acciones

    private func abrir(_ medicion: MedicionGuardada) {
        do {
            sesionAbierta = try SesionMedicion(guardada: medicion)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrar(_ seleccion: [MedicionGuardada]) {
        for medicion in seleccion { contexto.delete(medicion) }
        try? contexto.save()
    }

    private func exportar(_ seleccion: [MedicionGuardada]) {
        do {
            exportado = ArchivoExportado(url: try ExportacionCSV.archivo(seleccion))
        } catch {
            self.error = "No se pudo crear el CSV: \(error.localizedDescription)"
        }
    }
}

/// Fila de la lista: cliente, identificación, tipo de sesión, observaciones, fotos adjuntas y hora.
private struct FilaMedicion: View {
    let medicion: MedicionGuardada

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(medicion.cliente.isEmpty ? "Sin nombre" : medicion.cliente)
                    .font(.headline)
                Text([medicion.identificacion, medicion.nombreTipoSesion].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !medicion.notas.isEmpty {
                    Label(medicion.notas, systemImage: "note.text")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let n = medicion.adjuntos?.count, n > 0 {
                    Label(n == 1 ? "1 foto adjunta" : "\(n) fotos adjuntas", systemImage: "paperclip")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(medicion.fecha.formatted(date: .omitted, time: .shortened))
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

enum FiltroFecha: String, CaseIterable, Identifiable {
    case todas, hoy, semana, mes, rango

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .todas: return "Todas"
        case .hoy: return "Hoy"
        case .semana: return "Últimos 7 días"
        case .mes: return "Este mes"
        case .rango: return "Entre fechas"
        }
    }
}

enum CampoBusqueda: String, CaseIterable, Identifiable {
    case todos, nombre, identificacion

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .todos: return "Todo"
        case .nombre: return "Nombre"
        case .identificacion: return "Identificación"
        }
    }

    var indicacion: String {
        switch self {
        case .todos: return "Buscar por nombre o identificación"
        case .nombre: return "Buscar por nombre"
        case .identificacion: return "Buscar por identificación"
        }
    }
}

/// Sesiones de un mismo día.
private struct GrupoDia {
    let dia: Date
    let mediciones: [MedicionGuardada]
}

/// CSV recién generado, pendiente de compartir.
private struct ArchivoExportado: Identifiable {
    let id = UUID()
    let url: URL
}

/// Hoja de compartir del sistema (AirDrop, Mail, Guardar en Archivos…).
private struct HojaCompartir: UIViewControllerRepresentable {
    let elementos: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: elementos, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
