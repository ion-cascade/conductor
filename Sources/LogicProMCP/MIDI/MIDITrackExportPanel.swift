@preconcurrency import ApplicationServices
import Foundation
import CoreGraphics

/// Whole-project MIDI route. It changes neither region selection nor Cycle.
/// The caller owns acquisition and supplies the original project window.
@MainActor
final class MIDITrackExportPanel {
    struct Keyboard {
        var post: @MainActor (CGKeyCode, CGEventFlags) -> Bool

        static let production = withFocus { keys, pid in
            keys.isLogicFrontmost() && keys.focusedApplicationPID() == pid
        }

        static func withFocus(_ focus: @escaping @MainActor (CGEventChannel.Runtime, pid_t) -> Bool) -> Self {
            Keyboard(post: { key, flags in
                let keys = CGEventChannel.Runtime.production
                guard keys.canPostEvents(), let pid = keys.logicProPID(), focus(keys, pid) else { return false }
                if key == 5 {
                    // No input-source selection. Refuse an unverified command key
                    // map; the subsequent GoToWindow observation proves delivery.
                    guard Keyboard.goToFolderKeyIsMapped(using: keys) else { return false }
                }
                // This AppKit Save-panel route did not receive postToPid even
                // when that API returned true. Use the foreground event route only
                // after the caller checks the exact owned panel's keyboard focus.
                guard let source = CGEventSource(stateID: .hidSystemState) else { return false }
                var events: [CGEvent] = []
                for spec in CGEventChannel.keyEventSequence(keyCode: key, flags: flags) {
                    let event: CGEvent?
                    switch spec.kind {
                    case .keyDown, .keyUp:
                        event = CGEvent(keyboardEventSource: source, virtualKey: spec.keyCode, keyDown: spec.kind == .keyDown)
                    case .flagsChanged:
                        event = CGEvent(source: source); event?.type = .flagsChanged
                    }
                    guard let event else { return false }
                    event.flags = spec.flags; events.append(event)
                }
                guard focus(keys, pid) else { return false }
                if key == 5 && !Keyboard.goToFolderKeyIsMapped(using: keys) { return false }
                for event in events { event.post(tap: .cghidEventTap) }
                return true
            })
        }

        static func goToFolderKeyIsMapped(using keys: CGEventChannel.Runtime) -> Bool {
            guard let layout = keys.asciiCapableLayoutID(), keys.layoutIsEnabled(layout) else { return false }
            return keys.layoutLetter(layout, 5) == "g"
        }
    }

    enum Failure: Error, Equatable {
        case unavailable(String)
        case recovered(String)
    }

    private struct AttributeReadError: Error {
        let attribute: String
        let status: Int32
    }

    private let window: AXUIElement
    private let document: String
    private let runtime: AXLogicProElements.Runtime
    private let keyboard: Keyboard
    private let permittingAction: @MainActor () -> Bool
    private let sleep: @MainActor (UInt64) async throws -> Void
    private var started = false
    private var ownedGoToSheet: AXUIElement?

