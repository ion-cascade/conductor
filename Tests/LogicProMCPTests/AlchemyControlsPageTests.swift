import Testing
@testable import LogicProMCP

struct AlchemyControlsPageTests {
    @MainActor @Test func refreshRequiresOnlyOneMislabeledFormantButton() {
        typealias Controls = AlchemyNative.CombinedControls
        #expect(Controls.needsFormantRefresh(mode: [434], checkboxes: [], buttons: [435]))
        for (mode, checks, buttons) in [
            ([434], [435], []), ([434], [], []), ([], [], [435]), ([434], [], [434]),
            ([434], [435], [436]), ([434], [], [435, 436]), ([434, 435], [], [436])
        ] {
            #expect(!Controls.needsFormantRefresh(mode: mode, checkboxes: checks, buttons: buttons))
        }
    }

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

    @Test func aliasedVisibleRowsAreRefusedBeforeReadingAnyCell() throws {
        typealias Controls = AlchemyNative.CombinedControls
        let page = [20, 21, 22]
        var visited = [Int]()
        for duplicate in [0, 19, 23, 39] {
            for alias in page {
                var rows = Array(0..<40)
                rows[duplicate] = alias
                #expect(throws: AlchemyNative.Failure.self) {
                    try Controls.visitPage(rows, page: page, remaining: 21..<22, equal: ==) {
                        index, _ in visited.append(index)
                    }
                }
                #expect(throws: AlchemyNative.Failure.self) {
                    try Controls.visibleTargets(rows, page: page, count: 40, indices: [21], equal: ==)
                }
            }
        }
        #expect(visited.isEmpty)
        // Duplicates within the visible slice must also fail, even when
        // the requested row itself is unambiguous.
        #expect(throws: AlchemyNative.Failure.self) {
            try AlchemyNative.viewportRange([0, 1, 2, 2], [1, 2, 2], equal: ==)
        }
        // An unrelated offscreen duplicate cannot alias this page.
        #expect(try AlchemyNative.viewportRange([0, 0, 1, 2], [1, 2], equal: ==) == 2..<4)
    }

    @Test func sliderRejectsStaleCensusEvenWhenTheTargetIsStillVisible() throws {
        typealias Controls = AlchemyNative.CombinedControls
        let original = Array(0..<40)
        let page = [20, 21, 22]
        func resolve(_ current: [Int], _ shown: [Int], _ index: Int = 21) throws -> Int {
            try Controls.sliderRow(original: original, current: current, page: shown, index: index, equal: ==)
        }
        #expect(try resolve(original, page) == 21)
        var shifted = original
        shifted.swapAt(20, 21)
        var replaced = original
        replaced[39] = 99
        var alias = original
        alias[0] = 21
        for (current, shown) in [(shifted, [21, 20, 22]), (replaced, page), (alias, page),
                                 (original + [40], page), (original, [20, 21, 21]),
                                 (original, [19, 21, 22]), (original, [22, 23, 24])] {
            #expect(throws: AlchemyNative.Failure.self) { try resolve(current, shown) }
        }
        for index in [-1, 40, Int.max] {
            #expect(throws: AlchemyNative.Failure.self) { try resolve(original, page, index) }
        }
    }

    @Test func changedViewportStopsBeforeTheNextCell() throws {
        typealias Controls = AlchemyNative.CombinedControls
        let rows = Array(0..<1114)
        let page = Array(239..<262)
        for replacement in [Array(260..<283), Array(240..<263), Array(page.dropLast()), []] {
            for shift in [1, 7, 20] {
                var seen = [Int]()
                #expect(throws: AlchemyNative.Failure.self) {
                    try Controls.visitCurrentPage(rows, remaining: 242..<320,
                                                  visible: { seen.count < shift ? page : replacement },
                                                  equal: ==) { _, row in seen.append(row) }
                }
                #expect(seen == Array(242..<(242 + shift)))
            }
        }
        var seen = [Int]()
        let result = try Controls.visitCurrentPage(rows, remaining: 242..<320, visible: { page },
                                                   equal: ==) { _, row in seen.append(row) }
        #expect(seen == Array(242..<262))
        #expect(result.next == 262 && result.count == 23)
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

extension AlchemyControlsPageTests {
    @Test func changedPageNeverMaterializesAStaleCell() throws {
        let page = Array(240..<263)
        var calls = [Int]()
        func read(_ before: [Int], _ after: [Int], cell: Int = 5000) throws -> [Int] {
            calls.removeAll()
            return try AlchemyNative.CombinedControls.readCell(
                241, visible: { calls.isEmpty ? before : after }, equal: ==,
                isCell: { $0 == 5000 }, children: { node in
                    calls.append(node)
                    return node == 241 ? [cell] : [6000]
                })
        }
        #expect(try read(page, page) == [6000])
        #expect(calls == [241, 5000])
        for moved in [[], Array(263..<286), Array(241..<264), Array(page.dropLast()), Array(page.reversed())] {
            #expect(throws: AlchemyNative.Failure.self) { try read(page, moved) }
            #expect(calls == [241])
        }
        for invalid in [[], [241, 241], [242], Array(240..<305)] {
            #expect(throws: AlchemyNative.Failure.self) { try read(invalid, page) }
            #expect(calls.isEmpty)
        }
        #expect(throws: AlchemyNative.Failure.self) { try read(page, page, cell: 5001) }
        #expect(calls == [241])
    }
}
