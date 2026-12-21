import ApplicationServices
import Foundation

extension AlchemyNative.CombinedControls {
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

    func position(_ value: Double) async throws {
        let (retained, bar) = try table()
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
              let request = AXValueCreate(.cgRect, &strip),
              CFEqual(try table().0, retained), frame(area) == view, frame(retained) == content,
              OperationTraceContext.claimDeadlineEffect("alchemy_controls_reveal", rejectTaskCancellationWithoutContext: true),
              AXHelpers.setAttribute(area, key, request, runtime: ax)
        else { throw AlchemyNative.Failure.unavailable("combined_reveal") }
        try await Task.sleep(for: .milliseconds(160))
    }

    /// Requesting AXChildren of an offscreen cell can force AppKit to
    /// materialize a SwiftUI row. Page the table itself and require a
    /// continuous sequence of visible row identities. Never guess an index.
    func visitVisible(_ retained: AXUIElement, _ rows: [AXUIElement], _ range: Range<Int>,
                      visit: (Int, AXUIElement) throws -> Void) async throws {
        guard !range.isEmpty, range.lowerBound >= 0, range.upperBound <= rows.count else {
            throw AlchemyNative.Failure.unavailable("controls_range")
        }
        func visible() throws -> [AXUIElement] {
            guard let page: [AXUIElement] = AXHelpers.getAttribute(retained, kAXVisibleRowsAttribute, runtime: ax),
                  !page.isEmpty, page.count <= rows.count else {
                throw AlchemyNative.Failure.unavailable("controls_viewport")
            }
            return page
        }
        var next = range.lowerBound
        var count = try visible().count
        while next < range.upperBound {
            try Task.checkCancellation()
            let position = Self.scrollPosition(next: next, count: count, total: rows.count)
            try await self.position(position)
            guard native.holdsTarget() else { throw AlchemyNative.Failure.unavailable("controls_scroll_target_changed") }
            guard CFEqual(try table().0, retained) else {
                throw AlchemyNative.Failure.unavailable("controls_table_changed")
            }
            let page = try visible()
            count = page.count
            guard let offset = page.firstIndex(where: { CFEqual($0, rows[next]) }) else {
                throw AlchemyNative.Failure.unavailable("controls_scroll_gap")
            }
            for row in page.dropFirst(offset) {
                if next == range.upperBound { break }
                try Task.checkCancellation()
                guard CFEqual(row, rows[next]) else { throw AlchemyNative.Failure.unavailable("controls_rows_changed") }
                try visit(next, row)
                next += 1
            }
            let current = try visible()
            guard current.count == page.count, zip(page, current).allSatisfy({ CFEqual($0, $1) }) else {
                throw AlchemyNative.Failure.unavailable("controls_viewport_changed")
            }
        }
        guard native.holdsTarget(), CFEqual(try table().0, retained),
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
