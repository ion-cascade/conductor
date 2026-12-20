import ApplicationServices
import Foundation

extension AlchemyNative.CombinedControls {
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
