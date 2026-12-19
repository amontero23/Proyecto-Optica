import PhotosUI
import SwiftUI
import UIKit
import MedicionCore

/// Lo que se edita en la hoja de datos; se aplica a la sesión al pulsar «Guardar».
struct DatosMedicion {
    var nombre: String
    var identificacion: String
    var observaciones: String
    var pupilometro: LecturaPupilometro
    var adjuntos: [AdjuntoSesion]
}

/// Hoja al guardar: cliente, lectura del pupilómetro (comparada con la app), fotos adjuntas y observaciones.
/// Nada cambia en la sesión hasta pulsar «Guardar»; «Cancelar» descarta también las fotos añadidas.
struct DatosMedicionView: View {
    let resultado: ResultadoMedicion?
    let alGuardar: (DatosMedicion) -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var datos: DatosMedicion
    @State private var seleccionFotos: [PhotosPickerItem] = []
    @State private var cargandoFotos = false
    @State private var mostrandoCamara = false
    @State private var viendo: AdjuntoSesion?

    init(sesion: SesionMedicion, alGuardar: @escaping (DatosMedicion) -> Void) {
        self.resultado = sesion.resultado
        self.alGuardar = alGuardar
        let r = sesion.registro
        _datos = State(initialValue: DatosMedicion(nombre: r.cliente, identificacion: r.identificacion ?? "",
                                                   observaciones: r.notas ?? "",
                                                   pupilometro: r.pupilometro ?? LecturaPupilometro(),
                                                   adjuntos: sesion.adjuntos))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cliente") {
                    TextField("Nombre", text: $datos.nombre)
                        .textContentType(.name)
                    TextField("Identificación", text: $datos.identificacion)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }

                Section {
                    filaPupilometro("DNP lejos", \.dnpLejos, app: resultado?.dnpLejos, conTotal: true)
                    filaPupilometro("DNP cerca", \.dnpCerca, app: resultado?.dnpCerca, conTotal: true)
                    filaPupilometro("Altura lejos", \.alturaLejos, app: resultado?.alturaLejos, conTotal: false)
                    filaPupilometro("Altura cerca", \.alturaCerca, app: resultado?.alturaCerca, conTotal: false)
                } header: {
                    Text("Pupilómetro")
                } footer: {
                    Text("Opcional, en mm. Debajo de cada campo, el valor de la app y la diferencia (app − pupilómetro).")
                }

                Section {
                    adjuntos
                } header: {
                    Text("Fotos adjuntas")
                } footer: {
                    Text("Receta, montura, ticket del pupilómetro… Toca una foto para verla o eliminarla.")
                }

