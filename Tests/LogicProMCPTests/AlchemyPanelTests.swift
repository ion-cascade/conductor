@preconcurrency import ApplicationServices
import os
import Foundation
import Testing
@testable import LogicProMCP

/// Emulates the observed Alchemy Save and Open controls. A test press only
/// dismisses the panel. Independent native setting evidence belongs upstream.
@MainActor
private struct AlchemyPanelFixture {
    let b = FakeAXRuntimeBuilder()
    let file: URL
    let folder: URL
    let saving: Bool
    let runtime: AXLogicProElements.Runtime
    let keyboard: MIDITrackExportPanel.Keyboard
    let app: AXUIElement
    let editor: AXUIElement

    let host: LogicHostIdentity

    init(saving: Bool, fault: String = "", audio: Bool = false, pid: pid_t = getpid(),
         onSubmit: @escaping @Sendable () -> Void = {}) throws {
        host = try #require(LogicHostIdentity.read(pid))
        self.saving = saving
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        self.folder = folder
        let file = folder.appendingPathComponent(audio ? "A warm pad.wav" : "A warm pad.acp")
        self.file = file
        if !saving { try Data([1, 2, 3]).write(to: file, options: .withoutOverwriting) }
        let target = saving ? folder : file
        let fileReference = try #require((target as NSURL).fileReferenceURL())
        let selectedURL = try #require(NSURL(string: fileReference.absoluteString))

        let b = self.b
        let app = b.element(0), project = b.element(1), editor = b.element(2), panel = b.element(3)
        self.app = app
        self.editor = editor
        let split = b.element(4), content = b.element(5), ok = b.element(6), cancel = b.element(7)
        let sheet = b.element(8), path = b.element(9), close = b.element(10), name = b.element(11)
        let browser = b.element(12), area = b.element(13), list = b.element(14), group = b.element(15)
        let field = b.element(16), row = b.element(17), outline = b.element(18), cell = b.element(19)
        let replacement = b.element(20), extra = b.element(21)
        for (element, role) in [
            (app, "AXApplication"), (project, "AXWindow"), (editor, "AXWindow"), (panel, "AXWindow"),
            (split, "AXSplitGroup"), (content, "AXSplitGroup"), (ok, "AXButton"), (cancel, "AXButton"),
            (sheet, "AXSheet"), (path, "AXTextField"), (close, "AXButton"), (name, "AXTextField"),
            (browser, "AXBrowser"), (area, "AXScrollArea"), (list, "AXList"), (group, "AXGroup"),
            (field, "AXTextField"), (row, "AXRow"), (outline, "AXOutline"), (cell, "AXCell"),
            (extra, "AXWindow")
        ] { b.setRole(element, role) }
        for (element, id) in [
            (panel, saving ? "save-panel" : "open-panel"), (ok, "OKButton"), (cancel, "CancelButton"),
            (sheet, "GoToWindow"), (path, "PathTextField"), (close, "CloseButton"), (name, "saveAsNameTextField"),
            (browser, "ColumnView"), (outline, "ListView")
        ] { b.setAttribute(element, kAXIdentifierAttribute, id) }
        b.setAttribute(project, kAXDocumentAttribute, "file:///AlchemyFixture.logicx/")
        b.setAttribute(app, kAXFrontmostAttribute, true)
        b.setAttribute(app, kAXFocusedWindowAttribute, panel)
        b.setAttribute(app, kAXWindowsAttribute, [project, editor, panel])
        let title = saving ? "Save Setting as:" : "Open"
        b.setAttribute(panel, kAXTitleAttribute, fault == "different_panel" ? "Open Project" : title)
        b.setChildren(panel, [split])
        b.setChildren(split, saving ? [content, name, ok, cancel] : [content, ok, cancel])
        b.setChildren(sheet, [path, close])
        for element in [ok, cancel, close] { b.setAttribute(element, kAXEnabledAttribute, true) }
        if saving {
            b.setChildren(content, [browser])
            // Do not use the browser's projected children as columns.
            b.setChildren(browser, [extra])
            b.setAttribute(browser, kAXColumnsAttribute, fault == "duplicate_column" ? [area, area] : [area])
            b.setChildren(area, [list])
            b.setAttribute(list, kAXSelectedChildrenAttribute, [group])
            b.setChildren(group, [field])
        } else {
            b.setChildren(content, [area])
            b.setChildren(area, [outline])
            b.setAttribute(outline, kAXSelectedRowsAttribute, fault == "duplicate_row" ? [row, row] : [row])
            b.setAttribute(row, kAXSelectedAttribute, true)
            b.setAttribute(field, kAXSelectedAttribute, true)
            b.setChildren(row, [cell])
            b.setChildren(cell, [field])
        }
        b.setAttribute(field, kAXURLAttribute, selectedURL)
        if fault == "wrong_selection" {
            b.setAttribute(field, kAXURLAttribute, folder.deletingLastPathComponent() as NSURL)
        }
        runtime = b.makeLogicRuntime(pid: pid, appElement: app, attributeValueHandler: { element, attribute in
            if CFEqual(element, ok), attribute == kAXEnabledAttribute {
                if fault == "late_filename" { b.setAttribute(name, kAXValueAttribute, "Wrong.acp") }
                if fault == "late_selection" { b.setAttribute(field, kAXURLAttribute, folder.deletingLastPathComponent() as NSURL) }
                if fault == "late_collision", !FileManager.default.fileExists(atPath: file.path) {
                    try? Data([9]).write(to: file, options: .withoutOverwriting)
                }
                if fault == "late_source_edit" { try? Data([8, 9]).write(to: file) }
            }
            return nil
        }, attributeValueResultHandler: { element, attribute in
            guard CFEqual(element, app), attribute == kAXFrontmostAttribute,
                  b.attributeValue(ok, "presses") as? Int == 1 else { return nil }
            if fault == "background_after_open" { return .success(false as NSNumber) }
            if fault == "busy_after_open", b.attributeValue(app, "seen_busy") == nil {
                b.setAttribute(app, "seen_busy", true)
                return .failure(.init(raw: AXError.cannotComplete.rawValue))
            }
            return nil
        }, setAttributeHandler: nil, performActionHandler: { element, action in
            guard action == kAXPressAction else { return false }
            b.setAttribute(element, "presses", (b.attributeValue(element, "presses") as? Int ?? 0) + 1)
            if CFEqual(element, ok) { onSubmit() }
            if CFEqual(element, close) { b.setAttribute(path, kAXValueAttribute, "" as NSString) }
            if CFEqual(element, cancel) || (CFEqual(element, ok) && fault != "stalled_confirmation") {
                let current = fault == "editor_replaced" ? extra : editor
                b.setAttribute(app, kAXWindowsAttribute, [project, current])
                b.setAttribute(app, kAXFocusedWindowAttribute, current)
            }
            return true
        })
        keyboard = .init(post: { code, flags in
            b.setAttribute(app, "key_\(code)", (b.attributeValue(app, "key_\(code)") as? Int ?? 0) + 1)
            if code == 5 {
                guard flags == [.maskCommand, .maskShift] else { return false }
                if ["editor_temporarily_hidden", "editor_lost", "editor_replaced", "editor_new_document"].contains(fault) {
                    b.setAttribute(app, kAXWindowsAttribute, [project, panel])
                } else if fault == "editor_replaced_early" {
                    b.setAttribute(app, kAXWindowsAttribute, [project, extra, panel])
                }
                b.setChildren(panel, [split, sheet])
                b.setAttribute(app, kAXFocusedUIElementAttribute, fault == "wrong_path_focus" ? name : path)
                return true
            }
            if code == 53 && flags.isEmpty {
                b.setChildren(panel, [split])
                return true
            }
            guard code == 36, flags.isEmpty else { return false }
            if fault == "stalled_navigation" { return true }
            b.setChildren(panel, [split])
            switch fault {
            case "editor_temporarily_hidden": b.setAttribute(app, kAXWindowsAttribute, [project, editor, panel])
            case "editor_replaced", "editor_new_document":
                if fault == "editor_new_document" {
                    b.setAttribute(project, kAXDocumentAttribute, "file:///Another.logicx/")
                }
                b.setAttribute(app, kAXWindowsAttribute, [project, extra, panel])
            case "other_sheet":
                b.setRole(replacement, "AXSheet")
                b.setAttribute(replacement, kAXIdentifierAttribute, "GoToWindow")
                b.setChildren(panel, [split, replacement])
            case "other_panel":
                b.setRole(replacement, "AXWindow")
                b.setAttribute(replacement, kAXIdentifierAttribute, saving ? "save-panel" : "open-panel")
                b.setAttribute(replacement, kAXTitleAttribute, title)
                b.setAttribute(app, kAXWindowsAttribute, [project, editor, replacement])
                b.setAttribute(app, kAXFocusedWindowAttribute, replacement)
            case "project_changed": b.setAttribute(project, kAXDocumentAttribute, "file:///Another.logicx/")
            case "focus_lost": b.setAttribute(app, kAXFocusedWindowAttribute, editor)
            case "alert": b.setAttribute(app, kAXWindowsAttribute, [project, editor, panel, extra])
            default: break
            }
            return true
        })
    }

