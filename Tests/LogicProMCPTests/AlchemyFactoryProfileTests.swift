import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryProfileTests {
    private typealias Profile = AlchemyFactoryProfile

    @Test func catalogHintsAreExactAndNeverSubstituteForTheInstalledFile() {
        for (name, category) in [("Analog Glide Lead", "Bass"), ("Glorious Sunrise", "Pad"),
                                 ("Filter Synth", "Mallets"), ("Futuristic", "Pad")] {
            let path = "z_Legacy/\(category)"
            #expect(Profile.recognizes(name: name, category: path, origin: "factory"))
            #expect(Profile.recognizes(name: name, category: category, origin: "factory"))
            for wrongName in [name.lowercased(), name + " ", name + " II", "Unmeasured"] {
                #expect(!Profile.recognizes(name: wrongName, category: path, origin: "factory"))
            }
            for wrongCategory in ["Other", "Sub" + category, path + "/Other", path + "/", "../" + category] {
                #expect(!Profile.recognizes(name: name, category: wrongCategory, origin: "factory"))
            }
            for other in ["user", "bundled", "built_in", "Factory"] {
                #expect(!Profile.recognizes(name: name, category: path, origin: other))
            }
            let replaced = AlchemyLibrary.Preset(
                id: "synthetic", name: name, category: path, origin: "factory",
                url: URL(fileURLWithPath: "/unused/\(name).acp"), data: Data("<alchemypreset>\nName = \(name)".utf8)
            )
            #expect(Profile.resolve(replaced) == nil)
        }
    }

    #if DEBUG
    @Test func installedDigestsArePairedWithTheCorrectMigratedSnapshots() {
        let observations = [
            ("Analog Glide Lead", "Bass",
             "b12cee5612498186e8090627399b791621032afd7a5165430f0ea38effd11948",
             "cad60a2c8703555eb42f628d6648f86f7f3c9d502ce00af7d27143fc8bb85361"),
            ("Glorious Sunrise", "Pad",
             "3c181bb96feaea9382aae01ddef0f060cd8e963cb77528c6f07bf5992788663a",
             "553f0f0179c5c77a5bba515223d6695f3e604ac4f31bec3407e15dfcb249839f"),
            ("Filter Synth", "Mallets",
             "43ce354238cc22d51091feb5fe1b33e1322dbb26fe9edeb234cf8997b8e6a078",
             "969c35a9bf2a58a3be38a405e46ee4b559062d67ad3f2955128106b31847b6ac"),
            ("Futuristic", "Pad",
             "53c106bdb61426b0e31a46b6d036861bddd1e74ea1f80a5461f5dddad145f6a8",
             "b9d28e61bb1b6bceee588907a3f24773077df0119ffd02c22c42617522b6805e"),
        ]
        for (name, category, digest, snapshot) in observations {
            #expect(Profile.matchesObservation(name: name, category: category, sha256: digest, snapshot: snapshot))
            for (_, _, otherDigest, otherSnapshot) in observations where otherDigest != digest {
                #expect(!Profile.matchesObservation(name: name, category: category, sha256: otherDigest, snapshot: snapshot))
                #expect(!Profile.matchesObservation(name: name, category: category, sha256: digest, snapshot: otherSnapshot))
            }
        }
    }
    #endif
}
