import AppKit

@MainActor
enum KeyboardAccess {
    #if APP_STORE
    // El sistema gestiona el atajo registrado y el usuario pega el dictado manualmente.
    static let canListen = true
    static let reservesKey = false
    static let isGranted = true
    #else
    static var canListen: Bool { AXIsProcessTrusted() }
    static var canPost: Bool { AXIsProcessTrusted() }
    static let reservesKey = true
    static let title = "Accesibilidad"
    static let detail = "Para detectar la tecla de dictado desde cualquier app y pegar el texto donde estés escribiendo."
    static let settingsButton = "Abrir Ajustes de Accesibilidad"
    private static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    /// La llamada añade FluFlu a la lista de Accesibilidad, pero su diálogo solo sale la primera vez:
    /// si se descartó, el panel de Ajustes es la salida que siempre existe.
    static func request() {
        // Clave literal: la constante global de ApplicationServices no es segura bajo Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { NSWorkspace.shared.open(settingsURL) }
    }

    /// Solo el diálogo del sistema, sin abrir Ajustes: lo usa el arranque cuando la bienvenida ya se completó.
    static func promptOnce() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    static var isGranted: Bool { canListen && canPost }
    #endif
}
