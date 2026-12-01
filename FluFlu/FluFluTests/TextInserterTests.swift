import AppKit
import Testing
@testable import FluFlu

#if !APP_STORE
/// Todo el borde de entrega está en memoria: no crea CGEvents ni consulta el portapapeles del Mac.
@MainActor
final class FakeTextInsertion {
    let original = InsertionTarget(processID: 123, launchDate: Date(timeIntervalSince1970: 1), bundleIdentifier: "test.original")
    let other = InsertionTarget(processID: 456, launchDate: Date(timeIntervalSince1970: 2), bundleIdentifier: "test.other")
    var identities: [Int32: InsertionTarget] = [:]
    var focused: InsertionTarget?
    var clipboard = "previous clipboard"
    var writes = 0
    var posts: [InsertionTarget] = []
    var permission = true
    var creationFails = false
    var beforeDispatch: (() -> Void)?
    var afterKeyDown: (() -> Void)?

    init() {
        identities[original.processID] = original
        identities[other.processID] = other
        focused = original
    }

    var effects: TextInsertionEffects {
        TextInsertionEffects(
            canPost: { self.permission },
            identity: { self.identities[$0] },
            prepareCommand: {
                if self.creationFails { throw TextInsertionFailure.eventCreationFailed }
                return PreparedPasteCommand(keyDown: { processID in
                    if let identity = self.identities[processID] { self.posts.append(identity) }
                    self.afterKeyDown?()
                }, keyUp: { processID in
                    if let identity = self.identities[processID] { self.posts.append(identity) }
                })
            },
            writeTransientText: { text in
                let previous = self.clipboard
                self.clipboard = text
                self.writes += 1
                self.beforeDispatch?()
                return { self.clipboard = previous }
            },
            waitForReceiver: {}
        )
    }
}

@MainActor
struct TextInserterTests {
    @Test func focusChangeBetweenCheckAndDispatchCannotRetargetPaste() async throws {
        let f = FakeTextInsertion()
        f.beforeDispatch = { f.focused = f.other }
        try await TextInserter(effects: f.effects).insert("synthetic text", to: f.original)
        #expect(f.focused == f.other)
        #expect(f.posts == [f.original, f.original])
        #expect(!f.posts.contains(f.other))
        #expect(f.clipboard == "previous clipboard")
    }

    @Test func disappearanceAfterClipboardWriteDoesNotDispatchAndRestoresClipboard() async {
        let f = FakeTextInsertion()
        f.beforeDispatch = { f.identities[f.original.processID] = nil }
        await #expect(throws: TextInsertionFailure.targetUnavailable) {
            try await TextInserter(effects: f.effects).insert("synthetic text", to: f.original)
        }
        #expect(f.posts.isEmpty)
        #expect(f.writes == 1)
        #expect(f.clipboard == "previous clipboard")
    }

    @Test(arguments: [true, false])
    func reusedPIDOrChangedBundleDoesNotReceiveEvents(changeLaunchDate: Bool) async {
        let f = FakeTextInsertion()
        let replacement = InsertionTarget(processID: f.original.processID,
                                          launchDate: changeLaunchDate ? Date(timeIntervalSince1970: 9) : f.original.launchDate,
                                          bundleIdentifier: changeLaunchDate ? f.original.bundleIdentifier : "test.replacement")
        f.beforeDispatch = { f.identities[f.original.processID] = replacement }
        await #expect(throws: TextInsertionFailure.targetUnavailable) {
            try await TextInserter(effects: f.effects).insert("synthetic text", to: f.original)
        }
        #expect(f.posts.isEmpty)
        #expect(f.clipboard == "previous clipboard")
    }

    @Test func noLaunchIdentityFailsBeforeClipboardAccess() async {
        let f = FakeTextInsertion()
        let unknown = InsertionTarget(processID: 123, launchDate: nil)
        f.identities[123] = unknown
        await #expect(throws: TextInsertionFailure.targetUnavailable) {
            try await TextInserter(effects: f.effects).insert("synthetic text", to: unknown)
        }
        #expect(f.writes == 0)
        #expect(f.posts.isEmpty)
    }

    @Test func targetReplacedAfterKeyDownIsUncertainAndNeverReceivesKeyUp() async {
        let f = FakeTextInsertion()
        let replacement = InsertionTarget(processID: 123, launchDate: Date(timeIntervalSince1970: 9))
        f.afterKeyDown = { f.identities[123] = replacement }
        await #expect(throws: TextInsertionFailure.deliveryUncertain) {
            try await TextInserter(effects: f.effects).insert("synthetic text", to: f.original)
        }
        #expect(f.posts == [f.original])
        #expect(f.clipboard == "previous clipboard")
    }

    @Test func eventCreationFailureDoesNotWriteClipboardOrDispatch() async {
        let f = FakeTextInsertion()
        f.creationFails = true
        await #expect(throws: TextInsertionFailure.eventCreationFailed) {
            try await TextInserter(effects: f.effects).insert("synthetic text", to: f.original)
        }
        #expect(f.writes == 0)
        #expect(f.posts.isEmpty)
    }

    @Test func permissionFailureDoesNotWriteClipboardOrDispatch() async {
        let f = FakeTextInsertion()
        f.permission = false
        await #expect(throws: TextInsertionFailure.keyboardDenied) {
            try await TextInserter(effects: f.effects).insert("synthetic text", to: f.original)
        }
        #expect(f.writes == 0)
        #expect(f.posts.isEmpty)
    }
}
#endif

@MainActor
struct DictationClipboardTests {
    @Test func copyKeepsTextAndPrivacyMarkersOnANamedClipboard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let count = try DictationClipboard.copy("dictado de prueba", on: board)
        #expect(board.changeCount == count)
        #expect(board.string(forType: .string) == "dictado de prueba")
        #expect(board.types?.contains(DictationClipboard.transient) == true)
        #expect(board.types?.contains(DictationClipboard.concealed) == true)
    }

    #if !APP_STORE
    @Test func restorationKeepsAllOriginalItemsAndRepresentations() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let first = NSPasteboardItem()
        let second = NSPasteboardItem()
        let rich = Data([1, 2, 3])
        first.setString("uno", forType: .string)
        first.setData(rich, forType: .rtf)
        second.setString("dos", forType: .string)
        board.writeObjects([first, second])
        let restore = try DictationClipboard.writeTemporarily("dictado", on: board)
        #expect(board.string(forType: .string) == "dictado")
        restore()
        #expect(board.pasteboardItems?.map { $0.string(forType: .string) } == ["uno", "dos"])
        #expect(board.pasteboardItems?.first?.data(forType: .rtf) == rich)
    }

    @Test(arguments: ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"])
    func previousProtectedClipboardIsNeverRepublished(marker: String) throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let protected = NSPasteboardItem()
        protected.setString("fixture temporal", forType: .string)
        protected.setData(Data(), forType: .init(marker))
        board.writeObjects([protected])
        let restore = try DictationClipboard.writeTemporarily("dictado", on: board)
        restore()
        #expect(board.string(forType: .string) == nil)
    }

    @Test func newerClipboardOwnerWinsEvenWithIdenticalText() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("anterior", forType: .string)
        let restore = try DictationClipboard.writeTemporarily("igual", on: board)
        board.clearContents()
        board.setString("igual", forType: .string)
        restore()
        #expect(board.string(forType: .string) == "igual")
    }
    #endif
}