    func run(rebind: (@MainActor (AXUIElement) -> Bool)? = nil, mediaUnchanged: @MainActor () -> Bool = { true }) async throws {
        try await AlchemyPanel.complete(app: app, editor: editor, host: host, url: file, saving: saving,
                                        runtime: runtime, keyboard: keyboard, rebind: rebind,
                                        mediaUnchanged: mediaUnchanged, pause: {}, permitted: { true })
    }

    func refusal(rebind: (@MainActor (AXUIElement) -> Bool)? = nil) async throws -> AlchemyPanel.Failure {
        do {
            try await run(rebind: rebind)
            throw TestError.unexpectedSuccess
        } catch let failure as AlchemyPanel.Failure { return failure }
    }

    enum TestError: Error { case unexpectedSuccess }
    var submissions: Int { b.attributeValue(b.element(6), "presses") as? Int ?? 0 }
    var cancellations: Int { b.attributeValue(b.element(7), "presses") as? Int ?? 0 }
    var escapes: Int { b.attributeValue(app, "key_53") as? Int ?? 0 }
    var returns: Int { b.attributeValue(app, "key_36") as? Int ?? 0 }
    func cleanup() { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Test(arguments: [true, false])
func alchemyPanelOpensOrSavesUsingActualSelectedReference(saving: Bool) async throws {
    let f = try AlchemyPanelFixture(saving: saving)
    defer { f.cleanup() }
    try await f.run()
    #expect(f.submissions == 1 && f.returns == 1 && f.cancellations == 0)
    let path = f.b.attributeValue(f.b.element(9), kAXValueAttribute) as? String
    #expect(path == (saving ? f.folder.path + "/" : f.file.path))
    if saving {
        #expect(f.b.attributeValue(f.b.element(11), kAXValueAttribute) as? String == f.file.lastPathComponent)
    }
}

#if DEBUG
@MainActor @Test(arguments: ["unchanged", "replaced", "removed"])
func alchemyPanelChecksOriginalPresetAfterNavigation(change: String) async throws {
    let f = try AlchemyPanelFixture(saving: false)
    defer { f.cleanup() }
    let resolved = try #require(realpath(f.folder.path, nil))
    defer { free(resolved) }
    let home = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
    let source = home.appendingPathComponent("Music/Logic Pro Library.bundle/Plug-In Settings/Alchemy/Keys/Pad.ACP")
    try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = Data("<alchemypreset>".utf8)
    try bytes.write(to: source)
    let selected = try library.read(try #require(try library.catalog().first))
    try #require(selected.revisionIsCurrent())
    var changed = false
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file,
            saving: false, runtime: f.runtime, keyboard: f.keyboard, selectedPreset: selected,
            mediaUnchanged: {
                do {
                    if change == "removed" { try FileManager.default.removeItem(at: source) }
                    if change == "replaced" { try bytes.write(to: source, options: .atomic) }
                    changed = true
                    return true
                } catch { return false }
            }, pause: {}, permitted: { true })
        #expect(change == "unchanged")
    } catch let failure as AlchemyPanel.Failure {
        #expect(change != "unchanged")
        #expect(failure.reason == AlchemyLibrary.Failure.stalePreset.rawValue)
        #expect(!failure.submitted && failure.uiRestored)
    }
    #expect(changed)
    #expect(f.submissions == (change == "unchanged" ? 1 : 0))
    #expect(f.cancellations == (change == "unchanged" ? 0 : 1))
}
#endif

@MainActor @Test func alchemyPanelRejectsMediaChangeBeforeConfirmation() async throws {
    let f = try AlchemyPanelFixture(saving: false)
    defer { f.cleanup() }
    do {
        try await f.run(mediaUnchanged: { false })
        Issue.record("Confirmed despite changed factory media")
    } catch let failure as AlchemyPanel.Failure {
        #expect(failure.reason == "alchemy_sample_changed")
        #expect(!failure.submitted && failure.uiRestored)
    }
    #expect(f.returns == 1 && f.submissions == 0 && f.cancellations == 1)
}

@MainActor @Test(arguments: ["wrong_selection", "duplicate_column", "late_filename", "late_selection", "late_collision"])
func alchemyPanelRefusesUnprovenSaveDestination(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: true, fault: fault)
    defer { f.cleanup() }
    let failure = try await f.refusal()
    #expect(!failure.submitted && failure.uiRestored)
    #expect(f.submissions == 0 && f.cancellations == 1 && f.returns == 1)
    if fault == "late_collision" { #expect(try Data(contentsOf: f.file) == Data([9])) }
}

@MainActor @Test(arguments: ["wrong_selection", "duplicate_row", "late_selection", "late_source_edit"])
func alchemyPanelRefusesUnprovenOpenSource(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: false, fault: fault)
    defer { f.cleanup() }
    let failure = try await f.refusal()
    #expect(!failure.submitted && failure.uiRestored)
    #expect(f.submissions == 0 && f.cancellations == 1)
}

