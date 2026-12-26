@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation

/// Completes exactly one native Alchemy setting-panel transaction. The
/// instrument driver must have observed only the retained editor and its
/// project before choosing Load or Save A Copy As. Panel retirement proves
/// neither a successful write nor a patch change. The caller reads that back.
@MainActor
final class AlchemyPanel {
    struct Failure: Error {
        let reason: String
        let submitted: Bool
        let uiRestored: Bool
    }

    struct Refusal: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    private let app: AXUIElement
    private var editor: AXUIElement
    private var rebind: (@MainActor (AXUIElement) -> Bool)?
    private var audio = false
    private var peers = [AlchemyPeer]()
    private var target = ""
    private var withdrewEditors = false
    private var returningFromFolder = false
    private let host: LogicHostIdentity
    private var pid: pid_t { host.pid }
    private let saving: Bool
    let runtime: AXLogicProElements.Runtime
    private let keyboard: MIDITrackExportPanel.Keyboard?
    private let pause: @MainActor () async throws -> Void
    private let permitted: @MainActor () -> Bool
    private var document: String?
    private var arrange: AXUIElement?
    private var owned: AXUIElement?
    private var go: AXUIElement?
    private var submitted = false

    private init(
        app: AXUIElement, editor: AXUIElement, host: LogicHostIdentity, saving: Bool, runtime: AXLogicProElements.Runtime,
        keyboard: MIDITrackExportPanel.Keyboard?, pause: @escaping @MainActor () async throws -> Void,
        permitted: @escaping @MainActor () -> Bool
    ) {
        self.app = app
        self.editor = editor
        self.host = host
        self.saving = saving
        self.runtime = runtime
        self.keyboard = keyboard
        self.pause = pause
        self.permitted = permitted
    }

    static func complete(
        app: AXUIElement, editor: AXUIElement, host: LogicHostIdentity, url: URL, saving: Bool,
        runtime: AXLogicProElements.Runtime, keyboard: MIDITrackExportPanel.Keyboard? = nil,
        peers: [AlchemyPeer] = [], target: String = "", audio: Bool = false,
        rebind: (@MainActor (AXUIElement) -> Bool)? = nil,
        prepared: AlchemyPanelFile? = nil,
        selectedPreset: AlchemyLibrary.Preset? = nil,
        mediaUnchanged: @MainActor () -> Bool = { true },
        pause: @escaping @MainActor () async throws -> Void = { try await Task.sleep(for: .milliseconds(75)) },
        permitted: @escaping @MainActor () -> Bool
    ) async throws {
        let session = AlchemyPanel(app: app, editor: editor, host: host, saving: saving, runtime: runtime,
                                   keyboard: keyboard, pause: pause, permitted: permitted)
        do {
            session.audio = audio
            session.peers = peers
            session.target = target
            session.rebind = rebind
            try await session.run(url: url, prepared: prepared, selectedPreset: selectedPreset, mediaUnchanged: mediaUnchanged)
            guard host.matches(runtime.logicProPID()) else { throw Refusal("panel_host_changed") }
        } catch {
            let reason: String
            if case AlchemyNative.Failure.unavailable(let detail) = error {
                reason = detail
            } else {
                reason = (error as? Refusal)?.reason ?? (error is CancellationError ? "cancelled" : "panel_unavailable")
            }
            let restored = await session.recover()
            if host.exited {
                throw Failure(reason: "logic_host_exited", submitted: session.submitted, uiRestored: false)
            }
            throw Failure(reason: reason, submitted: session.submitted, uiRestored: restored)
        }
    }

