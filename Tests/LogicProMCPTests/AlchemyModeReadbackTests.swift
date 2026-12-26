import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyModeReadbackTests {
    @Test func nativeModeReadbackMatchesTheAdvertisedChoices() throws {
        for (key, size) in [("SGrMode", 2), ("SAdMode", 2), ("SSpMode", 2), ("MorAll", 6), ("MorLinMd", 3)] {
            let choices = (0..<size).map { String($0) }
            func read(_ text: String) throws -> AlchemyPatch.Field {
                try AlchemyPatch.Field(["\(key) = \(text)"], index: 0, key: key,
                                       kind: .mode(choices), modulatable: false)
            }
            for value in choices {
                let field = try read(value)
                #expect(field.decoded as? String == value)
                #expect(field.rendered == ["\(key) = \(value)"])
            }
            for invalid in [String(size), "100", "-1", "01", "1.0", " 0"] {
                #expect(throws: AlchemyPatch.Failure.self) { try read(invalid) }
            }
        }
    }

    @Test func unknownModesRejectTheWholePatch() throws {
        let text = AlchemyPatchTests().example()
        for (key, value) in [("SGrMode", "0"), ("SAdMode", "0"), ("MorAll", "2"), ("MorLinMd", "2")] {
            let original = "\(key) = \(value)"
            let range = try #require(text.range(of: original, options: .backwards))
            let altered = text.replacingCharacters(in: range, with: "\(key) = 99")
            #expect(throws: AlchemyPatch.Failure.self) { try AlchemyPatch(data: Data(altered.utf8)) }
        }
    }
}
