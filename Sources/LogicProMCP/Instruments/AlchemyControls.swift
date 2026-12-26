import ApplicationServices
import Foundation

extension AlchemyNative {
    // The Controls table is dynamic and contains duplicate labels. A row is
    // evidence about this view only. Never turn its ordinal into a write ID.
    nonisolated static let editorZoomTitles = ["50%", "75%", "100%", "125%", "150%", "175%", "200%"]

    /// AX reports the outer Logic wrapper. Its zoom cannot identify
    /// Alchemy's Browse, Simple or Advanced tab.
    struct EditorLayout: Equatable {
        let title: String
        let origin: CGPoint
        let size: CGSize

        init?(title: String, origin: CGPoint, size: CGSize) {
            guard title == "Controls" || AlchemyNative.editorZoomTitles.contains(title),
                  origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite,
                  size.width > 0, size.height > 0 else { return nil }
            self.title = title
            self.origin = origin
            self.size = size
        }

        // GuiMode comes from the paired native export. Browse and Advanced
        // share the same frame. Controls can carry an inactive saved mode.
        func report(guiMode: String?) -> [String: Any] {
            var result = report
            guard title != "Controls" else { return result }
            switch guiMode {
            case "0": result["tab"] = "browse"
            case "1": result["tab"] = "simple"
            case "2": result["tab"] = "advanced"
            default: break
            }
            return result
        }

        var report: [String: Any] {
            var result: [String: Any] = ["view": title == "Controls" ? "controls" : "editor",
                                         "x": Double(origin.x), "y": Double(origin.y),
                                         "width": Double(size.width), "height": Double(size.height)]
            if let zoom = Int(title.dropLast()) { result["zoom_percent"] = zoom }
            return result
        }
    }

    // Position, size and zoom are separate AX requests. A move or view
    // switch can otherwise combine measurements from different window states.
    static func stableLayout(measure: () -> EditorLayout?) throws -> EditorLayout {
        guard let first = measure(), measure() == first else {
            throw Failure.unavailable("editor_layout_unverified")
        }
        return first
    }

    func measuredLayout() throws -> EditorLayout {
        try Self.stableLayout(measure: editorLayout)
    }

    private func editorLayout() -> EditorLayout? {
        guard let title = try? viewTitle(),
              let origin = AXHelpers.getPosition(editor, runtime: runtime.ax),
              let size = AXHelpers.getSize(editor, runtime: runtime.ax) else { return nil }
        return EditorLayout(title: title, origin: origin, size: size)
    }

    // A dismissed panel alone says nothing about the window left behind.
    // Read only while the original target is held and check it again after AX.
    static func retainedLayoutMatches(_ original: EditorLayout?, panelsRestored: Bool,
                                      holds: () -> Bool, measure: () -> EditorLayout?) -> Bool {
        guard panelsRestored, let original, holds(), measure() == original else { return false }
        return holds()
    }

    func restoredExistingEditor(_ original: EditorLayout?) -> Bool {
        guard originalFocusRestored, peers.allSatisfy({ $0.layoutRestored(ax: runtime.ax) }) else { return false }
        return Self.retainedLayoutMatches(original, panelsRestored: panelRestored,
                                          holds: { self.holdsTarget() && self.originalFocusRestored }, measure: { try? self.measuredLayout() })
    }

    func controlsInventory(revealing row: Int? = nil) async throws -> (rows: [[String: Any]], total: Int) {
        guard holdsTarget() else { throw Failure.unavailable("controls_context") }
        let original = try viewTitle()
        let change = original != "Controls"
        if change {
            guard Self.editorZoomTitles.contains(original) else {
                throw Failure.unavailable("controls_view_unknown")
            }
            controlsRestored = false
        }
        let result: (rows: [[String: Any]], total: Int)
        do {
            if change { try await switchView(from: original, to: "Controls") }
            if let row {
                result = try await readControlsPage(row)
            } else {
                result = try readVisibleControls()
            }
        } catch {
            if change, holdsTarget(), (try? viewTitle()) == "Controls" {
                try? await switchView(from: "Controls", to: original)
                controlsRestored = (try? viewTitle()) == original
            }
            throw error
        }
        if change {
            try await switchView(from: "Controls", to: original)
        }
        controlsRestored = true
        return result
    }

