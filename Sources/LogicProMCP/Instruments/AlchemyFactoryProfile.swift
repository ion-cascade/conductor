import Foundation

/// Logic 13.0.1 migrates legacy factory presets when loading them. These are
/// distinct witnesses: the installed file before load and the canonical patch
/// from an independent native Save A Copy As after load.
struct AlchemyFactoryProfile: Sendable {
    private let name: String
    private let category: String
    let sha256: String
    let snapshot: String

    private static let measured: [Self] = [
        .init(name: "Analog Glide Lead", category: "Bass",
              sha256: "b12cee5612498186e8090627399b791621032afd7a5165430f0ea38effd11948",
              snapshot: "cad60a2c8703555eb42f628d6648f86f7f3c9d502ce00af7d27143fc8bb85361"),
        .init(name: "Glorious Sunrise", category: "Pad",
              sha256: "3c181bb96feaea9382aae01ddef0f060cd8e963cb77528c6f07bf5992788663a",
              snapshot: "553f0f0179c5c77a5bba515223d6695f3e604ac4f31bec3407e15dfcb249839f"),
        .init(name: "Filter Synth", category: "Mallets",
              sha256: "43ce354238cc22d51091feb5fe1b33e1322dbb26fe9edeb234cf8997b8e6a078",
              snapshot: "969c35a9bf2a58a3be38a405e46ee4b559062d67ad3f2955128106b31847b6ac"),
        .init(name: "Futuristic", category: "Pad",
              sha256: "53c106bdb61426b0e31a46b6d036861bddd1e74ea1f80a5461f5dddad145f6a8",
              snapshot: "b9d28e61bb1b6bceee588907a3f24773077df0119ffd02c22c42617522b6805e"),
    ]

    /// A metadata-only hint for browsing. Only resolve() can admit file bytes.
    static func recognizes(name: String, category: String, origin: String) -> Bool {
        candidate(name: name, category: category, origin: origin) != nil
    }

    static func resolve(_ preset: AlchemyLibrary.Preset) -> Self? {
        match(name: preset.name, category: preset.category, origin: preset.origin,
              digest: AlchemyLibrary.digest(preset.data))
    }

    private static func match(name: String, category: String, origin: String,
                              digest: @autoclosure () -> String) -> Self? {
        guard let profile = candidate(name: name, category: category, origin: origin),
              profile.sha256 == digest() else { return nil }
        return profile
    }

    private static func candidate(name: String, category: String, origin: String) -> Self? {
        guard origin == "factory" else { return nil }
        let components = category.split(separator: "/", omittingEmptySubsequences: false)
        guard let leaf = components.last,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return measured.first {
            $0.name.utf8.elementsEqual(name.utf8) && $0.category.utf8.elementsEqual(leaf.utf8)
        }
    }

    #if DEBUG
    /// Exercise the measured pairs without shipping or substituting factory files.
    static func matchesObservation(name: String, category: String, sha256: String, snapshot: String) -> Bool {
        match(name: name, category: category, origin: "factory", digest: sha256)?.snapshot == snapshot
    }
    #endif
}
