import ApplicationServices
import Foundation

extension AlchemyNative {
    // The last partial row contributes to AXVisibleRows. Estimate a whole
    // row pitch from the table instead. Geometry only requests a position.
    // The actual page must contain the requested AX row exactly once.
    nonisolated static func controlsPosition(row: Int, count: Int, height: Double,
                                             viewport: Double) throws -> Double {
        guard (1...2048).contains(count), (0..<count).contains(row),
              height.isFinite, viewport.isFinite, height > viewport, viewport > 1 else {
            throw Failure.unavailable("controls_range")
        }
        let pitch = (height / Double(count)).rounded()
        guard pitch > 0, pitch <= viewport else { throw Failure.unavailable("controls_geometry") }
        let inset = min(3, max(0, Int(viewport / pitch) / 4))
        // AppKit snaps the bottom to the last whole row. A request for
        // fraction 1 can overshoot that point by nearly a row.
        let span = height - viewport
        let first = min(Double(max(0, row - inset)), floor(span / pitch))
        return first * pitch / span
    }

    func readControlsPage(_ row: Int) async throws -> (rows: [[String: Any]], total: Int) {
        let controls = CombinedControls(self)
        let context = try controls.table()
        let (table, bar) = context
        let ax = runtime.ax
        guard let rows: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
              rows.indices.contains(row), rows.count <= 2048 else { throw Failure.unavailable("controls_range") }

        func page() throws -> Range<Int> {
            let live = try controls.table()
            guard CFEqual(live.0, table), CFEqual(live.1, bar),
                  let all: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
                  all.count == rows.count, zip(all, rows).allSatisfy({ CFEqual($0, $1) }),
                  let visible: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax)
            else { throw Failure.unavailable("controls_table_changed") }
            return try Self.viewportRange(rows, visible, equal: { CFEqual($0, $1) })
        }

        let original = try page()
        if original.contains(row) {
            return try readVisibleControls(expected: (table, bar, rows), containing: row)
        }
        func frame(_ node: AXUIElement) throws -> CGRect {
            guard let point = AXHelpers.getPosition(node, runtime: ax),
                  let size = AXHelpers.getSize(node, runtime: ax) else { throw Failure.unavailable("controls_geometry") }
            return CGRect(origin: point, size: size)
        }
        func position() throws -> Double {
            guard let value: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
                  (0...1).contains(value) else { throw Failure.unavailable("controls_scroll") }
            return value
        }
        guard let area: AXUIElement = AXHelpers.getAttribute(table, kAXParentAttribute, runtime: ax),
              AXHelpers.getRole(area, runtime: ax) == kAXScrollAreaRole else {
            throw Failure.unavailable("controls_area")
        }
        let view = try frame(area)
        let content = try frame(table)
        let prior = try position()
        let target = try Self.controlsPosition(row: row, count: rows.count,
                                               height: content.height, viewport: view.height)
        func confirmed(_ fraction: Double) throws -> Bool {
            guard let parent: AXUIElement = AXHelpers.getAttribute(table, kAXParentAttribute, runtime: ax),
                  CFEqual(area, parent), try frame(area) == view else { return false }
            return try CombinedControls.observedReveal(view: view, original: content, current: frame(table),
                                                       requested: fraction, observed: position())
        }
        guard try confirmed(prior), try page() == original else { throw Failure.unavailable("controls_geometry") }
        controlsScrollRestored = false
        let result: Result<(rows: [[String: Any]], total: Int), Error>
        do {
            try await controls.position(target, revealing: rows[row], using: context)
            guard try page().contains(row), try confirmed(target) else {
                throw Failure.unavailable("controls_row_unconfirmed")
            }
            result = .success(try readVisibleControls(expected: (table, bar, rows), containing: row))
        } catch {
            result = .failure(error)
        }
        // Never overwrite a user's intervening scroll or touch a rebuilt table.
        let current = try page()
        if try confirmed(target) {
            try await controls.position(prior, revealing: nil, using: context)
        } else if current != original {
            throw Failure.unavailable("controls_scroll_changed")
        }
        guard try page() == original, try confirmed(prior) else {
            throw Failure.unavailable("controls_restore_unconfirmed")
        }
        controlsScrollRestored = true
        return try result.get()
    }
}