@MainActor @Test(arguments: ["different_panel", "other_sheet", "other_panel", "focus_lost", "project_changed", "alert"])
func alchemyPanelNeverDismissesUnownedDialogs(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: false, fault: fault)
    defer { f.cleanup() }
    let failure = try await f.refusal()
    #expect(!failure.submitted && !failure.uiRestored)
    #expect(f.submissions == 0 && f.cancellations == 0)
    if fault == "different_panel" { #expect(f.returns == 0) }
}

@MainActor @Test(arguments: ["wrong_path_focus", "stalled_navigation", "stalled_confirmation"])
func alchemyPanelTimeoutRecoveryDoesNotReplayEffects(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: true, fault: fault)
    defer { f.cleanup() }
    let failure = try await f.refusal()
    #expect(failure.uiRestored == (fault != "wrong_path_focus"))
    #expect(failure.submitted == (fault == "stalled_confirmation"))
    #expect(f.escapes == (fault == "stalled_navigation" ? 1 : 0))
    #expect(f.returns == (fault == "wrong_path_focus" ? 0 : 1))
    #expect(f.submissions == (fault == "stalled_confirmation" ? 1 : 0))
    #expect(f.cancellations == (fault == "wrong_path_focus" ? 0 : 1))
}

@MainActor @Test func alchemyPanelRefusesDanglingSymlinkAndExistingFiles() async throws {
    let f = try AlchemyPanelFixture(saving: true)
    defer { f.cleanup() }
    try FileManager.default.createSymbolicLink(at: f.file, withDestinationURL: f.folder.appendingPathComponent("absent"))
    let failure = try await f.refusal()
    #expect(failure.reason == "acp_destination_occupied")
    #expect(f.submissions == 0 && f.returns == 0)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: f.file.path).hasSuffix("absent"))
}

@MainActor @Test(arguments: [true, false])
func alchemyPanelAllowsOnlyTemporaryWithdrawalDuringOwnedGoSheet(saving: Bool) async throws {
    let f = try AlchemyPanelFixture(saving: saving, fault: "editor_temporarily_hidden")
    defer { f.cleanup() }
    try await f.run()
    #expect(f.submissions == 1 && f.returns == 1 && f.cancellations == 0)
    let missing = try AlchemyPanelFixture(saving: saving, fault: "editor_lost")
    defer { missing.cleanup() }
    let refusal = try await missing.refusal()
    #expect(!refusal.submitted && !refusal.uiRestored)
    #expect(missing.submissions == 0)
}

@MainActor @Test(arguments: [true, false])
func alchemyPanelRebindsOnlyTheCorroboratedReplacementAfterFolderReturn(saving: Bool) async throws {
    let f = try AlchemyPanelFixture(saving: saving, fault: "editor_replaced")
    defer { f.cleanup() }
    var calls = 0
    try await f.run(rebind: { candidate in
        calls += 1
        return f.returns == 1 && CFEqual(candidate, f.b.element(21))
    })
    #expect(calls == 1 && f.submissions == 1 && f.cancellations == 0)
}

@MainActor @Test(arguments: ["editor_replaced", "editor_replaced_early", "editor_new_document"])
func alchemyPanelRejectsUncorroboratedEditorWithoutRebindingDuringCleanup(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: false, fault: fault)
    defer { f.cleanup() }
    var attempts = 0
    let failure = try await f.refusal { _ in
        attempts += 1
        return attempts > 1
    }
    #expect(attempts == (fault == "editor_replaced" ? 1 : 0))
    #expect(!failure.submitted && !failure.uiRestored)
    #expect(f.submissions == 0 && f.cancellations == 0)
}

