import ARKit
import SceneKit
import SwiftUI
import MedicionCore

/// Toma las fotos de una sesión en orden (lejos y/o cerca) con guía de posición y orientación.
struct CapturaView: View {
    let tipoSesion: TipoSesion
    /// Si se indica, solo se toma esa foto (para repetirla desde los resultados).
    var soloFoto: TipoFoto? = nil
    /// Devuelve las fotos tomadas, o nil si se cancela.
    let alTerminar: ([TipoFoto: FotoProcesada]?) -> Void

    @State private var controlador = CapturaController()
    @State private var paso = 0
    @State private var fotos: [TipoFoto: FotoProcesada] = [:]
    @State private var mostrandoTransicion = false
    @State private var procesando = false
    @State private var error: String?
    /// Foto ya procesada en la que no se encontró la montura, a la espera de que el óptico decida.
    @State private var sinMontura: FotoProcesada?
    @State private var mostrandoSinMontura = false
    /// Segundos que faltan para disparar (3, 2, 1), o nil si no hay cuenta atrás.
    @State private var cuentaAtras: Int?
    @State private var tareaCuenta: Task<Void, Never>?
    /// Brillo de la pantalla antes del flash de pantalla, para restaurarlo; nil si el flash no está encendido.
    @State private var brilloPrevio: CGFloat?
    /// Pantalla en blanco y brillo al máximo mientras se dispara, para iluminar la cara.
    @State private var destello = false
    @AppStorage("flashPantalla") private var flashPantalla = false
    /// Linterna de la cámara trasera al disparar; activada por defecto.
    @AppStorage("flashTrasera") private var flashTrasera = true
    @AppStorage(CapturaController.claveCamaraLejos) private var camaraLejos: CamaraCaptura = .trasera

    static let segundosCuentaAtras = 3
    /// Número de la cuenta atrás en el que se enciende el flash: queda encendido hasta el disparo, así la cámara
    /// tiene tiempo de ajustar la exposición sin alargar la cuenta.
    static let cuentaEncendidoFlash = 2

    private var pasos: [TipoFoto] { soloFoto.map { [$0] } ?? tipoSesion.fotos }
    private var fotoActual: TipoFoto { pasos[paso] }

