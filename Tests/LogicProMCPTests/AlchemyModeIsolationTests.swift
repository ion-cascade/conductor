import ApplicationServices
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyModeIsolationTests {
    // Locate fields by native section order, independently of the MCP field map.
    private func check(_ original: AlchemyPatch, id: String, key: String,
                       ordinal: Int, count: Int, choices: [String]) throws {
        let rows = original.lines.indices.filter { original.lines[$0].hasPrefix(key + " = ") }
        try #require(rows.count == count)
        let row = rows[ordinal]
        let old = String(original.lines[row].dropFirst(key.count + 3))
        try #require(choices.contains(old))
        for value in choices where value != old {
            var patch = original
            try patch.apply(changes: [id: value])
            var expected = original.lines
            expected[row] = key + " = " + value
            let bytes = Data(expected.joined(separator: original.newline).utf8)
            try #require(patch.data == bytes)
            var reopened = try AlchemyPatch(data: bytes)
            let report = reopened.report()
            let values = try #require(report["parameters"] as? [String: Any])
            #expect(values[id] as? String == value)
            try reopened.apply(changes: [id: old])
            #expect(reopened.data == original.data)
        }
    }

    @Test(arguments: ["a", "b", "c", "d"])
    func eachEngineChangesOnlyItsOwnSource(source: String) throws {
        let sources = ["a", "b", "c", "d"]
        let ordinal = try #require(sources.firstIndex(of: source))
        let base = "source." + source + "."
        var patch = try AlchemyPatch(data: Data(AlchemyPatchTests().example().utf8))
        // Populate all four slots so misdirected edits cannot hide behind a disabled peer.
        for slot in sources {
            let url = URL(fileURLWithPath: "/tmp/Conductor-\(slot).wav")
            try patch.importSample(url: url, frames: 96_000, source: slot, mode: "granular")
            try patch.apply(changes: ["source." + slot + ".additive.enabled": true])
        }
        for (engine, key) in [("granular", "SGrMode"), ("additive", "SAdMode")] {
            let id = base + engine + ".mode"
            var active = patch
            if engine == "additive" {
                // A waveform alone cannot supply a resynthesis zone, even
                // when a different slot has its own analysis.
                var rows = patch.lines
                for index in rows.indices where rows[index].hasPrefix("ZnFile = ") {
                    if !rows[index].hasSuffix("-\(source).wav") {
                        rows[index] = rows[index].replacingOccurrences(of: ".wav", with: ".aaz")
                    }
                }
                var missing = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                let prior = missing.data
                #expect(throws: AlchemyPatch.Failure.self) {
                    try missing.apply(changes: [id: "1", "morph.mode": "3"])
                }
                #expect(missing.data == prior)
                let zone = try #require(rows.firstIndex(of: "ZnFile = /tmp/Conductor-\(source).wav"))
                rows[zone] = "ZnFile = /tmp/Conductor-\(source).aaz"
                active = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
            }
            try check(active, id: id, key: key, ordinal: ordinal, count: 4, choices: ["0", "1"])
            for toggle in [base + "enabled", base + engine + ".enabled"] {
                var candidate = active
                let changes: [String: Any] = [toggle: false, id: "1", "morph.mode": "3"]
                #expect(throws: AlchemyPatch.Failure.self) { try candidate.apply(changes: changes) }
                #expect(candidate.data == active.data)
            }
        }
    }

    @Test func morphAndLinearModesRemainIndependent() throws {
        let patch = try AlchemyPatch(data: Data(AlchemyPatchTests().example().utf8))
        try check(patch, id: "morph.mode", key: "MorAll", ordinal: 0, count: 1,
                  choices: ["0", "1", "2", "3", "4", "5"])
        try check(patch, id: "morph.linear_mode", key: "MorLinMd", ordinal: 0, count: 1,
                  choices: ["0", "1", "2"])
    }
}

