import ApplicationServices
import Foundation

extension AlchemyNative.CombinedControls {
    // AXChildren(row) and AXChildren(cell) are separate host calls. Logic
    // can scroll or rebuild the page between them. Never request children
    // from a cell whose row has left the page during the first call.
    nonisolated static func readCell<T>(_ row: T, visible: () throws -> [T],
                                        equal: (T, T) -> Bool, isCell: (T) -> Bool,
                                        children: (T) throws -> [T]) throws -> [T] {
        try Task.checkCancellation()
        let before = try visible()
        guard (1...64).contains(before.count), before.filter({ equal($0, row) }).count == 1 else {
            throw AlchemyNative.Failure.unavailable("controls_viewport_changed")
        }
        let cells = try children(row)
        guard cells.count == 1, let cell = cells.first, isCell(cell) else {
            throw AlchemyNative.Failure.unavailable("controls_cell")
        }
        try Task.checkCancellation()
        let after = try visible()
        guard before.count == after.count, zip(before, after).allSatisfy({ equal($0, $1) }) else {
            throw AlchemyNative.Failure.unavailable("controls_viewport_changed")
        }
        return try children(cell)
    }

    func cellElements(_ row: AXUIElement, in table: AXUIElement) throws -> [AXUIElement] {
        try Self.readCell(row, visible: {
            guard let page: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax)
            else { throw AlchemyNative.Failure.unavailable("controls_viewport") }
            return page
        }, equal: { CFEqual($0, $1) }, isCell: { AXHelpers.getRole($0, runtime: ax) == kAXCellRole },
           children: native.children)
    }

    // The mode menu and slider writes can rebuild or move the page while
    // the caller is suspended. Check the complete visible slice before
    // asking for any cell children, including during cleanup.
    nonisolated static func visibleTargets<T>(_ rows: [T], page: [T], count: Int,
                                               indices: [Int], equal: (T, T) -> Bool) throws -> Range<Int> {
        let range = try AlchemyNative.viewportRange(rows, page, equal: equal)
        guard rows.count == count, !indices.isEmpty, Set(indices).count == indices.count,
              indices.allSatisfy({ i in
                  range.contains(i) && page.filter { equal($0, rows[i]) }.count == 1
              }) else { throw AlchemyNative.Failure.unavailable("controls_viewport_changed") }
        return range
    }

    // Recheck the original census after each reveal and between writes.
    // A matching label on a shifted row cannot authorize a slider change.
    nonisolated static func sliderRow<T>(original: [T], current: [T], page: [T], index: Int,
                                         equal: (T, T) -> Bool) throws -> T {
        guard current.count == original.count, zip(current, original).allSatisfy({ equal($0, $1) }) else {
            throw AlchemyNative.Failure.unavailable("controls_rows_changed")
        }
        _ = try visibleTargets(current, page: page, count: original.count, indices: [index], equal: equal)
        return current[index]
    }

    func sliderRow(_ context: (AXUIElement, AXUIElement), original: [AXUIElement], index: Int) throws -> AXUIElement {
        guard try matchesContext(context),
              let rows: [AXUIElement] = AXHelpers.getAttribute(context.0, kAXRowsAttribute, runtime: ax),
              let page: [AXUIElement] = AXHelpers.getAttribute(context.0, kAXVisibleRowsAttribute, runtime: ax)
        else { throw AlchemyNative.Failure.unavailable("analysis_visibility") }
        return try Self.sliderRow(original: original, current: rows, page: page, index: index,
                                  equal: { CFEqual($0, $1) })
    }

    func visibleRows(_ table: AXUIElement, count: Int, indices: [Int]) throws -> [AXUIElement] {
        guard let rows: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
              let page: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax)
        else { throw AlchemyNative.Failure.unavailable("controls_viewport") }
        _ = try Self.visibleTargets(rows, page: page, count: count, indices: indices, equal: { CFEqual($0, $1) })
        return rows
    }

    // Avoid NSScroller accessibilitySetValueAttribute. Ask the enclosing
    // area to reveal a strip in screen coordinates. Never derive an edit
    // target from geometry. Callers verify live row identities afterward.
    static func revealStrip(view: CGRect, table: CGRect, fraction: Double) -> CGRect? {
        guard (0...1).contains(fraction),
              [view, table].allSatisfy({ $0.origin.x.isFinite && $0.origin.y.isFinite &&
                  $0.width.isFinite && $0.height.isFinite && $0.width > 1 && $0.height > 1 }),
              table.height > view.height, table.minX <= view.midX, table.maxX >= view.midX,
              table.minY <= view.minY + 1, table.maxY >= view.maxY - 1 else { return nil }
        let y = table.minY + (table.height - view.height) * fraction
        guard y.isFinite, view.midX.isFinite else { return nil }
        return CGRect(x: view.midX, y: y, width: 1, height: view.height)
    }

    /// AXMakeScreenRectVisible can report failure after AppKit has moved
    /// the requested strip into place. Require independent geometric and
    /// scroll value agreement, allowing only screen-pixel rounding.
    static func observedReveal(view: CGRect, original: CGRect, current: CGRect,
                               requested: Double, observed: Double) -> Bool {
        guard (0...1).contains(observed), current.size == original.size,
              current.minX == original.minX,
              let strip = revealStrip(view: view, table: current, fraction: requested) else { return false }
        let span = current.height - view.height
        return abs(strip.minY - view.minY) <= 2 && abs(observed - requested) * span <= 2
    }

    func position(_ value: Double, revealing row: AXUIElement? = nil) async throws {
        try await position(value, revealing: row, using: table())
    }

    func position(_ value: Double, revealing row: AXUIElement?, using context: (AXUIElement, AXUIElement)) async throws {
        let (retained, bar) = context
        let key = "AXMakeScreenRectVisible"
        func frame(_ node: AXUIElement) -> CGRect? {
            guard let point = AXHelpers.getPosition(node, runtime: ax),
                  let size = AXHelpers.getSize(node, runtime: ax) else { return nil }
            return CGRect(origin: point, size: size)
        }
        guard (0...1).contains(value),
              let current: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
              (0...1).contains(current) else { throw AlchemyNative.Failure.unavailable("combined_scroll") }
        if abs(current - value) < 0.00001 { return }
        guard let area: AXUIElement = AXHelpers.getAttribute(retained, kAXParentAttribute, runtime: ax),
              AXHelpers.getRole(area, runtime: ax) == kAXScrollAreaRole,
              AXHelpers.isAttributeSettable(area, key, runtime: ax) == true,
              let view = frame(area), let content = frame(retained),
              var strip = Self.revealStrip(view: view, table: content, fraction: value),
              let request = AXValueCreate(.cgRect, &strip)
        else { throw AlchemyNative.Failure.unavailable("combined_reveal_geometry") }
        guard try matchesContext(context), frame(area) == view, frame(retained) == content,
              OperationTraceContext.claimDeadlineEffect("alchemy_controls_reveal", rejectTaskCancellationWithoutContext: true)
        else { throw AlchemyNative.Failure.unavailable("combined_reveal_scope") }
        let acknowledged = AXHelpers.setAttribute(area, key, request, runtime: ax)
        try await Task.sleep(for: .milliseconds(160))
        if !acknowledged {
            // AppKit can clamp a page to row boundaries. A unique live
            // row proves a reveal directly. Restoration has no target
            // row and requires the original scroll value and geometry.
            // Allow the view to settle without submitting a second scroll.
            for attempt in 0..<3 {
                if attempt > 0 { try await Task.sleep(for: .milliseconds(240)) }
                guard try matchesContext(context), frame(area) == view, let moved = frame(retained),
                      moved.size == content.size, moved.minX == content.minX else {
                    throw AlchemyNative.Failure.unavailable("combined_reveal_scope")
                }
                if let row {
                    if let page: [AXUIElement] = AXHelpers.getAttribute(retained, kAXVisibleRowsAttribute, runtime: ax),
                       page.filter({ CFEqual($0, row) }).count == 1 { return }
                } else if let observed: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
                          Self.observedReveal(view: view, original: content, current: moved,
                                              requested: value, observed: observed) { return }
            }
            throw AlchemyNative.Failure.unavailable(row == nil ? "combined_restore_unconfirmed" : "combined_row_unconfirmed")
        }
    }

    private func matchesContext(_ expected: (AXUIElement, AXUIElement)) throws -> Bool {
        let current = try table()
        return CFEqual(current.0, expected.0) && CFEqual(current.1, expected.1)
    }

    // Validate even the overlap and trailing rows before looking inside
    // any cell. A partially rebuilt page can still contain the next row.
    nonisolated static func visitPage<T>(_ rows: [T], page: [T], remaining: Range<Int>,
                                         equal: (T, T) -> Bool,
                                         visit: (Int, T) throws -> Void) throws -> Int {
        let visible = try AlchemyNative.viewportRange(rows, page, equal: equal)
        guard !remaining.isEmpty, remaining.upperBound <= rows.count,
              visible.contains(remaining.lowerBound) else {
            throw AlchemyNative.Failure.unavailable("controls_scroll_gap")
        }
        let end = min(visible.upperBound, remaining.upperBound)
        for index in remaining.lowerBound..<end {
            try Task.checkCancellation()
            try visit(index, page[index - visible.lowerBound])
        }
        return end
    }

    // A scroll can occur inside a page scan. Refuse the next cell before
    // asking SwiftUI to materialize a row which is no longer on screen.
    nonisolated static func visitCurrentPage<T>(_ rows: [T], remaining: Range<Int>,
                                                visible: () throws -> [T], equal: (T, T) -> Bool,
                                                visit: (Int, T) throws -> Void) throws -> (next: Int, count: Int) {
        let page = try visible()
        func confirm() throws {
            let current = try visible()
            guard current.count == page.count, zip(page, current).allSatisfy({ equal($0, $1) }) else {
                throw AlchemyNative.Failure.unavailable("controls_viewport_changed")
            }
        }
        let next = try visitPage(rows, page: page, remaining: remaining, equal: equal) { index, row in
            if index != remaining.lowerBound { try confirm() }
            try visit(index, row)
        }
        try confirm()
        return (next, page.count)
    }

    /// Requesting AXChildren of an offscreen cell can force AppKit to
    /// materialize a SwiftUI row. Page the table itself and require a
    /// continuous sequence of visible row identities. Never guess an index.
    func visitVisible(_ context: (AXUIElement, AXUIElement), _ rows: [AXUIElement], _ range: Range<Int>,
                      visit: (Int, AXUIElement) throws -> Void) async throws {
        guard !range.isEmpty, range.lowerBound >= 0, range.upperBound <= rows.count else {
            throw AlchemyNative.Failure.unavailable("controls_range")
        }
        let retained = context.0
        func visible() throws -> [AXUIElement] {
            guard let page: [AXUIElement] = AXHelpers.getAttribute(retained, kAXVisibleRowsAttribute, runtime: ax),
                  !page.isEmpty, page.count <= rows.count else {
                throw AlchemyNative.Failure.unavailable("controls_viewport")
            }
            return page
        }
        var next = range.lowerBound
        var count = try AlchemyNative.viewportRange(rows, visible(), equal: { CFEqual($0, $1) }).count
        while next < range.upperBound {
            try Task.checkCancellation()
            let position = Self.scrollPosition(next: next, count: count, total: rows.count)
            // position verifies the full slot and both retained identities
            // before each reveal. Only read labels and values until the next
            // slot check. A changed target invalidates the entire census.
            try await self.position(position, revealing: rows[next], using: context)
            try inspectVisibleTable(retained)
            guard let live: [AXUIElement] = AXHelpers.getAttribute(retained, kAXRowsAttribute, runtime: ax),
                  live.count == rows.count, zip(live, rows).allSatisfy({ CFEqual($0, $1) }) else {
                throw AlchemyNative.Failure.unavailable("controls_rows_changed")
            }
            (next, count) = try Self.visitCurrentPage(rows, remaining: next..<range.upperBound,
                                                      visible: visible, equal: { CFEqual($0, $1) }, visit: visit)
        }
        guard try matchesContext(context),
              let final: [AXUIElement] = AXHelpers.getAttribute(retained, kAXRowsAttribute, runtime: ax),
              rows.count == final.count, zip(rows, final).allSatisfy({ CFEqual($0, $1) }) else {
            throw AlchemyNative.Failure.unavailable("controls_rows_changed")
        }
    }

    static func scrollPosition(next: Int, count: Int, total: Int) -> Double {
        let overlap = min(3, max(0, count / 4))
        return min(1, max(0, Double(next - overlap) / Double(max(1, total - count))))
    }
}
