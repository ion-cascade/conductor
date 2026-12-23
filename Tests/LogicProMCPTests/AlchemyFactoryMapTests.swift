import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryMapTests {
    private func example() -> [String] {
        var rows = [String]()
        for i in 0..<4 {
            rows += ["SFile = ", "ZnNum = 1", "GpNum = 1", "GpName = Group",
                     "GpTrig = 1", "GpFadTim = 0.000", "GpPoly = 0", "StNum = 1", "StType = 0", "StLgcOp = 0"]
            for key in AlchemyFactoryMap.zone {
                let value = key == "ZnFile" ? (i == 1 ? AlchemyFactoryMedia.token + "Tone.wav" : "") : "0"
                rows.append(key + " = " + value)
            }
        }
        return rows
    }

    @Test func onlyInstalledSettingsMayOmitBothBoundaries() throws {
        let native = example()
        let expected = try #require(AlchemyFactoryMap(native, installed: false))
        let old = native.filter { !$0.hasPrefix("ZnSmp") }.map {
            $0.replacingOccurrences(of: AlchemyFactoryMedia.token, with: AlchemyFactoryMedia.legacy)
        }
        #expect(AlchemyFactoryMap(old, installed: true) == expected)
        #expect(AlchemyFactoryMap(old, installed: false) == nil)
        #expect(AlchemyFactoryMap(native.filter { !$0.hasPrefix("ZnSmpOff") }, installed: true) == nil)
        #expect(AlchemyFactoryMap(native + ["ZnKey = 0"], installed: false) == nil)
    }

    @Test func emptySlotsAndSourceBoundariesMatter() throws {
        var native = example()
        let expected = try #require(AlchemyFactoryMap(native, installed: true))
        let positions = native.indices.filter { native[$0].hasPrefix("ZnFile = ") }
        native.swapAt(positions[0], positions[1])
        let moved = try #require(AlchemyFactoryMap(native, installed: false))
        #expect(moved != expected)
        native[1] = "ZnNum = 2"
        #expect(AlchemyFactoryMap(native, installed: false) == nil)
    }

    @Test func startRulesBelongToIndividualGroups() throws {
        var rows = example()
        let index = try #require(rows.firstIndex(of: "StType = 0"))
        rows[index] = "StType = 1"
        #expect(AlchemyFactoryMap(rows, installed: true) == nil)
        rows.insert("StRRPos = 2", at: index + 2)
        let baseline = try #require(AlchemyFactoryMap(rows, installed: true))
        #expect(AlchemyFactoryMap(["Stars = 4"] + rows, installed: false) == baseline)
        for invalid in ["StNum = 0", "StType = 2", "StLgcOp = 1", "StRRPos = 0"] {
            var copy = rows
            let prefix = String(invalid.prefix { $0 != "=" })
            let row = try #require(copy.firstIndex { $0.hasPrefix(prefix) })
            copy[row] = invalid
            #expect(AlchemyFactoryMap(copy, installed: false) == nil)
        }
        for extra in ["StRRPos = 1", "StType = 0", "StUnknown = 0"] {
            var copy = rows
            copy.insert(extra, at: index + 3)
            #expect(AlchemyFactoryMap(copy, installed: false) == nil)
        }
        rows[index + 2] = "StRRPos = 1"
        let changed = try #require(AlchemyFactoryMap(rows, installed: false))
        #expect(changed != baseline)
    }

    #if DEBUG
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VORTEX"] != nil))
    func checkInstalledMapsAndChangedRoundRobinOrder() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin != "user" }
        try #require(entries.count == AlchemyInstalledRevisions.byLocation.count)
        var starts = 0
        var positions = 0
        for entry in entries {
            let preset = try library.read(entry)
            let text = try #require(String(data: preset.data, encoding: .utf8))
            let lines = text.split(whereSeparator: { $0.isNewline }).map(String.init)
            try #require(AlchemyFactoryMap(lines, installed: true) != nil, "Map for \(entry.name)")
            if entry.origin == "factory" {
                starts += lines.filter { $0 == "StNum = 1" }.count
                positions += lines.filter { $0.hasPrefix("StRRPos = ") }.count
            }
        }
        #expect(starts == 2090)
        #expect(positions == 486)
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VORTEX"])
        let patch = try AlchemyPatch(data: Data(contentsOf: URL(fileURLWithPath: path)))
        let entry = try #require(entries.first { $0.name == "Dimension Vortex" })
        let installed = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        try #require(installed.matchesControls(in: patch))
        let positionsInExport = patch.lines.indices.filter { patch.lines[$0].hasPrefix("StRRPos = ") }
        try #require(positionsInExport.count == 10)
        for index in positionsInExport {
            var rows = patch.lines
            rows[index] = rows[index] == "StRRPos = 1" ? "StRRPos = 2" : "StRRPos = 1"
            let changed = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
            #expect(!installed.matchesControls(in: changed))
        }
        var swapped = patch.lines
        swapped.swapAt(positionsInExport[0], positionsInExport[1])
        let reordered = try AlchemyPatch(data: Data(swapped.joined(separator: patch.newline).utf8))
        #expect(!installed.matchesControls(in: reordered))
    }
    #endif
}