    private func viewButton() throws -> AXUIElement {
        let buttons = try children(editor).filter {
            AXHelpers.getRole($0, runtime: runtime.ax) == "AXMenuButton" &&
                AXHelpers.getDescription($0, runtime: runtime.ax) == "view"
        }
        guard buttons.count == 1, let button = buttons.first else { throw Failure.unavailable("controls_view_button") }
        return button
    }

    func viewTitle() throws -> String {
        guard let title = AXHelpers.getTitle(try viewButton(), runtime: runtime.ax) else {
            throw Failure.unavailable("controls_view_title")
        }
        return title
    }

    /// Switching views and enabling engines both replace the Controls tree.
    /// During relayout tolerate only a busy AXWindows query. Never press again.
    func waitForAlchemyLayout(context: String) async throws {
        let ax = runtime.ax
        let deadline = ContinuousClock.now.advanced(by: .seconds(12))
        let minimum = ContinuousClock.now.advanced(by: .milliseconds(1500))
        while true {
            try await Task.sleep(for: .milliseconds(250))
            guard ProjectScore.foreground(pid, runtime: runtime) else {
                throw Failure.unavailable("\(context)_focus")
            }
            // A busy Logic can time out AXWindows while rebuilding this
            // table. Only wait for that precise error. A positive report
            // of a missing window is terminal, even on the first read.
            let read: Result<[AXUIElement]?, AXHelpers.AXStatusError> =
                AXHelpers.getAttributeResult(app, kAXWindowsAttribute, runtime: ax)
            switch read {
            case .failure(let error) where error.raw == AXError.cannotComplete.rawValue:
                guard ContinuousClock.now < deadline else { throw Failure.unavailable("\(context)_timeout") }
                continue
            case .success(.some(let windows)):
                guard windows.contains(where: { CFEqual($0, editor) }),
                      windows.contains(where: { CFEqual($0, slot.physical.window) }) else {
                    throw Failure.unavailable("\(context)_window_changed")
                }
            default: throw Failure.unavailable("\(context)_windows_unavailable")
            }
            if ContinuousClock.now >= minimum { break }
        }
    }

    func switchView(from previous: String, to expected: String) async throws {
        let button = try viewButton()
        guard holdsTarget(), try viewTitle() == previous,
              try children(button).isEmpty,
              OperationTraceContext.claimDeadlineEffect("alchemy_controls_menu", rejectTaskCancellationWithoutContext: true)
        else { throw Failure.unavailable("controls_view_context") }
        let ax = runtime.ax
        _ = AXHelpers.performAction(button, kAXPressAction, runtime: ax)
        let choice = expected == "Controls" ? "Controls" : "Editor"
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(60))
            guard holdsTarget(), CFEqual(button, try viewButton()) else { throw Failure.unavailable("controls_view_changed") }
            let menus = try children(button)
            if menus.isEmpty { continue }
            guard menus.count == 1, let menu = menus.first, AXHelpers.getRole(menu, runtime: ax) == kAXMenuRole else {
                throw Failure.unavailable("controls_menu_changed")
            }
            let matches = try children(menu).filter {
                AXHelpers.getRole($0, runtime: ax) == kAXMenuItemRole && AXHelpers.getTitle($0, runtime: ax) == choice
            }
            guard matches.count == 1, let item = matches.first,
                  (AXHelpers.getAttribute(item, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                  holdsTarget(), try viewTitle() == previous,
                  OperationTraceContext.claimDeadlineEffect("alchemy_controls_view", rejectTaskCancellationWithoutContext: true)
            else {
                if holdsTarget() { _ = AXHelpers.performAction(menu, kAXCancelAction, runtime: ax) }
                throw Failure.unavailable("controls_choice")
            }
            _ = AXHelpers.performAction(item, kAXPressAction, runtime: ax)
            try await waitForAlchemyLayout(context: "controls_switch")
            for attempt in 0..<25 {
                if attempt > 0 { try await Task.sleep(for: .milliseconds(80)) }
                guard holdsTarget() else { throw Failure.unavailable("controls_target_changed") }
                let title = try viewTitle()
                if expected == "Editor" ? Self.editorZoomTitles.contains(title) : title == expected { return }
            }
            break
        }
        throw Failure.unavailable("controls_switch_timeout")
    }