@MainActor @Test(arguments: ["same", "renamed", "linked", "missing", "duplicate", "foreign"])
func alchemyPeerReconciliationRequiresEveryDistinctUnlinkedOwner(fault: String) throws {
    let f = try AlchemyPanelFixture(saving: true)
    defer { f.cleanup() }
    let b = f.b
    func editor(_ base: Int, _ name: String, linked: Bool = false) -> AXUIElement {
        let win = b.element(base), instrument = b.element(base + 1)
        let owner = b.element(base + 2), link = b.element(base + 3)
        b.setRole(win, "AXWindow")
        b.setAttribute(win, kAXTitleAttribute, name)
        b.setRole(instrument, "AXStaticText")
        b.setAttribute(instrument, kAXValueAttribute, "Alchemy")
        b.setRole(owner, "AXStaticText")
        b.setAttribute(owner, kAXValueAttribute, name)
        b.setRole(link, "AXCheckBox")
        b.setAttribute(link, kAXDescriptionAttribute, "link")
        b.setAttribute(link, kAXValueAttribute, linked ? 1 : 0)
        b.setChildren(win, [instrument, owner, link])
        return win
    }
    let previous = editor(30, "Control")
    let peer = try AlchemyPeer(previous, excluding: "Lead", ax: f.runtime.ax)
    let project = b.element(1)
    let tip = b.element(70)
    b.setRole(tip, kAXHelpTagRole)
    func canOpen(_ windows: [AXUIElement]) -> Bool {
        b.setAttribute(f.app, kAXWindowsAttribute, windows)
        return AlchemyPeer.canOpen([peer], app: f.app, project: project, target: "Lead", ax: f.runtime.ax)
    }
    #expect(canOpen([project, previous]))
    #expect(canOpen([tip, previous, project]))
    #expect(!canOpen([project]))
    #expect(!canOpen([previous]))
    #expect(!canOpen([project, previous, f.editor]))
    #expect(!canOpen([project, previous, previous]))
    #expect(!canOpen([project, previous, b.element(71)]))
    let next = editor(40, fault == "renamed" ? "Other" : "Control", linked: fault == "linked")
    #expect(!canOpen([project, next]))
    var editors = [editor(50, fault == "foreign" ? "Other" : "Lead")]
    if fault != "missing" { editors.append(next) }
    if fault == "duplicate" { editors.append(editor(60, "Control")) }
    do {
        try AlchemyPeer.reconcile([peer], in: editors, target: "Lead", previousTarget: f.editor,
                                  ax: f.runtime.ax) { CFEqual($0, editors[0]) }
        #expect(fault == "same")
        #expect(CFEqual(peer.window, next))
    } catch {
        #expect(fault != "same")
        #expect(CFEqual(peer.window, previous))
    }
}

@MainActor @Test(arguments: [true, false])
func alchemyAudioPanelChecksAuthorityAfterItsSingleSubmission(retained: Bool) async throws {
    let f = try AlchemyPanelFixture(saving: false, audio: true)
    defer { f.cleanup() }
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file,
            saving: false, runtime: f.runtime, keyboard: f.keyboard, audio: true,
            pause: {}, permitted: { retained || f.submissions == 0 })
        #expect(retained)
    } catch let failure as AlchemyPanel.Failure {
        #expect(!retained)
        #expect(failure.submitted)
        #expect(failure.reason == "panel_target_changed_after_commit")
    }
    #expect(f.submissions == 1 && f.returns == 1 && f.cancellations == 0)
}

@Test func alchemyAnalysisInvalidatesReplacedAndLinkedFiles() throws {
    let fm = FileManager.default
    let root = try #require(realpath(fm.temporaryDirectory.path, nil))
    defer { free(root) }
    let folder = URL(fileURLWithPath: String(cString: root)).appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("source.wav")
    let other = folder.appendingPathComponent("other.wav")
    let bytes = Data("fixture".utf8)
    try bytes.write(to: url)
    let before = try #require(AlchemyAnalysisFile.revision(of: url))
    try bytes.write(to: url, options: .atomic)
    #expect(AlchemyAnalysisFile.revision(of: url) != before)
    try fm.linkItem(at: url, to: other)
    #expect(AlchemyAnalysisFile.revision(of: url) == nil)
    try fm.removeItem(at: url)
    try fm.createSymbolicLink(at: url, withDestinationURL: other)
    #expect(AlchemyAnalysisFile.revision(of: url) == nil)
}

@MainActor @Test(arguments: ["wrong_selection", "late_source_edit", "project_changed", "editor_lost",
                             "focus_lost", "different_panel", "other_sheet", "other_panel", "alert"])
func alchemyAnalysisPickerRefusesAmbiguousTargetsAndChangedAudio(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: false, fault: fault, audio: true)
    defer { f.cleanup() }
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file,
            saving: false, runtime: f.runtime, keyboard: f.keyboard, audio: true,
            pause: {}, permitted: { true })
        Issue.record("Unexpected audio submission for \(fault)")
    } catch let failure as AlchemyPanel.Failure {
        #expect(!failure.submitted)
    }
    #expect(f.submissions == 0)
}

@MainActor @Test(arguments: ["busy_after_open", "background_after_open"])
func alchemyAudioBusyReadNeverRepeatsOpenOrIgnoresFocusLoss(fault: String) async throws {
    let f = try AlchemyPanelFixture(saving: false, fault: fault, audio: true)
    defer { f.cleanup() }
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file,
            saving: false, runtime: f.runtime, keyboard: f.keyboard, audio: true,
            pause: {}, permitted: { true })
        #expect(fault == "busy_after_open")
        #expect(f.b.attributeValue(f.app, "seen_busy") as? Bool == true)
    } catch let failure as AlchemyPanel.Failure {
        #expect(fault == "background_after_open")
        #expect(failure.reason == "panel_not_frontmost")
        #expect(failure.submitted)
    }
    #expect(f.submissions == 1 && f.cancellations == 0)
}

