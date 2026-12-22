import Testing
@testable import LogicProMCP

struct AlchemyControlsPageTests {
    @Test func rejectInconsistentPagesBeforeReadingAnyCell() throws {
        let rows = Array(0..<1114)
        var visited = [Int]()
        func scan(_ page: [Int]) throws -> Int {
            try AlchemyNative.CombinedControls.visitPage(rows, page: page, remaining: 80..<83, equal: ==) {
                index, row in
                #expect(index == row)
                visited.append(index)
            }
        }

        // Include mismatches both outside and inside the requested range.
        for page in [[], [78, 80, 81], [80, 81, 83], [80, 81, 82, 84],
                     [80, 81, 81], [81, 82], Array(78..<143)] {
            #expect(throws: AlchemyNative.Failure.self) { try scan(page) }
            #expect(visited.isEmpty)
        }
        #expect(try scan([78, 79, 80, 81]) == 82)
        #expect(visited == [80, 81])
        visited.removeAll()
        #expect(try scan([79, 80, 81, 82, 83]) == 83)
        #expect(visited == [80, 81, 82])
    }

    @MainActor @Test func overlappingPagesReadEachRequestedCellOnce() throws {
        typealias Controls = AlchemyNative.CombinedControls
        let rows = Array(0..<1114)
        for requested in [0..<320, 80..<1114, rows.indices] {
            var next = requested.lowerBound
            var visited = [Int]()
            while next < requested.upperBound {
                let count = 42
                let fraction = Controls.scrollPosition(next: next, count: count, total: rows.count)
                let first = Int((fraction * Double(rows.count - count)).rounded())
                let page = Array(rows[first..<(first + count)])
                let end = try Controls.visitPage(rows, page: page, remaining: next..<requested.upperBound,
                                                 equal: ==) { _, row in visited.append(row) }
                try #require(end > next)
                next = end
            }
            #expect(visited == Array(requested))
        }
    }
}

extension AlchemyControlsPageTests {
    @Test func revealUsesWholeRowsAndClampsEnds() throws {
        let position = AlchemyNative.controlsPosition
        #expect(try position(128, 659, 22423, 752) == 4250.0 / 21671.0)
        #expect(try position(607, 675, 22967, 752) == 20536.0 / 22215.0)
        #expect(try position(0, 659, 22423, 752) == 0)
        #expect(try position(658, 659, 22423, 752) == 21658.0 / 21671.0)
        #expect(try position(809, 810, 27557, 752) == 26792.0 / 26805.0)
        #expect(try position(99, 100, 3400, 680) == 1)
        for row in [-1, 659, Int.max] {
            #expect(throws: AlchemyNative.Failure.self) { try position(row, 659, 22423, 752) }
        }
        for height in [0.0, 752, .infinity, .nan] {
            #expect(throws: AlchemyNative.Failure.self) { try position(1, 659, height, 752) }
        }
    }
}
