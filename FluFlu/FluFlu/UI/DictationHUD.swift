import AppKit
import SwiftUI

nonisolated enum DictationRecoveryAction: String, CaseIterable, Sendable {
    case retryCleanup = "Reintentar limpieza"
    #if APP_STORE
    case pasteOriginal = "Copiar original"
    #else
    case pasteOriginal = "Pegar original"
    #endif
    case discard = "Descartar"
}

@MainActor
protocol DictationHUDPresenting: AnyObject {
    func show(status: String)
    func update(status: String)
    func showRecovery(reason: String, allowsDelivery: Bool, onAction: @escaping (DictationRecoveryAction) -> Void)
    func hide()
}

/// Panel flotante sin foco. Las acciones no activan FluFlu: la app de destino debe seguir activa.
@MainActor
final class DictationHUD: DictationHUDPresenting {
    private static let width: CGFloat = 480
    private static let bottomMargin: CGFloat = 80

    private var panel: NSPanel?
    private let model = HUDModel()

    func show(status: String) {
        update(status: status)
        model.showsFullStatus = true
        present()
    }

    func update(status: String) {
        model.status = status
        model.showsFullStatus = false
        model.clearRecovery()
        resizeAndPosition()
    }

    func showRecovery(reason: String, allowsDelivery: Bool, onAction: @escaping (DictationRecoveryAction) -> Void) {
        model.status = reason
        model.showsFullStatus = true
        model.recoveryActions = allowsDelivery ? DictationRecoveryAction.allCases : [.discard]
        model.onAction = onAction
        present()
    }

    func hide() {
        model.clearRecovery()
        panel?.orderOut(nil)
    }

    private func present() {
        if panel == nil { panel = makePanel() }
        resizeAndPosition()
        panel?.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 72),
                            styleMask: [.nonactivatingPanel, .borderless, .hudWindow],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: HUDView(model: model))
        return panel
    }

    private func resizeAndPosition() {
        guard let panel, let content = panel.contentView, let screen = NSScreen.main else { return }
        content.layoutSubtreeIfNeeded()
        let height = max(72, content.fittingSize.height)
        let frame = screen.visibleFrame
        panel.setFrame(NSRect(x: frame.midX - Self.width / 2, y: frame.minY + Self.bottomMargin,
                              width: Self.width, height: height), display: true)
    }
}

@Observable
@MainActor
final class HUDModel {
    var status = ""
    var showsFullStatus = false
    var recoveryActions: [DictationRecoveryAction] = []
    var onAction: ((DictationRecoveryAction) -> Void)?

    func perform(_ action: DictationRecoveryAction) {
        guard recoveryActions.contains(action) else { return }
        onAction?(action)
    }

    func clearRecovery() {
        recoveryActions = []
        onAction = nil
    }
}

struct HUDView: View {
    let model: HUDModel

    private var isRecovering: Bool { !model.recoveryActions.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isRecovering ? "exclamationmark.bubble" : "waveform")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 6) {
                    if isRecovering { Text("Dictado pendiente").font(.headline) }
                    Text(model.status)
                        .font(.body)
                        .lineLimit(model.showsFullStatus ? nil : 2)
                        .truncationMode(.head)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if isRecovering {
                HStack(spacing: 10) {
                    ForEach(model.recoveryActions, id: \.self) { action in
                        Button(action.rawValue) { model.perform(action) }
                            .accessibilityIdentifier("recovery.\(String(describing: action))")
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(width: 480, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