@MainActor @Test(arguments: ["during_media_check", "during_press", "stalled_confirmation"], ["patch", "audio", "copy"])
func alchemyPanelHostExitNeverReplaysOrCancels(stage: String, kind: String) async throws {
    // Keep the original PID and the AX fixture available after the child
    // exits. Neither is sufficient authority to act on the panel.
    let child = Process()
    let input = Pipe()
    child.executableURL = URL(fileURLWithPath: "/bin/cat")
    child.standardInput = input
    child.standardOutput = FileHandle.nullDevice
    try child.run()
    let finish: @Sendable () -> Void = {
        if child.isRunning {
            input.fileHandleForWriting.closeFile()
            child.waitUntilExit()
        }
    }
    defer { finish() }
    let beforePress = stage == "during_media_check"
    let f = try AlchemyPanelFixture(saving: kind == "copy", fault: stage, audio: kind == "audio", pid: child.processIdentifier,
                                    onSubmit: { if !beforePress { finish() } })
    defer { f.cleanup() }
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file,
            saving: f.saving, runtime: f.runtime, keyboard: f.keyboard, audio: kind == "audio",
            mediaUnchanged: {
                if beforePress { finish() }
                return true
            }, pause: {}, permitted: { true })
        Issue.record("The load completed after its host exited")
    } catch let failure as AlchemyPanel.Failure {
        #expect(failure.reason == "logic_host_exited")
        #expect(failure.submitted == !beforePress)
        #expect(!failure.uiRestored)
        // Save A Copy As is an observation. Its temporary file is not
        // a submitted change to the instrument.
        let attempted = !f.saving && !beforePress
        let operation = kind == "audio" ? "plugin.import_alchemy_audio" : "plugin.edit_alchemy_patch"
        let result = PluginsDispatcher.alchemyHostExit(operation: operation, attempted: !f.saving && failure.submitted)
        let body = try #require(sharedJSONObject(sharedToolText(result)))
        #expect(body["state"] as? String == (attempted ? "B" : "C"))
        #expect(body["write_attempted"] as? Bool == attempted)
        #expect(body["safe_to_retry"] as? Bool == false)
        #expect(body["ui_restored"] as? Bool == false)
    }
    #expect(f.host.exited)
    #expect(f.submissions == (beforePress ? 0 : 1))
    #expect(f.cancellations == 0)
    #expect(f.escapes == 0)
}

@MainActor @Test func alchemyPanelRechecksSelectionAfterMediaVerification() async throws {
    let f = try AlchemyPanelFixture(saving: false)
    defer { f.cleanup() }
    do {
        try await f.run(mediaUnchanged: {
            f.b.setAttribute(f.b.element(16), kAXURLAttribute, f.folder as NSURL)
            return true
        })
        Issue.record("Submitted a different file after checking media")
    } catch let failure as AlchemyPanel.Failure {
        #expect(!failure.submitted)
        #expect(failure.uiRestored)
    }
    #expect(f.submissions == 0 && f.cancellations == 1)
}

@MainActor @Test(arguments: ["missingOwnerText", "missingCheckboxDescription", "duplicateInstrument",
                            "duplicateOwner", "duplicateLink", "unreadableRole", "sheet", "menu"])
func alchemyPeerRequiresUnambiguousControls(fault: String) throws {
    let b = FakeAXRuntimeBuilder()
    let window = b.element(100)
    let instrument = b.element(101)
    let owner = b.element(102)
    let link = b.element(103)
    let other = b.element(104)
    b.setRole(window, kAXWindowRole)
    b.setAttribute(window, kAXTitleAttribute, "Control")
    b.setRole(instrument, kAXStaticTextRole)
    b.setAttribute(instrument, kAXValueAttribute, "Alchemy")
    b.setRole(owner, kAXStaticTextRole)
    b.setAttribute(owner, kAXValueAttribute, "Control")
    b.setRole(link, kAXCheckBoxRole)
    b.setAttribute(link, kAXDescriptionAttribute, "link")
    b.setAttribute(link, kAXValueAttribute, 0)
    let ax = b.makeAXRuntime()
    b.setChildren(window, [instrument, owner, link])
    let peer = try AlchemyPeer(window, excluding: "Lead", ax: ax)
    switch fault {
    case "missingOwnerText": b.setRole(other, kAXStaticTextRole)
    case "missingCheckboxDescription": b.setRole(other, kAXCheckBoxRole)
    case "duplicateInstrument", "duplicateOwner":
        b.setRole(other, kAXStaticTextRole)
        b.setAttribute(other, kAXValueAttribute, fault == "duplicateOwner" ? "Control" : "Alchemy")
    case "duplicateLink":
        b.setRole(other, kAXCheckBoxRole)
        b.setAttribute(other, kAXDescriptionAttribute, "link")
        b.setAttribute(other, kAXValueAttribute, 0)
    case "sheet": b.setRole(other, kAXSheetRole)
    case "menu": b.setRole(other, kAXMenuRole)
    default: break
    }
    b.setChildren(window, [instrument, owner, link, other])
    #expect(throws: Error.self) {
        try AlchemyPeer.withoutPeers([peer], in: [window], target: "Lead", ax: ax)
    }
}

