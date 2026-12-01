import Foundation
import Testing
@testable import FluFlu

@MainActor
private final class RecordingHUD: DictationHUDPresenting {
    var status = ""
    var actions: [DictationRecoveryAction] = []
    var action: ((DictationRecoveryAction) -> Void)?
    var isVisible = false
    func show(status: String) { update(status: status); isVisible = true }
    func update(status: String) { self.status = status; actions = []; action = nil }
    func hide() { isVisible = false; actions = []; action = nil }
    func showRecovery(reason: String, allowsDelivery: Bool, onAction: @escaping (DictationRecoveryAction) -> Void) {
        status = reason
        actions = allowsDelivery ? DictationRecoveryAction.allCases : [.discard]
        action = onAction
        isVisible = true
    }
}

@MainActor
private final class DictationFixture {
    let suite = "FluFluTests.\(UUID().uuidString)"
    let settings: AppSettings
    let defaults: UserDefaults
    var raw = "hay 12 tareas"
    var cleaned = "Hay 12 tareas."
    var cleanupFailure: OllamaFailure? = .transport
    var target: InsertionTarget? = InsertionTarget(processID: 123, launchDate: Date(timeIntervalSince1970: 1))
    var inserts: [String] = []
    var cleanupCalls = 0
    var captureStarts = 0
    var captureStops = 0
    let hud = RecordingHUD()
    var permission = true
    var canPost = true
    var captureFails = false
    var holdCapture = false
    var holdCleanup = false
    var holdInsertion = false
    var insertionFails = false
    var insertImplementation: (@MainActor (String, InsertionTarget) async throws -> Void)?
    var captureContinuation: CheckedContinuation<String, any Error>?
    var cleanupContinuation: CheckedContinuation<String, any Error>?
    var insertionContinuation: CheckedContinuation<Void, any Error>?
    var confirmAudioImmediately = true
    var firstAudio: (@MainActor @Sendable () -> Void)?
    var stopTails: [Bool] = []
    var cleanupLocales: [Locale] = []
    let muteDevice = FakeMuteDevice()
    lazy var mute = OutputMuteSession(device: muteDevice)

    var delivery: DictationDelivery {
        #if APP_STORE
        .clipboard { text in
            if self.insertionFails { throw TextInsertionFailure.clipboardUnavailable }
            self.inserts.append(text)
        }
        #else
        .application(canPost: { self.canPost }, target: { self.target }, insert: { text, target in
            if let insert = self.insertImplementation { try await insert(text, target); return }
            self.inserts.append(text)
            if self.holdInsertion { try await withCheckedThrowingContinuation { self.insertionContinuation = $0 } }
            if self.insertionFails { throw DictationFailure.insertion }
        })
        #endif
    }

    lazy var controller = DictationController(settings: settings, effects: DictationEffects(
        delivery: delivery, requestMicrophone: { self.permission },
        prepare: { _ in }, startCapture: { _, onFirstAudio in
            self.captureStarts += 1
            if self.captureFails { throw DictationFailure.audioEngine }
            self.firstAudio = onFirstAudio
            if self.confirmAudioImmediately { onFirstAudio() }
        }, stopCapture: { includeTail in
            self.captureStops += 1
            self.stopTails.append(includeTail)
        },
        transcribe: { _, _ in
            if self.holdCapture { return try await withCheckedThrowingContinuation { self.captureContinuation = $0 } }
            return self.raw
        }, clean: { _, _, locale in
            self.cleanupCalls += 1
            self.cleanupLocales.append(locale)
            if self.holdCleanup { return try await withCheckedThrowingContinuation { self.cleanupContinuation = $0 } }
            if let failure = self.cleanupFailure { throw failure }
            return self.cleaned
        }, prewarm: { _ in }, beginMute: { self.mute.begin(enabled: $0) }, endMute: { self.mute.end() }
    ), hud: hud)

    init() {
        defaults = UserDefaults(suiteName: suite)!
        settings = AppSettings(defaults: defaults)
        settings.localeIdentifier = "es-ES"
        settings.recoverFailedCleanup = true
    }

    func dispose() { controller.shutdown(); defaults.removePersistentDomain(forName: suite) }

