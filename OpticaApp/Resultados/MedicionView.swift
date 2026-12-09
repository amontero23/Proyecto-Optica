import SwiftData
import SwiftUI
import MedicionCore

/// Pantalla principal de una medición: foto con marcas (lejos o cerca), paneles de resultados y opciones.
struct MedicionView: View {
    @Bindable var sesion: SesionMedicion
    @Environment(\.dismiss) private var cerrar
    @Environment(\.modelContext) private var contexto
    @AppStorage(Marca.claveAlmacen) private var marca: Marca = .predeterminada

    @State private var foto: TipoFoto
    @State private var editando = false
    @State private var pidiendoNombre = false
    @State private var nombre = ""
    @State private var error: String?
    /// Foto que se está repitiendo (abre la captura solo para ella).
    @State private var repitiendo: TipoFoto?

    init(sesion: SesionMedicion) {
        _sesion = Bindable(sesion)
        _foto = State(initialValue: sesion.registro.fotosDisponibles.first ?? .lejos)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    CabeceraResultados(marca: marca, registro: sesion.registro)

                    if sesion.registro.fotosDisponibles.count > 1 {
                        Picker("Foto", selection: $foto) {
                            ForEach(sesion.registro.fotosDisponibles, id: \.self) { Text($0.nombre).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 320)
                    }

                    FotoMedicionView(sesion: sesion, foto: foto, editando: editando)
                        .frame(maxHeight: 360)

                    let captura = sesion.registro.captura(foto)
                    ForEach([captura?.avisoSinMontura, captura?.avisoInclinacionLateral].compactMap { $0 }, id: \.self) {
                        Label($0, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }

                    if let resultado = sesion.resultado {
                        PanelesResultadosView(sesion: sesion, resultado: resultado)
                    }

                    OpcionesMedicionView(sesion: sesion, foto: foto)
                }
                .padding()
            }
            .scrollDisabled(editando)   // para que arrastrar las asas no desplace la pantalla
            .background(Color(.systemGroupedBackground))
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { cerrar() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(editando ? "Listo" : "Modificar") { editando.toggle() }
                    Button("Intercambiar D/I") { sesion.intercambiarOjos(en: foto) }
                    Button {
                        editando = false
                        repitiendo = foto
                    } label: {
                        Label("Repetir foto de \(foto.nombre.lowercased())", systemImage: "camera.rotate")
                            .labelStyle(.titleAndIcon)
                    }
                    Button("Guardar") {
                        nombre = sesion.registro.cliente
                        pidiendoNombre = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .fullScreenCover(item: $repitiendo) { repetida in
                CapturaView(tipoSesion: sesion.registro.tipoSesion, soloFoto: repetida) { fotos in
                    if let nueva = fotos?[repetida] { sesion.repetirFoto(repetida, con: nueva) }
                    repitiendo = nil
                }
            }
            .alert("Guardar medición", isPresented: $pidiendoNombre) {
                TextField("Nombre del cliente", text: $nombre)
                Button("Guardar", action: guardar)
                Button("Cancelar", role: .cancel) {}
            }
            .alert("No se pudo guardar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        .tint(marca.color)
    }

    private var titulo: String {
        let cliente = sesion.registro.cliente
        return cliente.isEmpty ? sesion.registro.tipoSesion.nombre : "\(cliente) · \(sesion.registro.tipoSesion.nombre)"
    }

    private func guardar() {
        sesion.registro.cliente = nombre.trimmingCharacters(in: .whitespaces)
        do {
            try sesion.guardar(en: contexto)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Franja superior de los resultados con el logo de la marca, el cliente y el tipo de sesión.
private struct CabeceraResultados: View {
    let marca: Marca
    let registro: RegistroMedicion

    var body: some View {
        HStack(spacing: 16) {
            LogoMarca(marca: marca, altura: 40)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(registro.cliente.isEmpty ? "Cliente sin nombre" : registro.cliente)
                    .font(.headline)
                Text(registro.tipoSesion.nombre)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16)
                .fill(marca.color)
                .frame(width: 6)
        }
    }
}

/// Interruptores y tipo de lente, debajo de los paneles.
struct OpcionesMedicionView: View {
    @Bindable var sesion: SesionMedicion
    let foto: TipoFoto

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { contenido }
            VStack(alignment: .leading, spacing: 12) { contenido }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private var contenido: some View {
        Picker("Tipo de lente", selection: $sesion.registro.parametros.tipoLente) {
            ForEach(TipoLente.allCases, id: \.self) { Text($0.nombre).tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 360)

        Toggle("Altura del reflejo corneal", isOn: $sesion.registro.parametros.usarReflejoCorneal)
            .fixedSize()
        Toggle("Corrección de rotación de la cabeza", isOn: $sesion.registro.parametros.corregirRotacionCabeza)
            .fixedSize()
        // Foto de lejos: las pupilas están detrás de la montura y miran la cámara, no el infinito.
        Toggle("Lejos: escala en el plano de la pupila", isOn: $sesion.registro.parametros.escalaPlanoPupila)
            .fixedSize()
        Toggle("Lejos: compensar la convergencia", isOn: $sesion.registro.parametros.compensarConvergencia)
            .fixedSize()

        if let captura = sesion.registro.captura(foto) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Giro: \(captura.yawCabezaGrados, specifier: "%.1f")°  ·  Distancia a la montura: \(captura.profundidadPlanoMM, specifier: "%.0f") mm")
                // El ángulo pantoscópico es la suma de estas dos inclinaciones.
                Text("Inclinación del iPad: \(captura.pitchCamaraGrados, specifier: "%.1f")°  ·  Inclinación del aro (profundidad): \(Self.grados(captura.datosSensor.inclinacionMarcoGrados))")
                Text("Gafas (Vision): \(captura.confianzaGafas.map { String(format: "%.2f", $0) } ?? "—")  ·  Montura detectada: \(captura.monturaDetectada.map { $0 ? "sí" : "no" } ?? "—")")
                // Se acepta entre 15 y 35 mm; fuera de ese rango se usa el vértice por defecto.
                Text("Centro de rotación sin filtrar: \(captura.centroRotacionSinFiltrar.map { String(format: "D %.1f / I %.1f mm", $0.derecho, $0.izquierdo) } ?? "—")")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private static func grados(_ valor: Double?) -> String {
        valor.map { String(format: "%.1f°", $0) } ?? "—"
    }
}
