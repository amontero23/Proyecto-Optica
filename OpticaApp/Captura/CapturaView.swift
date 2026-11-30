import ARKit
import SceneKit
import SwiftUI
import MedicionCore

/// Toma las fotos de una sesión en orden (lejos y/o cerca) con guía de posición y orientación.
struct CapturaView: View {
    let tipoSesion: TipoSesion
    /// Devuelve la sesión con todas sus fotos, o nil si se cancela.
    let alTerminar: (SesionMedicion?) -> Void

    @State private var controlador = CapturaController()
    @State private var paso = 0
    @State private var fotos: [TipoFoto: FotoProcesada] = [:]
    @State private var mostrandoTransicion = false
    @State private var procesando = false
    @State private var error: String?

    private var pasos: [TipoFoto] { tipoSesion.fotos }
    private var fotoActual: TipoFoto { pasos[paso] }

    var body: some View {
        GeometryReader { geo in
            let vertical = geo.size.height > geo.size.width
            let orientacionCorrecta = (fotoActual == .cerca) == vertical

            ZStack {
                VistaAR(sesion: controlador.sesionAR)
                    .ignoresSafeArea()

                // En vertical la cámara frontal queda arriba al centro: el cliente debe mirar ahí.
                if fotoActual == .cerca, vertical {
                    PuntoFijacion()
                        .frame(maxHeight: .infinity, alignment: .top)
                }

                VStack(spacing: 12) {
                    barraSuperior

                    Text(instruccion)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.top, fotoActual == .cerca && vertical ? 60 : 0)

                    Spacer()

                    avisos(orientacionCorrecta: orientacionCorrecta)

                    Button(action: capturar) {
                        Label("Capturar \(fotoActual.nombre.lowercased())", systemImage: "camera.fill")
                            .font(.title2.bold())
                            .padding(.horizontal, 24)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(controlador.avisos.isEmpty && orientacionCorrecta ? .green : .orange)
                    .disabled(procesando || mostrandoTransicion || !controlador.caraDetectada || !orientacionCorrecta)
                }
                .padding()

                if mostrandoTransicion { transicion }

                if procesando {
                    ProgressView("Procesando…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
        .onAppear {
            controlador.foto = fotoActual
            controlador.iniciar()
        }
        .onDisappear { controlador.detener() }
        .onChange(of: paso) { controlador.foto = fotoActual }
        .onChange(of: controlador.error?.localizedDescription) { _, nuevo in
            if let nuevo { error = nuevo }
        }
        .alert("No se pudo capturar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    // MARK: Partes

    private var barraSuperior: some View {
        HStack {
            Button("Cancelar") { alTerminar(nil) }
                .buttonStyle(.borderedProminent)
                .tint(.black.opacity(0.6))
            Spacer()
            Text(pasos.count > 1 ? "Foto \(paso + 1) de \(pasos.count): \(fotoActual.nombre)" : tipoSesion.nombre)
                .font(.headline)
                .padding(10)
                .background(.thinMaterial, in: Capsule())
            Spacer()
            if let d = controlador.distanciaMM {
                Text("\(Int(d.rounded())) mm")
                    .monospacedDigit()
                    .padding(10)
                    .background(.thinMaterial, in: Capsule())
            }
        }
    }

    private var instruccion: String {
        switch fotoActual {
        case .lejos:
            return "Coloca el iPad en horizontal, a la altura de los ojos del cliente. El cliente mira a la cámara con la cabeza recta."
        case .cerca:
            return "Da el iPad al cliente en vertical, sostenido como para leer. Debe mirar el punto junto a la cámara."
        }
    }

    @ViewBuilder
    private func avisos(orientacionCorrecta: Bool) -> some View {
        let textos = (orientacionCorrecta ? [] : [fotoActual == .cerca ? "Gira el iPad en vertical." : "Gira el iPad en horizontal."])
            + controlador.avisos.map(\.mensaje)
        if !textos.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(textos, id: \.self) { texto in
                    Label(texto, systemImage: "exclamationmark.triangle.fill")
                }
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var transicion: some View {
        let siguiente = pasos[min(paso + 1, pasos.count - 1)]
        return VStack(spacing: 16) {
            Label("Foto de \(fotoActual.nombre.lowercased()) lista", systemImage: "checkmark.circle.fill")
                .font(.title2.bold())
                .foregroundStyle(.green)
            Text(siguiente == .cerca
                 ? "Ahora la foto de cerca: da el iPad al cliente en vertical, en posición de lectura."
                 : "Ahora la foto de \(siguiente.nombre.lowercased()).")
                .multilineTextAlignment(.center)
            HStack {
                Button("Repetir foto de \(fotoActual.nombre.lowercased())") { mostrandoTransicion = false }
                    .buttonStyle(.bordered)
                Button("Continuar") {
                    mostrandoTransicion = false
                    paso += 1
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(maxWidth: 480)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: Acciones

    private func capturar() {
        let cruda: CapturaCruda
        do {
            cruda = try controlador.capturar()
        } catch {
            self.error = error.localizedDescription
            return
        }
        let foto = fotoActual
        procesando = true
        Task {
            let resultado = await Task.detached(priority: .userInitiated) {
                try ProcesadorCaptura.procesar(cruda)
            }.result
            procesando = false
            switch resultado {
            case .success(let procesada):
                fotos[foto] = procesada
                if paso + 1 < pasos.count {
                    mostrandoTransicion = true
                } else {
                    alTerminar(SesionMedicion(tipoSesion: tipoSesion, fotos: fotos))
                }
            case .failure(let e):
                error = e.localizedDescription
            }
        }
    }
}

/// Marca en la parte superior de la pantalla, junto a la cámara, para que el cliente fije la mirada.
private struct PuntoFijacion: View {
    @State private var pulso = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "arrow.up")
                .font(.title2.bold())
            Circle()
                .fill(.red)
                .frame(width: 18, height: 18)
                .scaleEffect(pulso ? 1.3 : 0.8)
            Text("Mire aquí")
                .font(.caption.bold())
        }
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulso = true }
        }
    }
}

/// ARSCNView que muestra la sesión de ARKit.
struct VistaAR: UIViewRepresentable {
    let sesion: ARSession

    func makeUIView(context: Context) -> ARSCNView {
        let vista = ARSCNView()
        vista.session = sesion
        vista.automaticallyUpdatesLighting = true
        return vista
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