    init(window: AXUIElement, document: String, runtime: AXLogicProElements.Runtime = .production,
         keyboard: Keyboard = .production, permittingAction: @escaping @MainActor () -> Bool,
         sleep: @escaping @MainActor (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) }) {
        self.window = window; self.document = document; self.runtime = runtime
        self.keyboard = keyboard; self.permittingAction = permittingAction; self.sleep = sleep
    }

    func exportAll(to destination: URL) async throws {
        guard !started else { throw Failure.unavailable("export_already_attempted") }
        started = true
        guard destination.isFileURL, destination.pathExtension == "mid",
              ExportTemporaryFiles.isManagedTemporaryExportFile(destination.path),
              !FileManager.default.fileExists(atPath: destination.path) else {
            throw Failure.unavailable("destination_not_new_managed_temporary_file")
        }
        let app = try currentApp()
        guard try mainWindow(in: app).map({ CFEqual($0, window) }) == true else {
            throw Failure.unavailable("original_window_not_main")
        }
        guard AXLogicProElements.dialogPresenceReason(runtime: runtime) == .noBlockingWindow else {
            throw Failure.unavailable("preexisting_dialog_or_unreadable_modal_state")
        }
        let originalWindows = try windows(app)
        var ownedPanel: AXUIElement?
        var stage = "open_save_panel"
        do {
            guard let bar: AXUIElement = AXHelpers.getAttribute(app, "AXMenuBar", runtime: runtime.ax) else {
                throw Failure.unavailable("menu_bar_unavailable")
            }
            let file = try label(AXLocalePolicy.fileMenuBar, role: kAXMenuBarItemRole as String, in: bar)
            try act(file, action: kAXPressAction as String)
            let export = try label(AXLocalePolicy.exportMenuItem, role: kAXMenuItemRole as String, in: file)
            try act(export, action: kAXPressAction as String)
            let leaf = try label(AXLocalePolicy.allMIDITracksAsMIDIFileMenuItem, role: kAXMenuItemRole as String, in: export)
            try act(leaf, action: kAXPickAction as String)
            let panel = try await wait("save_panel") {
                let candidates = try self.windows(app).filter { candidate in
                    !originalWindows.contains(where: { CFEqual($0, candidate) })
                }
                guard candidates.count <= 1 else { throw Failure.unavailable("ambiguous_new_windows") }
                guard let panel = candidates.first else { return nil }
                guard AXHelpers.getIdentifier(panel, runtime: self.runtime.ax) == "save-panel",
                      AXHelpers.getRole(panel, runtime: self.runtime.ax) == kAXWindowRole as String else {
                    throw Failure.unavailable("unexpected_new_window")
                }
                return panel
            }
            ownedPanel = panel
            try await saveOpenedPanel(panel, to: destination, stage: &stage)
            // Panel disappearance is not artifact evidence. The shared file
            // flow separately opens, validates and binds the resulting SMF.
        } catch {
            let panelClosed: Bool
            if let panel = ownedPanel {
                panelClosed = await recoverOwnedPanel(panel, app: app, originalWindows: originalWindows)
            } else {
                panelClosed = false
            }
            if let read = error as? AttributeReadError {
                throw Failure.unavailable("\(stage):panel_attribute_unreadable:\(read.attribute):\(read.status)")
            }
            if case Failure.unavailable(let detail) = error {
                let reason = "\(stage):\(detail)"
                if panelClosed && (stage == "directory_navigation" || stage == "destination_selection") {
                    throw Failure.recovered(reason)
                }
                throw Failure.unavailable(reason)
            }
            throw error
        }
    }

    /// Complete an already acquired AppKit Save panel under the same project custody.
    /// The producer owns the operation that acquired the panel and the file evidence.
    func saveOpenedPanel(
        _ panel: AXUIElement, to destination: URL, stage: inout String,
        beforeCommit: @escaping @MainActor () throws -> Void = {}
    ) async throws {
        try await saveOpenedPanel(panel, to: destination, stage: &stage,
                                  afterCommit: {}, beforeCommit: beforeCommit)
    }

    func saveOpenedPanel(
        _ panel: AXUIElement, to destination: URL, stage: inout String,
        afterCommit: @MainActor () async throws -> Void,
        beforeCommit: @escaping @MainActor () throws -> Void
    ) async throws {
        let app = try currentApp()
        stage = "save_panel_ready"
        try assertOwned(panel, app: app)
        guard try attachedSheet(on: panel) == nil else {
            throw Failure.unavailable("unexpected_sheet")
        }
        try assertKeyboardFocus(panel, app: app)
        guard keyboard.post(5, [.maskCommand, .maskShift]) else { throw Failure.unavailable("go_to_folder_key_refused") }
        stage = "go_to_folder"
        ownedGoToSheet = nil
        let go = try await wait("go_to_folder", observeBeforeCustodyCheck: true) {
            guard let sheet = try self.attachedSheet(on: panel) else { return nil }
            guard try self.string(kAXIdentifierAttribute as String, of: sheet) == "GoToWindow" else {
                throw Failure.unavailable("unexpected_sheet")
            }
            // Capture the first attached sheet on the previously empty panel before
            // checking custody. Cleanup must still prove focus and this exact identity.
            self.ownedGoToSheet = sheet
            return sheet
        }
        try assertOwned(panel, app: app)
        let path = try required(identifier: "PathTextField", role: kAXTextFieldRole as String, in: go)
        let directory = destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        try setValue(directory.hasSuffix("/") ? directory : directory + "/", on: path)
        guard try attachedSheet(on: panel).map({ CFEqual($0, go) }) == true else {
            throw Failure.unavailable("owned_go_to_folder_lost")
        }
        try assertKeyboardFocus(panel, app: app, sheet: go)
        guard keyboard.post(36, []) else { throw Failure.unavailable("go_to_folder_return_refused") }
        stage = "directory_navigation"
        _ = try await wait("directory_navigation", allowingRetiringElement: true) {
            try self.assertOwned(panel, app: app)
            return try self.ownedSheetIsGone(go, on: panel) ? panel : nil
        }
        try assertOwned(panel, app: app)
        stage = "destination_selection"
        // GoToWindow retirement and ColumnView selection are separate AppKit
        // transitions. Wait read-only for positive destination evidence; never
        // repeat Return or Save, and keep the original panel custody checks.
        _ = try await wait("destination_selection", allowingRetiringElement: true) {
            try self.assertOwned(panel, app: app)
            return try self.directorySelected(directory, in: panel) ? panel : nil
        }
        let name = try required(identifier: "saveAsNameTextField", role: kAXTextFieldRole as String, in: panel)
        try setValue(destination.lastPathComponent, on: name)
        stage = "save"
        // Repeat the scope and folder checks after the final field write.
        try assertOwned(panel, app: app)
        guard try directorySelected(directory, in: panel),
              !FileManager.default.fileExists(atPath: destination.path) else { throw Failure.unavailable("destination_changed") }
        let save = try required(identifier: "OKButton", role: kAXButtonRole as String, in: panel)
        try assertOwned(panel, app: app)
        try act(save, action: kAXPressAction as String, panel: panel, app: app, beforeAction: {
            // The Save capability read can outlive the earlier folder and
            // filename proof. Renew the exact controls and destination
            // after that read, not just the enclosing panel's identity.
            guard let currentName = try self.unique(identifier: "saveAsNameTextField", role: kAXTextFieldRole as String, in: panel),
                  let currentSave = try self.unique(identifier: "OKButton", role: kAXButtonRole as String, in: panel),
                  CFEqual(currentName, name), CFEqual(currentSave, save),
                  try self.directorySelected(directory, in: panel),
                  try self.string(kAXValueAttribute as String, of: currentName)?.utf8.elementsEqual(destination.lastPathComponent.utf8) == true,
                  !FileManager.default.fileExists(atPath: destination.path) else {
                throw Failure.unavailable("destination_changed")
            }
            try self.assertOwned(panel, app: app)
            try beforeCommit()
        })
        stage = "save_panel_closed"
        // A producer may observe its output while Logic owns the
        // progress window. Do not send input during this transition.
        // Require full custody again before accepting panel closure.
        try await afterCommit()
        _ = try await wait("save_panel_closed") {
            let current = try self.windows(app)
            return current.contains(where: { CFEqual($0, panel) }) ? nil : self.window
        }
        _ = try currentApp()
    }

    /// AppKit attaches modal sheets directly to the Save window. Reading
    /// its sheet state should never walk the file browser or sidebar.
    private func panelChildren(_ panel: AXUIElement) throws -> [AXUIElement] {
        guard case .success(let children) = AXHelpers.childrenResult(panel, runtime: runtime.ax) else {
            throw Failure.unavailable("save_panel_children_unreadable")
        }
        return children
    }

    private func attachedSheet(on panel: AXUIElement) throws -> AXUIElement? {
        let sheets = try panelChildren(panel).filter { try string(kAXRoleAttribute as String, of: $0) == kAXSheetRole as String }
        guard sheets.count <= 1 else { throw Failure.unavailable("ambiguous_save_panel_sheets") }
        return sheets.first
    }

    private func ownedSheetIsGone(_ sheet: AXUIElement, on panel: AXUIElement) throws -> Bool {
        guard let current = try attachedSheet(on: panel) else { return true }
        guard CFEqual(current, sheet),
              try string(kAXIdentifierAttribute as String, of: current) == "GoToWindow" else {
            throw Failure.unavailable("unexpected_sheet")
        }
        return false
    }

    func recoverOwnedPanel(
        _ panel: AXUIElement, app: AXUIElement, originalWindows: [AXUIElement]
    ) async -> Bool {
        func onlyOwnedWindowWasAdded() throws -> Bool {
            let current = try windows(app)
            return current.count == originalWindows.count + 1 &&
                originalWindows.allSatisfy { original in current.contains { CFEqual($0, original) } } &&
                current.contains { CFEqual($0, panel) }
        }
        func ownCancelButton() throws -> AXUIElement? {
            let candidates = try descendants(panel, controlsOnly: true).filter {
                try string(kAXRoleAttribute as String, of: $0) == kAXButtonRole as String &&
                    string(kAXIdentifierAttribute as String, of: $0) == "CancelButton"
            }
            return candidates.count == 1 ? candidates[0] : nil
        }
        do {
            try assertOwned(panel, app: app)
            guard try onlyOwnedWindowWasAdded() else { return false }
            if let sheet = try attachedSheet(on: panel) {
                guard let ownedGoToSheet, CFEqual(sheet, ownedGoToSheet),
                      try string(kAXIdentifierAttribute as String, of: sheet) == "GoToWindow" else { return false }
                try assertKeyboardFocus(panel, app: app, sheet: sheet)
                guard try onlyOwnedWindowWasAdded(),
                      try attachedSheet(on: panel).map({ CFEqual($0, sheet) }) == true,
                      keyboard.post(53, []) else { return false }
                _ = try await wait("cancel_go_to_folder", allowingRetiringElement: true) {
                    try self.assertOwned(panel, app: app)
                    guard try onlyOwnedWindowWasAdded() else { throw Failure.unavailable("unexpected_new_window") }
                    return try self.ownedSheetIsGone(sheet, on: panel) ? panel : nil
                }
            }
            guard let cancel = try ownCancelButton() else { return false }
            try act(cancel, action: kAXPressAction as String, panel: panel, app: app) {
                guard try onlyOwnedWindowWasAdded(), try self.attachedSheet(on: panel) == nil,
                      try ownCancelButton().map({ CFEqual($0, cancel) }) == true else {
                    throw Failure.unavailable("save_panel_cleanup_scope_changed")
                }
                try self.assertKeyboardFocus(panel, app: app)
            }
            _ = try await wait("cancel_save_panel") {
                let current = try self.windows(app)
                if current.contains(where: { CFEqual($0, panel) }) { return nil }
                guard current.count == originalWindows.count,
                      originalWindows.allSatisfy({ original in current.contains { CFEqual($0, original) } }) else {
                    throw Failure.unavailable("save_panel_cleanup_scope_changed")
                }
                return self.window
            }
            return AXLogicProElements.dialogPresenceReason(runtime: runtime) == .noBlockingWindow
        } catch {
            return false
        }
    }

    private func currentApp() throws -> AXUIElement {
        func lost(_ stage: String) throws -> Never {
            Log.debug("Save panel project custody: \(stage)", subsystem: "midi")
            throw Failure.unavailable("project_custody_lost")
        }
        guard permittingAction() else { try lost("caller_before_read") }
        guard let app = AXLogicProElements.appRoot(runtime: runtime) else { try lost("application_unavailable") }
        guard try windows(app).filter({ CFEqual($0, window) }).count == 1 else { try lost("original_window_unavailable") }
        guard case .success(.some(let current)) = AXLogicProElements.projectPickerDocumentRead(window, runtime: runtime) else {
            try lost("original_document_unreadable")
        }
        guard document.utf8.elementsEqual(current.utf8) else { try lost("original_document_changed") }
        guard permittingAction() else { try lost("caller_after_read") }
        return app
    }

    private func assertOwned(_ panel: AXUIElement, app: AXUIElement) throws {
        try Task.checkCancellation()
        guard CFEqual(try currentApp(), app),
              try windows(app).filter({ CFEqual($0, panel) }).count == 1,
              try string(kAXIdentifierAttribute as String, of: panel) == "save-panel",
              try mainWindow(in: app).map({ CFEqual($0, window) || CFEqual($0, panel) }) == true else {
            throw Failure.unavailable("owned_save_panel_lost")
        }
    }

    private func assertKeyboardFocus(_ panel: AXUIElement, app: AXUIElement, sheet: AXUIElement? = nil) throws {
        let raw: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(app, kAXFocusedWindowAttribute as String, runtime: runtime.ax)
        guard case .success(.some(let value)) = raw, CFGetTypeID(value) == AXUIElementGetTypeID(),
              CFEqual(value, panel) || sheet.map({ CFEqual(value, $0) }) == true else {
            throw Failure.unavailable("owned_save_panel_not_keyboard_focused")
        }
        try assertOwned(panel, app: app)
    }

    private func windows(_ app: AXUIElement) throws -> [AXUIElement] {
        guard case .success(.elements(let values)) = AXHelpers.getAXUIElementArrayRead(app, kAXWindowsAttribute as String, runtime: runtime.ax) else {
            throw Failure.unavailable("windows_unreadable")
        }
        return values
    }

    private func label(_ labels: AXLocalePolicy.LabelSet, role: String, in root: AXUIElement) throws -> AXUIElement {
        // The bar owns its items directly; an item owns its menu, then that
        // menu's immediate items. Traversing unrelated submenus can fail on
        // lazy AppKit branches and must not widen this exact command path.
        let depth = role == kAXMenuBarItemRole as String ? 1 : 2
        let observed = AXLocalePolicy.censusDescendantResult(of: root, role: role,
                matching: labels, mode: .exactStrict, maxDepth: depth, runtime: runtime.ax)
        switch observed {
        case .success(let census) where census.candidates == 1:
            if let element = census.element { return element }
        case .success(let census):
            Log.debug("MIDI menu label \(labels.canonical) role \(role): \(census.candidates) candidates", subsystem: "midi")
        case .failure(let error):
            Log.debug("MIDI menu label \(labels.canonical) role \(role): read failure \(error)", subsystem: "midi")
        }
        throw Failure.unavailable("menu_label_unavailable_or_ambiguous")
    }

    private func descendants(
        _ root: AXUIElement, stopAtLists: Bool = false, skipBrowserContents: Bool = true, controlsOnly: Bool = false
    ) throws -> [AXUIElement] {
        var nodes: [AXUIElement] = []
        var seen: [CFHashCode: [AXUIElement]] = [:]
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        func visit(_ element: AXUIElement, depth: Int) throws {
            try Task.checkCancellation()
            guard depth < 24, nodes.count < 10_000, ContinuousClock.now < deadline else {
                throw Failure.unavailable("panel_tree_limit:\(nodes.count):\(depth)")
            }
            if !CFEqual(element, root) {
                let role = try string(kAXRoleAttribute as String, of: element)
                if stopAtLists && role == kAXListRole as String { return }
                if controlsOnly && [kAXBrowserRole, kAXScrollAreaRole, kAXOutlineRole,
                                    kAXListRole, kAXTableRole].contains(where: { $0 as String == role }) { return }
                if skipBrowserContents && role == kAXBrowserRole as String,
                   try string(kAXIdentifierAttribute as String, of: element) == "ColumnView" { return }
            }
            let children: [AXUIElement]
            switch AXHelpers.childrenResult(element, runtime: runtime.ax) {
            case .success(let values): children = values
            case .failure(let error) where error.isDefinitiveAbsence: children = []
            case .failure(let error) where error.raw == AXError.invalidUIElement.rawValue:
                throw AttributeReadError(attribute: kAXChildrenAttribute, status: error.raw)
            case .failure(let error): throw Failure.unavailable("panel_tree_unreadable:\(error.raw)")
            }
            for child in children {
                let hash = CFHash(child)
                guard !(seen[hash] ?? []).contains(where: { CFEqual($0, child) }) else { throw Failure.unavailable("panel_tree_repeated_object") }
                seen[hash, default: []].append(child)
                nodes.append(child); try visit(child, depth: depth + 1)
            }
        }
        try visit(root, depth: 0)
        return nodes
    }

    private func unique(identifier: String, role: String, in root: AXUIElement, optional: Bool = false) throws -> AXUIElement? {
        let matches = try descendants(root).filter {
            try string(kAXRoleAttribute as String, of: $0) == role && string(kAXIdentifierAttribute as String, of: $0) == identifier
        }
        guard matches.count <= 1, optional || matches.count == 1 else { throw Failure.unavailable("panel_control_unavailable_or_ambiguous:\(identifier)") }
        return matches.first
    }

    private func required(identifier: String, role: String, in root: AXUIElement) throws -> AXUIElement {
        guard let result = try unique(identifier: identifier, role: role, in: root) else { throw Failure.unavailable("panel_control_missing:\(identifier)") }
        return result
    }

    private func directorySelected(_ directory: String, in panel: AXUIElement) throws -> Bool {
        let browser = try required(identifier: "ColumnView", role: kAXBrowserRole as String, in: panel)
        // AXColumns is the browser's column producer. Its semantic columns
        // need not be physical descendants of the host's projected child tree.
        // https://developer.apple.com/documentation/applicationservices/carbon_accessibility/attributes
        // Never enumerate file entries to obtain a selection.
        let columns: [AXUIElement]
        switch AXHelpers.getAXUIElementArrayRead(browser, kAXColumnsAttribute as String, runtime: runtime.ax) {
        case .success(.elements(let values)): columns = values
        case .success(.absent): return false
        case .failure(let error) where error.isDefinitiveAbsence: return false
        case .failure(let error) where error.raw == AXError.invalidUIElement.rawValue:
            throw AttributeReadError(attribute: kAXColumnsAttribute, status: error.raw)
        default: throw Failure.unavailable("directory_columns_unreadable")
        }
        guard !columns.isEmpty else { return false }
        guard columns.count <= 64 else { throw Failure.unavailable("directory_columns_limit") }
        var lists: [AXUIElement] = []
        var observedColumns: [AXUIElement] = []
        for column in columns {
            guard CFGetTypeID(column) == AXUIElementGetTypeID(),
                  !observedColumns.contains(where: { CFEqual($0, column) }),
                  try string(kAXRoleAttribute as String, of: column) == kAXScrollAreaRole as String else {
                throw Failure.unavailable("directory_column_unavailable_or_ambiguous")
            }
            observedColumns.append(column)
            let candidates = try descendants(column, stopAtLists: true, skipBrowserContents: false).filter {
                try string(kAXRoleAttribute as String, of: $0) == kAXListRole as String
            }
            guard candidates.count == 1, let list = candidates.first else {
                throw Failure.unavailable("directory_column_selection_unavailable_or_ambiguous")
            }
            lists.append(list)
        }
        var selectedDirectories: [URL] = []
        var selectionCounts: [Int] = []
        var selectedRoots: [AXUIElement] = []
        for list in lists {
            let selected: [AXUIElement]
            switch AXHelpers.getAXUIElementArrayRead(list, kAXSelectedChildrenAttribute as String, runtime: runtime.ax) {
            case .success(.elements(let values)): selected = values
            case .success(.absent): selectionCounts.append(-1); continue
            case .failure(let error) where error.isDefinitiveAbsence: selectionCounts.append(-2); continue
            default: throw Failure.unavailable("directory_selection_unreadable")
            }
            selectionCounts.append(selected.count)
            selectedRoots.append(contentsOf: selected)
            for group in selected {
                for field in try descendants(group) where try string(kAXRoleAttribute as String, of: field) == kAXTextFieldRole as String {
                    let raw: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(field, kAXURLAttribute as String, runtime: runtime.ax)
                    guard case .success(.some(let value)) = raw, CFGetTypeID(value) == CFURLGetTypeID(),
                          let url = value as? URL, url.isFileURL,
                          url.host == nil || url.host == "" || url.host == "localhost" else {
                        throw Failure.unavailable("selected_directory_url_unreadable")
                    }
                    selectedDirectories.append(url)
                }
            }
        }
        // Path spelling is not directory ancestry: Foundation may standardize
        // /private/var to /var while leaving an ancestor spelled /private.
        // Ask the filesystem about the actual selected directories, including
        // AppKit's file-reference URLs. Every selected column must remain an
        // ancestor or the destination itself; a deeper selection refuses.
        let destination = URL(fileURLWithPath: directory, isDirectory: true)
        var sawDestination = false
        for selected in selectedDirectories {
            var relationship = FileManager.URLRelationship.other
            do {
                try FileManager.default.getRelationship(&relationship, ofDirectoryAt: selected, toItemAt: destination)
            } catch {
                Log.debug("MIDI directory relationship failed: selected=\(selected.absoluteString) destination=\(destination.absoluteString) error=\(error)", subsystem: "midi")
                return false
            }
            switch relationship {
            case .same: sawDestination = true
            case .contains: break
            case .other:
                Log.debug("MIDI directory unrelated: selected=\(selected.absoluteString) destination=\(destination.absoluteString)", subsystem: "midi")
                return false
            @unknown default: return false
            }
        }
        if !sawDestination {
            Log.debug("MIDI directory not selected: destination=\(destination.absoluteString) canonical_columns=\(columns.count) selected_counts=\(selectionCounts) root_roles=\(selectedRoots.map { AXHelpers.getRole($0, runtime: runtime.ax) ?? "absent" }) selected=\(selectedDirectories.map(\.absoluteString))", subsystem: "midi")
        }
        return sawDestination
    }

    private func string(_ attribute: String, of element: AXUIElement) throws -> String? {
        let raw: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(element, attribute, runtime: runtime.ax)
        switch raw {
        case .success(.none): return nil
        case .failure(let error) where error.isDefinitiveAbsence: return nil
        case .success(.some(let value)):
            guard CFGetTypeID(value) == CFStringGetTypeID(), let result = value as? String else {
                throw Failure.unavailable("malformed_panel_attribute:\(attribute)")
            }
            return result
        case .failure(let error): throw AttributeReadError(attribute: attribute, status: error.raw)
        }
    }

    private func mainWindow(in app: AXUIElement) throws -> AXUIElement? {
        let raw: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(app, kAXMainWindowAttribute as String, runtime: runtime.ax)
        guard case .success(.some(let value)) = raw, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            throw Failure.unavailable("main_window_unreadable")
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private func setValue(_ value: String, on element: AXUIElement) throws {
        try Task.checkCancellation(); _ = try currentApp()
        guard AXHelpers.setAttribute(element, kAXValueAttribute as String, value as CFString, runtime: runtime.ax),
              let actual = try string(kAXValueAttribute as String, of: element),
              value.utf8.elementsEqual(actual.utf8) else { throw Failure.unavailable("field_value_not_confirmed") }
    }

    private func act(_ element: AXUIElement, action: String, panel: AXUIElement? = nil, app: AXUIElement? = nil,
                     beforeAction: (@MainActor () throws -> Void)? = nil) throws {
        try Task.checkCancellation(); _ = try currentApp()
        let raw: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(element, kAXEnabledAttribute as String, runtime: runtime.ax)
        guard case .success(.some(let value)) = raw, CFGetTypeID(value) == CFBooleanGetTypeID(),
              (value as? Bool) == true else { throw Failure.unavailable("control_disabled_or_unreadable") }
        if let panel, let app { try assertOwned(panel, app: app) }
        else { _ = try currentApp() }
        try beforeAction?()
        _ = AXHelpers.performAction(element, action, runtime: runtime.ax)
    }

    private func wait(_ stage: String, allowingRetiringElement: Bool = false,
                      observeBeforeCustodyCheck: Bool = false,
                      _ read: @MainActor () throws -> AXUIElement?) async throws -> AXUIElement {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        for attempt in 0..<100 {
            try Task.checkCancellation()
            if !observeBeforeCustodyCheck { _ = try currentApp() }
            do {
                let found = try read()
                if observeBeforeCustodyCheck { _ = try currentApp() }
                if let found { return found }
            } catch let error as AttributeReadError where allowingRetiringElement && error.status == AXError.invalidUIElement.rawValue {
                // The GoTo sheet can remain in one children snapshot while
                // AppKit retires it. Reacquire read-only under the same custody;
                // never repeat Return, Save, or another action.
            }
            guard ContinuousClock.now < deadline else { throw Failure.unavailable("panel_transition_not_observed:\(stage)") }
            if attempt < 99 { try await sleep(100_000_000) }
        }
        throw Failure.unavailable("panel_transition_not_observed:\(stage)")
    }
}