@MainActor @Test func alchemyPeerReadsEditorRolesOncePerCheckAndRenewsLinkState() {
    let b = FakeAXRuntimeBuilder()
    let children = (200..<216).map { b.element($0) }
    for child in children { b.setRole(child, kAXGroupRole) }
    for (index, label) in [(4, "View:"), (6, "Side Chain:"), (14, "Alchemy"), (15, "Lead")] {
        b.setRole(children[index], kAXStaticTextRole)
        b.setAttribute(children[index], kAXValueAttribute, label)
    }
    for (index, name) in [(2, "link"), (8, "compare")] {
        b.setRole(children[index], kAXCheckBoxRole)
        b.setAttribute(children[index], kAXDescriptionAttribute, name)
        b.setAttribute(children[index], kAXValueAttribute, 0)
    }
    let roles = OSAllocatedUnfairLock(initialState: 0)
    let ax = b.makeAXRuntime(attributeValueHandler: { _, attribute in
        if attribute == kAXRoleAttribute as String { roles.withLock { $0 += 1 } }
        return nil
    }, setAttributeHandler: nil, performActionHandler: nil)
    func matches(_ allowMenu: Bool) -> Bool {
        AlchemyPeer.identifiesEditor(children, owner: "Lead", allowSettingsMenu: allowMenu, ax: ax)
    }
    #expect(matches(true))
    #expect(roles.withLock { $0 } == children.count)
    b.setAttribute(children[2], kAXValueAttribute, 1)
    #expect(!matches(true))
    #expect(roles.withLock { $0 } == 2 * children.count)
    b.setAttribute(children[2], kAXValueAttribute, 0)
    b.setRole(children[9], kAXMenuRole)
    #expect(matches(true))
    #expect(!matches(false))
    b.setRole(children[9], kAXSheetRole)
    #expect(!matches(true))
}

@MainActor @Test(arguments: ["identical", "changed", "linked", "directory", "collision"])
func alchemyPanelKeepsThePreparedRevisionAcrossAcquisition(fault: String) async throws {
    let saving = fault == "directory" || fault == "collision"
    let f = try AlchemyPanelFixture(saving: saving)
    defer { f.cleanup() }
    let fm = FileManager.default
    let prepared = try AlchemyPanelFile(url: f.file, saving: saving)
    let original = f.folder.appendingPathExtension("original")
    defer { if fault == "directory" { try? fm.removeItem(at: original) } }
    switch fault {
    case "directory":
        try fm.moveItem(at: f.folder, to: original)
        try fm.createDirectory(at: f.folder, withIntermediateDirectories: false)
        #expect(!prepared.sameFolder())
    case "linked":
        try fm.linkItem(at: f.file, to: f.folder.appendingPathComponent("second.acp"))
        #expect(throws: AlchemyPanel.Refusal.self) { try AlchemyPanelFile(url: f.file, saving: false) }
    case "identical":
        try Data([1, 2, 3]).write(to: f.file, options: .atomic)
    default:
        try Data([3, 2, 1]).write(to: f.file, options: .atomic)
    }
    #expect(!prepared.unchanged())
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file,
            saving: saving, runtime: f.runtime, keyboard: f.keyboard, prepared: prepared,
            pause: {}, permitted: { true })
        Issue.record("Accepted changed prepared setting for \(fault)")
    } catch let failure as AlchemyPanel.Failure {
        #expect(failure.reason == "panel_prepared_file_changed")
        #expect(!failure.submitted && failure.uiRestored)
    }
    #expect(f.returns == 0 && f.submissions == 0 && f.cancellations == 1)
}

@Test func alchemyPanelReadsOnlyTheBoundedOriginalSetting() throws {
    let fm = FileManager.default
    let root = try #require(realpath(fm.temporaryDirectory.path, nil))
    defer { free(root) }
    let folder = URL(fileURLWithPath: String(cString: root)).appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("Test.acp")
    let bytes = Data([1, 2, 3])
    try bytes.write(to: url)
    let file = try AlchemyPanelFile(url: url, saving: false)
    #expect(try file.presetBytes() == bytes)
    try bytes.write(to: url, options: .atomic)
    #expect(throws: AlchemyLibrary.Failure.self) { try file.presetBytes() }
    try Data(repeating: 1, count: AlchemyLibrary.maximumPresetBytes + 1).write(to: url)
    let large = try AlchemyPanelFile(url: url, saving: false)
    #expect(!large.validPresetSize)
    #expect(throws: AlchemyLibrary.Failure.self) { try large.presetBytes() }
}

@MainActor @Test(arguments: ["focused", "project", "peer", "unreadable", "foreign", "changed", "lost",
                            "linked", "lateInvalid", "failed", "failedButFocused", "menu"])
