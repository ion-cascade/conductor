import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryMapTests {
    private func example() -> [String] {
        var rows = [String]()
        for i in 0..<4 {
            rows += ["SFile = ", "ZnNum = 1", "GpNum = 1", "GpName = Group",
                     "GpTrig = 1", "GpFadTim = 0.000", "GpPoly = 0"]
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
}
