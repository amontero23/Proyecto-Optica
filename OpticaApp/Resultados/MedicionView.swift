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
    @State private var pidiendoDatos = false
    @State private var error: String?
    /// Foto que se está repitiendo (abre la captura solo para ella).
    @State private var repitiendo: TipoFoto?
    /// Foto ya repetida: al cerrarse la captura se abre el asistente de ajuste para ella.
    @State private var repetida: TipoFoto?
    @State private var ajuste: SolicitudAjuste?

    init(sesion: SesionMedicion) {
        _sesion = Bindable(sesion)
        _foto = State(initialValue: sesion.registro.fotosDisponibles.first ?? .lejos)
        // Medición recién capturada: se empieza por ajustar las marcas, como en la app actual.
        _ajuste = State(initialValue: sesion.ajustePendiente ? SolicitudAjuste(fotos: sesion.registro.fotosDisponibles) : nil)
    }

    var body: some View {
        // El asistente sustituye al contenido en vez de presentarse encima: esta pantalla ya es una presentación
        // a pantalla completa y encadenar otra al abrirla no siempre funciona.
        if let solicitud = ajuste {
            AjusteMarcasView(sesion: sesion, solicitud: solicitud) {
                sesion.ajustePendiente = false
                ajuste = nil
            }
        } else {
            contenido
        }
    }

    private var contenido: some View {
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

                    FotoMedicionView(sesion: sesion, foto: foto)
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { cerrar() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Ajustar marcas") { ajuste = SolicitudAjuste(fotos: sesion.registro.fotosDisponibles) }
                    Button("Intercambiar D/I") { sesion.intercambiarOjos(en: foto) }
                    Button {
                        repitiendo = foto
                    } label: {
                        Label("Repetir foto de \(foto.nombre.lowercased())", systemImage: "camera.rotate")
                            .labelStyle(.titleAndIcon)
                    }
                    Button("Guardar") { pidiendoDatos = true }
                    .buttonStyle(.borderedProminent)
                }
            }
            .fullScreenCover(item: $repitiendo, onDismiss: {
                // Al terminar de cerrarse la captura se ajustan las marcas de la foto nueva.
                if let f = repetida { ajuste = SolicitudAjuste(fotos: [f]) }
                repetida = nil
            }) { tipo in
                CapturaView(tipoSesion: sesion.registro.tipoSesion, soloFoto: tipo) { fotos in
                    if let nueva = fotos?[tipo] {
                        sesion.repetirFoto(tipo, con: nueva)
                        repetida = tipo
                    }
                    repitiendo = nil
                }
            }
            .sheet(isPresented: $pidiendoDatos) {
                DatosClienteView(registro: sesion.registro) { nombre, identificacion, notas in
                    guardar(nombre: nombre, identificacion: identificacion, notas: notas)
                }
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

    private func guardar(nombre: String, identificacion: String, notas: String) {
        let limpio = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        sesion.registro.cliente = limpio(nombre)
        sesion.registro.identificacion = limpio(identificacion).isEmpty ? nil : limpio(identificacion)
        sesion.registro.notas = limpio(notas).isEmpty ? nil : limpio(notas)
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
                if let identificacion = registro.identificacion {
                    Text(identificacion)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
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

/// Formulario al guardar: datos del cliente y notas de la medición.
private struct DatosClienteView: View {
    let alGuardar: (_ nombre: String, _ identificacion: String, _ notas: String) -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var nombre: String
    @State private var identificacion: String
    @State private var notas: String

    init(registro: RegistroMedicion,
         alGuardar: @escaping (_ nombre: String, _ identificacion: String, _ notas: String) -> Void) {
        self.alGuardar = alGuardar
        _nombre = State(initialValue: registro.cliente)
        _identificacion = State(initialValue: registro.identificacion ?? "")
        _notas = State(initialValue: registro.notas ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cliente") {
                    TextField("Nombre", text: $nombre)
                        .textContentType(.name)
                    TextField("Identificación", text: $identificacion)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
                Section {
                    TextField("Pupilómetro, otra app, tipo de montura…", text: $notas, axis: .vertical)
                        .lineLimit(4...10)
                } header: {
                    Text("Notas")
                } footer: {
                    Text("Se incluyen en la exportación CSV.")
                }
            }
            .navigationTitle("Guardar medición")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { cerrar() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        alGuardar(nombre, identificacion, notas)
                        cerrar()
                    }
                }
            }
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
                Text("Cámara: \((captura.camara ?? .frontal).nombre.lowercased())  ·  Giro: \(captura.yawCabezaGrados, specifier: "%.1f")°  ·  Distancia a la montura: \(captura.profundidadPlanoMM, specifier: "%.0f") mm")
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