    private func run(url: URL, prepared: AlchemyPanelFile?, selectedPreset: AlchemyLibrary.Preset?,
                     mediaUnchanged: @MainActor () -> Bool) async throws {
        guard permitted() else { throw Refusal("panel_target_lost") }
        try await wait("acquisition") {
            guard let candidate = try self.presentPanel() else { return false }
            guard self.focused(candidate) else { return false }
            self.owned = candidate
            return true
        }
        guard let panel = owned else { throw Refusal("panel_unavailable") }
        let file: AlchemyPanelFile
        if let prepared {
            guard !audio, prepared.url == url, prepared.saving == saving, prepared.unchanged() else {
                throw Refusal("panel_prepared_file_changed")
            }
            file = prepared
        } else {
            file = try AlchemyPanelFile(url: url, saving: saving, audio: audio)
        }
        try await navigate(panel, file: file)
        try await wait("selection", retiring: true) {
            try self.check(panel)
            return try self.selected(panel, file: file)
        }
        var name: AXUIElement?
        if saving {
            let field = try unique(in: controls(panel), role: kAXTextFieldRole, id: "saveAsNameTextField")
            try fill(field, value: file.url.lastPathComponent, panel: panel)
            name = field
        }
        try await wait("ok_button") {
            try self.check(panel)
            return try self.flag(self.button("OKButton", panel), kAXEnabledAttribute)
        }
        let button = try self.button("OKButton", panel)
        // Factory media verification may outlive the selection or host.
        guard mediaUnchanged() else { throw Refusal("alchemy_sample_changed") }
        // Renew the exact selection and filename after the caller's final
        // track and transport checks, which themselves involve native reads.
        try authorize(panel)
        guard flag(button, kAXEnabledAttribute), try selected(panel, file: file),
              CFEqual(button, try self.button("OKButton", panel)) else { throw Refusal("panel_selection_changed") }
        if let name {
            guard CFEqual(name, try unique(in: controls(panel), role: kAXTextFieldRole, id: "saveAsNameTextField")),
                  try text(name, kAXValueAttribute)?.utf8.elementsEqual(file.url.lastPathComponent.utf8) == true else {
                throw Refusal("panel_filename_changed")
            }
        }
        try check(panel)
        if let selectedPreset, !selectedPreset.revisionIsCurrent() {
            throw Refusal(AlchemyLibrary.Failure.stalePreset.rawValue)
        }
        guard file.unchanged(), host.matches(runtime.logicProPID()), OperationTraceContext.claimDeadlineEffect(
            saving ? "alchemy_save_copy" : "alchemy_load_setting", rejectTaskCancellationWithoutContext: true
        ) else { throw Refusal("panel_commit_scope_changed") }
        submitted = true
        _ = AXHelpers.performAction(button, kAXPressAction, runtime: runtime.ax)
        // A panel press may return cannotComplete even after taking effect.
        // Observe the actual transition. Never replay the confirmation.
        try await wait("retirement", retiring: true) { try self.presentPanel() == nil }
        // Logic rebuilds the source rows asynchronously on audio import.
        // Spend the analysis settling interval here, before inspecting the
        // slot. Reconfirm the same editor and document without another press.
        if audio {
            try await Task.sleep(for: .seconds(1))
            try await wait("audio_settle", retiring: true) {
                guard try self.presentPanel() == nil else { throw Refusal("panel_returned_after_commit") }
                return true
            }
        }
        guard permitted() else { throw Refusal("panel_target_changed_after_commit") }
    }

    private func navigate(_ panel: AXUIElement, file: AlchemyPanelFile) async throws {
        try post(5, panel: panel)
        try await wait("go_to_folder", retiring: true) {
            guard try self.presentPanel(openingFolder: true).map({ CFEqual($0, panel) }) == true else { throw Refusal("panel_lost") }
            guard let sheet = try self.sheet(on: panel) else { return false }
            guard try self.identifier(sheet) == "GoToWindow" else { throw Refusal("unexpected_panel_sheet") }
            self.go = sheet
            return true
        }
        guard let go else { throw Refusal("folder_sheet_unavailable") }
        let path = try unique(in: children(go), role: kAXTextFieldRole, id: "PathTextField")
        try fill(path, value: file.navigationPath, panel: panel, sheet: go)
        guard CFEqual(path, try unique(in: children(go), role: kAXTextFieldRole, id: "PathTextField")),
              try text(path, kAXValueAttribute)?.utf8.elementsEqual(file.navigationPath.utf8) == true,
              file.unchanged() else { throw Refusal("folder_path_changed") }
        try post(36, panel: panel, sheet: go, field: path)
        returningFromFolder = true
        try await wait("folder_navigation", retiring: true) {
            guard try self.presentPanel().map({ CFEqual($0, panel) }) == true else { throw Refusal("panel_lost") }
            guard let current = try self.sheet(on: panel) else { return self.focused(panel) }
            guard CFEqual(current, go) else { throw Refusal("folder_sheet_replaced") }
            return false
        }
        returningFromFolder = false
        self.go = nil
    }

    private func fill(_ field: AXUIElement, value: String, panel: AXUIElement, sheet: AXUIElement? = nil) throws {
        try authorize(panel, sheet: sheet)
        guard OperationTraceContext.claimDeadlineEffect("alchemy_panel_field", rejectTaskCancellationWithoutContext: true),
              AXHelpers.setAttribute(field, kAXValueAttribute, value as CFString, runtime: runtime.ax),
              try text(field, kAXValueAttribute)?.utf8.elementsEqual(value.utf8) == true else {
            throw Refusal("panel_field_readback_failed")
        }
    }