func alchemyEditorRequiresObservedFocusBeforeAcquisition(scenario: String) async throws {
    let b = FakeAXRuntimeBuilder()
    let app = b.element(500), project = b.element(501), target = b.element(502)
    let other = b.element(503), control = b.element(504)
    let label = b.element(505), instrument = b.element(506), link = b.element(507)
    b.setRole(control, kAXWindowRole)
    b.setAttribute(control, kAXTitleAttribute, "Control")
    b.setRole(label, kAXStaticTextRole)
    b.setAttribute(label, kAXValueAttribute, "Control")
    b.setRole(instrument, kAXStaticTextRole)
    b.setAttribute(instrument, kAXValueAttribute, "Alchemy")
    b.setRole(link, kAXCheckBoxRole)
    b.setAttribute(link, kAXDescriptionAttribute, "link")
    b.setAttribute(link, kAXValueAttribute, 0)
    b.setChildren(control, [label, instrument, link])
    let ax = b.makeAXRuntime()
    let peer = try AlchemyPeer(control, excluding: "Lead", ax: ax)
    func focus(_ window: AXUIElement) { b.setAttribute(app, kAXFocusedWindowAttribute, window) }
    switch scenario {
    case "focused": focus(target)
    case "peer": focus(control)
    case "foreign": focus(other)
    case "unreadable": break
    default: focus(project)
    }
    func permitsSetting() -> Bool {
        AlchemyNative.FocusOwner.permitsSetting(app: app, editor: target, project: project, peers: [peer], ax: ax)
    }
    #expect(permitsSetting() == (scenario == "focused"))
    func restoredAfterClose(_ prior: AlchemyNative.FocusOwner?) -> Bool {
        AlchemyNative.FocusOwner.restoredAfterClose(prior, app: app, project: project, peers: [peer], ax: ax)
    }
    #expect(!restoredAfterClose(nil))
    #expect(!restoredAfterClose(.editor))
    #expect(restoredAfterClose(.peer(0)) == (scenario == "peer"))
    #expect(restoredAfterClose(.project) == !["focused", "peer", "foreign", "unreadable"].contains(scenario))
    var raises = 0
    let expected = ["focused", "project", "peer", "failedButFocused"].contains(scenario)
    do {
        let initial = try await AlchemyNative.focusEditor(app: app, editor: target, project: project, peers: [peer], ax: ax,
            ready: {
                if scenario == "changed" { focus(control) }
                if scenario == "menu" { throw AlchemyNative.Failure.unavailable("preexisting_editor_menu") }
                if scenario == "linked" { b.setAttribute(link, kAXValueAttribute, 1) }
                let visible = try? AlchemyPeer.withoutPeers([peer], in: [project, target, control], target: "Lead", ax: ax)
                return visible?.count == 2 && (scenario != "lateInvalid" || raises == 0)
            }, raise: {
                raises += 1
                if scenario != "failed" { focus(target) }
                return !scenario.hasPrefix("failed")
            }, pause: {
                if scenario == "lost" { focus(other) }
            })
        #expect(expected)
        let owner: AlchemyNative.FocusOwner = scenario == "focused" ? .editor : scenario == "peer" ? .peer(0) : .project
        #expect(initial == owner)
        #expect(permitsSetting())
        focus(control)
        #expect(!permitsSetting())
        focus(target)
        func restored() -> Bool {
            AlchemyNative.FocusOwner.current(app: app, editor: target, project: project, peers: [peer], ax: ax) == initial
        }
        #expect(restored() == (scenario == "focused"))
        focus(other)
        #expect(!restored())
        focus(scenario == "focused" ? target : scenario == "peer" ? control : project)
        #expect(restored())
    } catch AlchemyNative.Failure.unavailable(let reason) {
        #expect(!expected)
        #expect(reason == (scenario == "menu" ? "preexisting_editor_menu" : "editor_not_focused"))
    }
    let shouldRaise = ["project", "peer", "lost", "lateInvalid", "failed", "failedButFocused"].contains(scenario)
    #expect(raises == (shouldRaise ? 1 : 0))
}

@MainActor @Test(arguments: ["targetWasPeer", "peerWasTarget", "swappedPeers", "rejectedTarget", "acceptedTarget"], [false, true])
func alchemyFolderReturnPreservesWindowOwnership(scenario: String, audio: Bool) async throws {
    let f = try AlchemyPanelFixture(saving: false, fault: "editor_temporarily_hidden", audio: audio)
    defer { f.cleanup() }
    let b = f.b
    let project = b.element(1), panel = b.element(3)
    func identify(_ window: AXUIElement, _ base: Int, _ name: String) {
        let instrument = b.element(base), owner = b.element(base + 1), link = b.element(base + 2)
        b.setRole(window, kAXWindowRole)
        b.setAttribute(window, kAXTitleAttribute, name)
        b.setRole(instrument, kAXStaticTextRole)
        b.setAttribute(instrument, kAXValueAttribute, "Alchemy")
        b.setRole(owner, kAXStaticTextRole)
        b.setAttribute(owner, kAXValueAttribute, name)
        b.setRole(link, kAXCheckBoxRole)
        b.setAttribute(link, kAXDescriptionAttribute, "link")
        b.setAttribute(link, kAXValueAttribute, 0)
        b.setChildren(window, [instrument, owner, link])
    }
    let first = b.element(30), second = b.element(40)
    identify(f.editor, 51, "Lead")
    identify(first, 31, "Control")
    identify(second, 41, "Pad")
    let peers = try [first, second].map { try AlchemyPeer($0, excluding: "Lead", ax: f.runtime.ax) }
    b.setAttribute(f.app, kAXWindowsAttribute, [project, first, f.editor, panel, second])
    let newTarget = scenario == "targetWasPeer" ? first : b.element(60)
    let control = scenario == "peerWasTarget" ? f.editor : scenario == "swappedPeers" ? second : b.element(70)
    let pad = scenario == "swappedPeers" ? first : b.element(80)
    let keys = MIDITrackExportPanel.Keyboard(post: { code, flags in
        if code == 36 {
            #expect((b.attributeValue(f.app, kAXWindowsAttribute) as? [AXUIElement])?.count == 2)
        }
        guard f.keyboard.post(code, flags) else { return false }
        if code == 5 {
            b.setAttribute(f.app, kAXWindowsAttribute, audio ? [project, panel, first] : [project, panel, first, second, f.editor])
        }
        if code == 36 {
            identify(newTarget, 61, "Lead")
            identify(control, 71, "Control")
            identify(pad, 81, "Pad")
            b.setAttribute(f.app, kAXWindowsAttribute, [project, panel, pad, newTarget, control])
        }
        return true
    })
    var attempts = 0
    do {
        try await AlchemyPanel.complete(app: f.app, editor: f.editor, host: f.host, url: f.file, saving: false,
            runtime: f.runtime, keyboard: keys, peers: peers, target: "Lead", audio: audio, rebind: { candidate in
                attempts += 1
                return CFEqual(candidate, newTarget) && scenario != "rejectedTarget"
            }, mediaUnchanged: { false }, pause: {
                if (b.attributeValue(f.app, "key_5") as? Int) == 1,
                   b.attributeValue(f.app, "key_36") == nil {
                    b.setAttribute(f.app, kAXWindowsAttribute, [project, panel])
                }
            }, permitted: { true })
        Issue.record("Unexpected submission")
    } catch let failure as AlchemyPanel.Failure {
        #expect(!failure.submitted)
    }
    let accepted = scenario == "acceptedTarget"
    #expect(attempts == (accepted || scenario == "rejectedTarget" ? 1 : 0))
    #expect(CFEqual(peers[0].window, accepted ? control : first))
    #expect(CFEqual(peers[1].window, accepted ? pad : second))
    #expect(f.submissions == 0)
    #expect(f.cancellations == (accepted ? 1 : 0))
}

