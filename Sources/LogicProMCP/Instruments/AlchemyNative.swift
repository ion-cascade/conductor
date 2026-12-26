import ApplicationServices
import Foundation

@MainActor
final class AlchemyNative {
    enum Failure: Error { case unavailable(String) }
    var submitted = false
    private let settingsMenu = AlchemySettingsMenu()
    var filePanelRestored = true
    private var closeUnconfirmed = false
    // Save A Copy As may return focus to Tracks. Compare the actual
    // windows at the boundaries, including a verified editor rebind.
    enum FocusOwner: Equatable {
        case project, editor, peer(Int)

        @MainActor static func current(app: AXUIElement, editor: AXUIElement?, project: AXUIElement,
                            peers: [AlchemyPeer], ax: AXHelpers.Runtime) -> Self? {
            guard let focused: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedWindowAttribute, runtime: ax)
            else { return nil }
            if let editor, CFEqual(focused, editor) { return .editor }
            if CFEqual(focused, project) { return .project }
            return peers.firstIndex(where: { CFEqual($0.window, focused) }).map(Self.peer)
        }

        @MainActor static func permitsSetting(app: AXUIElement, editor: AXUIElement, project: AXUIElement,
                                              peers: [AlchemyPeer], ax: AXHelpers.Runtime) -> Bool {
            peers.isEmpty || current(app: app, editor: editor, project: project, peers: peers, ax: ax) == .editor
        }