    func wait(_ condition: () -> Bool) async {
        for _ in 0..<1000 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("Controller did not reach the expected state")
    }
    var isRecovering: Bool { if case .recovery = controller.phase { true } else { false } }
}

@MainActor
struct DictationControllerTests {
    @Test func recoveryHUDShowsReasonAndPasteActionDeliversOnce() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(f.hud.status == DictationFailure.cleanup(OllamaFailure.transport.reason).userMessage)
        #expect(f.hud.actions == [.retryCleanup, .pasteOriginal, .discard])
        let action = f.hud.action
        action?(.pasteOriginal)
        action?(.pasteOriginal)
        #expect(f.hud.actions.isEmpty)
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.raw])
        #if APP_STORE
        #expect(f.hud.isVisible)
        #expect(f.hud.status.contains("Pulsa ⌘V"))
        #else
        #expect(!f.hud.isVisible)
        #endif
    }

    @Test func obsoleteRecoveryActionCannotAffectNewPendingDictation() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        let obsolete = f.hud.action
        f.hud.action?(.discard)
        f.raw = "hay 15 tareas"
        f.controller.startDictation()
        await f.wait { f.captureStarts == 2 && f.isRecovering }
        obsolete?(.pasteOriginal)
        obsolete?(.retryCleanup)
        obsolete?(.discard)
        #expect(f.isRecovering)
        #expect(f.controller.hasPendingDictation)
        #expect(f.inserts.isEmpty)
        #expect(f.cleanupCalls == 2)
        f.hud.action?(.pasteOriginal)
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == ["hay 15 tareas"])
    }

    @Test func hudRetryIsExplicitAndCannotDuplicateDelivery() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.cleanupFailure = nil
        let action = f.hud.action
        action?(.retryCleanup)
        action?(.pasteOriginal)
        action?(.retryCleanup)
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.cleaned])
        #expect(f.cleanupCalls == 2)
    }

    #if !APP_STORE
    @Test func permissionFailureIsVisibleAndKeepsOriginal() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.holdCleanup = true
        f.controller.startDictation()
        await f.wait { f.cleanupContinuation != nil }
        f.canPost = false
        f.cleanupContinuation?.resume(returning: f.cleaned)
        await f.wait { f.isRecovering }
        #expect(f.hud.status == DictationFailure.accessibilityDenied.userMessage)
        #expect(f.controller.hasPendingDictation)
        #expect(f.inserts.isEmpty)
        f.canPost = true
        f.hud.action?(.pasteOriginal)
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.raw])
    }

    #else
    @Test func copyCanRecoverWithoutTargetOrKeyboardPermission() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.target = nil
        f.canPost = false
        f.cleanupFailure = nil
        f.insertionFails = true
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(f.captureStarts == 1)
        #expect(!f.controller.deliveryUncertain)
        #expect(f.hud.status == TextInsertionFailure.clipboardUnavailable.userMessage)
        #expect(DictationRecoveryAction.pasteOriginal.rawValue == "Copiar original")
        f.insertionFails = false
        f.hud.action?(.pasteOriginal)
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.raw])
        #expect(f.controller.deliveryNotice?.contains("Copiado") == true)
    }
    #endif

    @Test func hudModelOnlyInvokesVisibleActionsAndClearsCallbacks() {
        let model = HUDModel()
        var invoked: [DictationRecoveryAction] = []
        model.recoveryActions = [.discard]
        model.onAction = { invoked.append($0) }
        model.perform(.pasteOriginal)
        model.perform(.retryCleanup)
        model.perform(.discard)
        #expect(invoked == [.discard])
        model.clearRecovery()
        model.perform(.discard)
        #expect(invoked == [.discard])
        #expect(model.onAction == nil)
    }

    @Test(arguments: [
        ("necesito treinta y dos unidades", "Necesito 32 unidades."),
        ("necesito dieciséis unidades", "Necesito 16 unidades."),
        ("necesito 1 unidad", "Necesito una unidad.")
    ])
    func numericFormattingReachesDelivery(raw: String, cleaned: String) async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.raw = raw
        f.cleaned = cleaned
        f.cleanupFailure = nil
        f.controller.startDictation()
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [cleaned])
        #expect(!f.controller.hasPendingDictation)
    }

    @Test func defaultsKeepExistingPolicyAndDoNotMute() {
        let fixture = DictationFixture()
        defer { fixture.dispose() }
        let fresh = AppSettings(defaults: UserDefaults(suiteName: "FluFluTests.defaults.\(UUID().uuidString)")!)
        #expect(!fresh.recoverFailedCleanup)
        #expect(!fresh.muteOutputDuringDictation)
    }

    @Test func failureRetainsOriginalAndExplicitPasteDeliversOnce() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(f.controller.hasPendingDictation)
        #expect(f.inserts.isEmpty)
        f.controller.startDictation()
        #expect(f.captureStarts == 1)
        f.controller.pasteOriginal()
        f.controller.pasteOriginal()
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.raw])
        #expect(!f.controller.hasPendingDictation)
    }

    @Test func legacyPolicyPastesRawAfterFailure() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.settings.recoverFailedCleanup = false
        f.controller.startDictation()
        await f.wait { !f.inserts.isEmpty }
        #expect(f.inserts == [f.raw])
        #expect(!f.controller.hasPendingDictation)
    }

    @Test func unsafeOutputRetainsOriginal() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.cleanupFailure = nil
        f.cleaned = "Hay 13 tareas."
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(f.inserts.isEmpty)
        f.controller.pasteOriginal()
        await f.wait { !f.inserts.isEmpty }
        #expect(f.inserts == [f.raw])
    }

    @Test func retryDoesNotOverwritePendingAndSuccessDeliversOnce() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.controller.retryCleanup()
        f.controller.retryCleanup()
        await f.wait { f.isRecovering }
        #expect(f.cleanupCalls == 2)
        #expect(f.controller.hasPendingDictation)
        f.cleanupFailure = nil
        f.controller.retryCleanup()
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.cleaned])
    }

    @Test func rejectedConsentOnRetryKeepsOriginalEvenIfPolicyWasDisabled() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.cleanupFailure = .consentMissing
        f.settings.recoverFailedCleanup = false
        f.controller.retryCleanup()
        await f.wait { f.isRecovering }
        #expect(f.inserts.isEmpty)
        #expect(f.controller.hasPendingDictation)
    }

    @Test func discardClearsPendingAndAllowsNewDictation() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.controller.discardPending()
        #expect(f.controller.phase == .idle)
        #expect(!f.controller.hasPendingDictation)
        f.controller.startDictation()
        await f.wait { f.captureStarts == 2 && f.isRecovering }
        #expect(f.inserts.isEmpty)
    }

    @Test func cancelCaptureRestoresMuteAndIgnoresLateResult() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.settings.muteOutputDuringDictation = true
        f.holdCapture = true
        f.controller.startDictation()
        await f.wait { f.captureContinuation != nil }
        f.controller.cancelDictation()
        #expect(f.controller.phase == .idle)
        #expect(f.muteDevice.writes == [true, false])
        let old = f.captureContinuation
        f.captureContinuation = nil
        f.controller.startDictation()
        await f.wait { f.captureContinuation != nil }
        old?.resume(returning: "stale text")
        await Task.yield()
        #expect(f.inserts.isEmpty)
        #expect(f.controller.phase == .recording(partial: ""))
        f.controller.cancelDictation()
        f.captureContinuation?.resume(returning: f.raw)
    }

    @Test func cancelCleanupIgnoresLateOutputAndRetainsRaw() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.holdCleanup = true
        f.controller.startDictation()
        await f.wait { f.cleanupContinuation != nil }
        f.controller.cancelDictation()
        #expect(f.isRecovering)
        f.controller.pasteOriginal()
        await f.wait { f.controller.phase == .idle }
        f.cleanupContinuation?.resume(returning: f.cleaned)
        await Task.yield()
        #expect(f.inserts == [f.raw])
    }

    @Test func cancelRetryKeepsOriginalAndIgnoresLateCompletion() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.holdCleanup = true
        f.controller.retryCleanup()
        await f.wait { f.cleanupContinuation != nil }
        f.controller.cancelDictation()
        f.cleanupContinuation?.resume(returning: f.cleaned)
        await Task.yield()
        #expect(f.isRecovering)
        #expect(f.controller.hasPendingDictation)
        #expect(f.inserts.isEmpty)
    }

    #if !APP_STORE
    @Test func cancellationAtInsertionCannotDuplicateDelivery() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.cleanupFailure = nil
        f.holdInsertion = true
        f.controller.startDictation()
        await f.wait { f.insertionContinuation != nil }
        f.controller.cancelDictation()
        f.controller.retryCleanup()
        f.controller.pasteOriginal()
        f.controller.startDictation()
        #expect(f.inserts == [f.cleaned])
        #expect(f.controller.phase == .inserting)
        f.insertionContinuation?.resume()
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts.count == 1)
    }

    @Test func ambiguousInsertionFailureOnlyAllowsDiscard() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.cleanupFailure = nil
        f.insertionFails = true
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(f.controller.deliveryUncertain)
        #expect(f.hud.actions == [.discard])
        #expect(f.hud.status.contains("No se pudo confirmar"))
        f.hud.action?(.retryCleanup)
        f.hud.action?(.pasteOriginal)
        f.controller.retryCleanup()
        f.controller.pasteOriginal()
        #expect(f.inserts.count == 1)
        f.controller.discardPending()
        #expect(!f.controller.hasPendingDictation)
    }

    @Test(arguments: ["pid", "launchDate", "bundle"])
    func differentTargetPreservesPendingInsteadOfPastingElsewhere(change: String) async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.holdCleanup = true
        f.controller.startDictation()
        await f.wait { f.cleanupContinuation != nil }
        let original = f.target
        f.target = InsertionTarget(processID: change == "pid" ? 124 : 123,
                                   launchDate: Date(timeIntervalSince1970: change == "launchDate" ? 2 : 1),
                                   bundleIdentifier: change == "bundle" ? "test.replacement" : nil)
        f.cleanupContinuation?.resume(returning: f.cleaned)
        await f.wait { f.isRecovering }
        #expect(f.inserts.isEmpty)
        #expect(f.hud.status.contains("Vuelve a la aplicación"))
        f.hud.action?(.pasteOriginal)
        await f.wait { f.isRecovering }
        #expect(f.inserts.isEmpty)
        f.target = original
        f.controller.pasteOriginal()
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.raw])
    }

    #endif

    @Test(arguments: ["stop", "error", "quit"])
    func everyCaptureExitRestoresOwnedMute(exit: String) async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.settings.muteOutputDuringDictation = true
        f.holdCapture = true
        f.captureFails = exit == "error"
        f.controller.startDictation()
        if exit == "error" {
            await f.wait { if case .failed = f.controller.phase { true } else { false } }
        } else {
            await f.wait { f.captureContinuation != nil }
            if exit == "stop" { f.controller.finishDictation() } else { f.controller.shutdown() }
            f.captureContinuation?.resume(returning: f.raw)
        }
        #expect(f.muteDevice.writes == [true, false])
        #expect(f.captureStops > 0)
    }

    @Test func failedRestoreShowsActionableNoticeWithoutFailingDictation() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.settings.muteOutputDuringDictation = true
        f.holdCapture = true
        f.controller.startDictation()
        await f.wait { f.captureContinuation != nil }
        f.muteDevice.succeeds = false
        f.controller.finishDictation()
        #expect(f.controller.audioRestoreNotice != nil)
        f.captureContinuation?.resume(returning: f.raw)
        await f.wait { f.isRecovering }
        #expect(f.controller.hasPendingDictation)
    }


    @Test func retryAfterDisablingCleanupStillRequiresExplicitRawPaste() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.settings.cleanupEnabled = false
        f.controller.retryCleanup()
        await f.wait { f.isRecovering }
        #expect(f.inserts.isEmpty)
        #expect(f.cleanupCalls == 1)
        f.controller.pasteOriginal()
        await f.wait { f.controller.phase == .idle }
        #expect(f.inserts == [f.raw])
    }


    #if !APP_STORE
    @Test func controllerPassesCapturedIdentityEvenWhenFocusChangesInsideInserter() async {
        let f = DictationFixture()
        defer { f.dispose() }
        let delivery = FakeTextInsertion()
        f.target = delivery.original
        f.cleanupFailure = nil
        delivery.beforeDispatch = { f.target = delivery.other }
        let inserter = TextInserter(effects: delivery.effects)
        f.insertImplementation = { try await inserter.insert($0, to: $1) }
        f.controller.startDictation()
        await f.wait { f.controller.phase == .idle }
        #expect(delivery.posts == [delivery.original, delivery.original])
        #expect(!f.controller.hasPendingDictation)
        #expect(delivery.clipboard == "previous clipboard")
    }

    @Test func vanishedTargetBeforeDispatchKeepsOriginalRecoverable() async {
        let f = DictationFixture()
        defer { f.dispose() }
        let delivery = FakeTextInsertion()
        f.target = delivery.original
        f.cleanupFailure = nil
        delivery.beforeDispatch = { delivery.identities[delivery.original.processID] = nil }
        let inserter = TextInserter(effects: delivery.effects)
        f.insertImplementation = { try await inserter.insert($0, to: $1) }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(delivery.posts.isEmpty)
        #expect(f.controller.hasPendingDictation)
        #expect(!f.controller.deliveryUncertain)
        #expect(delivery.clipboard == "previous clipboard")
    }

    @Test func targetReplacementAfterKeyDownPreventsRecoveryFromDuplicatingPaste() async {
        let f = DictationFixture()
        defer { f.dispose() }
        let delivery = FakeTextInsertion()
        f.target = delivery.original
        f.cleanupFailure = nil
        delivery.afterKeyDown = { delivery.identities[delivery.original.processID] = nil }
        let inserter = TextInserter(effects: delivery.effects)
        f.insertImplementation = { try await inserter.insert($0, to: $1) }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        #expect(f.controller.deliveryUncertain)
        f.controller.pasteOriginal()
        f.controller.retryCleanup()
        #expect(delivery.posts == [delivery.original])
        #expect(f.controller.hasPendingDictation)
    }
    #endif

    @Test func releaseBeforePreparationExplainsThatNoAudioWasCaptured() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        #expect(f.controller.phase == .preparing())
        f.controller.finishDictation()
        await Task.yield()
        #expect(f.captureStarts == 0)
        #expect(f.controller.phase == .failed(.releasedBeforeCapture))
        #expect(f.hud.isVisible)
    }

    @Test func listeningStartsOnlyWithFirstAudio() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.confirmAudioImmediately = false
        f.holdCapture = true
        f.controller.startDictation()
        await f.wait { f.captureContinuation != nil }
        #expect(f.controller.phase == .preparing())
        #expect(f.hud.status.contains("Preparando"))
        f.firstAudio?()
        #expect(f.controller.phase == .recording(partial: ""))
        f.controller.finishDictation()
        #expect(f.stopTails == [true])
        f.captureContinuation?.resume(returning: f.raw)
        await f.wait { f.isRecovering }
    }

    @Test(arguments: ["", "audio recibido"])
    func releaseBeforeFirstAudioNotificationDrainsAlreadyBufferedText(buffered: String) async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.confirmAudioImmediately = false
        f.holdCapture = true
        f.settings.cleanupEnabled = false
        f.controller.startDictation()
        await f.wait { f.captureContinuation != nil }
        f.controller.finishDictation()
        #expect(f.stopTails == [false])
        f.firstAudio?()
        #expect(f.controller.phase == .transcribing)
        f.captureContinuation?.resume(returning: buffered)
        if buffered.isEmpty {
            await f.wait { f.controller.phase == .failed(.releasedBeforeCapture) }
            #expect(f.inserts.isEmpty)
        } else {
            await f.wait { f.controller.phase == .idle }
            #expect(f.inserts == [buffered])
        }
    }

    @Test func retryUsesLanguageOfOriginalDictation() async {
        let f = DictationFixture()
        defer { f.dispose() }
        f.controller.startDictation()
        await f.wait { f.isRecovering }
        f.settings.localeIdentifier = "en-US"
        f.controller.retryCleanup()
        await f.wait { f.isRecovering }
        #expect(f.cleanupLocales == Array(repeating: Locale(identifier: "es-ES"), count: 2))
    }
}