    var body: some View {
        GeometryReader { geo in
            let vertical = geo.size.height > geo.size.width
            // Cerca exige vertical (posición de lectura). Lejos admite las dos: lo que importa es que la cámara
            // quede a la altura de los ojos y el iPad sin inclinar.
            let orientacionCorrecta = fotoActual == .lejos || vertical
            let guia = rectanguloGuia(en: geo.size, vertical: vertical)
            // La vista AR ocupa toda la pantalla; la geometría excluye las zonas seguras.
            let origen = geo.frame(in: .global).origin
            let ojos = controlador.ojosEnPantalla.map { CGPoint(x: $0.x - origen.x, y: $0.y - origen.y) }
            let alineado = Self.ojosAlineados(ojos, en: guia)
            let habilitado = !procesando && !mostrandoTransicion && sinMontura == nil
                && controlador.caraDetectada && orientacionCorrecta
            let listo = controlador.avisos.isEmpty && orientacionCorrecta && alineado
            let lado = LadoCamara.actual(vertical: vertical)
            // Con la trasera el cliente mira el objetivo, por detrás del iPad: no hay punto de fijación en pantalla
            // ni sirve el flash de pantalla.
            let trasera = controlador.camara == .trasera
            // En vertical el centro de la barra queda bajo la cámara frontal: ahí va el punto de fijación, así que
            // el título pasa al recuadro de instrucciones.
            let tituloEnInstrucciones = !trasera && lado == .arriba

            ZStack {
                VistaAR(sesion: controlador.sesionAR) { controlador.vista = $0 }
                    .ignoresSafeArea()

                // Flash de pantalla: tapa la vista previa, pero no el punto de fijación, la cuenta atrás ni los
                // botones (para poder cancelar).
                if destello {
                    Color.white.ignoresSafeArea()
                }

                if orientacionCorrecta {
                    GuiaEncuadre(rect: guia, alineado: alineado)
                }

                VStack(spacing: 12) {
                    barraSuperior(conTitulo: !tituloEnInstrucciones, trasera: trasera)

                    VStack(spacing: 4) {
                        if tituloEnInstrucciones {
                            Text(titulo).font(.subheadline.bold())
                        }
                        Text(instruccion).font(.headline)
                    }
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.top, tituloEnInstrucciones ? 70 : 0)
                    .padding(.horizontal, tituloEnInstrucciones ? 0 : 90)   // deja libre el punto del lateral

                    Spacer()

                    avisos(orientacionCorrecta: orientacionCorrecta,
                           desalineado: controlador.caraDetectada && !alineado)
                        .padding(.horizontal, 90)   // no tapa los botones laterales
                }
                .padding()

                // Un botón al alcance de cada pulgar, a media altura de los lados: el iPad pesa y se sujeta con
                // más estabilidad por el centro (pruebas del 18-12-2026). En horizontal la cámara frontal queda
                // en el centro de un lateral: hay que cuidar de no taparla con el dedo.
                HStack {
                    botonCaptura(listo: listo, habilitado: habilitado)
                    Spacer()
                    botonCaptura(listo: listo, habilitado: habilitado)
                }
                .padding(.horizontal, 12)

                // El cliente mira el punto junto a la cámara; la cuenta atrás aparece debajo para que la vea sin
                // apartar la mirada. Se dibuja después de lo demás para que nada lo tape.
                if orientacionCorrecta && !trasera {
                    PuntoFijacion(lado: lado, cuenta: cuentaAtras)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: lado.alineacion)
                        .padding(4)
                } else if trasera, let cuentaAtras {
                    // La cuenta atrás es para el óptico, que es quien mira la pantalla.
                    Text("\(cuentaAtras)")
                        .font(.system(size: 120, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 4)
                        .allowsHitTesting(false)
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
            controlador.preparar(foto: fotoActual, preferenciaLejos: camaraLejos)
        }
        .onDisappear {
            cancelarCuenta()
            controlador.detener()
        }
        // En progresivos, la de lejos puede ir con la trasera y la de cerca va con la frontal: cambia la sesión.
        .onChange(of: paso) { controlador.preparar(foto: fotoActual, preferenciaLejos: camaraLejos) }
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

    private var titulo: String {
        if soloFoto != nil { return "Repetir foto de \(fotoActual.nombre.lowercased())" }
        return pasos.count > 1 ? "Foto \(paso + 1) de \(pasos.count): \(fotoActual.nombre)" : tipoSesion.nombre
    }

    private func barraSuperior(conTitulo: Bool, trasera: Bool) -> some View {
        HStack {
            Button("Cancelar") {
                cancelarCuenta()
                alTerminar(nil)
            }
            .buttonStyle(.borderedProminent)
            .tint(.black.opacity(0.6))
            // Frontal: flash de pantalla. Trasera: linterna LED. Cada uno recuerda su estado.
            let flash = trasera ? $flashTrasera : $flashPantalla
            Button {
                flash.wrappedValue.toggle()
            } label: {
                Label("Flash", systemImage: flash.wrappedValue ? "bolt.fill" : "bolt.slash")
            }
            .buttonStyle(.borderedProminent)
            .tint(flash.wrappedValue ? Color.yellow : Color.black.opacity(0.6))
            .foregroundStyle(flash.wrappedValue ? Color.black : Color.white)
            .accessibilityLabel(flash.wrappedValue ? "Flash activado" : "Flash desactivado")
            if trasera {
                Label("Cámara trasera", systemImage: "camera.rotate")
                    .padding(10)
                    .background(.thinMaterial, in: Capsule())
            }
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
        case .lejos where controlador.camara == .trasera:
            return "Sostén el iPad sin inclinarlo, a unos 50 cm, con la cámara trasera a la altura de los ojos del "
                + "cliente. Sus ojos, sobre la línea de la guía; mira el objetivo de la cámara con la cabeza recta."
        case .lejos:
            return "iPad en horizontal o vertical, sin inclinarlo, con la cámara a la altura de los ojos del cliente. "
                + "Sus ojos, sobre la línea de la guía; mira el punto junto a la cámara con la cabeza recta."
        case .cerca:
            return "Da el iPad al cliente en vertical, sostenido como para leer. Debe mirar el punto junto a la cámara."
        }
    }

    /// Botón lateral: inicia la cuenta atrás, o la cancela si ya está en marcha.
    private func botonCaptura(listo: Bool, habilitado: Bool) -> some View {
        let contando = cuentaAtras != nil
        return Button(action: contando ? cancelarCuenta : iniciarCuentaAtras) {
            Image(systemName: contando ? "xmark" : "camera.fill")
                .font(.largeTitle)
                .frame(width: 64, height: 130)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 24))
        .tint(contando ? Color.gray : listo ? Color.green : Color.orange)
        .disabled(!habilitado && !contando)
        .accessibilityLabel(contando ? "Cancelar cuenta atrás" : "Capturar \(fotoActual.nombre.lowercased())")
    }

    @ViewBuilder
    private func avisos(orientacionCorrecta: Bool, desalineado: Bool) -> some View {
        let textos = (orientacionCorrecta ? [] : ["Gira el iPad en vertical."])
            + controlador.avisos.map(\.mensaje)
            + (controlador.avisos.contains(.pocaLuz) && !flashActivo ? ["Puedes activar el flash."] : [])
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
                 ? "Ahora la foto de cerca, con la cámara frontal: da el iPad al cliente en vertical, en posición de lectura."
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

    /// Flash que corresponde a la cámara en uso.
    private var flashActivo: Bool {
        controlador.camara == .trasera ? flashTrasera : flashPantalla
    }

    /// Cuenta 3, 2, 1 y dispara. Con flash, lo enciende al llegar a `cuentaEncendidoFlash` (pantalla en blanco al
    /// máximo brillo con la frontal, linterna con la trasera) y lo apaga justo después de disparar.
    private func iniciarCuentaAtras() {
        guard tareaCuenta == nil else { return }
        tareaCuenta = Task { @MainActor in
            for n in stride(from: Self.segundosCuentaAtras, through: 1, by: -1) {
                withAnimation { cuentaAtras = n }
                if n == Self.cuentaEncendidoFlash { encenderFlash() }
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            cuentaAtras = nil
            capturar()   // copia el frame en el acto; el procesado sigue en segundo plano
            apagarFlash()
            tareaCuenta = nil
        }
    }

    /// Enciende el flash que corresponde a la cámara en uso, si está activado.
    private func encenderFlash() {
        if flashTrasera && controlador.camara == .trasera {
            controlador.linterna(true)
        } else if flashPantalla && controlador.camara == .frontal && brilloPrevio == nil {
            brilloPrevio = Pantalla.brillo
            destello = true
            Pantalla.brillo = 1
        }
    }

    /// Apaga la linterna y restaura la pantalla y su brillo.
    private func apagarFlash() {
        if controlador.camara == .trasera { controlador.linterna(false) }
        destello = false
        if let brillo = brilloPrevio {
            Pantalla.brillo = brillo
            brilloPrevio = nil
        }
    }

    /// Cancela la cuenta atrás y apaga el flash si ya estaba encendido.
    private func cancelarCuenta() {
        guard cuentaAtras != nil else { return }
        tareaCuenta?.cancel()
        tareaCuenta = nil
        cuentaAtras = nil
        apagarFlash()
    }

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
            alTerminar(fotos)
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

/// Borde de la pantalla donde queda la cámara frontal. En el iPad Pro 11" de 4.ª gen. está en el centro del lado
/// corto: arriba en vertical y en un lateral en horizontal.
enum LadoCamara {
    case arriba, izquierda, derecha

    /// `landscapeRight` deja la parte superior del iPad (la cámara) a la izquierda; `landscapeLeft`, a la derecha.
    static func actual(vertical: Bool) -> LadoCamara {
        if vertical { return .arriba }
        let interfaz = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
            .first
        return interfaz == .landscapeRight ? .izquierda : .derecha
    }

    var alineacion: Alignment {
        switch self {
        case .arriba: return .top
        case .izquierda: return .leading
        case .derecha: return .trailing
        }
    }

    var flecha: String {
        switch self {
        case .arriba: return "arrow.up"
        case .izquierda: return "arrow.left"
        case .derecha: return "arrow.right"
        }
    }
}

/// Brillo de la pantalla, para el flash.
private enum Pantalla {
    private static var actual: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    static var brillo: CGFloat {
        get { actual?.brightness ?? 0.5 }
        set { actual?.brightness = newValue }
    }
}

/// Marca junto a la cámara para que el cliente fije la mirada, con la cuenta atrás debajo.
private struct PuntoFijacion: View {
    let lado: LadoCamara
    let cuenta: Int?
    @State private var pulso = false

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                if lado == .izquierda { flecha }
                VStack(spacing: 4) {
                    if lado == .arriba { flecha }
                    Circle()
                        .fill(.red)
                        .frame(width: 18, height: 18)
                        .scaleEffect(pulso ? 1.3 : 0.8)
                        // Animación limitada al punto, para que no afecte a la aparición de la cuenta atrás.
                        .animation(.easeInOut(duration: 0.8).repeatForever(), value: pulso)
                }
                if lado == .derecha { flecha }
            }
            Text("Mire aquí")
                .font(.caption.bold())
            if let cuenta {
                Text("\(cuenta)")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
        }
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
        .onAppear { pulso = true }
    }

    private var flecha: some View {
        Image(systemName: lado.flecha).font(.title2.bold())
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
