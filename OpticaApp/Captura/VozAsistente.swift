import AVFoundation

/// Voz del asistente de captura: dice al cliente las indicaciones de `GuiaVoz`.
@MainActor
final class VozAsistente {
    /// Clave de `@AppStorage` del interruptor de Ajustes (activada por defecto).
    static let claveActiva = "vozAsistente"

    private let sintetizador = AVSpeechSynthesizer()
    private let voz = AVSpeechSynthesisVoice(language: "es-MX") ?? AVSpeechSynthesisVoice(language: "es-ES")

    /// Dice el texto, cortando la frase anterior si aún no ha terminado: la indicación nueva es la que vale.
    func decir(_ texto: String) {
        prepararAudio()
        if sintetizador.isSpeaking { sintetizador.stopSpeaking(at: .word) }
        let frase = AVSpeechUtterance(string: texto)
        frase.voice = voz
        sintetizador.speak(frase)
    }

    /// Categoría de reproducción: sin ella la voz no suena con el iPad en modo silencio. Baja el volumen de otras apps
    /// mientras habla.
    private var audioPreparado = false
    private func prepararAudio() {
        guard !audioPreparado else { return }
        let sesion = AVAudioSession.sharedInstance()
        do {
            try sesion.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
            try sesion.setActive(true)
            audioPreparado = true
        } catch {
            // Si falla, se intenta de nuevo en la siguiente frase; la voz puede sonar igualmente.
        }
    }

    func callar() {
        sintetizador.stopSpeaking(at: .immediate)
    }
}