        // Closing a newly opened editor can leave a different peer focused.
        // Compare logical owners so a verified AX rebind remains valid.
        @MainActor static func restoredAfterClose(_ prior: Self?, app: AXUIElement, project: AXUIElement,
                                                   peers: [AlchemyPeer], ax: AXHelpers.Runtime) -> Bool {
            guard let prior, prior != .editor else { return false }
            return current(app: app, editor: nil, project: project, peers: peers, ax: ax) == prior
        }
    }
    private var initialFocus: FocusOwner?
    private var focusBeforeOpen: FocusOwner?

    var originalFocusRestored: Bool {
        guard !openedEditor, let initialFocus else { return false }
        return FocusOwner.current(app: app, editor: editor, project: slot.physical.window,
                                  peers: peers, ax: runtime.ax) == initialFocus
    }

    var controlsRestored = true
    var controlsScrollRestored = true
    var settingPanelsRestored: Bool { settingsMenu.restored && filePanelRestored && !closeUnconfirmed }
    var panelRestored: Bool { controlsRestored && controlsScrollRestored && settingPanelsRestored }
    struct AcquisitionFailure: Error {
        let reason: String
        let uiRestored: Bool
    }
    let slot: AlchemySlot
    let runtime: AXLogicProElements.Runtime
    let identity: LogicHostIdentity
    var pid: pid_t { identity.pid }
    let app: AXUIElement
    private(set) var editor: AXUIElement
    let openedEditor: Bool
    let peers: [AlchemyPeer]

    private init(slot: AlchemySlot, identity: LogicHostIdentity, app: AXUIElement,
                 editor: AXUIElement, opened: Bool, peers: [AlchemyPeer]) {
        self.peers = peers
        self.slot = slot
        runtime = slot.physical.runtime
        self.identity = identity
        self.app = app
        self.editor = editor
        openedEditor = opened
    }

    // AX can fail after dispatch. A matching window appearing later is
    // insufficient evidence that we opened it and may close it on failure.
    static func pressOpen(identity: LogicHostIdentity, currentPID: () -> pid_t?,
                          ready: () -> Bool, press: () -> Bool) throws -> Bool {
        guard identity.matches(currentPID()), ready(), identity.matches(currentPID()),
              OperationTraceContext.claimDeadlineEffect("alchemy_open_editor", rejectTaskCancellationWithoutContext: true)
        else { throw Failure.unavailable("open_editor_authority") }
        return press()
    }

    // Logic can return an AX failure while its newly presented preference
    // alert is blocking Open. Only the verified No path corroborates it.
    static func requireOpenEvidence(acknowledged: Bool, declinedPreference: Bool) throws {
        guard acknowledged || declinedPreference else {
            throw AcquisitionFailure(reason: "editor_open_unconfirmed", uiRestored: false)
        }
    }

    static func acquire(slot: AlchemySlot, identity: LogicHostIdentity, openEditor: Bool = false) async throws -> AlchemyNative {
        let runtime = slot.physical.runtime
        guard slot.name != "Alchemy" else { throw Failure.unavailable("instrument_name_ambiguous") }
        guard AXIsProcessTrusted() else { throw Failure.unavailable("instrument_accessibility") }
        guard let pid = runtime.logicProPID(), identity.matches(pid), let host = runtime.observeHost(pid),
              host.logicVersion == "13.0.1", host.logicBuild == "7801.111.1"
        else { throw Failure.unavailable("instrument_host") }
        guard ProjectScore.foreground(pid, runtime: runtime) else { throw Failure.unavailable("instrument_foreground") }
        guard slot.isCurrent() else { throw Failure.unavailable("instrument_slot_changed") }
        guard let app = AXLogicProElements.appRoot(runtime: runtime),
              let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax)
        else { throw Failure.unavailable("instrument_windows") }
        guard let activity = try? AXLogicProElements.observedTransportActivity(
            in: slot.physical.window, runtime: runtime, checking: {}
        ) else { throw Failure.unavailable("instrument_transport_unobserved") }
        guard !activity.isPlaying, !activity.isRecording else { throw Failure.unavailable("instrument_transport_active") }
        let visible = windows.filter { AXHelpers.getRole($0, runtime: runtime.ax) != kAXHelpTagRole }
        guard visible.filter({ CFEqual($0, slot.physical.window) }).count == 1 else { throw Failure.unavailable("project_window") }
        func candidate(_ window: AXUIElement) -> Bool {
            guard slot.matches(AXHelpers.getTitle(window, runtime: runtime.ax)),
                  case .success(let children) = AXHelpers.childrenResult(window, runtime: runtime.ax) else { return false }
            return children.filter {
                AXHelpers.getRole($0, runtime: runtime.ax) == kAXStaticTextRole
                    && (AXHelpers.getAttribute($0, kAXValueAttribute, runtime: runtime.ax) as String?) == "Alchemy"
            }.count == 1
        }
        var found = visible.filter(candidate)
        let opened = found.isEmpty
        let extras = visible.filter { window in
            !CFEqual(window, slot.physical.window) && !found.contains(where: { CFEqual(window, $0) })
        }
        let peers = try extras.map { try AlchemyPeer($0, excluding: slot.name, ax: runtime.ax) }
        guard Set(peers.map(\.owner)).count == peers.count, found.count <= 1 else { throw Failure.unavailable("other_editor_or_dialog") }
        guard !opened || openEditor else { throw Failure.unavailable("open_editor_required") }
        for peer in peers { peer.captureLayout(ax: runtime.ax) }
        var prior: FocusOwner?
        var pressedOpen = false
        var attemptedOpen = false
        do {
            if opened {
                prior = FocusOwner.current(app: app, editor: nil, project: slot.physical.window, peers: peers, ax: runtime.ax)
                let acknowledged = try pressOpen(identity: identity, currentPID: { runtime.logicProPID() }, ready: {
                    guard slot.isCurrent(), let activity = try? AXLogicProElements.observedTransportActivity(
                        in: slot.physical.window, runtime: runtime, checking: {}
                    ), !activity.isPlaying, !activity.isRecording else { return false }
                    return AlchemyPeer.canOpen(peers, app: app, project: slot.physical.window,
                                               target: slot.name, ax: runtime.ax)
                        && ProjectScore.foreground(pid, runtime: runtime)
                }, press: {
                    attemptedOpen = true
                    return AXHelpers.performAction(slot.openButton, kAXPressAction, runtime: runtime.ax)
                })
                pressedOpen = acknowledged
                var declinedPreference = false
                for _ in 0..<30 {
                    try Task.checkCancellation()
                    guard identity.matches(runtime.logicProPID()), slot.isCurrent(), ProjectScore.foreground(pid, runtime: runtime),
                          let current: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax) else {
                        throw Failure.unavailable("editor_acquisition_changed")
                    }
                    // Logic offers to change the global default on every accessibility
                    // open. Decline only this newly presented question, leaving both
                    // the global preference and the suppression checkbox untouched.
                    let shown = current.filter { AXHelpers.getRole($0, runtime: runtime.ax) != kAXHelpTagRole }
                    let dialogs = try AlchemyPeer.withoutPeers(peers, in: shown, target: slot.name, ax: runtime.ax)
                    if !declinedPreference, dialogs.count == 2,
                       let alert = dialogs.first(where: { !CFEqual($0, slot.physical.window) }),
                       AXHelpers.getDescription(alert, runtime: runtime.ax) == "alert",
                       case .success(let controls) = AXHelpers.childrenResult(alert, runtime: runtime.ax),
                       controls.contains(where: {
                           AXHelpers.getRole($0, runtime: runtime.ax) == kAXStaticTextRole
                            && (AXHelpers.getAttribute($0, kAXValueAttribute, runtime: runtime.ax) as String?)
                            == "Would you like to change the settings for plug-ins to open in Controls view?"
                       }),
                       let checkbox = controls.first(where: { AXHelpers.getRole($0, runtime: runtime.ax) == kAXCheckBoxRole }),
                       case .success(.some(false)) = AXValueExtractors.extractButtonStateResult(checkbox, runtime: runtime.ax),
                       let button = controls.first(where: {
                           AXHelpers.getRole($0, runtime: runtime.ax) == kAXButtonRole
                            && AXHelpers.getTitle($0, runtime: runtime.ax) == "No"
                       }), let focused: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedWindowAttribute, runtime: runtime.ax),
                       CFEqual(focused, alert), slot.isCurrent(), ProjectScore.foreground(pid, runtime: runtime),
                       OperationTraceContext.claimDeadlineEffect("alchemy_keep_editor_preference", rejectTaskCancellationWithoutContext: true) {
                        guard identity.matches(runtime.logicProPID()) else {
                            throw Failure.unavailable("editor_acquisition_changed")
                        }
                        guard AXHelpers.performAction(button, kAXPressAction, runtime: runtime.ax) else {
                            throw AcquisitionFailure(reason: "editor_preference_unconfirmed", uiRestored: false)
                        }
                        declinedPreference = true
                    }
                    try requireOpenEvidence(acknowledged: acknowledged, declinedPreference: declinedPreference)
                    pressedOpen = true
                    found = current.filter(candidate)
                    if found.count == 1 { break }
                    try await Task.sleep(for: .milliseconds(80))
                }
            }
            guard found.count == 1, let editor = found.first,
                  case .success(let children) = AXHelpers.childrenResult(editor, runtime: runtime.ax) else {
                throw Failure.unavailable("editor_unavailable")
            }
            let views = children.filter {
                AXHelpers.getRole($0, runtime: runtime.ax) == "AXMenuButton"
                    && AXHelpers.getDescription($0, runtime: runtime.ax) == "view"
            }
            guard views.count == 1, let view = AXHelpers.getTitle(views[0], runtime: runtime.ax), !view.isEmpty else {
                throw Failure.unavailable("editor_view_unknown")
            }
            let source = AlchemyNative(slot: slot, identity: identity, app: app, editor: editor, opened: opened, peers: peers)
            // A matching title and View menu do not prove ownership. Verify
            // the target, peers and absence of a menu before changing focus.
            source.focusBeforeOpen = prior
            try await source.acquireFocus()
            return source
        } catch {
            // Once Open has been pressed, acquisition can be cancelled before
            // the editor is returned. Retire only the uniquely identified editor
            // created by this acquisition, under the original document guard.
            if identity.exited { throw AcquisitionFailure(reason: "logic_host_exited", uiRestored: false) }
            if attemptedOpen && !pressedOpen {
                throw AcquisitionFailure(reason: "editor_open_unconfirmed", uiRestored: false)
            }
            if pressedOpen {
                var restored = false
                if let current: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax) {
                    let owned = current.filter(candidate)
                    if owned.count == 1, let editor = owned.first {
                        let cleanup = AlchemyNative(slot: slot, identity: identity, app: app,
                            editor: editor, opened: true, peers: peers)
                        cleanup.focusBeforeOpen = prior
                        restored = await cleanup.closeAfterFailedOpen()
                    }
                }
                throw AcquisitionFailure(reason: String(describing: error), uiRestored: restored)
            }
            throw error
        }
    }

    private func acquireFocus() async throws {
        let prior = try await Self.focusEditor(app: app, editor: editor, project: slot.physical.window,
                                   peers: peers, ax: runtime.ax, ready: {
            guard self.holdsTarget(), let population = try? self.children(self.editor) else { return false }
            for child in population {
                guard let role = AXHelpers.getRole(child, runtime: self.runtime.ax) else { return false }
                if role == kAXMenuRole { throw Failure.unavailable("preexisting_editor_menu") }
            }
            return self.identity.matches(self.runtime.logicProPID())
        }, raise: {
            guard self.identity.matches(self.runtime.logicProPID()),
                  OperationTraceContext.claimDeadlineEffect("alchemy_focus_editor", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("editor_not_focused") }
            return AXHelpers.performAction(self.editor, kAXRaiseAction, runtime: self.runtime.ax)
        })
        if initialFocus == nil { initialFocus = prior }
    }

    /// Only transfer focus from the project or a known peer. A failed AX
    /// action can still move focus, so observe the result without retrying.
    @discardableResult
    static func focusEditor(app: AXUIElement, editor: AXUIElement, project: AXUIElement,
                            peers: [AlchemyPeer], ax: AXHelpers.Runtime, ready: () throws -> Bool,
                            raise: () throws -> Bool,
                            pause: () async throws -> Void = { try await Task.sleep(for: .milliseconds(100)) }) async throws -> FocusOwner {
        func focus() -> FocusOwner? {
            FocusOwner.current(app: app, editor: editor, project: project, peers: peers, ax: ax)
        }
        guard let initial = focus(), try ready(), focus() == initial else {
            throw Failure.unavailable("editor_not_focused")
        }
        if initial == .editor { return initial }
        _ = try raise()
        try await pause()
        guard try ready(), focus() == .editor else { throw Failure.unavailable("editor_not_focused") }
        return initial
    }

    func holdsTarget(panel: Bool = false) -> Bool {
        guard !Task.isCancelled, identity.matches(runtime.logicProPID()), slot.isCurrent() else { return false }
        return holdsEditor(panel: panel)
    }

    /// Only for passive reads between full slot checks. No UI effect may
    /// rely on the editor and document alone, including a scroll reveal.
    func canInspectVisiblePage() -> Bool {
        guard !Task.isCancelled, identity.matches(runtime.logicProPID()),
              slot.physical.currentWindowAndDocumentMatch() else { return false }
        return holdsEditor(panel: false)
    }

    private func holdsEditor(panel: Bool) -> Bool {
        guard (AXHelpers.getAttribute(app, kAXFrontmostAttribute, runtime: runtime.ax) as Bool?) == true,
              panel || ProjectScore.foreground(pid, runtime: runtime),
              let activity = try? AXLogicProElements.observedTransportActivity(in: slot.physical.window, runtime: runtime, checking: {}),
              !activity.isPlaying, !activity.isRecording,
              let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax) else { return false }
        let shown = windows.filter { AXHelpers.getRole($0, runtime: runtime.ax) != kAXHelpTagRole }
        // During the owned Go to Folder sheet, the panel driver separately
        // binds the exact project, sheet and panel. It will never submit the
        // setting until this editor returns and passes the full checks.
        if panel, shown.count == 2, !shown.contains(where: { CFEqual($0, editor) }) {
            return shown.contains { CFEqual($0, slot.physical.window) }
        }
        guard let visible = try? AlchemyPeer.withoutPeers(peers, in: shown, target: slot.name, ax: runtime.ax)
        else { return false }
        guard slot.matches(AXHelpers.getTitle(editor, runtime: runtime.ax)),
              case .success(let controls) = AXHelpers.childrenResult(editor, runtime: runtime.ax) else { return false }
        guard case .success(let projectChildren) = AXHelpers.childrenResult(slot.physical.window, runtime: runtime.ax),
              projectChildren.allSatisfy({
                  guard let role = AXHelpers.getRole($0, runtime: runtime.ax) else { return false }
                  return role != kAXSheetRole
              }),
              AlchemyPeer.identifiesEditor(controls, owner: slot.name, allowSettingsMenu: true, ax: runtime.ax)
        else { return false }
        return (panel || visible.count == 2) && visible.contains { CFEqual($0, editor) }
            && visible.contains { CFEqual($0, slot.physical.window) }
    }

    func children(_ node: AXUIElement) throws -> [AXUIElement] {
        switch AXHelpers.childrenResult(node, runtime: runtime.ax) {
        case .success(let values): return values
        case .failure(let error) where error.isDefinitiveAbsence: return []
        case .failure: throw Failure.unavailable("native_children_unreadable")
        }
    }

    private func settings() throws -> AXUIElement {
        let buttons = try children(editor).filter {
            AXHelpers.getRole($0, runtime: runtime.ax) == kAXPopUpButtonRole
                && (AXHelpers.getAttribute($0, kAXHelpAttribute, runtime: runtime.ax) as String?)?.isEmpty != false
        }
        guard buttons.count == 1 else { throw Failure.unavailable("settings_button") }
        return buttons[0]
    }

    func presetName() throws -> String {
        guard let name: String = AXHelpers.getAttribute(try settings(), kAXValueAttribute, runtime: runtime.ax),
              !name.isEmpty else { throw Failure.unavailable("setting_name") }
        return name
    }

    private func choose(_ title: String) async throws {
        let ax = runtime.ax
        // A completed panel can leave a peer active. Window membership
        // alone does not establish which instrument Logic will export.
        if !peers.isEmpty { try await acquireFocus() }
        func ownsMenu() -> Bool {
            FocusOwner.permitsSetting(app: app, editor: editor, project: slot.physical.window, peers: peers, ax: ax)
        }
        let button = try settings()
        guard holdsTarget(), ownsMenu(), try settingsMenu.visible(in: editor, ax: ax) == nil,
              OperationTraceContext.claimDeadlineEffect("alchemy_settings", rejectTaskCancellationWithoutContext: true)
        else { throw Failure.unavailable("settings_context") }
        settingsMenu.begin()
        _ = AXHelpers.performAction(button, kAXPressAction, runtime: ax)
        for _ in 0..<24 {
            guard holdsTarget() else { throw Failure.unavailable("menu_context") }
            if let menu = try settingsMenu.visible(in: editor, ax: ax) {
                settingsMenu.retain(menu)
                let selected = try children(menu).filter {
                    AXHelpers.getRole($0, runtime: ax) == kAXMenuItemRole && AXHelpers.getTitle($0, runtime: ax) == title
                }
                guard selected.count == 1, let item = selected.first,
                      (AXHelpers.getAttribute(item, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                      holdsTarget(), let current = try settingsMenu.visible(in: editor, ax: ax), CFEqual(current, menu), ownsMenu(),
                      OperationTraceContext.claimDeadlineEffect("alchemy_choose", rejectTaskCancellationWithoutContext: true)
                else { throw Failure.unavailable("setting_unavailable") }
                if title == "Initialize Setting" { submitted = true }
                _ = AXHelpers.performAction(item, kAXPressAction, runtime: ax)
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure.unavailable("menu_timeout")
    }

    /// The menu may stay in the editor's AX tree until its file panel retires.
    /// Neither pressing the menu item nor closing a panel proves its dismissal.
    private func performSetting(_ title: String, action: @MainActor () async throws -> Void) async throws {
        do {
            try await choose(title)
            try await action()
            for _ in 0..<30 {
                try await Task.sleep(for: .milliseconds(80))
                if holdsTarget(), try settingsMenu.confirmDismissal(in: editor, ax: runtime.ax) { return }
            }
            throw Failure.unavailable("post_setting_target_changed")
        } catch {
            await settingsMenu.recover(in: editor, app: app, ax: runtime.ax, permitted: { self.holdsTarget() })
            throw error
        }
    }

    func initialize() async throws {
        // Initializing in Controls clears Lbl1Ato...Lbl8Ato on Logic 13.0.1.
        // Use the native graphical reset and keep one exact baseline.
        let initial = try measuredLayout()
        guard initial.title == "Controls" else {
            try await performSetting("Initialize Setting") {}
            return
        }
        controlsRestored = false
        do {
            try await switchView(from: "Controls", to: "Editor")
            let zoom = try viewTitle()
            guard Self.editorZoomTitles.contains(zoom) else { throw Failure.unavailable("initialize_view") }
            try await performSetting("Initialize Setting") {}
            try await switchView(from: zoom, to: "Controls")
            controlsRestored = restoreControlsWidth(initial, setting: "Manual")
        } catch {
            if holdsTarget(), let current = try? viewTitle() {
                if Self.editorZoomTitles.contains(current), settingsMenu.restored {
                    try? await switchView(from: current, to: "Controls")
                }
                controlsRestored = holdsTarget() && (try? measuredLayout()) == initial
            }
            throw error
        }
    }

    func rebindControls(_ candidate: AXUIElement) -> Bool {
        let previous = editor
        editor = candidate
        guard holdsTarget(panel: true), (try? presetName()) == "Manual",
              (try? viewTitle()) == "Controls" else {
            editor = previous
            return false
        }
        return true
    }

    func transfer(_ file: AlchemyPanelFile, installed: AlchemyInstalledPreset? = nil,
                  selected: AlchemyLibrary.Preset? = nil, checkMedia: @MainActor () -> Bool = { true }) async throws {
        let saving = file.saving
        let previousName = try presetName()
        try await performSetting(saving ? "Save A Copy As…" : "Load…") {
            filePanelRestored = false
            do {
                try await AlchemyPanel.complete(app: app, editor: editor, host: identity, url: file.url,
                    saving: saving, runtime: runtime, peers: peers, target: slot.name, rebind: { candidate in
                        let previous = self.editor
                        self.editor = candidate
                        guard self.holdsTarget(panel: true), let name = try? self.presetName(),
                              name.utf8.elementsEqual(previousName.utf8) else {
                            self.editor = previous
                            return false
                        }
                        return true
                    }, prepared: file, selectedPreset: installed?.preset ?? selected,
                    mediaUnchanged: { (installed?.mediaUnchanged() ?? true) && checkMedia() },
                    permitted: { self.holdsTarget(panel: true) })
                filePanelRestored = true
                if !saving { submitted = true }
            } catch let error as AlchemyPanel.Failure {
                if !saving && error.submitted { submitted = true }
                filePanelRestored = error.uiRestored
                throw Failure.unavailable(error.reason)
            }
        }
    }

    func confirmedClosed() -> Bool {
        guard let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax),
              let remaining = try? AlchemyPeer.withoutPeers(peers, in: windows, target: slot.name, ax: runtime.ax)
        else { return false }
        let visible = remaining.filter { AXHelpers.getRole($0, runtime: runtime.ax) != kAXHelpTagRole }
        return visible.count == 1 && CFEqual(visible[0], slot.physical.window)
            && ProjectScore.foreground(pid, runtime: runtime) && slot.isCurrent()
    }

    func closeAfterFailedOpen() async -> Bool {
        guard openedEditor, await close() else { return false }
        guard peers.allSatisfy({ $0.layoutRestored(ax: runtime.ax) }), confirmedClosed() else { return false }
        return FocusOwner.restoredAfterClose(focusBeforeOpen, app: app, project: slot.physical.window,
                                             peers: peers, ax: runtime.ax)
    }

    func close() async -> Bool {
        guard holdsTarget(), let buttons = try? children(editor).filter({
            AXHelpers.getRole($0, runtime: runtime.ax) == kAXButtonRole
                && AXHelpers.getDescription($0, runtime: runtime.ax) == "close"
        }), buttons.count == 1, OperationTraceContext.claimDeadlineEffect("alchemy_close", rejectTaskCancellationWithoutContext: true)
        else { return false }
        closeUnconfirmed = true
        _ = AXHelpers.performAction(buttons[0], kAXPressAction, runtime: runtime.ax)
        for _ in 0..<20 {
            guard identity.matches(runtime.logicProPID()) else { return false }
            if confirmedClosed() {
                closeUnconfirmed = false
                return true
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}

/// A menu opened by this request is outstanding from the first press until a
/// complete editor census shows it has gone. An unreadable role is not absence.
@MainActor
final class AlchemySettingsMenu {
    private(set) var restored = true
    private var owned: AXUIElement?

    func begin() {
        restored = false
        owned = nil
    }

    func retain(_ menu: AXUIElement) {
        owned = menu
    }

    func visible(in editor: AXUIElement, ax: AXHelpers.Runtime) throws -> AXUIElement? {
        guard case .success(let children) = AXHelpers.childrenResult(editor, runtime: ax),
              !children.isEmpty else { throw AlchemyNative.Failure.unavailable("menu_census_unreadable") }
        var menu: AXUIElement?
        for child in children {
            guard let role = AXHelpers.getRole(child, runtime: ax) else {
                throw AlchemyNative.Failure.unavailable("menu_role_unreadable")
            }
            if role == kAXMenuRole {
                guard menu == nil else { throw AlchemyNative.Failure.unavailable("menu_ambiguous") }
                menu = child
            }
        }
        return menu
    }

    func confirmDismissal(in editor: AXUIElement, ax: AXHelpers.Runtime) throws -> Bool {
        guard owned != nil, try visible(in: editor, ax: ax) == nil else { return false }
        owned = nil
        restored = true
        return true
    }

    func recover(in editor: AXUIElement, app: AXUIElement, ax: AXHelpers.Runtime,
                 pause: @MainActor () async -> Void = { try? await Task.sleep(for: .milliseconds(50)) },
                 permitted: @MainActor () -> Bool) async {
        guard let owned, permitted() else { return }
        do {
            if try confirmDismissal(in: editor, ax: ax) { return }
            guard let current = try visible(in: editor, ax: ax), CFEqual(current, owned),
                  permitted(), let focus: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedWindowAttribute, runtime: ax),
                  CFEqual(focus, editor) else { return }
            _ = AXHelpers.performAction(owned, kAXCancelAction, runtime: ax)
            for _ in 0..<8 {
                guard permitted() else { return }
                if try confirmDismissal(in: editor, ax: ax) { return }
                await pause()
            }
        } catch {
            // Preserve the initiating error. Restoration remains unconfirmed.
        }
    }
}
