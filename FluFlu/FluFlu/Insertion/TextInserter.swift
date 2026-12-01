import AppKit

/// Una entrega parcial o
/// no confirmable nunca se convierte en reintento automático: ⌘V puede actuar en el key-down.
nonisolated enum TextInsertionFailure: Error, Equatable {
    case targetUnavailable
    case keyboardDenied
    case clipboardUnavailable
    case eventCreationFailed
    case deliveryUncertain

    var wasNotDispatched: Bool {
        switch self {
        case .targetUnavailable, .keyboardDenied, .clipboardUnavailable, .eventCreationFailed: true
        case .deliveryUncertain: false
        }
    }

    var userMessage: String {
        switch self {
        case .clipboardUnavailable: "No se pudo escribir en el portapapeles. El dictado sigue pendiente."
        case .targetUnavailable: "La aplicación de destino ya no tiene la identidad original. No se ha pegado; el dictado sigue pendiente."
        case .keyboardDenied: DictationFailure.accessibilityDenied.userMessage
        case .eventCreationFailed: "No se pudo preparar el pegado. No se ha enviado; el dictado sigue pendiente."
        case .deliveryUncertain: "No se pudo confirmar la entrega al proceso original. Comprueba el destino antes de descartar."
        }
    }
}

/// Cada escritura queda en este Mac, incluida la restauración de una copia anterior.
@MainActor
enum DictationClipboard {
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    @discardableResult
    static func copy(_ text: String, on board: NSPasteboard) throws -> Int {
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string),
              item.setData(Data(), forType: transient),
              item.setData(Data(), forType: concealed) else { throw TextInsertionFailure.clipboardUnavailable }
        let count = board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([item]), board.changeCount == count else { throw TextInsertionFailure.clipboardUnavailable }
        return count
    }

    #if !APP_STORE
    /// Una copia confidencial o transitoria pertenece a quien controla su caducidad.
    /// No materializar sus datos ni recrearla después de que su propietario la haya retirado.
    static func writeTemporarily(_ text: String, on board: NSPasteboard) throws -> @MainActor () -> Void {
        let originalCount = board.changeCount
        let items = board.pasteboardItems ?? []
        let protected = items.contains { $0.types.contains(transient) || $0.types.contains(concealed) }
        var previous: [NSPasteboardItem] = []
        if !protected {
            for source in items {
                let item = NSPasteboardItem()
                for type in source.types {
                    guard let data = source.data(forType: type) else {
                        // AppKit anuncia esta conversión para algunos elementos con texto y RTF
                        // aunque el propietario solo proporcione el texto UTF-8.
                        if type.rawValue == "public.utf16-external-plain-text", source.types.contains(.string) { continue }
                        throw TextInsertionFailure.clipboardUnavailable
                    }
                    guard item.setData(data, forType: type) else { throw TextInsertionFailure.clipboardUnavailable }
                }
                previous.append(item)
            }
        }
        guard board.changeCount == originalCount else { throw TextInsertionFailure.clipboardUnavailable }
        let ownCount = try copy(text, on: board)
        return {
            guard board.changeCount == ownCount else { return }
            board.prepareForNewContents(with: .currentHostOnly)
            if !previous.isEmpty { board.writeObjects(previous) }
        }
    }
    #endif
}

#if APP_STORE
@MainActor
final class TextInserter {
    func copy(_ text: String) throws { try DictationClipboard.copy(text, on: .general) }
}
#else
@MainActor
struct PreparedPasteCommand {
    let keyDown: @MainActor (Int32) -> Void
    let keyUp: @MainActor (Int32) -> Void

    func send(to target: InsertionTarget, identity: @MainActor (Int32) -> InsertionTarget?) throws {
        // La fecha impide considerar suficiente un PID reutilizado o una identidad desconocida.
        guard target.launchDate != nil, identity(target.processID) == target else {
            throw TextInsertionFailure.targetUnavailable
        }
        keyDown(target.processID)
        guard identity(target.processID) == target else { throw TextInsertionFailure.deliveryUncertain }
        keyUp(target.processID)
    }
}

/// Efectos del borde de entrega. Los tests usan un portapapeles en memoria y eventos registrados;
/// ni NSPasteboard.general ni CGEvent se ejecutan al construir el insertor con efectos inyectados.
@MainActor
struct TextInsertionEffects {
    var canPost: @MainActor () -> Bool
    var identity: @MainActor (Int32) -> InsertionTarget?
    var prepareCommand: @MainActor () throws -> PreparedPasteCommand
    /// Devuelve la restauración, también necesaria si el destino desaparece antes del despacho.
    var writeTransientText: @MainActor (String) throws -> (@MainActor () -> Void)
    var waitForReceiver: @MainActor () async -> Void

    static var live: TextInsertionEffects {
        TextInsertionEffects(
            canPost: { KeyboardAccess.canPost },
            identity: { processID in
                guard let app = NSRunningApplication(processIdentifier: processID), !app.isTerminated else { return nil }
                return InsertionTarget(processID: processID, launchDate: app.launchDate, bundleIdentifier: app.bundleIdentifier)
            },
            prepareCommand: {
                guard let source = CGEventSource(stateID: .combinedSessionState),
                      let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
                      let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
                    throw TextInsertionFailure.eventCreationFailed
                }
                down.flags = .maskCommand
                up.flags = .maskCommand
                // El proceso es parte del despacho. Un cambio de foco nunca convierte el pegado
                // en un evento global y no existe fallback hacia la aplicación recién activada.
                return PreparedPasteCommand(keyDown: { down.postToPid($0) }, keyUp: { up.postToPid($0) })
            },
            writeTransientText: { try DictationClipboard.writeTemporarily($0, on: .general) },
            waitForReceiver: { try? await Task.sleep(for: TextInserter.restoreDelay) }
        )
    }
}

/// Envía ⌘V al proceso original usando un portapapeles transitorio. No promete un campo concreto
/// ni confirmación de recepción: CGEvent.postToPid no devuelve un acknowledgement de la aplicación.
@MainActor
final class TextInserter {
    static let restoreDelay: Duration = .milliseconds(600)
    private let effects: TextInsertionEffects

    init(effects: TextInsertionEffects = .live) { self.effects = effects }

    func insert(_ text: String, to target: InsertionTarget) async throws {
        guard effects.canPost() else { throw TextInsertionFailure.keyboardDenied }
        guard target.launchDate != nil, effects.identity(target.processID) == target else {
            throw TextInsertionFailure.targetUnavailable
        }
        let command = try effects.prepareCommand()
        let restore = try effects.writeTransientText(text)
        defer { restore() }
        try command.send(to: target, identity: effects.identity)
        await effects.waitForReceiver()
    }
}
#endif