@MainActor @Test func alchemyAnalysisImportLimitsPeerContexts() {
    func allowed(_ count: Int, direct: Bool = true, source: String = "a",
                 mode: AlchemyNative.AnalysisMode = .combined, formant: Bool? = nil) -> Bool {
        AlchemyNative.permitsAnalysisImport(peerCount: count, direct: direct, source: source,
                                           mode: mode, formant: formant)
    }
    #expect(allowed(0, direct: false, source: "b", mode: .spectral, formant: false))
    #expect(allowed(1))
    #expect(!allowed(2))
    #expect(!allowed(1, direct: false))
    #expect(!allowed(1, source: "b"))
    #expect(!allowed(1, mode: .additive))
    #expect(!allowed(1, mode: .spectral))
    #expect(!allowed(1, formant: false))
    #expect(!allowed(1, formant: true))
}

@MainActor @Test func alchemyPeerLayerEditRequiresOneCombinedOwner() {
    let a = AlchemyPatch.AnalysisSlider(label: "Spectral Volume A:", prior: 7943, target: 4000)
    let b = AlchemyPatch.AnalysisSlider(label: "Spectral Volume B:", prior: 7943, target: 4000)
    func allowed(_ edit: AlchemyNative.LayerEdit, _ owner: String? = "a") -> Bool {
        AlchemyNative.permitsPeerEdit(edit, combinedSource: owner)
    }
    #expect(allowed(.synthesis("a", true)))
    #expect(allowed(.sliders([a])))
    #expect(!allowed(.synthesis("a", true), nil))
    #expect(!allowed(.synthesis("b", false)))
    #expect(!allowed(.sliders([a]), "b"))
    #expect(!allowed(.sliders([a, b])))
    #expect(!allowed(.sliders([])))
    #expect(!allowed(.enabled("a", true)))
    #expect(!allowed(.phase(from: 0, to: 10000)))
}

@MainActor @Test(arguments: ["stable", "move", "resize", "zoom", "controls", "duplicate", "missing"])
func alchemyPeerLayoutRestorationRequiresStableOriginalFrame(change: String) throws {
    let b = FakeAXRuntimeBuilder()
    let window = b.element(100), instrument = b.element(101), owner = b.element(102)
    let link = b.element(103), view = b.element(104)
    b.setRole(window, kAXWindowRole)
    b.setAttribute(window, kAXTitleAttribute, "Control")
    b.setRole(instrument, kAXStaticTextRole)
    b.setAttribute(instrument, kAXValueAttribute, "Alchemy")
    b.setRole(owner, kAXStaticTextRole)
    b.setAttribute(owner, kAXValueAttribute, "Control")
    b.setRole(link, kAXCheckBoxRole)
    b.setAttribute(link, kAXDescriptionAttribute, "link")
    b.setAttribute(link, kAXValueAttribute, 0)
    b.setRole(view, "AXMenuButton")
    b.setAttribute(view, kAXDescriptionAttribute, "view")
    b.setAttribute(view, kAXTitleAttribute, "100%")
    b.setChildren(window, [instrument, owner, link, view])
    let ax = b.makeAXRuntime()
    let peer = try AlchemyPeer(window, excluding: "Lead", ax: ax)
    b.setAttribute(window, kAXPositionAttribute, axPoint(-1200, 50))
    if change != "missing" { b.setAttribute(window, kAXSizeAttribute, axSize(900, 600)) }
    peer.captureLayout(ax: ax)
    switch change {
    case "move": b.setAttribute(window, kAXPositionAttribute, axPoint(0, 50))
    case "resize": b.setAttribute(window, kAXSizeAttribute, axSize(901, 600))
    case "zoom": b.setAttribute(view, kAXTitleAttribute, "75%")
    case "controls": b.setAttribute(view, kAXTitleAttribute, "Controls")
    case "duplicate": b.setChildren(window, [instrument, owner, link, view, view])
    case "missing": b.setAttribute(window, kAXSizeAttribute, axSize(900, 600))
    default: break
    }
    #expect(peer.layoutRestored(ax: ax) == (change == "stable"))
}

#if DEBUG
@MainActor @Test(arguments: ["unchanged", "selected", "existing", "missing"])
func alchemyPanelRevalidatesSelectedAndExistingSamplesBeforeOpen(change: String) async throws {
    let f = try AlchemyPanelFixture(saving: false)
    defer { f.cleanup() }
    let resolved = try #require(realpath(f.folder.path, nil))
    defer { free(resolved) }
    let home = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
    let first = home.appendingPathComponent("Music/First.wav")
    let second = home.appendingPathComponent("Music/Second.wav")
    try FileManager.default.createDirectory(at: first.deletingLastPathComponent(), withIntermediateDirectories: true)
    let fixture = AlchemySampleReadbackTests()
    try fixture.audio(first)
    try fixture.audio(second, changed: true)
    let input = try library.sample(path: second.path)
    let patch = try fixture.patch(source: first.path, zone: first.path, second: second.path)
    let expected = AlchemySampleExpectation(try AlchemySampleReadback.observe(patch, exportedAt: nil, home: home))
    var checked = false
    do {
        try await f.run(mediaUnchanged: {
            do {
                if change == "missing" { try FileManager.default.removeItem(at: first) }
                if change == "selected" { try fixture.audio(second) }
                if change == "existing" { try fixture.audio(first, changed: true) }
            } catch { return false }
            checked = true
            return expected.permitsLoad(inputs: [input]) {
                try AlchemySampleReadback.observe(patch, exportedAt: nil, home: home)
            }
        })
        #expect(change == "unchanged")
    } catch let failure as AlchemyPanel.Failure {
        #expect(change != "unchanged")
        #expect(failure.reason == "alchemy_sample_changed")
        #expect(!failure.submitted && failure.uiRestored)
    }
    #expect(checked)
    #expect(f.submissions == (change == "unchanged" ? 1 : 0))
    #expect(f.cancellations == (change == "unchanged" ? 0 : 1))
}
#endif
