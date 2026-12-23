extension AlchemyInstalledPreset {
    // Logic rewrites the resonance of specific legacy version 0 rack
    // filters. Only adjust the installed expectation. Never normalize
    // a native export or infer a conversion for a different revision.
    private static let rackResonance: [String: (installed: String, saved: String)] = [
        "2dc7d07240eedb91693f16c7c5fb220390edf305c7486b8ee833b06949211625": ("0.0000", "1.0000"), // Amphibian
        "f4d15adc664e7d62fbd21dcd862aad415b8387cce79597179b5c54ec75f7f192": ("0.6700", "0.6650"), // Aquatic Mallets
        "5072c1e6967db354665f5f2e19c9e614ba9e1f0166c460ff8f4ffe62d48099d0": ("0.6350", "0.6825"), // Byzantium Reeds
        "62369e2e665f8284cad1ae356b8654c997684a30d5a1a61a4ff030652bd4494e": ("0.0000", "1.0000"), // Chiming Bells
        "22dc88e78698dc3713e7903dbc9045c56d468222a4b49f655bfc9f0dbaaba19a": ("0.0000", "1.0000"), // Distant Battle Horn
        "1f88712ac1d0526c7980ae600595f793ce54d4546c8b2c8a4ab48122b6ccb33a": ("0.9950", "0.5025"), // Hydro Sub
        "8f352d8392179defea09ff504812a31cebecc6473f489bebfe531d4e25fc0152": ("0.0000", "1.0000"), // Hypnotizing Lead
        "67bb0b243634b4214c31169097d221bbd5ebc9da6468851d24bf0369ee38ac58": ("0.2800", "0.8600"), // Ice Water Keys
        "3e79bd42ddb4b5d9c91faf29e73e415b90b824bd571b4c536dd14fe3b1da3ea8": ("0.9350", "0.5325"), // Impact Atmosphere
        "b10901f98aac339b5c525433a7a369f61a37d42f778c50bf6211d5b3bdb9dc17": ("0.0000", "1.0000"), // Mallet Sticks
        "d41e4ea24f76bbe973ed7a3927c341d48d299fbfd4e3ee06d67dda6b1e4ef78f": ("0.5200", "0.7400"), // Moon Water Keys
        "5e9d81c453f39a9e23ee12ad9d4e23a14f78bf077713e1c3867f6dadb374e965": ("0.9800", "0.5100"), // Quicksilver Multi SFX
        "0500aad002b0a84bf579801c192ebb71f1d770f828c2b5629bb9d68fb9c8ad80": ("0.0000", "1.0000"), // Rainy Tape Bass
        "31864787957d36b5f25e171350b78bd60087f42df67d1da00acafa3dfcb07ed4": ("1.0000", "0.5000"), // Short Vox Brass
        "0ed5ec7e53d7b568a776c2675388f62efc0df58b00fb24e7ce64e2a250fb6434": ("0.5850", "0.7075"), // Struck Metal Drum
        "72e32d4a1842987a8158515fccab1834c46b3d2b29a0805ec53a3783466bdab9": ("0.0000", "1.0000"), // Thumping Loop
        "70a05b109e94fc4e6efe1a458742ba33c9683b03a7da6cd5370c616a4c41f7d3": ("0.0000", "1.0000"), // Trumpet Fusion
        "2fbe4bb711ee4e4898ceb3283722677d6383dc365db8bd294615ce0199190312": ("0.9350", "0.5325"), // War Of The Drums
        "4bb82ad53d8ca32198bb43eaed72badfd6100ad6608753ccc692e9465899047c": ("0.9800", "0.5100"), // Water Creature Bass
        "6a6ccd0cc725c53867285c7381ad2ab96238ac183dedc9e6c1d2fb32a8b3917f": ("1.0000 0.0000 1", "0.5000 0.0000 1"), // Let Her Go
        "18c68facb07ac885b016b6acbbdcbbc7e6b5317917dcfb7686ddbb46be7eebf6": ("1.0000 0.0000 1", "0.5000 0.0000 1"), // Celtic Fairy
        "b37e7c9c9408904da1a2734bd141af11d162562d0f7a225e477e2f4ab5406fd7": ("1.0000 0.0000 1", "0.5000 0.0000 1"), // Slavic Lands
        "6c753c03b86dc17ec594f6a596e7fd79f73eb47283e1558df7a5d8931d87f3c6": ("0.9350", "0.5325"), // Abstracted Possibilities
        "250d9aea60ff4a28935161bec6f3eabac6e4a9f39d6265688d4abbd30fcb969d": ("0.0000", "1.0000"), // Retrotronics
        "166eb2687d797e7803400703577705c767ad39854cc81dc0f840f4f895a87fbf": ("0.9350", "0.5325"), // Impact Suspense
        "53a1207cae9fa287b93864f97436e60ef8698b893687c57dae20ab95d5961a25": ("0.9350", "0.5325"), // Suspense
    ]

    static func migrateRackResonance(in controls: inout [String: [String]], revision: String) throws {
        guard let conversion = rackResonance[revision] else { return }
        guard measuredSounds[revision] != nil,
              controls["FilType"] == ["36"], controls["FilVer"] == ["0.000"],
              controls["FilFat"] == ["0.000"], controls["FilRes"] == [conversion.installed]
        else { throw AlchemyLibrary.Failure.invalidPreset }
        controls["FilRes"] = [conversion.saved]
    }
}