    nonisolated static func viewportRange<T>(_ rows: [T], _ page: [T], equal: (T, T) -> Bool) throws -> Range<Int> {
        guard (1...2048).contains(rows.count), (1...64).contains(page.count),
              let first = page.first, let start = rows.firstIndex(where: { equal($0, first) }),
              start + page.count <= rows.count,
              zip(rows.dropFirst(start), page).allSatisfy({ equal($0, $1) }) else {
            throw Failure.unavailable("controls_viewport")
        }
        // A contiguous slice alone cannot exclude the same row
        // identity at another index in the table. Reject aliases
        // even in the leading and trailing rows before inspecting cells.
        for (offset, row) in page.enumerated() {
            let index = start + offset
            guard !rows.prefix(index).contains(where: { equal($0, row) }),
                  !rows.dropFirst(index + 1).contains(where: { equal($0, row) }) else {
                throw Failure.unavailable("controls_viewport")
            }
        }
        return start..<(start + page.count)
    }

    // Logic has aborted while setting AXValue on its table scrollbar.
    // Only read the live viewport. Explicit reveals use the enclosing area.
    func readVisibleControls(expected: (table: AXUIElement, bar: AXUIElement, rows: [AXUIElement])? = nil,
                             containing target: Int? = nil) throws -> (rows: [[String: Any]], total: Int) {
        let controls = CombinedControls(self)
        let ax = runtime.ax
        let (table, bar) = try controls.table()
        guard let initial: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
              (1...2048).contains(initial.count) else { throw Failure.unavailable("controls_rows") }
        if let expected {
            guard CFEqual(expected.table, table), CFEqual(expected.bar, bar),
                  expected.rows.count == initial.count,
                  zip(expected.rows, initial).allSatisfy({ CFEqual($0, $1) }) else {
                throw Failure.unavailable("controls_table_changed")
            }
        }
        var result = [[String: Any]]()
        func viewport() throws -> [AXUIElement] {
            let live = try controls.table()
            guard CFEqual(live.0, table), CFEqual(live.1, bar),
                  let page: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax)
            else { throw Failure.unavailable("controls_viewport_changed") }
            return page
        }
        let page = try viewport()
        let range = try Self.viewportRange(initial, page, equal: { CFEqual($0, $1) })
        if let target {
            _ = try CombinedControls.visibleTargets(initial, page: page, count: initial.count,
                                                    indices: [target], equal: { CFEqual($0, $1) })
        }
        for (index, row) in zip(range, page) {
            try Task.checkCancellation()
            try controls.inspectVisibleTable(table)
            guard let live: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax),
                  live.count == page.count, zip(page, live).allSatisfy({ CFEqual($0, $1) })
            else { throw Failure.unavailable("controls_viewport_changed") }
            let elements = try controls.cellElements(row, in: table)
            var values = [[String: Any]]()
            for node in elements {
                // One AX round trip per element. Preserve the positional
                // status of each attribute, including absent titles.
                let attributes = AXHelpers.getNonHelpAttributes(node,
                    [kAXRoleAttribute, kAXTitleAttribute, kAXValueAttribute], runtime: ax,
                    permittingRead: { !Task.isCancelled })
                func read(_ index: Int) throws -> AnyObject? {
                    switch attributes[index] {
                    case .success(let result): return result
                    case .failure(let error) where error.isDefinitiveAbsence: return nil
                    default: throw Failure.unavailable("controls_attribute")
                    }
                }
                guard let role = try read(0) as? String else { throw Failure.unavailable("controls_role") }
                var value: [String: Any] = ["role": role]
                if let label = try read(1) as? String, !label.isEmpty { value["title"] = label }
                let raw = try read(2)
                if let text = raw as? String { value["value"] = text }
                if let number = raw as? NSNumber, number.doubleValue.isFinite { value["value"] = number }
                values.append(value)
            }
            result.append(["row": index, "elements": values])
        }
        let current = try viewport()
        guard let final: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
              initial.count == final.count, zip(initial, final).allSatisfy({ CFEqual($0, $1) }),
              try Self.viewportRange(final, current, equal: { CFEqual($0, $1) }) == range else {
            throw Failure.unavailable("controls_viewport_changed")
        }
        return (result, initial.count)
    }
}
