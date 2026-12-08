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
    /// Foto ya procesada en la que no se encontró la montura, a la espera de que el óptico decida.
    @State private var sinMontura: FotoProcesada?
    @State private var mostrandoSinMontura = false

    private var pasos: [TipoFoto] { tipoSesion.fotos }
    private var fotoActual: TipoFoto { pasos[paso] }

    var body: some View {
        GeometryReader { geo in
            let vertical = geo.size.height > geo.size.width
            let orientacionCorrecta = (fotoActual == .cerca) == vertical
            let guia = rectanguloGuia(en: geo.size, vertical: vertical)
            // La vista AR ocupa toda la pantalla; la geometría excluye las zonas seguras.
            let origen = geo.frame(in: .global).origin
            let ojos = controlador.ojosEnPantalla.map { CGPoint(x: $0.x - origen.x, y: $0.y - origen.y) }
            let alineado = Self.ojosAlineados(ojos, en: guia)
            let habilitado = !procesando && !mostrandoTransicion && sinMontura == nil
                && controlador.caraDetectada && orientacionCorrecta
            let listo = controlador.avisos.isEmpty && orientacionCorrecta && alineado

            ZStack {
                VistaAR(sesion: controlador.sesionAR) { controlador.vista = $0 }
                    .ignoresSafeArea()

                if orientacionCorrecta {
                    GuiaEncuadre(rect: guia, alineado: alineado)
                }

                VStack(spacing: 12) {
                    // En la foto de cerca el centro de la barra queda bajo la cámara: ahí va el punto de fijación,
                    // así que el título pasa al recuadro de instrucciones.
                    barraSuperior(conTitulo: !puntoVisible(vertical: vertical))

                    VStack(spacing: 4) {
                        if puntoVisible(vertical: vertical) {
                            Text(titulo).font(.subheadline.bold())
                        }
                        Text(instruccion).font(.headline)
                    }
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.top, puntoVisible(vertical: vertical) ? 70 : 0)

                    Spacer()

                    avisos(orientacionCorrecta: orientacionCorrecta,
                           desalineado: controlador.caraDetectada && !alineado)

                    // En vertical (foto de cerca) el botón va abajo; en horizontal, a los lados.
                    if vertical {
                        botonCaptura(lateral: false, listo: listo, habilitado: habilitado)
                    }
                }
                .padding()

                // En horizontal el óptico sujeta el iPad con las dos manos: un botón al alcance de cada pulgar.
                if !vertical {
                    HStack {
                        botonCaptura(lateral: true, listo: listo, habilitado: habilitado)
                        Spacer()
                        botonCaptura(lateral: true, listo: listo, habilitado: habilitado)
                    }
                    .padding(.horizontal, 12)
                }

                // En vertical la cámara frontal queda arriba al centro: el cliente debe mirar ahí.
                // Se dibuja después de todo lo demás para que nada lo tape.
                if puntoVisible(vertical: vertical) {
                    PuntoFijacion()
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 4)
                }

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
        .alert("No se detectó la montura", isPresented: $mostrandoSinMontura) {
            Button("Repetir foto", role: .cancel) { sinMontura = nil }
            Button("Continuar") {
                if let procesada = sinMontura { aceptar(procesada) }
                sinMontura = nil
            }
        } message: {
            Text("Comprueba que el cliente lleva puesta la montura. Si continúas, tendrás que ajustar los aros a mano.")
        }
    }

    // MARK: Guía

    /// Recuadro centrado donde deben quedar los ojos, con la línea de los ojos en su mitad.
    private func rectanguloGuia(en tamano: CGSize, vertical: Bool) -> CGRect {
        let ancho = tamano.width * (vertical ? 0.8 : 0.62)
        let alto = vertical ? tamano.height * 0.22 : tamano.height * 0.4
        return CGRect(x: (tamano.width - ancho) / 2, y: (tamano.height - alto) / 2, width: ancho, height: alto)
    }

    /// Los dos ojos dentro del recuadro y cerca de la línea central.
    static func ojosAlineados(_ ojos: [CGPoint], en rect: CGRect) -> Bool {
        let tolerancia = rect.height * 0.15
        return ojos.count == 2 && ojos.allSatisfy { rect.contains($0) && abs($0.y - rect.midY) <= tolerancia }
    }

    // MARK: Partes

    private func puntoVisible(vertical: Bool) -> Bool { fotoActual == .cerca && vertical }

    private var titulo: String {
        pasos.count > 1 ? "Foto \(paso + 1) de \(pasos.count): \(fotoActual.nombre)" : tipoSesion.nombre
    }

    private func barraSuperior(conTitulo: Bool) -> some View {
        HStack {
            Button("Cancelar") { alTerminar(nil) }
                .buttonStyle(.borderedProminent)
                .tint(.black.opacity(0.6))
            Spacer()
            if conTitulo {
                Text(titulo)
                    .font(.headline)
                    .padding(10)
                    .background(.thinMaterial, in: Capsule())
                Spacer()
            }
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
            return "iPad en horizontal, a la altura de los ojos del cliente. Sus ojos, sobre la línea de la guía; "
                + "mira a la cámara con la cabeza recta."
        case .cerca:
            return "Da el iPad al cliente en vertical, sostenido como para leer. Debe mirar el punto junto a la cámara."
        }
    }

    private func botonCaptura(lateral: Bool, listo: Bool, habilitado: Bool) -> some View {
        Button(action: capturar) {
            if lateral {
                Image(systemName: "camera.fill")
                    .font(.largeTitle)
                    .frame(width: 64, height: 150)
            } else {
                Label("Capturar \(fotoActual.nombre.lowercased())", systemImage: "camera.fill")
                    .font(.title2.bold())
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
            }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: lateral ? 24 : 12))
        .tint(listo ? .green : .orange)
        .disabled(!habilitado)
        .accessibilityLabel("Capturar \(fotoActual.nombre.lowercased())")
    }

    @ViewBuilder
    private func avisos(orientacionCorrecta: Bool, desalineado: Bool) -> some View {
        let textos = (orientacionCorrecta ? [] : [fotoActual == .cerca ? "Gira el iPad en vertical." : "Gira el iPad en horizontal."])
            + controlador.avisos.map(\.mensaje)
            + (orientacionCorrecta && desalineado ? ["Centra los ojos del cliente sobre la línea de la guía."] : [])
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
        procesando = true
        Task {
            let resultado = await Task.detached(priority: .userInitiated) {
                try ProcesadorCaptura.procesar(cruda)
            }.result
            procesando = false
            switch resultado {
            case .success(let procesada):
                if procesada.captura.monturaDetectada == false {
                    sinMontura = procesada   // el óptico decide en la alerta
                    mostrandoSinMontura = true
                } else {
                    aceptar(procesada)
                }
            case .failure(let e):
                error = e.localizedDescription
            }
        }
    }

    /// Guarda la foto del paso actual y pasa al siguiente, o termina la sesión.
    private func aceptar(_ procesada: FotoProcesada) {
        fotos[fotoActual] = procesada
        if paso + 1 < pasos.count {
            mostrandoTransicion = true
        } else {
            alTerminar(SesionMedicion(tipoSesion: tipoSesion, fotos: fotos))
        }
    }
}

/// Recuadro con la línea de los ojos. Blanco mientras los ojos no están en su sitio; verde cuando sí.
private struct GuiaEncuadre: View {
    let rect: CGRect
    let alineado: Bool

    var body: some View {
        let color: Color = alineado ? .green : .white
        ZStack {
            Path { $0.addRoundedRect(in: rect, cornerSize: CGSize(width: 16, height: 16)) }
                .stroke(color, lineWidth: 3)
            Path { p in
                p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [10, 8]))
        }
        .shadow(color: .black.opacity(0.5), radius: 2)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.2), value: alineado)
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
    /// Recibe la vista creada (para proyectar puntos 3D a la pantalla).
    var alCrear: (ARSCNView) -> Void = { _ in }

    func makeUIView(context: Context) -> ARSCNView {
        let vista = ARSCNView()
        vista.session = sesion
        vista.automaticallyUpdatesLighting = true
        alCrear(vista)
        return vista
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