    private func authorize(_ panel: AXUIElement, sheet: AXUIElement? = nil) throws {
        try Task.checkCancellation()
        guard permitted() else { throw Refusal("panel_target_lost") }
        try check(panel, sheet: sheet)
    }

    private func post(_ code: CGKeyCode, panel: AXUIElement, sheet: AXUIElement? = nil, field: AXUIElement? = nil) throws {
        try authorize(panel, sheet: sheet)
        if let field {
            guard let focus: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedUIElementAttribute, runtime: runtime.ax),
                  CFEqual(focus, field) else { throw Refusal("folder_field_focus_lost") }
        }
        let keys = keyboard ?? MIDITrackExportPanel.Keyboard.withFocus { [self] _, observedPID in
            guard observedPID == pid, !Task.isCancelled, ownsKeyboard(field: field),
                  (try? check(panel, sheet: sheet)) != nil else { return false }
            return true
        }
        guard OperationTraceContext.claimDeadlineEffect("alchemy_panel_navigation", rejectTaskCancellationWithoutContext: true),
              keys.post(code, code == 5 ? [.maskCommand, .maskShift] : []) else {
            throw Refusal("panel_key_refused")
        }
    }

    /// AppKit can present its Open/Save helper as focused. Accept only the
    /// identical focused element projected through this retained Logic host.
    private func ownsKeyboard(field: AXUIElement?) -> Bool {
        guard let windows = runtime.onScreenWindowList(),
              LogicOnScreenWindows.keyboardOwnerIsLogic(windows, logicPID: pid, focusedApplicationPID: nil) == true
        else { return false }
        let focus = FocusedApplicationOwnership.Runtime.production
        guard let active = focus.focusedApplication(), let activePID = focus.elementPID(active) else { return false }
        let hostControl: AXUIElement? = AXHelpers.getAttribute(app, kAXFocusedUIElementAttribute, runtime: runtime.ax)
        if let field {
            guard let hostControl, CFEqual(hostControl, field) else { return false }
        }
        if activePID == pid { return true }
        guard focus.bundleID(activePID) == FocusedApplicationOwnership.panelServiceBundle, let hostControl,
              let serviceControl: AXUIElement = AXHelpers.getAttribute(active, kAXFocusedUIElementAttribute, runtime: runtime.ax),
              CFEqual(hostControl, serviceControl), let renewed = focus.focusedApplication() else { return false }
        return CFEqual(renewed, active) || CFEqual(renewed, app)
    }

    /// Keep one project and one editor throughout. A different panel with
    /// the same title and identifier cannot take over an existing transaction.
    private func presentPanel(openingFolder: Bool = false) throws -> AXUIElement? {
        guard host.matches(runtime.logicProPID()) else { throw Refusal("panel_pid_changed") }
        guard let current = AXLogicProElements.appRoot(runtime: runtime), CFEqual(current, app) else {
            throw Refusal("panel_host_changed")
        }
        let front: Result<AnyObject?, AXHelpers.AXStatusError> =
            AXHelpers.getAttributeResult(app, kAXFrontmostAttribute, runtime: runtime.ax)
        // An audio analysis can leave Logic busy after Open. Only an AX
        // timeout during retirement permits another observation. A negative
        // foreground response still ends the transaction immediately.
        if audio, submitted, case .failure(let error) = front,
           error.raw == AXError.cannotComplete.rawValue { throw Refusal("retiring_panel_element") }
        guard case .success(.some(let frontValue)) = front, CFGetTypeID(frontValue) == CFBooleanGetTypeID(),
              (frontValue as? Bool) == true else { throw Refusal("panel_not_frontmost") }
        let visible = try array(app, kAXWindowsAttribute).filter { try role($0) != kAXHelpTagRole }
        // The folder sheet can appear before Logic withdraws even the first editor.
        // Observe only. Never type or press with a partial set of editors.
        if openingFolder, !peers.isEmpty, let owned, let arrange, let document,
           visible.count > 2, visible.count <= peers.count + 3,
           visible.contains(where: { CFEqual($0, owned) }),
           visible.contains(where: { CFEqual($0, arrange) }),
           visible.allSatisfy({ window in
               CFEqual(window, owned) || CFEqual(window, arrange) || CFEqual(window, editor)
                   || peers.contains { CFEqual(window, $0.window) }
           }), try text(arrange, kAXDocumentAttribute)?.utf8.elementsEqual(document.utf8) == true {
            throw Refusal("retiring_panel_element")
        }
        let windows: [AXUIElement]
        // Go to Folder can withdraw every floating editor. Only the
        // independently retained sheet host and project may remain.
        if let owned, let arrange, visible.count == 2,
           visible.contains(where: { CFEqual($0, owned) }),
           visible.contains(where: { CFEqual($0, arrange) }) {
            if let sheet = try sheet(on: owned), try identifier(sheet) == "GoToWindow" {
                withdrewEditors = true
            }
            windows = visible
        } else {
            if !peers.isEmpty, withdrewEditors, returningFromFolder, go != nil,
               let owned, let arrange, let document,
               visible.contains(where: { CFEqual($0, owned) }),
               visible.contains(where: { CFEqual($0, arrange) }),
               try sheet(on: owned) == nil, focused(owned),
               try text(arrange, kAXDocumentAttribute)?.utf8.elementsEqual(document.utf8) == true {
                withdrewEditors = false
                let editors = visible.filter { !CFEqual($0, owned) && !CFEqual($0, arrange) }
                returningFromFolder = false
                try AlchemyPeer.reconcile(peers, in: editors, target: target, previousTarget: editor,
                                          ax: runtime.ax) { candidate in
                    guard try role(candidate) == kAXWindowRole, try sheet(on: candidate) == nil else { return false }
                    if CFEqual(candidate, editor) { return permitted() }
                    guard rebind?(candidate) == true else { return false }
                    editor = candidate
                    return true
                }
            }
            windows = try AlchemyPeer.withoutPeers(peers, in: visible, target: target, ax: runtime.ax)
        }
        // The panel service may recreate the floating AX window when it
        // dismisses Go to Folder. Require the retained modal and project,
        // an observed navigation, and a newly corroborated instrument slot.
        if returningFromFolder, go != nil, let owned, let arrange, windows.count == 3,
           !windows.contains(where: { CFEqual($0, editor) }),
           windows.contains(where: { CFEqual($0, owned) }),
           windows.contains(where: { CFEqual($0, arrange) }),
           let candidate = windows.first(where: { !CFEqual($0, owned) && !CFEqual($0, arrange) }),
           try sheet(on: owned) == nil, focused(owned) {
            // Rebinding is a single opportunity during this transition. A
            // rejected replacement must not be adopted on a cleanup read.
            returningFromFolder = false
            guard let document, try text(arrange, kAXDocumentAttribute)?.utf8.elementsEqual(document.utf8) == true,
                  try role(candidate) == kAXWindowRole, try sheet(on: candidate) == nil,
                  rebind?(candidate) == true else { throw Refusal("panel_editor_changed") }
            editor = candidate
        }
        let editors = windows.filter { CFEqual($0, editor) }.count
        guard (2...3).contains(windows.count), editors <= 1 else { throw Refusal("unexpected_panel_windows") }
        // Logic 13.0.1 temporarily withdraws the floating instrument window
        // from AXWindows while Go to Folder is attached. Only the retained
        // panel and project may remain. Submission still requires the same
        // editor to reappear after this sheet has gone.
        if editors == 0 {
            if returningFromFolder, let owned, let arrange, windows.count == 2,
               windows.contains(where: { CFEqual($0, owned) }), windows.contains(where: { CFEqual($0, arrange) }),
               try sheet(on: owned) == nil {
                throw Refusal("retiring_panel_element")
            }
            guard let owned, let arrange, windows.count == 2,
                  windows.contains(where: { CFEqual($0, owned) }),
                  windows.contains(where: { CFEqual($0, arrange) }),
                  let attached = try sheet(on: owned), try identifier(attached) == "GoToWindow",
                  go.map({ CFEqual($0, attached) }) ?? true else { throw Refusal("unexpected_panel_windows") }
        }
        let candidates = windows.filter { !CFEqual($0, editor) }
        let projects = try candidates.filter { try text($0, kAXDocumentAttribute)?.isEmpty == false }
        guard projects.count == 1, let window = projects.first,
              let observed = try text(window, kAXDocumentAttribute),
              let url = URL(string: observed), url.isFileURL,
              try sheet(on: window) == nil, try (editors == 0 || sheet(on: editor) == nil) else {
            throw Refusal("panel_project_unavailable")
        }
        if let arrange, let document {
            guard CFEqual(window, arrange), observed.utf8.elementsEqual(document.utf8) else {
                throw Refusal("panel_project_changed")
            }
        } else {
            arrange = window
            document = observed
        }
        guard let other = candidates.first(where: { !CFEqual($0, window) }) else { return nil }
        guard try role(other) == kAXWindowRole,
              try identifier(other) == (saving ? "save-panel" : "open-panel"),
              try text(other, kAXTitleAttribute) == (saving ? "Save Setting as:" : "Open"),
              owned.map({ CFEqual($0, other) }) ?? true else { throw Refusal("unexpected_panel") }
        return other
    }

    private func sheet(on window: AXUIElement) throws -> AXUIElement? {
        let sheets = try children(window).filter { try role($0) == kAXSheetRole }
        guard sheets.count <= 1 else { throw Refusal("ambiguous_panel_sheet") }
        return sheets.first
    }

    private func focused(_ panel: AXUIElement, sheet: AXUIElement? = nil) -> Bool {
        guard let focus: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedWindowAttribute, runtime: runtime.ax)
        else { return false }
        return CFEqual(focus, panel) || sheet.map { CFEqual(focus, $0) } == true
    }

    private func check(_ panel: AXUIElement, sheet expected: AXUIElement? = nil) throws {
        guard let observed = try presentPanel(), CFEqual(observed, panel) else { throw Refusal("panel_lost") }
        let attached = try sheet(on: panel)
        if let expected {
            guard let attached, CFEqual(attached, expected), try identifier(attached) == "GoToWindow" else {
                throw Refusal("folder_sheet_lost")
            }
        } else if attached != nil { throw Refusal("unexpected_panel_sheet") }
        guard focused(panel, sheet: expected) else { throw Refusal("panel_focus_lost") }
    }

    private func button(_ identifier: String, _ panel: AXUIElement) throws -> AXUIElement {
        try unique(in: controls(panel), role: kAXButtonRole, id: identifier)
    }

    private func wait(
        _ stage: String, retiring: Bool = false, cleanup: Bool = false,
        until observe: @MainActor () throws -> Bool
    ) async throws {
        let deadline = ContinuousClock.now.advanced(by: cleanup ? .seconds(2) : .seconds(6))
        for attempt in 0..<(cleanup ? 20 : 60) {
            if !cleanup { try Task.checkCancellation() }
            do {
                if try observe() { return }
            } catch let refusal as Refusal where retiring && refusal.reason == "retiring_panel_element" {
                // AppKit may retire an element during this read. Reacquire
                // observations only, with the same project and panel identity.
            }
            guard ContinuousClock.now < deadline else { break }
            if attempt > 0 && cleanup && Task.isCancelled {
                await Task.detached { try? await Task.sleep(for: .milliseconds(75)) }.value
            } else if cleanup { try? await pause() }
            else { try await pause() }
        }
        throw Refusal("panel_timeout_" + stage)
    }

    private func recover() async -> Bool {
        guard host.matches(runtime.logicProPID()), let panel = owned else { return false }
        do {
            if try presentPanel() == nil { return true }
            if let attached = try sheet(on: panel) {
                guard let go, CFEqual(go, attached) else { return false }
                // AppKit's CloseButton clears the path. Escape dismisses the sheet.
                // Cleanup may run after cancellation, so authorize only this one
                // dismissal against the retained panel, project and focused field.
                let field = try unique(in: children(go), role: kAXTextFieldRole, id: "PathTextField")
                let keys = keyboard ?? MIDITrackExportPanel.Keyboard.withFocus { [self] _, observedPID in
                    observedPID == pid && ownsKeyboard(field: field) && (try? check(panel, sheet: go)) != nil
                }
                try check(panel, sheet: go)
                guard let focus: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedUIElementAttribute, runtime: runtime.ax),
                      CFEqual(focus, field), host.matches(runtime.logicProPID()), keys.post(53, []) else { return false }
                returningFromFolder = true
                try await wait("cancel_folder", retiring: true, cleanup: true) {
                    guard try self.presentPanel().map({ CFEqual($0, panel) }) == true else { throw Refusal("panel_lost") }
                    return try self.sheet(on: panel) == nil && self.focused(panel)
                }
                returningFromFolder = false
                self.go = nil
            }
            let cancel = try button("CancelButton", panel)
            guard flag(cancel, kAXEnabledAttribute), CFEqual(cancel, try button("CancelButton", panel)) else { return false }
            try check(panel)
            guard host.matches(runtime.logicProPID()) else { return false }
            _ = AXHelpers.performAction(cancel, kAXPressAction, runtime: runtime.ax)
            try await wait("cancel_panel", retiring: true, cleanup: true) { try self.presentPanel() == nil }
            return true
        } catch { return false }
    }
}
