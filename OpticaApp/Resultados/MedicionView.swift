import SwiftData
import SwiftUI
import MedicionCore

/// Pantalla principal de una medición: la foto con las guías y medidas ocupa el espacio libre y debajo van los
/// paneles de resultados, todo sin desplazarse. Las opciones y el diagnóstico están en una hoja aparte.
struct MedicionView: View {
    @Bindable var sesion: SesionMedicion
    @Environment(\.dismiss) private var cerrar
    @Environment(\.modelContext) private var contexto
    @AppStorage(Marca.claveAlmacen) private var marca: Marca = .predeterminada

    @State private var foto: TipoFoto
    @State private var pidiendoDatos = false
    @State private var mostrandoOpciones = false
    @State private var error: String?
    /// Foto que se está repitiendo (abre la captura solo para ella).
    @State private var repitiendo: TipoFoto?
    @State private var ajuste: SolicitudAjuste?

    init(sesion: SesionMedicion) {
        _sesion = Bindable(sesion)
        _foto = State(initialValue: sesion.registro.fotosDisponibles.first ?? .lejos)
    }

    var body: some View {
        // El asistente de marcas solo se abre a petición («Ajustar marcas»). Sustituye al contenido en vez de
        // presentarse encima: esta pantalla ya es una presentación a pantalla completa y encadenar otra no siempre
        // funciona.
        if let solicitud = ajuste {
            AjusteMarcasView(sesion: sesion, solicitud: solicitud) { ajuste = nil }
        } else {
            contenido
        }
    }

    private var contenido: some View {
        NavigationStack {
            VStack(spacing: 10) {
                FotoMedicionView(sesion: sesion, foto: foto)
                    .overlay(alignment: .topLeading) { selectorFoto.padding(10) }
                    .overlay(alignment: .topTrailing) {
                        Etiqueta(texto: "Lente \(sesion.registro.parametros.tipoLente.nombre.lowercased())")
                            .padding(10)
                    }
                    .overlay(alignment: .bottomLeading) { avisos.frame(maxWidth: 360, alignment: .leading).padding(10) }
                    .overlay(alignment: .bottom) { selectorPasillo.padding(10) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let resultado = sesion.resultado {
                    PanelesResultadosView(sesion: sesion, resultado: resultado)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { cerrar() }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 10) {
                        LogoMarca(marca: marca, altura: 26)
                        Text(titulo).font(.headline).lineLimit(1)
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Opciones") { mostrandoOpciones = true }
                    Button("Ajustar marcas") { ajuste = SolicitudAjuste(fotos: [foto]) }
                    Button {
                        repitiendo = foto
                    } label: {
                        Label("Repetir foto", systemImage: "camera.rotate")
                            .labelStyle(.titleAndIcon)
                    }
                    Button("Guardar") { pidiendoDatos = true }
                        .buttonStyle(.borderedProminent)
                }
            }
            .fullScreenCover(item: $repitiendo) { tipo in
                CapturaView(tipoSesion: sesion.registro.tipoSesion, soloFoto: tipo) { fotos in
                    if let nueva = fotos?[tipo] {
                        sesion.repetirFoto(tipo, con: nueva)
                        foto = tipo
                    }
                    repitiendo = nil
                }
            }
            .sheet(isPresented: $mostrandoOpciones) {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Button("Intercambiar D/I en la foto de \(foto.nombre.lowercased())") {
                                sesion.intercambiarOjos(en: foto)
                            }
                            .buttonStyle(.bordered)
                            OpcionesMedicionView(sesion: sesion, foto: foto)
                            Text("A patilla: ancho de aro impreso en la patilla. Si se indica, la escala sale de los "
                                 + "recuadros de los aros en vez del sensor. En los parámetros, un campo vacío usa "
                                 + "el valor medido.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                    }
                    .background(Color(.systemGroupedBackground))
                    .navigationTitle("Opciones")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { mostrandoOpciones = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .tint(marca.color)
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

    /// Lejos / Cerca sobre la foto, o solo el nombre si hay una.
    @ViewBuilder
    private var selectorFoto: some View {
        if sesion.registro.fotosDisponibles.count > 1 {
            Picker("Foto", selection: $foto) {
                ForEach(sesion.registro.fotosDisponibles, id: \.self) { Text("Visión de \($0.nombre.lowercased())").tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
            .padding(4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        } else {
            Etiqueta(texto: "Visión de \(foto.nombre.lowercased())")
        }
    }

    /// Longitud de pasillo del progresivo, sobre la foto de lejos (donde se dibuja la zona de cerca). Se marca la
    /// sugerida: la que lleva el círculo amarillo al punto de cerca medido.
    @ViewBuilder
    private var selectorPasillo: some View {
        if foto == .lejos, sesion.registro.parametros.tipoLente == .progresivo, let resultado = sesion.resultado,
           resultado.inset != nil {
            let sugerido = CalculadoraMedicion.pasilloSugerido(resultado)
            Menu {
                Picker("Longitud del pasillo", selection: $sesion.registro.parametros.corredorMM) {
                    ForEach(ConstantesOpticas.longitudesPasilloMM, id: \.self) { mm in
                        Text(mm == sugerido ? "\(Int(mm)) mm (sugerido)" : "\(Int(mm)) mm").tag(mm)
                    }
                }
            } label: {
                Text("Pasillo \(Int(sesion.registro.parametros.corredorMM.rounded())) mm")
                    .font(.title3.bold())
                    .foregroundStyle(.yellow)
                    .shadow(color: .black.opacity(0.8), radius: 2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("Longitud del pasillo")
        }
    }

    @ViewBuilder
    private var avisos: some View {
        let captura = sesion.registro.captura(foto)
        let textos = [captura?.avisoSinMontura, captura?.avisoInclinacionLateral].compactMap { $0 }
        if !textos.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(textos, id: \.self) {
                    Label($0, systemImage: "exclamationmark.triangle.fill")
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.orange)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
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

/// Rótulo sobre la foto (como los de la app actual).
private struct Etiqueta: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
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
