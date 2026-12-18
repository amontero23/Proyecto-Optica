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
        if sintetizador.isSpeaking { sintetizador.stopSpeaking(at: .word) }
        let frase = AVSpeechUtterance(string: texto)
        frase.voice = voz
        sintetizador.speak(frase)
    }

    func callar() {
        sintetizador.stopSpeaking(at: .immediate)
    }
}
