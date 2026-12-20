import ApplicationServices
import Foundation

@MainActor
final class AlchemyNative {
    enum Failure: Error { case unavailable(String) }
    private(set) var submitted = false
    private(set) var panelRestored = true
    struct AcquisitionFailure: Error {
        let reason: String
        let uiRestored: Bool
    }
    let slot: AlchemySlot
    let runtime: AXLogicProElements.Runtime
    let pid: pid_t
    let app: AXUIElement
    private(set) var editor: AXUIElement
    let openedEditor: Bool

    private init(slot: AlchemySlot, pid: pid_t, app: AXUIElement,
                 editor: AXUIElement, opened: Bool) {
        self.slot = slot
        runtime = slot.physical.runtime
        self.pid = pid
        self.app = app
        self.editor = editor
        openedEditor = opened
    }

    static func acquire(slot: AlchemySlot, openEditor: Bool = false) async throws -> AlchemyNative {
        let runtime = slot.physical.runtime
        guard AXIsProcessTrusted(), let pid = runtime.logicProPID(),
              let host = runtime.observeHost(pid), host.logicVersion == "13.0.1",
              host.logicBuild == "7801.111.1",
              ProjectScore.foreground(pid, runtime: runtime), slot.isCurrent(),
              let app = AXLogicProElements.appRoot(runtime: runtime),
              let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax),
              let activity = try? AXLogicProElements.observedTransportActivity(in: slot.physical.window, runtime: runtime, checking: {}),
              !activity.isPlaying, !activity.isRecording else { throw Failure.unavailable("instrument_context") }
        let visible = windows.filter { AXHelpers.getRole($0, runtime: runtime.ax) != kAXHelpTagRole }
        guard visible.filter({ CFEqual($0, slot.physical.window) }).count == 1 else { throw Failure.unavailable("project_window") }
        func candidate(_ window: AXUIElement) -> Bool {
            guard AXHelpers.getTitle(window, runtime: runtime.ax) == slot.name,
                  case .success(let children) = AXHelpers.childrenResult(window, runtime: runtime.ax) else { return false }
            return children.filter {
                AXHelpers.getRole($0, runtime: runtime.ax) == kAXStaticTextRole
                    && (AXHelpers.getAttribute($0, kAXValueAttribute, runtime: runtime.ax) as String?) == "Alchemy"
            }.count == 1
        }
        var found = visible.filter(candidate)
        let opened = found.isEmpty
        guard visible.count == (opened ? 1 : 2), found.count <= 1 else { throw Failure.unavailable("other_editor_or_dialog") }
        guard !opened || openEditor else { throw Failure.unavailable("open_editor_required") }
        var pressedOpen = false
        do {
            if opened {
                guard slot.isCurrent(), ProjectScore.foreground(pid, runtime: runtime),
                      OperationTraceContext.claimDeadlineEffect("alchemy_open_editor", rejectTaskCancellationWithoutContext: true) else {
                    throw Failure.unavailable("open_editor_authority")
                }
                _ = AXHelpers.performAction(slot.openButton, kAXPressAction, runtime: runtime.ax)
                pressedOpen = true
                var declinedPreference = false
                for _ in 0..<30 {
                    try Task.checkCancellation()
                    guard slot.isCurrent(), ProjectScore.foreground(pid, runtime: runtime),
                          let current: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax) else {
                        throw Failure.unavailable("editor_acquisition_changed")
                    }
                    // Logic offers to change the global default on every accessibility
                    // open. Decline only this newly presented question, leaving both
                    // the global preference and the suppression checkbox untouched.
                    if !declinedPreference, current.count == 2,
                       let alert = current.first(where: { !CFEqual($0, slot.physical.window) }),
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
                        declinedPreference = true
                        _ = AXHelpers.performAction(button, kAXPressAction, runtime: runtime.ax)
                    }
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
            let source = AlchemyNative(slot: slot, pid: pid, app: app, editor: editor, opened: opened)
            if let focused: AXUIElement = AXHelpers.getAttribute(app, kAXFocusedWindowAttribute, runtime: runtime.ax),
               !CFEqual(focused, editor), slot.isCurrent(), ProjectScore.foreground(pid, runtime: runtime),
               OperationTraceContext.claimDeadlineEffect("alchemy_focus_editor", rejectTaskCancellationWithoutContext: true) {
                _ = AXHelpers.performAction(editor, kAXRaiseAction, runtime: runtime.ax)
                try await Task.sleep(for: .milliseconds(100))
            }
            guard source.holdsTarget() else { throw Failure.unavailable("editor_not_focused") }
            let population = try source.children(editor)
            guard !population.contains(where: { AXHelpers.getRole($0, runtime: runtime.ax) == kAXMenuRole }) else {
                throw Failure.unavailable("preexisting_editor_menu")
            }
            return source
        } catch {
            // Once Open has been pressed, acquisition can be cancelled before
            // the editor is returned. Retire only the uniquely identified editor
            // created by this acquisition, under the original document guard.
            if pressedOpen {
                var restored = false
                if let current: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax) {
                    let owned = current.filter(candidate)
                    if owned.count == 1, let editor = owned.first {
                        let cleanup = AlchemyNative(slot: slot, pid: pid, app: app,
                            editor: editor, opened: true)
                        restored = await cleanup.close()
                    }
                }
                throw AcquisitionFailure(reason: String(describing: error), uiRestored: restored)
            }
            throw error
        }
    }

    func holdsTarget(panel: Bool = false) -> Bool {
        guard !Task.isCancelled, runtime.logicProPID() == pid,
              slot.isCurrent(), (AXHelpers.getAttribute(app, kAXFrontmostAttribute, runtime: runtime.ax) as Bool?) == true,
              panel || ProjectScore.foreground(pid, runtime: runtime),
              let activity = try? AXLogicProElements.observedTransportActivity(in: slot.physical.window, runtime: runtime, checking: {}),
              !activity.isPlaying, !activity.isRecording,
              let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax) else { return false }
        let visible = windows.filter { AXHelpers.getRole($0, runtime: runtime.ax) != kAXHelpTagRole }
        // During the owned Go to Folder sheet, the panel driver separately
        // binds the exact project, sheet and panel. It will never submit the
        // setting until this editor returns and passes the full checks.
        if panel, visible.count == 2, !visible.contains(where: { CFEqual($0, editor) }) {
            return visible.contains { CFEqual($0, slot.physical.window) }
        }
        guard AXHelpers.getTitle(editor, runtime: runtime.ax) == slot.name,
              case .success(let controls) = AXHelpers.childrenResult(editor, runtime: runtime.ax) else { return false }
        guard case .success(let projectChildren) = AXHelpers.childrenResult(slot.physical.window, runtime: runtime.ax),
              (controls + projectChildren).allSatisfy({
                  guard let role = AXHelpers.getRole($0, runtime: runtime.ax) else { return false }
                  return role != kAXSheetRole
              }) else { return false }
        let links = controls.filter {
            AXHelpers.getRole($0, runtime: runtime.ax) == kAXCheckBoxRole
                && AXHelpers.getDescription($0, runtime: runtime.ax) == "link"
        }
        let owners = controls.filter {
            AXHelpers.getRole($0, runtime: runtime.ax) == kAXStaticTextRole
                && (AXHelpers.getAttribute($0, kAXValueAttribute, runtime: runtime.ax) as String?) == slot.name
        }
        guard links.count == 1, owners.count == 1,
              case .success(.some(false)) = AXValueExtractors.extractButtonStateResult(links[0], runtime: runtime.ax) else { return false }
        let labels = controls.filter {
            AXHelpers.getRole($0, runtime: runtime.ax) == kAXStaticTextRole
                && (AXHelpers.getAttribute($0, kAXValueAttribute, runtime: runtime.ax) as String?) == "Alchemy"
        }
        return slot.name != "Alchemy" && labels.count == 1 && (panel || visible.count == 2) && visible.contains { CFEqual($0, editor) }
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
        let button = try settings()
        guard holdsTarget(), try !children(editor).contains(where: { AXHelpers.getRole($0, runtime: ax) == kAXMenuRole }),
              OperationTraceContext.claimDeadlineEffect("alchemy_settings", rejectTaskCancellationWithoutContext: true)
        else { throw Failure.unavailable("settings_context") }
        _ = AXHelpers.performAction(button, kAXPressAction, runtime: ax)
        var owned: AXUIElement?
        defer {
            if let owned, holdsTarget(), (try? children(editor).contains(where: { CFEqual($0, owned) })) == true {
                _ = AXHelpers.performAction(owned, kAXCancelAction, runtime: ax)
            }
        }
        for _ in 0..<24 {
            guard holdsTarget() else { throw Failure.unavailable("menu_context") }
            let menus = try children(editor).filter { AXHelpers.getRole($0, runtime: ax) == kAXMenuRole }
            if menus.count == 1, let menu = menus.first {
                owned = menu
                let selected = try children(menu).filter {
                    AXHelpers.getRole($0, runtime: ax) == kAXMenuItemRole && AXHelpers.getTitle($0, runtime: ax) == title
                }
                guard selected.count == 1, let item = selected.first,
                      (AXHelpers.getAttribute(item, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                      holdsTarget(), OperationTraceContext.claimDeadlineEffect("alchemy_choose", rejectTaskCancellationWithoutContext: true)
                else { throw Failure.unavailable("setting_unavailable") }
                if title == "Initialize Setting" { submitted = true }
                _ = AXHelpers.performAction(item, kAXPressAction, runtime: ax)
                owned = nil
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure.unavailable("menu_timeout")
    }

    func initialize() async throws {
        try await choose("Initialize Setting")
        try await settle()
    }

    private func settle() async throws {
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(80))
            if holdsTarget(), try !children(editor).contains(where: { AXHelpers.getRole($0, runtime: runtime.ax) == kAXMenuRole }) {
                return
            }
        }
        throw Failure.unavailable("post_setting_target_changed")
    }

    func transfer(_ url: URL, saving: Bool) async throws {
        let previousName = try presetName()
        try await choose(saving ? "Save A Copy As…" : "Load…")
        do {
            try await AlchemyPanel.complete(app: app, editor: editor, pid: pid, url: url,
                saving: saving, runtime: runtime, rebind: { candidate in
                    let previous = self.editor
                    self.editor = candidate
                    guard self.holdsTarget(panel: true), (try? self.presetName()) == previousName else {
                        self.editor = previous
                        return false
                    }
                    return true
                }, permitted: { self.holdsTarget(panel: true) })
            if !saving { submitted = true }
        } catch let error as AlchemyPanel.Failure {
            if !saving && error.submitted { submitted = true }
            panelRestored = error.uiRestored
            throw Failure.unavailable(error.reason)
        }
        try await settle()
    }

    func close() async -> Bool {
        guard holdsTarget(), let buttons = try? children(editor).filter({
            AXHelpers.getRole($0, runtime: runtime.ax) == kAXButtonRole
                && AXHelpers.getDescription($0, runtime: runtime.ax) == "close"
        }), buttons.count == 1, OperationTraceContext.claimDeadlineEffect("alchemy_close", rejectTaskCancellationWithoutContext: true)
        else { return false }
        _ = AXHelpers.performAction(buttons[0], kAXPressAction, runtime: runtime.ax)
        for _ in 0..<20 {
            if let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: runtime.ax),
               !windows.contains(where: { CFEqual($0, editor) }), slot.isCurrent() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
