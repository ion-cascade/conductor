import ApplicationServices
import Foundation

extension AlchemyNative {
    // The Controls table is dynamic and contains duplicate labels. A row is
    // evidence about this view only. Never turn its ordinal into a write ID.
    static let editorZoomTitles = ["50%", "75%", "100%", "125%", "150%", "175%", "200%"]

    func controlsInventory() async throws -> [[String: Any]] {
        guard holdsTarget() else { throw Failure.unavailable("controls_context") }
        let original = try viewTitle()
        let change = original != "Controls"
        if change {
            guard Self.editorZoomTitles.contains(original) else {
                throw Failure.unavailable("controls_view_unknown")
            }
            controlsRestored = false
        }
        let result: [[String: Any]]
        do {
            if change { try await switchView(from: original, to: "Controls") }
            result = try scanControls()
        } catch {
            if change, holdsTarget(), (try? viewTitle()) == "Controls" {
                try? await switchView(from: "Controls", to: original)
                controlsRestored = (try? viewTitle()) == original
            }
            throw error
        }
        if change {
            try await switchView(from: "Controls", to: original)
            controlsRestored = true
        }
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
            for _ in 0..<25 {
                try await Task.sleep(for: .milliseconds(80))
                guard holdsTarget() else { throw Failure.unavailable("controls_target_changed") }
                let title = try viewTitle()
                if expected == "Editor" ? Self.editorZoomTitles.contains(title) : title == expected { return }
            }
            break
        }
        throw Failure.unavailable("controls_switch_timeout")
    }

    private func scanControls() throws -> [[String: Any]] {
        let ax = runtime.ax
        func rows() throws -> [AXUIElement] {
            guard holdsTarget(), try viewTitle() == "Controls" else { throw Failure.unavailable("controls_target_changed") }
            let areas = try children(editor).filter { AXHelpers.getRole($0, runtime: ax) == kAXScrollAreaRole }
            guard areas.count == 1, let area = areas.first else { throw Failure.unavailable("controls_area") }
            let tables = try children(area).filter { AXHelpers.getRole($0, runtime: ax) == kAXTableRole }
            guard tables.count == 1, let table = tables.first,
                  let entries: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
                  (1...2048).contains(entries.count) else { throw Failure.unavailable("controls_rows") }
            return entries
        }
        let initial = try rows()
        var result = [[String: Any]]()
        for (index, row) in initial.enumerated() {
            try Task.checkCancellation()
            if index.isMultiple(of: 32), !holdsTarget() { throw Failure.unavailable("controls_target_changed") }
            let cells = try children(row)
            guard cells.count == 1, let cell = cells.first, AXHelpers.getRole(cell, runtime: ax) == kAXCellRole else {
                throw Failure.unavailable("controls_cell")
            }
            let elements = try children(cell)
            var values = [[String: Any]]()
            for node in elements {
                guard let role = AXHelpers.getRole(node, runtime: ax) else { throw Failure.unavailable("controls_role") }
                var value: [String: Any] = ["role": role]
                if let label = AXHelpers.getTitle(node, runtime: ax), !label.isEmpty { value["title"] = label }
                let raw: AnyObject? = AXHelpers.getAttribute(node, kAXValueAttribute, runtime: ax)
                if let text = raw as? String { value["value"] = text }
                if let number = raw as? NSNumber, number.doubleValue.isFinite { value["value"] = number }
                values.append(value)
            }
            result.append(["row": index, "elements": values])
        }
        let final = try rows()
        guard initial.count == final.count, zip(initial, final).allSatisfy({ CFEqual($0, $1) }) else {
            throw Failure.unavailable("controls_rows_changed")
        }
        return result
    }
}