                Section {
                    TextField("Observaciones de la medición", text: $datos.observaciones, axis: .vertical)
                        .lineLimit(4...10)
                } header: {
                    Text("Observaciones")
                } footer: {
                    Text("Se incluyen en la exportación CSV, junto con la lectura del pupilómetro.")
                }
            }
            .navigationTitle("Datos de la medición")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { cerrar() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        alGuardar(datos)
                        cerrar()
                    }
                    .disabled(cargandoFotos)
                }
            }
            .onChange(of: seleccionFotos) { _, elementos in
                guard !elementos.isEmpty else { return }
                cargar(elementos)
            }
            .fullScreenCover(isPresented: $mostrandoCamara) {
                CamaraFotos { imagen in agregar(imagen) }
                    .ignoresSafeArea()
            }
            .sheet(item: $viendo) { adjunto in
                VisorAdjunto(adjunto: adjunto) {
                    datos.adjuntos.removeAll { $0.id == adjunto.id }
                }
            }
        }
    }

    // MARK: Pupilómetro

    private func filaPupilometro(_ titulo: String, _ ruta: WritableKeyPath<LecturaPupilometro, ParOjosOpcional>,
                                 app: ParOjos?, conTotal: Bool) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Text(titulo)
                .frame(width: 100, alignment: .leading)
                .padding(.top, 6)
            ForEach(Ojo.allCases, id: \.self) { ojo in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(ojo.abreviatura).foregroundStyle(.secondary)
                        CampoMM(valor: Binding(get: { datos.pupilometro[keyPath: ruta][ojo] },
                                               set: { datos.pupilometro[keyPath: ruta][ojo] = $0 }))
                    }
                    comparacion(app: app?[ojo], pupilometro: datos.pupilometro[keyPath: ruta][ojo])
                }
            }
            if conTotal {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Total \(Self.mm(datos.pupilometro[keyPath: ruta].total))")
                        .monospacedDigit()
                        .padding(.top, 6)
                    comparacion(app: app.map { $0.derecho + $0.izquierdo },
                                pupilometro: datos.pupilometro[keyPath: ruta].total)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func comparacion(app: Double?, pupilometro: Double?) -> some View {
        var texto = "App \(Self.mm(app))"
        if let d = LecturaPupilometro.diferencia(app: app, pupilometro: pupilometro) {
            texto += " · Δ " + d.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()))
        }
        return Text(texto)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    /// Con el separador decimal del iPad, como los campos.
    private static func mm(_ valor: Double?) -> String {
        valor.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—"
    }

    // MARK: Adjuntos

    private var adjuntos: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !datos.adjuntos.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    ForEach(datos.adjuntos) { adjunto in
                        Button { viendo = adjunto } label: {
                            Image(uiImage: adjunto.miniatura)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 110, height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 12) {
                PhotosPicker(selection: $seleccionFotos, maxSelectionCount: 10, matching: .images) {
                    Label("Elegir de Fotos", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(.bordered)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { mostrandoCamara = true } label: {
                        Label("Hacer foto", systemImage: "camera")
                    }
                    .buttonStyle(.bordered)
                }
                if cargandoFotos { ProgressView() }
            }
        }
        .padding(.vertical, 4)
    }

    private func cargar(_ elementos: [PhotosPickerItem]) {
        cargandoFotos = true
        Task {
            for elemento in elementos {
                if let datos = try? await elemento.loadTransferable(type: Data.self),
                   let imagen = UIImage(data: datos) {
                    agregar(imagen)
                }
            }
            seleccionFotos = []
            cargandoFotos = false
        }
    }

    private func agregar(_ imagen: UIImage) {
        guard let jpeg = AdjuntoSesion.jpeg(de: imagen), let adjunto = AdjuntoSesion(jpeg: jpeg) else { return }
        datos.adjuntos.append(adjunto)
    }
}

/// Campo numérico en mm que puede quedar vacío.
private struct CampoMM: View {
    @Binding var valor: Double?

    var body: some View {
        TextField(value: $valor, format: .number.precision(.fractionLength(0...1)), prompt: Text("—")) {
            Text("mm")
        }
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.center)
        .frame(width: 70)
        .padding(.vertical, 4)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Foto adjunta a pantalla completa, con la opción de eliminarla.
private struct VisorAdjunto: View {
    let adjunto: AdjuntoSesion
    let alEliminar: () -> Void
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            Group {
                if let imagen = adjunto.imagen {
                    Image(uiImage: imagen)
                        .resizable()
                        .scaledToFit()
                } else {
                    ContentUnavailableView("No se pudo abrir la foto", systemImage: "photo")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .navigationTitle("Foto adjunta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Eliminar", role: .destructive) {
                        alEliminar()
                        cerrar()
                    }
                    .tint(.red)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { cerrar() }
                }
            }
        }
    }
}

/// Cámara del sistema para adjuntar una foto.
private struct CamaraFotos: UIViewControllerRepresentable {
    let alTomar: (UIImage) -> Void
    @Environment(\.dismiss) private var cerrar

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let padre: CamaraFotos
        init(_ padre: CamaraFotos) { self.padre = padre }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let imagen = info[.originalImage] as? UIImage { padre.alTomar(imagen) }
            padre.cerrar()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            padre.cerrar()
        }
    }
}