extension AlchemyModeIsolationTests {
    @MainActor @Test func importMenuRequiresSameMenuAndChoiceUntilCommit() throws {
        typealias Controls = AlchemyNative.CombinedControls
        for scenario in ["stable", "replaced", "late", "missing", "duplicate", "disabled", "other", "expired"] {
            var menus = 0, reads = 0, claims = 0
            func select() throws -> Int {
                try Controls.importItem(menu: 1, equal: { $0 == $1 }, currentMenu: {
                    menus += 1
                    if scenario == "replaced" && menus == 2 { return 2 }
                    if scenario == "late" && menus == 3 { return nil }
                    return 1
                }, choices: {
                    reads += 1
                    if reads == 2 {
                        if scenario == "duplicate" { return [3, 4] }
                        if scenario == "other" { return [4] }
                        if scenario == "missing" { return [] }
                    }
                    return [3]
                }, enabled: { _ in scenario != "disabled" || reads == 1 }, claim: {
                    claims += 1
                    return scenario != "expired"
                })
            }
            if scenario == "stable" {
                let selected = try select()
                #expect(selected == 3)
            } else {
                #expect(throws: AlchemyNative.Failure.self) { try select() }
            }
            #expect(claims == (["stable", "expired"].contains(scenario) ? 1 : 0))
        }
    }

    @MainActor @Test func importMenuCancellationDuringLookupCannotClaimSelection() async {
        let refused = await Task { @MainActor in
            var claims = 0
            do {
                _ = try AlchemyNative.CombinedControls.importItem(menu: 1, equal: { $0 == $1 },
                    currentMenu: { 1 }, choices: {
                        withUnsafeCurrentTask { $0?.cancel() }
                        return [3]
                    }, enabled: { _ in true }, claim: { claims += 1; return true })
                return false
            } catch is CancellationError {
                return claims == 0
            } catch { return false }
        }.value
        #expect(refused)
    }
}

extension AlchemyModeIsolationTests {
    @MainActor @Test func importPopupCancellationRetiresOnlyTheOriginalMenu() async {
        for scenario in ["owned", "replacement", "gone", "late", "unreadable", "cancelledTask"] {
            let result = await Task { @MainActor in
                var calls = 0
                var cancelled = [Int]()
                do {
                    _ = try await AlchemyNative.CombinedControls.presentedMenu(press: .success(()), current: { () throws -> Int? in
                        calls += 1
                        if calls == 1 { return scenario == "late" ? nil : 7 }
                        if scenario == "replacement" { return 8 }
                        if scenario == "gone" { return nil }
                        if scenario == "unreadable" { throw AlchemyNative.Failure.unavailable("lost") }
                        return 7
                    }, equal: { $0 == $1 }, pause: {
                        if scenario == "cancelledTask" { withUnsafeCurrentTask { $0?.cancel() } }
                        else { throw CancellationError() }
                    }, cancel: { cancelled.append($0) })
                    return false
                } catch is CancellationError {
                    return cancelled == (["owned", "cancelledTask"].contains(scenario) ? [7] : [])
                } catch { return false }
            }.value
            #expect(result)
        }
    }

    @MainActor @Test func importPopupRejectsReplacementDuringPresentation() async throws {
        for initial: Int? in [nil, 7, 8] {
            var shown = initial
            var cancelled = false
            do {
                let menu = try await AlchemyNative.CombinedControls.presentedMenu(press: .success(()), current: { shown },
                    equal: { $0 == $1 }, pause: { shown = 7 }, cancel: { _ in cancelled = true })
                #expect(menu == 7)
                #expect(initial != 8)
            } catch AlchemyNative.Failure.unavailable(let reason) {
                #expect(initial == 8)
                #expect(reason == "combined_menu_unavailable")
            }
            #expect(!cancelled)
        }
    }
}

extension AlchemyModeIsolationTests {
    @MainActor @Test func uncertainPressNeedsTheSameImmediateMenu() async throws {
        typealias Press = Result<Void, AXHelpers.AXActionError>
        let timeout = Press.failure(.status(.init(raw: AXError.cannotComplete.rawValue)))
        let stale = Press.failure(.status(.init(raw: AXError.invalidUIElement.rawValue)))
        let cases: [(Press, Int?, Bool)] = [
            (timeout, 7, true), (timeout, nil, false), (timeout, 8, false),
            (stale, 7, false), (.failure(.statusUnavailable), 7, false)
        ]
        for (press, initial, accepted) in cases {
            var shown = initial
            var cancelled = false
            do {
                let menu = try await AlchemyNative.CombinedControls.presentedMenu(
                    press: press, current: { shown }, equal: { $0 == $1 },
                    pause: { shown = 7 }, cancel: { _ in cancelled = true })
                #expect(accepted && menu == 7)
            } catch AlchemyNative.Failure.unavailable(let reason) {
                #expect(!accepted && reason == "combined_menu_unavailable")
            }
            #expect(!cancelled)
        }
    }
}
