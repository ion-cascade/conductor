import Foundation

/// The legacy file and native export use different layouts. Compare stable
/// controls with all repetitions and source ordinals intact. On the installed
/// library these controls distinguish every factory preset, independently
/// of its name, file, tags, search index and sample paths.
struct AlchemyInstalledPreset {
    private typealias Failure = AlchemyLibrary.Failure
    private let legacySlots: [Int]
    private let controls: [String: [String]]
    private let steps: AlchemyFactorySteps
    private let curves: [String]
    private let morphSlices: [AlchemyMorphSlices?]?
    private let zoneRates: [Double?]
    private let exactLoopEnds: [Int: Double]
    private let markers: AlchemyFactoryMarkers
    private let compatibility: AlchemyFactoryCompatibility
    private let spectralGain: AlchemySpectralGain
    private let performance: AlchemyFactoryPerformance
    private let playback: AlchemyFactoryMap
    private let paths: [String]
    private let decoder: AlchemySampleReadback.Decoder
    private let media: [String: Data]
    private let expectedSound: String?
    let settingName: String
    private let expandsWarpLoops: Bool
    private let mixedWarpLoops: Bool
    private let vinylWarpLoops: Bool

    private static let didgeridooFour = "20536ee695ba54d1990f113a7c280cf6cc62e7a295bce1d9bbbc27a0ebc9ef15"
    private static let cloudChamber = "1c11d648164053860ad63e3d1dd9158226782a798f4503febe9ecefd8778fb05"
    private static let rainOnWindscreen = "03ab0a3b7b7f70b28833200d17f013b778ba492104b4344f85d2c6e46f79149c"
    private static let powerDrone = "b9c27cb307215160be4c1bce7acbf7d3faa0df64e64bed6b4c11ac59bddbd8c8"
    private static let arcadia = "27115073bf1c4ef6d8d170dd021c936f76577be7848edc571635f8b1fa34b1cc"
    private static let knockingPercussion = "fc195cfaa42545ebf6391c170ea46a1e26abfeab9ca066c77b53465d56858a87"
    private static let positronicConsciousness = "488ad7abf666254b287227e8763561376603830bc17508d78e583f7dce39ea29"
    private static let landOfSnowAndIce = "790d5000e81be76c359ada45ba9e554a334c05f4cce76e58a79c56bc74bfc65d"
    private static let quicksilverMultiSFX = "5e9d81c453f39a9e23ee12ad9d4e23a14f78bf077713e1c3867f6dadb374e965"
    private static let seaweedCrossfades = "cb8ac36f33cef09d28b1bee7b4f03eb8f93ae4ac64080ca12d4a045fa9e2c9f3"
    private static let hybridCrossfades = "fd34b08ab931f26f9cde7da9e0c1f11364893b0cd625693b1cc9f5e1a46697f8"
    private static let mirrorCrossfades = "92c5aefc7b2039982daa947b0aaf1f3626a9b48836bb87b67ede3e5c4769116f"
    private static let melodiousCrossfades = "85ca1042cecae0287e45576099a79d195f8feef100505e2db1f627119bd05ef8"
    private static let reservoirTank = "b9151f4c9a9671da6ffefd17f5492c3987cea42efde46b52f2ebc642514aac1e"
    private static let bellVox = "285ad1f6faf1c4763cdac8d6c08b3f37d6eb3e72a9462b09017b614e48ba5231"
    private static let staccatoArps = "ea9c42d662772629094f1f6abf19ab91215a9de1b385fb22cb26d5b0b4320b3c"
    private static let carrierWave = "2b320f11d013586b489da520ac18ded779ef7cc5ecbd58353eb4795eaed7b210"
    private static let impactAtmosphere = "3e79bd42ddb4b5d9c91faf29e73e415b90b824bd571b4c536dd14fe3b1da3ea8"
    private static let caughtInADeepThought = "bf10f62e1c032aaff185186d7de64b2e9708e035397a2bc17e73ee65bed7f973"
    private static let orientalNights = "2a47f2bec204f967acd9bcdc80debf7d7964f8908a4201c45030239f9d65774b"
    private static let springBoing = "e341ade7471967cfba21e234584ebe5ee36bd54fd2a1cd1acb6314eac54611ce"
    private static let beneathTheWaves = "5cdce46064c90618dc258d0963813251906acb9b1a4a39a68b80f16dd1f5d4b4"
    private static let lusciousAmbientPatterns = "d6b18258000993b1b1541133c793b172b98b9522b4e1e885c33af543e77362ff"
    private static let jupiterRed = "5c127322401dc0e3524258ccdecb7d97afcc3ff230db1f55b36858ee4ef4cf80"
    private static let monetsGarden = "a56866a7cbf3a912ac8f252d06c63f4970a6501ee825099c876a5941df56c58c"
    private static let dreamtimePluck = "498a1199e379a7f012705543b1f652d6aa15e6a3a7e5633447e350fc790358a9"
    private static let icelandicChoirKit = "2aa3144ddeb5fc4dd010348f5f8689b63d5a49083c2dfc0abf5096694fa2d48d"
    private static let flyingThroughClouds = "a3419255b74d63a2d0adafc160fa0a566ab6c24229a5d6828d8d232e8c49557b"
    private static let europaX12 = "a37bad9a1c01ac75cc46db58e13e55a3de0e91619342cebd8dc6ffba03a59f4b"
    private static let rockPercussion = "3b97ab532bd4363b54dfd7725b1b67ee2709492728af2cfd64d7050a27f183ce"
    private static let iceFracturesKit = "414c0efeb3fb64ec6d3ae142b2e6e6fef973cdd5f3cc241bc688af4929895ff3"
    private static let happySplashes = "f3fdfd971c147ace761094711b5a3bd8773bacf629ed8ee10c19399ee23ec0f3"
    private static let glidingSynthLead = "c6ae972f046d15ca9012eca5176b439709e91fafeb10391dc7edfbee53d20cf3"
    private static let dreamyBells = "d01db5e4e66eb8fb4212294a3c08fe3a600f224d5746bb3c5e444470d975c9a7"
    private static let iceWaterKeys = "67bb0b243634b4214c31169097d221bbd5ebc9da6468851d24bf0369ee38ac58"
    private static let waterShredder = "07866261f6e3bd1895c95078585281e3753d6e2e294944815dff73c728e86c90"
    private static let crowGirls = "e1db018b10d79f72d2e4689b6885e02a60d1048c2760152a3a87b705de648159"
    private static let waterJugDrums = "4454acd149bb765f230431f84018535d752ab7ce6797407800021edcf2df0ee3"
    private static let baroque = "caa80d2bdedb2ad57d5ca901a629bca7f656f6dc2b408e6605f1295b494e228c"
    private static let holdMe = "c7d5f4234cd19e53d3d7c263ba4434fe41c4fc53b10cafe449cf0f74a4741ab3"
    private static let malletSticks = "b10901f98aac339b5c525433a7a369f61a37d42f778c50bf6211d5b3bdb9dc17"
    private static let roboticGroove = "cf24db16741d0939a73fd34f375224968c6c8c114c542ce75d977b897bcace7e"
    private static let hitMe = "af8072fe4e467da069ea9dc33b3cab250990bd4f1ffa4f8dcfd99e0abe276cee"
    private static let soundCloud = "d66ccfd3d801c1e9ab1077703d50b157b902d718b081ecf0971dcab076f97540"
    private static let distantOceanPad = "1daefb96c9147d05b4955b4a69365d57686e2fbd848c98424f15b02390137bcc"
    private static let glassySheenPad = "19eaf9b0d858573ff8eeeca3649c5f861546a587fb69f1888aa530f0faa993a3"
    private static let icarus = "e3e362de5b7e3cc44fc1fbd998f748aa30e16a2b4b57a993c02d550f647b77af"
    private static let powerChords = "c519109343041567f5999cf75d3d79e59fc759828b3686c45a4138284b4b3c2e"
    private static let rhythms = "77a0a9545b41f54a710d8379631b2a367e40812cafedf6a7043c9e5c9d98e6e2"
    private static let chrysalis = "32a533b79b22e7834182fac6a881040075ba07173fdca6040d6e546cd0e9c322"
    private static let reservoirRhodes = "5bb0c3ffb2cb89aa5324f147a37a0ed5df020fb593c3dab31c1fd2ec73475634"
    private static let pluckedThenBowed = "ed03926d6e9ffec03871c0502f69f7a94cb212935329d4a0595ea670a0359f3e"
    private static let overdriveLead = "3d421b8d3a9f3b8072e5f36d9e4e22392c652bd5ecae12d18ee988ff89fd2496"

    // Logic 13.0.1 converts the resonance of a particular legacy filter.
    // Apply this only to the installed expectation. The measured sound also
    // binds any changed route depths and newly added cutoff routes.
    private static let resonanceMigrations: [String: (slot: String, installed: String, saved: String)] = [
        "f6ee91716cb682ad636ddc5858612b3d06d7b482fff2ca5f1253399b8ebf1367": ("F2", "0.0000", "1.0000"),
        overdriveLead: ("F2", "0.0000", "1.0000"),
        powerChords: ("F2", "0.0000", "1.0000"),
        rhythms: ("F2", "0.0000", "1.0000"),
        pluckedThenBowed: ("F2", "0.0000", "1.0000"),
        chrysalis: ("F2", "0.0000", "1.0000"),
        reservoirRhodes: ("F1", "0.0000 0.0000 1", "1.0000 0.0000 1"),
        waterJugDrums: ("F1", "0.0000", "1.0000"),
        baroque: ("F2", "0.0000", "1.0000"),
        holdMe: ("F2", "0.0000 0.0000 1", "1.0000 0.0000 1"),
        malletSticks: ("F2", "0.0000", "1.0000"),
        roboticGroove: ("F2", "0.0000", "1.0000"),
        hitMe: ("F2", "0.0000 0.0000 1", "1.0000 0.0000 1"),
        soundCloud: ("F2", "0.0000 0.0000 1", "1.0000 0.0000 1"),
        distantOceanPad: ("F2", "0.6800", "0.6600"),
        glassySheenPad: ("F2", "0.5000", "0.7500"),
        icarus: ("F2", "0.0000 0.0000 1", "1.0000 0.0000 1")
    ]

    static func migrateFilterResonance(in expected: inout [String: [String]], revision: String) throws {
        guard let migration = resonanceMigrations[revision] else { return }
        let stem = migration.slot
        guard measuredSounds[revision] != nil || crossfadeLoss[revision] != nil,
              expected[stem + "Type"] == ["36"], expected[stem + "Ver"] == ["0"],
              expected[stem + "Res"] == [migration.installed] else { throw Failure.invalidPreset }
        expected[stem + "Res"] = [migration.saved]
    }

    // Only convert measured occurrences in the installed expectation.
    // Full sound fingerprints also bind rack filters and added modulation routes.
    private struct SourceFilter {
        let slot: String
        let types: [String]
        let installed: [String]
        let saved: [Int: String]  // Zero-based source index, A through D.
    }

    private static let sourceFilters: [String: [SourceFilter]] = [
        caughtInADeepThought: [
            SourceFilter(slot: "SF3", types: ["36", "34", "4", "4"],
                         installed: ["0.2650", "0.3350", "0.0000", "0.0000"], saved: [0: "0.8675"])
        ],
        dreamyBells: [
            SourceFilter(slot: "SF3", types: ["36", "34", "4", "4"],
                         installed: ["0.2650", "0.3350", "0.0000", "0.0000"], saved: [0: "0.8675"])
        ],
        "0c48bc3ec2f0b46fa5c4ebf527e59429b225a4dd38c38dac8612470f3bd8c9d1": [
            SourceFilter(slot: "SF1", types: ["4", "36", "4", "4"],
                         installed: ["0.0000", "0.0000", "0.0000", "0.0000"], saved: [1: "1.0000"])
        ],
        "cc20863bfc0c77645895535988e9c61cae95e203b086a16917e743fd33d991c0": [
            SourceFilter(slot: "SF1", types: ["36", "4", "28", "4"],
                         installed: ["0.0000", "0.0000", "0.6800", "0.0000"], saved: [0: "1.0000"])
        ],
        "6a7a79bf4890e47e041c9e0d91d73f21081b8ccf8e05889d4ffe6e9c3055fdae": [
            SourceFilter(slot: "SF1", types: ["36", "4", "4", "4"],
                         installed: ["0.0000 0.0000 1", "0.0000", "0.0000", "0.0000"], saved: [0: "1.0000 0.0000 1"])
        ],
        "76e19714da51092a728518c0236af114b3bf4ef37ae8232203b068656c942175": [
            SourceFilter(slot: "SF1", types: ["21", "13", "36", "4"],
                         installed: ["0.0000", "0.0000", "1.0000", "0.0000"], saved: [2: "0.5000"]),
            SourceFilter(slot: "SF2", types: ["4", "33", "36", "4"],
                         installed: ["0.0000", "0.9250", "1.0000", "0.0000"], saved: [2: "0.5000"]),
            SourceFilter(slot: "SF3", types: ["4", "33", "36", "4"],
                         installed: ["0.0000", "0.9800", "1.0000", "0.0000"], saved: [2: "0.5000"])
        ],
        "46e466815aa83dda30b283b46b128752ec11504c05b554423fbae4f4f189ae05": [
            SourceFilter(slot: "SF1", types: ["4", "36", "4", "21"],
                         installed: ["0.0000", "0.0550", "0.0000", "0.0000"], saved: [1: "0.9725"])
        ],
        "13ff00a4c04fbac9d63f3d0e2262069400f56d1df0593cda2d91cce89b15d325": [
            SourceFilter(slot: "SF1", types: ["36", "4", "4", "4"],
                         installed: ["1.0000", "1.0000", "0.0000", "0.0000"], saved: [0: "0.5000"])
        ],
        "72e32d4a1842987a8158515fccab1834c46b3d2b29a0805ec53a3783466bdab9": [
            SourceFilter(slot: "SF1", types: ["4", "4", "36", "4"],
                         installed: ["0.0000", "0.0000", "0.0000", "0.0000"], saved: [2: "1.0000"])
        ],
        "c10a8e33c0c629f6c78eeeae9f498d4aa9a2fd96e767673516d14df2a39f9e94": [
            SourceFilter(slot: "SF2", types: ["4", "21", "36", "4"],
                         installed: ["0.0000", "0.0000", "0.3050 0.0000 1", "0.0000"], saved: [2: "0.8475 0.0000 1"])
        ],
        "773bb84648f9c8696fc4aa84d7c68bc3f44cf16427c8a5c215cc8177bd5581bf": [
            SourceFilter(slot: "SF1", types: ["36", "36", "4", "4"],
                         installed: ["0.0000", "0.0000", "0.0000", "0.0000"], saved: [0: "1.0000", 1: "1.0000"])
        ],
        "22dc88e78698dc3713e7903dbc9045c56d468222a4b49f655bfc9f0dbaaba19a": [
            SourceFilter(slot: "SF2", types: ["36", "4", "4", "4"],
                         installed: ["0.0000", "0.0000", "0.0000", "0.0000"], saved: [0: "1.0000"])
        ],
        "30c0397113daf5e1996f57e257290f3c44eb234ac160bf72e287474b0fd81f42": [
            SourceFilter(slot: "SF1", types: ["36", "36", "4", "4"],
                         installed: ["0.0000", "0.0000", "0.0000", "0.0000"], saved: [0: "1.0000", 1: "1.0000"])
        ],
        "fdafa13e00f105755a72a7fb099bd04ae37ff30a057919866a90a2cf5e57f90b": [
            SourceFilter(slot: "SF2", types: ["36", "32", "33", "4"],
                         installed: ["1.0000", "1.0000", "1.0000", "0.0000"], saved: [0: "0.5000"])
        ],
        "ff33a07f2bc2795f5e88d01ab11917b41ad77b39418756c2589ec7ea52a3dcb9": [
            SourceFilter(slot: "SF1", types: ["28", "36", "4", "4"],
                         installed: ["0.6550", "0.0000 0.0000 1", "0.0000", "0.0000"], saved: [1: "1.0000 0.0000 1"]),
            SourceFilter(slot: "SF2", types: ["36", "4", "4", "4"],
                         installed: ["0.0000", "0.0000 0.0000 1", "0.0000", "0.0000"], saved: [0: "1.0000"])
        ],
        iceWaterKeys: [
            SourceFilter(slot: "SF2", types: ["4", "36", "4", "4"],
                         installed: ["0.0000", "0.0000", "0.0000", "0.0000"], saved: [1: "1.0000"])
        ],
        waterShredder: [
            SourceFilter(slot: "SF3", types: ["4", "21", "36", "21"],
                         installed: ["0.0000", "0.0000", "1.0000", "0.2850"], saved: [2: "0.5000"])
        ]
    ]

    static func migrateSourceResonance(in expected: inout [String: [String]], revision: String) throws {
        guard let filters = sourceFilters[revision] else { return }
        var migrated = expected
        for filter in filters {
            let slot = filter.slot
            guard measuredSounds[revision] != nil || crossfadeLoss[revision] != nil,
                  expected[slot + "Type"] == filter.types,
                  expected[slot + "Res"] == filter.installed,
                  let versions = expected[slot + "Ver"], versions.count == 4,
                  filter.types.count == 4, filter.installed.count == 4 else { throw Failure.invalidPreset }
            var rows = filter.installed
            for (source, value) in filter.saved {
                guard rows.indices.contains(source), filter.types[source] == "36", versions[source] == "0"
                else { throw Failure.invalidPreset }
                rows[source] = value
            }
            migrated[slot + "Res"] = rows
        }
        expected = migrated
    }

    // Independent Logic 13.0.1 exports, identical on load and after reopening.
    // Keys are the installed file digests. Keep the source/media checks even
    // when the complete migrated sound is known.
    static let measuredSounds: [String: String] = [
        "b12cee5612498186e8090627399b791621032afd7a5165430f0ea38effd11948":
            "cad60a2c8703555eb42f628d6648f86f7f3c9d502ce00af7d27143fc8bb85361",
        "9347fee7e35ca7c0b5413029080c48b68db65573736e2f6d312ec186c118df23":
            "0f4061655047bc1356596d61ff1877172bd16e1be3b755e706432e4b2bb457e2",
        "fbacf4f3232c777b1ae7f608f4a3b2565e06206211b46977278caa58ce9a21ad":
            "0280863b43baaa41e5fe353d96f81af4394b4bd9e143f0f8d8c7ba6ab9f76202",
        arcadia:
            "840ec8bf82bf6eba9e66f745484745315cad83d77c1276237f09d6619eb454d8",
        knockingPercussion:
            "7bd5aa7ca89abdbf14c8d12b22a647d8e3e343d968e27d47dfa2918ddf442758",
        positronicConsciousness:
            "028d0765df64d9588496847bc5dbba59fcc15007e624128b778d8d1e82905214",
        quicksilverMultiSFX:
            "2bc8820bff9cf1a48247fea41969613439c21df7d145849a90f148d217ebaf2e",
        seaweedCrossfades:
            "88ba2415201550b2213dcef4833ff37bd61d04062e84dfc3224c658ae2e277b9",
        hybridCrossfades:
            "565ae77bdcc01816ca15e2037683d1232cb8d81c99807d94fa5f9a959c00c604",
        mirrorCrossfades:
            "ab61fa576474d470e096300ea657d233d7efd7eb6c673bc87c0600543a342476",
        melodiousCrossfades:
            "e424f57a031b1e3144c26b922b69d58b9488f0064cd287dd92992ff8d5fceecc",
        bellVox:
            "b44df980832312cd3cbb594bd6491b4f5213d3824f8f41a3da9a2cd380322e75",
        staccatoArps:
            "c5d549ad257f658d9835b20ce5b9890e7d040234c1adfd075794610c4b20dcfd",
        carrierWave:
            "496d520aa8f71d7303e3246e44b9b0ef690c72add212ef6e28f988e8a8bd904e",
        "2ca6c12db2b3fb5a88c44ee8f08094693cf8c0eefdbe9f7a8c59bfb3cfb5b54d":
            "0046a93ab427d3068fce5b588ab555ceaa725a0f0209721d15852bf0b683b18b",
        "0f10593307e441994596ca540a8db015b509e77fb2d3e6d6d2d7c193ff4af276":
            "fa54af0fbb79493a8911c2974e1183d00dda3f629a16f421232b15cfe0f3145e",
        "2216602b6b0d9a3b16d90b757f75b905acb3073ac54640d690548f3427c54178":
            "717dd75bd7aa9a05a159fa8c386fb1503a3e9e146aca21bbca6e921da8e58839",
        "270fe64ca7bff55d46e644d75eff7ef0caa4b576efbe2dcbef3b0f40d92977fe":
            "827535e31e175d65460d093bdf3f6bb1f96fcc402abfc6a2503faed1c6b3fd98",
        "2dc7d07240eedb91693f16c7c5fb220390edf305c7486b8ee833b06949211625":
            "c033c3b97a3ebe3143ddc5e72bcf484732979b83559a9e0a0ec2213cc6ea99c0",
        "3acec7bc76b87d533c488ba6d3698a4ad1a0877fd4e28d783a040d6f8e1d8e9a":
            "806ad131c6551d2accfc9e9c61e9c92c14de47675ef7e6f52bd0bcda027d86e4",
        "567dde46fcd628166ff9d82de26bb4d90cc7bf5ab81b657eafbcd8960290d27a":
            "dbb3a8497c0e974fbc7e7587049fc7fb07d39f1d13b73d3492ae5763a990a0e7",
        "5f10ee734899fc2950cc4bda6139a91b85cf174bf9369674ce471351726d2f04":
            "2ba94d9bc510210bd024420422d5c279d902cf5dff48daa4742c70b967f6e72b",
        "63e2b02cad8ff309e8cbbef8fac063622f34fd0edaa4fa933389be1a62bf1853":
            "94dacc02f8ff689c276c0efb09f1637870096d98949eb2af4afe70774dfdae81",
        "6861efc9b0b234e4953fd80a564fa9726f3d737a89df51dc48d1a7772182fbfd":
            "768ab64264f52ddc88551883bef5b3514ac6c13407aad5d94bfce52383ffe0c5",
        "7dbc726a3c7f233c3f0e7862ae6dbc7623b61f0c6939ff52df243fe315539391":
            "a091caa5a23a2b64a548da4e6bdea8db48ca82a1bd7c33efa052e212e0070695",
        "8f4fdf5e4a0860e2d5359932fbfc97aca8e603d68a7904531d8be1e89c0e27e4":
            "70e3cdd3924d6ab56371cf46993a7af39a0a15bc734d62ecfea59226bf469fe2",
        "924a33c725a04c9cffe0903777fa07371666485ae6fcc62c3d5acf47f9700834":
            "40edbd4d5df48ce4cbd81df6b794901b36ad67bdf2e67670b8efdd7cb1da810c",
        "b795389899c1ec0b383cb08030bbb3444e016430489cf5d54843ecdde63b2ec7":
            "506de93d36c4df6e64ba90d20dc894a30b4c0cde828d4349019b38c82f1f1f1a",
        "d77dc9564af8877493fab635bd75b2788b8d8aae3c3eb7e953578f6edd3b335e":
            "2db777fe7f826fbd6f95a04861e10a366ac8c9d6a215357c6e8cb5f12f74269a",
        "f346f641effaa055d19f33d481d16bc1fabab2ed1df246f118e1a8c8d5533e08":
            "67bfece4a5c31fed14fbed84a7bc871388712e273e4963fea6c349080041b13e",
        "f393165b2c87290d0b3e646d1ae393a19d1edea7db8d462a63ada1f1d5cf6a91":
            "919bd920cc97ac5145f08334be4162cb65a70885b511e48ba240f7926d0b84f5",
        "f4d15adc664e7d62fbd21dcd862aad415b8387cce79597179b5c54ec75f7f192":
            "cd57344b93586b840a59448e8293cfda1dd263f4750f55792db366d374d2ef1c",
        "9666f7795e502238bf2f74fbcfffebb1d7b48e1048414f321b245de00f99530e":
            "485aa086c7cf0b1d3a6ff38aaaa1782bc1f95036be611d76b7e3284ec9080363",
        impactAtmosphere:
            "cb4eda60f462637487fcdef276984d14e6ac0a34effa59008b1e891eb924bc15",
        waterShredder:
            "e4a04d86116ab903732bb5bb5a4f7c2061fe9656b9c00da3a4a5938e6605c87b",
        chrysalis:
            "6f1eeb89177e5887e9e622c865cb4a80d4c32b9d741caaecff7937857ea25701",
        reservoirRhodes:
            "62a6fc703b53aa8845cf5a45485ecf3b77638667cab4bd7032c4f5b0896622d4",
        pluckedThenBowed:
            "07ca4ed55670a954c5944606463db766dc9dc2adb073b16d9e4eb36ffc4df3fb",
        overdriveLead:
            "91a4187ea093e7a0a0b80082dd21940696055d66c439b58ce2874ed94d6ad4f7",
        "a2356eda8d1c5139d42ff58fdbed4973b41dd7fbbfb5753b353ab37154f54c50":
            "d307e7cb73d77be80230f5266905fa7dc244ee9ad57389651bebd59d5b4360cc",
        "6b52a3e95c15839ca29f9e52dd71ed97a18efb742291fc66e1e6e7f0e14a2d0c":
            "9eab229c83558163fcc7211047173f70ff341a149af203a52a7841d4a1f6364b",
        "323da251fa98fbf30c080bfff0db59b5738604e19e641b50c4df2826db9ef172":
            "764eb551a7ac631f537ac6194bacdc673a816740b47950e7d32b8fcea8cc0d9d",
        "63c83a047c0e52e7f8a33fabe99c23072005bb00d98e76a077a8f720ece12797":
            "358ce440b6ac5e3be27caadb501120d4d3e72b0665632f7ae7af29fd1cea6533",
        "d54f183aba5ae6b0828701e266e614f001b9df41f36e13db4cd072fc29c89e10":
            "d6cf70345aab947596d4a7d8054613ae42a5b7cbb91d5f222a1985d02453022c",
        "0ecb2f58c2e008f31ab395cb87e44d469ad26cfd41744f14224568d553bb8028":
            "6ff906320dd9a133f2d55f5886ac5e7a6c6a4e1c7de247659e06e75221e16042",
        "593b1e9cdb64e6038f2b65f17c1b672be6912de07e4d2f1c346868feba7536bc":
            "2c6f921a412f135b5daba5d50b9d4afc13fb1afb24bf99f69ae26773d7b90988",
        "7da3d9b830f9a1fd7fd02e660efcbf0ec67331b155b2693398a0fa51e9cd3f85":
            "155a1c05dccffc242dbcc9b4d1b88caf16a3fd96d7c89920a1430c0900a9fe20",
        "4991d7ad4e5a049986a7ff49578202323ac310150f909cf1ce48814493e08f3f":
            "651c7301c66d8e0d0ae1bfd23f5122af6db3400a8243961296827be0b46b9cf4",
        "b93e274e9fd3e8530aa24d24589305f937ec05801be240b2a1af27dc1dd41a7a":
            "cf2f9c574b8cb768dfbf50c53b2fcffc8645e600832cd710d56e7968b973f290",
        didgeridooFour:
            "2bbb9e4247c4ea3257359809c194ea1837673c2a1622b37ab98ceed9d8e9a31c",
        cloudChamber:
            "682ad0ccc44036f1f0eac88c97fa828a8db2435368fad7cf5ab0176eb443357f",
        rainOnWindscreen:
            "3b8d3b5677e2b6cde0b49503d2a0c3bef91943685401776f737e58899b2e8d7d",
        powerDrone:
            "414bd3f31cfb84af8577d047bbfca92d141779ce83413d314b040845f4751ec3",
        "f64029d920ee812420b8a7c48c84b3f6c821c5a35f4853d6644cb348c44c2c32":
            "104886c45569515449a02406c10c3578fbf30ef224b45e71f61db2d34a60defe",
        "4b69441939b2ed98327793e4d37a3802af9adf1706085f3e0a8b8444e562f26b":
            "9861d6ce5d92a5f58627d160818ef4a116f22978dece6a7dd43c1e07c4f7de6e",
        "249afe9cd2661b75d9b4f0b0b8bd502c3728eff0311a78d7bc6c6eb3866959c2":
            "6d6c2d335093eb82b0e06ab6c01cb65c1a4fbdb12219f2f0caf38580bdae7a56",
        "8cf6a79fc59154f4fd3db1d54678ac741e924d766ba4df7f29c7d94188747dd1":
            "e4e8a2aeae53748d19590775a3886dbb4ab673dbbe6c18b656b227cd7ca33662",
        "ae4fc35cfe541c8d6f4506cab636636cc7b0d0c1666d5684c7ae125d929b2e0e":
            "f509247b705560955a8623358b7dde856a88e9753aa51a2d40b38b485c6892df",
        "98daa254b5543bc7cd55db875fc69f40a0fe2ec07ab8a0fe0697d5045f2b1f22":
            "4922ffd400c54dbdb7d427e80542fec7f86f5cc9a76d2ac93d1864cc0e70c3d1",
        "1e4c629802cfb5b345d1fbf08b5102a2807ecc6a02dbae656b5fd3cf213405f9":
            "3619efaebe5b576f1292be1eb84334be2c8570e8d2b1ab44c6c2f72f7343bcc0",
        "f7a8f3316c8199f51c3e197ba598ea5b5396dac7a0b57e85c3a49a73815540c7":
            "d4c8bdcd14b0581c3174fef572fad1487f8488911a112bedcc30fbf8d2e75787",
        "d56962d883349cd103cf343e39f0098283612c25417f7405112fbaa293e2fb5e":
            "e71323358f1b14ad897966983e68402de896b8df6b5d7e910c27a624f622b436",
        "9e277fdc1ac6523cc8f0ad803f13f89b88b2ee0b4a852f2437ab207519e8a840":
            "e15786cd1ed143594cf98b07f8abb3c48cdbe8a50c71c7d430c876d80487a6f0",
        "457e3154af2ee8d25435026aa4c63e1b405e817eba862e4f76acba14a3a2f843":
            "f87d76853c209e05f5abddc3d64c6f1d1466874a0f7cd76e5a2da6c2caacba81",
        "f8c0463490d1e193485620f7e28a070cfcaaded319793bb6599d3218abcc6d6e":
            "14af4ba153f75c47ab612df0c945e59b80ee5c0532494a1dbe217422feb56a17",
        "923a71b0f0b4ae649bb670b6329eaba4b41097edacee1b55b6d9f58a7f8f7032":
            "a0518c691db96e5ecb5b4abdd781100b25f8fe9709fddb3e16ddd5f5bb226455",
        "81ba82039573ed1e14c634dd5a7dfad13784531a75edc1cb166137159004429a":
            "83b8440718d425cedbdca14140a1303c9680d486fa17312b51ab4f00608f74a6",
        "c91c2bc898477f3b77b0a6e4cea446c1da75df847ac01e2626d85852ca2ac126":
            "1d2966cd337bb7133367fa55f8d5c51f274e4d62a5f9c9b6fbe0bd9e75619290",
        "71c572d7446f3dd0574dd03f26ad75503109d25602c0aba74665a9ef99a7400f":
            "8c6215a365f31ea3adbdee99af988ba95bc783d0792b842b11ceda839b176900",
        "f6692924f944d4151e1825dda7090aa9238c14677a9383696714810554eab7e9":
            "4f41fb7ce76b89bea9a841c31924135fd1f82179bb6ef5147f5ae7b7c37e9d46",
        "06f1b574393dfb4f3b06f2b36f3f91b73ce24d1b022732411f9ebe31ec66d1c6":
            "f2b9b37925be00bd5408d438d3045a39e70ed475c03d3b298627cbae60a8e300",
        "e3e362de5b7e3cc44fc1fbd998f748aa30e16a2b4b57a993c02d550f647b77af":
            "af73f679b4093492c7e918e553c0bcb4d828ae1e2037b3d093e1f7c508dfd19e",
        "94625bf8c8344426f09c1fa371341ebcde611dd60de839468eae7fa42f6e05c4":
            "72c5c11fbd456e2d38015b8e92785e03f2ac5866521d9a2c73f7226f833db9e6",
        "b20864b4bcf2340b4370e6896fe61e106a80245fff5abd0df65be51d5e45f86e":
            "7f8c592f6cb647d90aae89995e5c59885552cf570638b71d9f5a190436b011af",
        "0f118e86f13a2798f8260817a13b6b3dbe2b1c31844bf6b03b451f10acab7b30":
            "6c65d9f4f48fc320ee525a4a7b5304c6ad712b7ca5cfee7af9959128cc7097da",
        "1f9ea46e139f73517183d596799501bb23b4504cb34d10919c3cfd9f1c914590":
            "e11a59cdef8cab205693847565e0ef621a43e5eec11b6097e474cd453bd023f3",
        "fce1b34a1e8ca5ba4fa173857d9c911dbeda330af0ff0641014b77cd3634781e":
            "361f7228c46e600eddb23d08fb9edf5e3f60779b06845a150cc402417dae6144",
        "6ad5803c594ab7ed9bbd6c16294ac5cfa6eba22323587333f84e3efa81eb674a":
            "61117093ea39f0f530167aa7933ddd90516ea0ca79902bdf83d8f71e6b6166c4",
        "d218434687effa83a98d6f6f0198bc033bee745e13d4c5cb3b7fe7489a6f8155":
            "01eb95e58fdaafa749847e0a9834476e787e591ad405efa8e071302d228731c7",
        "e1db018b10d79f72d2e4689b6885e02a60d1048c2760152a3a87b705de648159":
            "119e1a355a60da9ff66178eaea28d51f4240cae3f912572f62c0c29fb5a4dfe1",
        powerChords:
            "06b7830e60bd069dd04950af357dc6a76426d613513becb27a4b97fa0316b047",
        rhythms:
            "8d8f7811f508e79ddb70898b2cef7a6df5b5221100d20eb2ed6df084e055d60d",
        "6b1146a0e2e29ab4e7a275f07218b168be52ba5e22ae4a8385c408fd522d31a5":
            "38bcf923152e95fc76794e9a2b592b8daa33cf35d2ad29f9317e8f23ab3365e1",
        "2b5b397d96225862ae98e64032176fcb7a7e367d379f2a1213ac91cac9edfb84":
            "6dc7bed261d4b8a935ea18209dc21de282f9f7fa079e35470136f14befa0a970",
        "8ffe9a9efb5687691b72a93c248215f742b7b922143e3f9daecf764832f4ac85":
            "f8dd3973afd7ad6c85d55d39a74ae684579cd9bd97e6eab694c5fad61d3f2314",
        "e3d6c35889987f68e55e135856accc2247c3fbb92c836862d1de93e0099ae976":
            "35950cdae2cf4055d173da49c5e1c4f2f795207594e0e91c3de13872856d1aa2",
        "7754a5d00fa7e8c71c709d78d4667b6e37667bb542ff1e3ccc4d07667a58ca7d":
            "6d3c3b1c28cda2a970c16f91da48e4a679616c34bb3cca6d27eb8d0b09f9ad8d",
        "6989786cb711ced9196fb142dfa98834cc7b9da0936ec412e8e734a99c993fa5":
            "61a8edaebe14c1194b2a226fdb8bbd7804c846bdd3237181b52f924bdb970110",
        "24f050dbb39d9dc9f83349cce8a77195effb2646a440c1d8cf6f9ef9a8df84f7":
            "8ce51ed93ece06318ed83c33717b0711ebbf3f8cb587f0f62c9ffbeb91f08543",
        "84d1a2c506d7c5037648714d7fbc86972d3e326f12c10fe3a5f5f3f0168e8653":
            "8656c7dcf208441fb4b5a41cd1d57ce5155a2e36120d3f736516fa7f727b57aa",
        "cfcf7fec83f4e14d13b1755082b30f8112c7809ff9708c1e5d90521f115d3215":
            "4782572126d6d9280a674796f19b22cffb2b45c795c0ffe2b33b57f49da9c947",
        "c1c5a24ebc913462ee98ae8b1dcbc22afd8cf135e8558540c60905abb21674cc":
            "f97609654e170f42a6131bd5925c26d8188162dae9b0ffb4e872144fd4d78635",
        "67f30e41c3c32c1120d690946cd9fa37b8437b9b82f410b175b2ea20fd21d9cd":
            "dbc9fa151cff7095e0b3cd0265c72abd2be98f152cba0b83325fe5386e972354",
        "d2ac9610bdfc27b03cc40548b4da8c7f7343d6977c89c308702ed336e703d1e5":
            "4e085f51e679142c427d9326dc24028b409d87cd8d870fd9309d10ce78f1017c",
        "6a213b61f2cd8824858903ac453ce78d5a5f04d0d988ea6c20d92d2bd2d9097f":
            "29f78ec301d9ef8376e837d38374c47c84365a7185fecbb71f94257531d1c2e4",
        "a7ea7beda6c1ec8ba053ec4d17718cd61cd221e1227ff06e755e07bfe5772472":
            "9398db334f0ca834f34ea3d9f3c160e94b5209f16ecd817cb843358562d2ba93",
        "6cef9371270e7241f0242e881773c6345e1d390a6c160b8f0657c8d7004dda93":
            "c294fcce9d00ac252e427fda62f522654199e00d5a4fa5e67afbeb3ae31b5443",
        "862c023f24cb5e53096184e66901e0d3b1df900e4174a7b84edd3dbda3182dc5":
            "a9d77d0936a14b188c08faac0ace35657841e2917d4dc995085c64d328b11f31",
        "407008e22de212af7c627822107c2d2a65ef1862af0fb53f24a3787a5d57046b":
            "84cb8156681d1182ecb7530f4649ebb52f310dc42f9a7087c4e761ed3860d8c1",
        "bccf3320bea5f7deb4b5127e4d6bb27dc5d18ab773c3eb190c4455fe9e0223ff":
            "31b7d9e1de1324e959f1ff9d3d6e5ec7b6420381a69727248dc71357c6461413",
        "34e7e2464c82c3d05d9a9ea89d06dfd8b3aa08f01536f871c425d5dec42b550a":
            "629176bdb3d3975db35b395692138d6d814dcd1b43c6ad2c6daa467982598184",
        "2fbe4bb711ee4e4898ceb3283722677d6383dc365db8bd294615ce0199190312":
            "5223dde419ad53cf76da23c8dee16a40c12bbc23e50ab9456cf38649b5940183",
        "bd956e6af4cf16f3fbc9fd7dcf1fc6e88beea4e3283f3e50a9a50d9e582a4f55":
            "14a5a2744d59006fb16fff75b1c925725b514a64f7bb7eaa21635b8d951ed70b",
        "7fe3de199b84e6656ee04943e812219a40349b6d509f80cf3131a06f8f64cfd5":
            "0061492b5c4d6fe239f88cf7821abb23d9e915281dd98c7cc581e1f73aa78e8e",
        "4c2e5137b7113307edebc62afe499cd9a096e3b02567c20a4a3fc73db72b4532":
            "5be3667b6d45953ac7f506d844c78540ec77e81363cff6aa695661786923375b",
        "e8315005a4754ba38b5553656fd383e20c0bbaf8005ac2b3d2bd01eda78761ba":
            "37121700adcfbbd79103f075e329b7124c83796d6bd76aa3575dad7174f87d0e",
        "bf2b39fb0161baa0a16f17f1fcc1448d41c7252b11d442bf7cb6a279a39c87f6":
            "171d0dbb4564494400d3de3687bd4bbe8380dfd12234284de3873d0382f0db69",
        "94b320a01a5304b6fbd3ed82e75c91563d29aff5fbfa02ed71614167be035875":
            "3ccbe81f07f058653af4736fdb319e0f4569c3dbcee61d43191087b537953642",
        "c2de2bf62a51d1d3278bd38be732f22cca0fb59610953424be26e0441dd79ddc":
            "5edf6ce031592cedf60597bc3104cd353f7798d55507aad4e7e0b3f6729e0bcd",
        "62369e2e665f8284cad1ae356b8654c997684a30d5a1a61a4ff030652bd4494e":
            "6b50857b9a93f845ee115efe99be776ce1d31f6eeb01cc7a92f4acab9a11341a",
        "9ccd510d8b5931acddd09874500987d62f9b4d80dc885450272fa6279cd450d3":
            "3e45f6ef3597265f9b101ba92ea6a4d2e46be3efa27455c5449c1bb19e04d0d1",
        "5072c1e6967db354665f5f2e19c9e614ba9e1f0166c460ff8f4ffe62d48099d0":
            "a24b47dc992e1f44ff0a41ca4fd8cf8006e6bb6dc1a26c2895505d275ac7af22",
        "2302fec988782cab7aca7c6665c3508b2eedcccf7b185a39b7e7bb124b3b4aa3":
            "12579b2a33f72acbc350236187d7e8a4d37a0a01e40fde26d84b01733ab6f43e",
        "ab99a7ade2ff09db429c8bcdda68b6e31b4443c5dd7e4e440440e1fabfe75fc1":
            "18d1da56d110b0ef9773a2e017b8e93ba20f8055010c1b93fc214ff8d1cd8fb4",
        "31864787957d36b5f25e171350b78bd60087f42df67d1da00acafa3dfcb07ed4":
            "22c61f943326ec633b8571f305aa3eadbc4ad927c9dcb0a48411e8940702ac9a",
        "70a05b109e94fc4e6efe1a458742ba33c9683b03a7da6cd5370c616a4c41f7d3":
            "5c3997ee7503b084c81e225edfb0eb30fc61946999fa3b31d19b556102b5f515",
        "115dc3a44af226810e8db94dd2f489fb3215d100e2e89ad363d6281d31ba514f":
            "2592e24a19b4fb697bf7ba28ef4fc12b94c8f4650c5e145bd8eed45e04384e00",
        "c00f02b980250ad82411afb892c167e96fb92bcc1484edc9fa01112c3be75aee":
            "641e9c1498cfb56ba80a8ddb2ad29784de94d7d7174a209485cb1c5deb52deb4",
        "93f8d4484355e7db69e5d03abcd989d5062e05147bcd2c697d537cf725cfbcfd":
            "f0a33225c31049ec3c65c3803437a44dcd76283a84d6956ef8891167c5a62b13",
        "4aec414dbe372b38d42f7dad1a1c799c08a5ba09346d78b02ef86b5f355181ae":
            "e3c0ca1bc8040097cf47d38b50c64aa37964c6ea02680becfd741fdfe3708be4",
        "dd60077af935eb0d3ed6c61733f2a7b84d45c8f4d844d7714924e730f14eff97":
            "738fa868ed9aa4f0f8bcad83360d19b0ec2a075b3ea5aaf9862c1f53fc3604db",
        "1ac84e8bdd06a94a4f4415ca17526b1ab23b7d15e7729e5648c3aa3f9d5671d8":
            "fa7d975d7e38484bc9dbce80006a94d545ca1d1c3331796ab468d94b65c0001d",
        "28e0718c42e3dc790786ba3f9f7b9dbe9149488de76d55f0e1a36e2a5cfa9a1d":
            "036dece49374170b47e95bf5b9fc94d2f0f7c200caec324ad99873d3c0cb7a83",
        "0a51eb30fb41192ab15c099ded35a5573864252e0dc46dfeaa9bb74f95e69457":
            "62ad695c442dcf1d8c29164e0ccc5ff24121787a4abcf5206ca43b1f05ad1d76",
        "2a01e019e20a9e777384644c08b730cb7aa69e541d44bf0bebcdcf6af341a940":
            "b79d01708abc822d0b80d0dd9e848e080c1e4c2dddf6e920b9c3d98f2ac47e75",
        "a7ade4b2d79b10c7272d6b5b43f655c43a4aa1c3cb7bcf889f738c1b47510ddd":
            "f28d8397541fefd8c10068a99339335df677089177c0116520367be15c8d4e9c",
        "fe38f261ef31756a3be1198b2931f950dd02ab74e981a75019e225d303565258":
            "104a7f0ac1267caa612cbc1455951276788090fbfa2fe7bb61471824d1c8d5fe",
        "4236901ccee58e7026063dfa7310457778f82c4ca425fb286beee82a18fd85b4":
            "7aa80e641b3c935db2eb23cb9c8509a310845e2c2eb00d40f497c2bad02770f5",
        "4454acd149bb765f230431f84018535d752ab7ce6797407800021edcf2df0ee3":
            "9813ea745e0c048c2b74097481db95cc81c445f85c1a79ee107115948c11c54f",
        "caa80d2bdedb2ad57d5ca901a629bca7f656f6dc2b408e6605f1295b494e228c":
            "f1307c626da12daf3043e3d38daffaf6b3c0dab7870bcf14b9296d39a14e49da",
        "c7d5f4234cd19e53d3d7c263ba4434fe41c4fc53b10cafe449cf0f74a4741ab3":
            "15bd71c7bcb03f874b45cc8f20aa608ab31aa5908350975691df12588d7c277b",
        "b10901f98aac339b5c525433a7a369f61a37d42f778c50bf6211d5b3bdb9dc17":
            "9cf573a007cbacb047802deb348bb6d2f61c23409b19ca83d446ead46b4feddf",
        "cf24db16741d0939a73fd34f375224968c6c8c114c542ce75d977b897bcace7e":
            "aa932d5b5d36848e33051ccc73e589c6a4a6b8153f519faba32d00a8d856c777",
        "af8072fe4e467da069ea9dc33b3cab250990bd4f1ffa4f8dcfd99e0abe276cee":
            "02f33ee99ba65b3f211ec8731c0c51c3f1cc1669c2ce07106bad67f88fab1ced",
        "d66ccfd3d801c1e9ab1077703d50b157b902d718b081ecf0971dcab076f97540":
            "916faa9a836c3291b5664f85d42303828c9b76aff9d0deb7f57821a291677ac6",
        "1daefb96c9147d05b4955b4a69365d57686e2fbd848c98424f15b02390137bcc":
            "3ac42a7d49f42cbb87ada6b5ade28965a08aef8420420bf2a3d66c1277dd0dcc",
        "19eaf9b0d858573ff8eeeca3649c5f861546a587fb69f1888aa530f0faa993a3":
            "ff052e7d4b7184e99bf67656f82789fab83938c0750aab4c4f1f7ba9a3412d23",
        iceWaterKeys:
            "116be03aee715f896e2f61d65b8c3cebe30e3e5fd12a5710916e9ae4416e19b7",
        "dd568290739067c469557bb4f6e6e1157e4e1b99eb29fd1c53fa2459f0bd3a5e":
            "d02d6147024bd212001eeb63d4a35063680be076d5e0bc44ab59d3db00a3f491",
        "8c0f6e5055b836d06b19f63135d165210863e53075dec03bd26453d4b241ebf7":
            "428dc355c622087fdabf902e95502d8ea681a5f07d2d4c50d179241c47583ba5",
        "691700b617f7bf3716eaaa05b1c36c44905c8541f3fbcd1479a4ca883941ab55":
            "67667fb1ab7b5f9a5ee9f39f29f10f238afb19249b237f14d98ec4d2c6768427",
        caughtInADeepThought:
            "c3758d586992675351cec9b6bf9dd3f6ddadd220dfdab7cf3504087a0fe5419c",
        dreamyBells:
            "75c594e25c4b73c9da54f9b8cec9fb2f0272a31ccf203edaa9e5a5fa74d6fad0",
        "cf31842d0b36384b8851875718b40414088244aebbc48df5b32d952f1daa5f2e":
            "7adf330919417c6d8c91d9a95d87207e54a3e3bf2d8e0427592526c8bc070063",
        "d29ab92b1b3a045dd71e6b03a195a523a66f8f1478ca7456e7a2041309fb5850":
            "8d763f21ee3325820a6c296f4ee43da69df27fd87ed63cf68e1523fcfd33ba43",
        "b9c51141a10aed209bce1cb8f7beae7d2bc15c597d63bfaeaba8e5d4b165a89b":
            "1f198e31d5e6662f29523711cc27475c241dfaa91fa5ce86bcf3685a49b8f4cc",
        "eadc25dbc63d295b45b1d43a856cac23539bb48fa93bfde17cf376f72b2ce9d9":
            "077ddc620aa9638fa274653a54ece0783556b07a75093dca107f68eb28917f1a",
        "5422246cd5ad179f9cfe68c75ea1ab509f60740ad4935447748a2d3a1ce3c55e":
            "6578f653dfee2216b66c0d87b5f77194f358f9cf1d13982985558ec33c0831f4",
        "97359f2453b66eae20aa2c80e3838c0e72a0d5fa03a413fb495e15bdde102c24":
            "293407d26571ad5deca8bb9a0bed200c597c9494569fceb17b2044968f83ff28",
        "70c6026435e3886cd0b5f4e0645887663aa4b4299d0b8f0c86d22079066e57f5":
            "36eb535c095f9a63e89a7953a11d34bc905435104d1c549521d5d752efc3bffc",
        "0c48bc3ec2f0b46fa5c4ebf527e59429b225a4dd38c38dac8612470f3bd8c9d1":
            "59837eecebe5a21dd1d11d4a6a612609b1cc5d170d0fbdf0c74ad2d992784efb",
        "6a7a79bf4890e47e041c9e0d91d73f21081b8ccf8e05889d4ffe6e9c3055fdae":
            "082efbac16f4078c2813a119538b11ae8e075e0e797adddb40d34d9d658e85f8",
        "76e19714da51092a728518c0236af114b3bf4ef37ae8232203b068656c942175":
            "ca2596bc9ab0e5ed4e917560629e7bc574f97645eaffdeb6c03222e50bfd01df",
        "46e466815aa83dda30b283b46b128752ec11504c05b554423fbae4f4f189ae05":
            "3c10edaf1d63f193970979a7f4a003c6c97586ffdd12c380d931db70378896c7",
        "13ff00a4c04fbac9d63f3d0e2262069400f56d1df0593cda2d91cce89b15d325":
            "92eabcf83d01e56facf1f05d73cbece1339098e92562eaa3211902e9deb4e546",
        "d41e4ea24f76bbe973ed7a3927c341d48d299fbfd4e3ee06d67dda6b1e4ef78f":
            "58628166633e96695b9f599a85d2004c7ad9b8434a40ea4f10250611b8f4553f",
        "72e32d4a1842987a8158515fccab1834c46b3d2b29a0805ec53a3783466bdab9":
            "48e8bafb01a804d4011f74b67dbab83a548bdcac1ebfcd0478d5dc2cc72f1c89",
        "c10a8e33c0c629f6c78eeeae9f498d4aa9a2fd96e767673516d14df2a39f9e94":
            "529e97a85a308f66a91c584ba0a5a010bca28f941c776260c796bd99dc236da3",
        "773bb84648f9c8696fc4aa84d7c68bc3f44cf16427c8a5c215cc8177bd5581bf":
            "4e825bd359cac19a6c9c0ab44ee22e1cee92178e8f5c87e577f1ad07adb6955b",
        "22dc88e78698dc3713e7903dbc9045c56d468222a4b49f655bfc9f0dbaaba19a":
            "0eee4bc09fab4e3dc462cbd14c0d2107531892d6784891fc147116863bc186c4",
        "30c0397113daf5e1996f57e257290f3c44eb234ac160bf72e287474b0fd81f42":
            "8c6d3573a8249af2f54b50f4c8870a4daf817a4579d2caea88a719ac0439f054",
        "fdafa13e00f105755a72a7fb099bd04ae37ff30a057919866a90a2cf5e57f90b":
            "6a524ad696f6ba49b957efc8b5493b6ca118483e8fd13343368707db3de320ed",
        "a2b06f96894e13fb3d63f1f1797ce8d46977b52a0c490247e1f932bd80d9c2ec":
            "c9102e781ba928979825c828c11bfb2fe4a447b626d62ce98f84a5ff9e4d3c6f",
        "8fbbb4332938126f5b493a25f9e855495bf8b6149b913152450c9446c1f591dc":
            "8c568e8e1ba84380c56b558d83bf329537a434a332311c8834cb996ec5f08706",
        "18a0a9f53d6d98e3c33b5e737f1ed0fc85b7f9963295b1a7fb412c2e2fce206d":
            "5894f526c2ed456af8e1ea609e8f2b662a0a211b7a9a066b016486a0cfbc2bf1",
        "e6faed99522cf4607a5ddacdbe96dff79771af67e36215fb9e4972b675584a48":
            "031a5a2f6d9d1b500c055ec4bc0abbfe2675772ed56b185d47ae1f784bc6818b",
        "5b13ffc56fb3acfa7287c0043db5ad6fc8165d979131ecc5a50e1316c2a3b659":
            "84c373638a05b50c22a793b742f9f159c3f57aaeda044146c7a7283c9ee04b28",
        "b3b4c98222a98246888acf9a52462f777a7c3f147719eca0242a6641c274ea90":
            "7a442ca3a168238d034effe18805e338cd2941b3ef79708a1850d60c343b5331",
        "2697cd13749e5caf908fa8f4299b68ca44436dc4297701a47dd74cf3c885dcb1":
            "1974107bc53922529283b1a773bd62be9f1e8847fe1c30db60987d21b239cd02",
        "74fc609aa04cd2582e97809d62d76111e078243985896cd98c24b19a976dfd4a":
            "36605fb18db62bb3980bc87820aca9cad2caf8c1461d0198c822c8358545c5dc",
        "1f88712ac1d0526c7980ae600595f793ce54d4546c8b2c8a4ab48122b6ccb33a":
            "efe4fcaa1205c7fa2b06d830697fe684e1ed1f14313efc8916b79ab26ea06c7a",
        "8f352d8392179defea09ff504812a31cebecc6473f489bebfe531d4e25fc0152":
            "5c5770dae5b83349ffd5d1f2630ef926a5a55b147611482e5a62530755a07552",
        "0500aad002b0a84bf579801c192ebb71f1d770f828c2b5629bb9d68fb9c8ad80":
            "4c5d6c77d98b7beb4bc470b80647a0b3a080ad4cd4a56e009fa8d053bf954f53",
        "4bb82ad53d8ca32198bb43eaed72badfd6100ad6608753ccc692e9465899047c":
            "a3d4d6f0bf2bc0acb2a26576f009fd1008854a4e1e9b398384940bea4610f4f7",
        "7b839b2d61096acc27feddb3f17380539f8d3a00ece8c797907932922e09ee2c":
            "f20e3bbd88dacfdae45bfbeaf85ea2b55f4c6f57934ea2e2914f4c5bb8baae01",
        "43784a70e2eabeafa032d58ed801fb5cc61b22873dcdcf49b5dabac9be4a8bf0":
            "cbc396bca95d6b35a0daeb40eab3b4ae84e4a28e2693a5f8324dd60e8a037895",
        "8734cc038ed68b5afb2ec453a5f06d4188f7afca0265dcfd203b5ed66f3e47dd":
            "6fffc7d1eda5488b1023be0a941bfb3f414aa9e1a2531580985182bed5fc432d",
        "3a758b69d688c441cf5cd4ab15cb18a03e991c4effe9f15e6e058829a1d16472":
            "81c0c40cb00a676711a6b8f7f16d083f17e3ffbf657b5b210e5efc29b4144514",
        "32003dfa13111d4395c86115671d48dcfa97c5d09cf8fd867bdbb492cbd3cc65":
            "b73e16f607910b295849b6ac6842f6dbbc03df48529a81fcf8001a31e87d5acb",
        "3d3ae41445da995570006aee0dbc24c6397cf1966b92764cbbc642572d452c84":
            "4b43c22a1d00c6bd89cba5903dcc49157854e75021caf8e23104e24c8019f20f",
        "69eaae49dee81cb163b6d32507a4b0a51a4e55ca5b78b36eac00ea3219675e55":
            "baa161b6bed0edf840dbb9bd78ebab011a10a023851631a4e3a45d2cae734672",
        "efd491daddc846c11d210f4c16717b2808f33e4a6c74d5524a9be63651aa2629":
            "1dccd0729c161d95f326ec1cf909863e49b70b0d756c8ac8b97dd6ed2a7b6596",
        "c6ae972f046d15ca9012eca5176b439709e91fafeb10391dc7edfbee53d20cf3": "d24d270501aead5d609fc3607f65d14f32bfa4b8fc808bd3f5460701adedd90d",
        "923cfcac5922886ce14c3c15688883daad292a0dcd8fa6c8fe038b857c828d41": "70bb17126d09441e5216cfa9c01b5a33a665c246bf9f8489e3a48be748a7f275",
        "6a4bc387b31973b20aebd5e8dc98046c14949f729ae3a0b65a7a44acad0c5dc5": "19d3a0b5e623ba672fb6b428ce87fa7e5703d244cde4b9d4eeecc12bd58964ad",
        "dbe9d20419e24732097339b8f1b035a4d6c5dcba906701894e07165ec47d5950": "9bb92864472223ebc257f39086c983a1b76680d3ec35c1296a624f4f7ea0fed3",
        "067f9cf661f9d0be29c2647ede5f92f2b5b5389aa4c673088073c5d40af22359": "1e348fd9c0f97d02ae3330d01600451cd82aafe3f2de339f421e5e4c5ddba785",
        "8204b2b6896f97c63c472bfb1424546cd3f550c7ef014450f99a4af6c97a77b9": "0f3cc5e22ae805f2d35007e60b549fbace1b59ced05790599fd9ddfd8dd51a1c",
        "a1ffe92879f3215c7c66b6ae5a182356657e944c172ac93f68198deace9c42d1": "0f7cbbd44a515a0300823c6ce1922629a0789ae1abf2fc38b67e7f8f1ae70a88",
        "0d296761eb235d4234dc8e10c8e4051f55ec3090708528b7367da145bd775801": "219d91c95439676253ec668667fe63a7096740bd24d093ba15c362ab3098c90f",
        "365f30b58c119051068e592a0163bbb10523f9e5e308555255ddc2667102df2c": "7e494b7422d8600a731b2cde1c10ad3412149fa1bbea69c3a168f4115da4834a",
        "5da5e315d8e0924e50d3b13ed0b61512686d273ac7c95de6020c64f17f4e9bec": "9085c60ea6d81e3fa234f14c0e282348e9932d47d988d5ba00a3a8eda206e004",
        "db41c6d8ed27c512d995fcf21a00b6322007e547f2fb744ee9a8e7398ea3a396": "51ef70370485ca1d8985e9e5f018d0b9780e4391eded36e40bdd928ec8900dd4",
        "565987b5a6f847c8c228eda8cf8041b1e01589460ff86a10d1cba691725afc41": "8502fbd6b0ff34bfa761def269165ed43a914a15f9b2d96d6a28bd6ab9209a9a",
        "8c12933f172cc19bdfb5b13dfd2c781ee7486fb8bc60121a87ad46bc0df0a4f1": "2d191ec144b34f1c6096ad9c269aca77bd7732b859028cc339889bfa29e3e21c",
        "904f5699f99f58d3f0b9463c1d262bfe759a7f18e1cac31111a0e1d3abb0a11b": "9eef2856714e6d3519508d338e8cae20821ce9f72251ef82fed7696e61a22c4e",
        "21c1658e88276f73bb987f30cb863175175441952db53f6083df561674f34aee": "8ddfa245d15c3d4294022dab8901490f13ba9b2ee11e647b4ec98a835b577aa7",
        "df5417a1acf894758191463bfce54b3d25a181006a475eaffb65592cc303f167": "913a10acbf41fee1aef363e43bce80c7903e8909631ced0044e7f63c3d248cc4",
        "12907af2d6b1ae0e389bf5c32a760efbef48e3059b3186b752efc69062a16808": "f87c09d39cfdc53c83a0ffcdd033dfd3373791c5d95e6863b0b7cd52714277fb",
        "ea27f8f9f0acd9c1c93472f919aec85e9a655dcb19563796c0dc0e0ed7ac9592": "9b2e9658b07bfcbef4fa077f1c150b7ccdfe39c08add6075fb0b5fac74dcf1f6",
        "c5545b358d81dd74c862cea1b215cdbc611ce5019457ae12d22e308500a204fe": "6a33cb5b03398635f318a24f153213f05544ecd1e5be72ad14ea25da0037d522",
        "d2938d2f70c85db0342e95e3a8ff2bc43cf9a70e172ef96a46495da25993638e": "a07610dbe895c4187e1aa8d053369c29839352e83b951178a9036eac67b580c7",
        "498a1199e379a7f012705543b1f652d6aa15e6a3a7e5633447e350fc790358a9": "ebf4d0c0c6fdae4b481d5f5ebd91892446119fceb98d86e9a5876fbd84d298c0",
        "9a298f4a8a401aded1ffd2d07b4a7a41d4ed50bb8b4ee87e2345c22b346b118b": "2f2d2927684268df302e610c35221f425265ad960e3d810b2168e1fc416b7527",
        "dd95b55b8899c2508f22c0da6bc97472947f18043753c5848c8a9e80e7567ee1": "7724975a197061a4f22aa2af8e7b710151a13e71c10aa2e94a2bd105dc7ad664",
        "e22120798175d5e7c693cf726d2876745ed5aac4b7032fccb8cf8448a8ed80cd": "697ebc05512f20478dbc9c5ceba126f3f66f59002230b627b367bde8fe91dff7",
        "3c65fde9ce753aff30b4e84c4f73b98b9f3687fd00b8c26462dc9f8f0f484488": "4889f1624a619b5373636549523b7da37e4695bcf2d77fe1b67d80f3ac641024",
        "a56866a7cbf3a912ac8f252d06c63f4970a6501ee825099c876a5941df56c58c": "d0f7fc204e2ecc964fc9f0e5da8e2926c1d6510e29c64cf3aa938b60ec1f326c",
        "b8a477cce823d9a53535baa2533230bca7b5b98015b7e5289f48d0225f45fba7": "93a6325d648c0a510a27a4c195a5e0ba248dc3049cdc3d5e81a70376b67e4203",
        "2a47f2bec204f967acd9bcdc80debf7d7964f8908a4201c45030239f9d65774b": "dc61d657f97084cb3f111c61a7ea49dfc404f9c2693c3c93cfa42c560deaeb82",
        "a2d5f507e908f59d93350b40d2ef62838bfd4949e8834d09aa0d2eab3e35273c": "d9dc119aa15deb86ce9e78724cb4547e5ef0f9d78c888e071e13bbd58d51213e",
        "46c9a7e0e132be167817444994186a8b4a243de0b5dd99828c0719130240449e": "217a9cc605fdaacdf83486f53c93bce9080cdc2e1bea5450b701fe8c69e00707",
        "0ed5ec7e53d7b568a776c2675388f62efc0df58b00fb24e7ce64e2a250fb6434": "3183078e21b5a75827386f49be3307b46eb93081cdf36dd6c1695281d1d673b6",
        "496488963676b1109ec9c43548eef2c99a69f01693b7c852e5775449b0eb84ef": "7c522669ce91b26fcf5b36dc856afe10651f1de213466417bb9477badd98c1a4",
        "281f380f1aaab69a3636ea76a452c6af052f8bd094a7cb25963b82c84e40d223": "ad826bddcf8da1f1787ccd82cdfae2ba2e9aa879e7e7fb2b9e0008451ec84449",
        "0bebe48e94d749d97999d5889a8d438dbb3be5d9c056fc121254978587de1986": "b745e2269df53f4e4f2d1b067a10de92fb1b6b6165d0d62ae46e8f149beac4c3",
        "be33b4c8325acd272ff280fdb34594844dbd6344f642123c35216f7a447aa578": "234b7425c41913f9b77d85047c2620f677d83073275a0f67c239dd9c9694639f",
        "450132d156b62bcadcd48bb24544bf4bf9722313722cc56e725684c52ea93f33": "7f9e62e1995a064c60285fed19ec6f56195584346cbc6297a7ffc00a7f45c403",
        "7c95a912d4f8675064b49bf624d7693f4e7f10514dfcf5936d59af1b496891fd": "9372e8a42f5f0fde019cf0e1a324c527a0e190d1f869d95b196a9b8d9a30dbdc",
        "43ce354238cc22d51091feb5fe1b33e1322dbb26fe9edeb234cf8997b8e6a078": "969c35a9bf2a58a3be38a405e46ee4b559062d67ad3f2955128106b31847b6ac",
        "60883309930c232de4c5fc3e11c8d79261f78da3801a05a112c5b4d1bbdadfc5": "20d71d7d0e8a2056cbfdde51691ef9dac81d89e36a44fbd4c0445117e06bc560",
        "9e550c95b73a1972a6233b7e1cc0440b18216e7cd911289e20972a456a8973da": "d8fe4690863fa3262f9b86de8ed0ea39b8cb56ce301bb0cf1ed2e47677427a16",
        "440509ddea3f0930bb3c8fe7fef2dd487b1789dd6a713c06a25b27e82306a08a": "4002d83be173a679422924308e1362b6ceb1a050ebeec222ad3baadcd65f8d38",
        "40f9a33c93075a788bc64f8643ac341019ddb6b7b6c0353ea877259c5df0cb8b": "ccbb2f0eb0b3f86352e718cb23b94520254b2ae517dc44243ba8fff470bc07ca",
        "1d50c92f08ddd6689e2728b1a360014eb3f1351c6560d70401d805967fc5f4d0": "278ab5d1a9dec07a78698cddc32e409a178bade1a67840f2aeea5cd083368aaf",
        "43fb6cd4a73895ce4f460fa6761c9b510f442e2b570983e388a8debe3dca75db": "cc86a9b6e2dd179a0508272a989953a5dd55403df3bb3d284df43911becf14a7",
        "6ced9a1bb585022200ba99847380efeb69ca9c4fcdcaf597b8a85ee54519c661": "f910799beacbdcc3c574e5c06598fd818991f39e13277b72bfe2c5a8d81dbcf4",
        "14ea73c5da37f2d02f85f70e06c51ca37ee4fc42701a18ec06ffb5a4e802f18b": "04532d560aa689c2cc7985b1c282b6cc0802a34dfe0897cf6f6dff2a8c66a6d2",
        "eb9370c5d92a9c363d97154d80459e2cf5526cb16e36f4f3b14f612480113e6d": "91c7aaf6cbbe4157161f3f73b5af136f7348bd9b842f11c97f4886133bfe6e83",
        "d2dc0d6d01deda349df35205efe96f88e104f667da273f4c71ad477b19d34960": "e453e7ab0ca1a94033196b0dd3a02c169800d8d022c651c4adaacc3f2027191b",
        "e992b171daed431cf693e74e5b7a28bfc5d3f4615eedb56515d24bbf7383d9a3": "66d81ec1ecadcca66f45c79f3685048affbeb9c6d78b8c1fe77fbe523c0cbcfb",
        "7d01d02179a03830344c36156e9eadd9c07da0208885bf3bac0e6e0d2f2a17e3": "c4ca2547a506d01851ec9b9d5ae25a3647165101335354eb13c08b019d19d827",
        "75d9f23c72feb7a690a4765b979cf629480dc0cd59a2d2b3b97f1b8dd90eb0a8": "3cea49205ded204f1f18bc02776d6b435adcf53731527d18b47d9dd6cefa09d8",
        "235ba5038b12a68d5edbbb08689148f5adca87b2a5f8d83b92666f5b81628a8d": "38a428e596d828dda6cfadfe9828bbbccb645d0244248d7691bb2d3cd41e73c3",
        "af5ac8c65489e7f39bf43df103c607827c2db59cbd80295e9fbdc8fa70fdc145": "1bcb7a7d3a1f56d4bc2e894f530b7038cd18211d20f6a17495ee52603275055b",
        "0bb493b67fa3b05f7b02ef6c0079214690234d1d65ceb0f8796c05d754e36400": "ab56ed533222fc06cd7de2d4bbefd503e94c29f41696266a65978717a2e7944d",
        "13128b91dd5c2a4b4ace8fdfd8115946388f0e38b48d01add2ff32f84e3c2251": "6e1b5342c409498f001063bb3264055c5b4ac7a69d558795f2396a7c2e785daa",
        "64439fbbb30c16308a68eb04f2ff7c2877f72800284621dd318b3c83a3f77a84": "7b042d0ee0f582f46be0b77f3130305f66e78e4731c1915403491b153835e384",
        "1dba110431c88aa76dcf6c6de322a6ce4a1663e1e59b8e6ab7937efa823e0482": "385b62d8f73974d6a09df4d29e6680c24afa387ca83e0b5a6ec5948db9829112",
        "08d3f721cbfedc8b6110c39aba666109dab495544e35de79f48c22f6895dd568": "ec41d2585e3eeecc42f0e5144d1e9df71a35ea61650e70a2fb3322dcf2878e1f",
        "ecc5e99440607f9206f8c21023518ac57d3a353f04f0dae71d4ef351cbb24341": "e2d2f2695175c9b7d4768ff1e51841937856c0bac76159bfb852c3aa4c199c78",
        "f4e07462461eaf3cedbd927f8014a9d4a67134b84d94ca628bfa670a94c6c333": "199de601b6a60cc89b56c00ff55f1401d1627fb1ae4f4cd6f4064cdcb019e8c9",
        "192a0a2b9dd3ba4d5d17b345e18fec7680bfd5da6d638bdbc0f2ef2636c0f89c": "c8b27455780e8267ece00d27b6df588507d4ffa587daf74fa5fb938664e2d690",
        "676857cb41bf0ac6efee1abb5368dc36985e5d87860617ee1fc8cba45b8fb85f": "a44b2795db1d555ddd874bc216639d2baffbfb79846bd89610884c4b5bcdb4dd",
        "b461f5452269995ba23d316242b61f749e4da9a00e1a663f587e953f4cd71f14": "35d66413e5a023890d952c9945c3a89ec5e594c579952a05f4cc053f610be9d6",
        "4fa4212f2694f9173c9c9db586d9721e93aaffec6532e92ebf4c67854a39ceb8": "7b8085a1598f10865daae857991ea71f4298da2e1d55fb1e12e8dfa027c432be",
        "ea0f2f4a234bf168de741ec71b9b42c88a96111b4b16741d6c985a2ba1cd320d": "f4ca9b84f06e20764e581a9fb40e3bcf72119aa5ef551bc9839508d0af6ce322",
        "fca31ff64ea04e8bd06a4775530e7e7b88d70a1eee85da3a4629caa15bae4667": "61d8193ba1c501871e4b9014868046415cad5ff96d4357c0123a4f8b4b329c9f",
        "046d7a7613faf799bed889c096b99eda3df7c36ce5e6b3d165fc99baaf56ae5b": "398e53de09fda05484d5ef4fe6e94198276a3f407af1dd87529341beb9c813f5",
        "c48ab4ca9a920ab59700eae387213cb39ebd122b010adbff2d58cb9fa1b6a6d6": "592e7930717ee87709dfcab28a47d767d9c13da29128fd122dd3e9eb5138e14f",
        "5ac06e929f52c42aaabe746510f64b9500b32aad8915a4e81c891c259c41a71b": "b535074e1305f306de820424c0766e4184c5ed4d2d49796d64c10435c2e5aaee",
        "f3fdfd971c147ace761094711b5a3bd8773bacf629ed8ee10c19399ee23ec0f3": "aa9887f025373006af54c9f8aa84f0dddc863dc674a9ed8893d7f35ec2dbd34e",
        "5820215195c2e1a6020ba9aad8b50ab8a7a43432713da62b281ba0de11285cb3": "c0998a5784ea7e1548ccec3218d8fadbb4d8c7ad9a81a40a6d9ac90aa7d51267",
        "d63e42afd11421da03bb1d9e7dbf3b9138eb532ce7e8f8a2a36749995d512e13": "81aa2fcbfbf172b282f8078b7a727f5dc801566da61c75ef5dbde45c30e67015",
        "54ab134c82a485da03e39de3f30902037fa025ed466db83c385a46a9f35db7e5": "542686fbf2c6184537c756076adbf36908a36de3781fe2bbd7a4153970bdd4dc",
        "e5b489cd72002cad7c86e680154b2807a02bab4abf47e80b621902ac32df58d9": "18bcdc2e9da5cc4a52906a2de22aaba4d1cdcb88b6bb09d1b1c2a92f7813c144",
        "ea73d9a4253f71c16f4299e59eee651719b34f67ad6fa56682cdbb0f04640203": "1c78f4044b041a70c8de1da4d08fe71c80cf37306716b4980817b0103eb126f9",
        "c858cf022a1d5d4aa94d412085bddcff5be6f3798e5a824788708464a8bf3c83": "8e627a66faf62c124ccaef33b630fec4210f24f5b103091c844b0e72a9cf4c57",
        "a3f25131e9863f2c8a47529fc140b3d9f41b8c8f1f79ac87d4c50e6e0f52f1fd": "f0424f9e40a48bc6ac689bf47b6ceee1dac235d6a7b883fd940569776fab3cdc",
        "a60cdbf407af7dc43d756af3e6f534381d206c209ecbdfe2de13bd470b0f65de": "90424704638ba1e27b871c96d2a42511dd8b8763099eecdcb994e0de06003938",
        "a6c45713dbccc008e30cc637c0b6d9b97b53ef5a2d1f96e93afb94a4d11e8af9": "50d77bae0d7ae1bf5b58991a38948dad93154f9af87f6ae282f7e02eb91e83ad",
        "38f90afb35d0ccfc66e94e2e90ccb31b7dc6c68a3aef982af1310846202d1e90": "5a6dd9d10ded7b77b1335efbf76d1a9b8737a0be7722fc00acc896d888f6fee9",
        "93c90b856e0bfacd76240ea992d402e563d6a246c6442e70f04b72b5f4184c24": "0d3d57c0831a05a7967cc08e3eddcc6d50f658bee9089b5780b7c60d04a5c3f8",
        "9b930a1aa83a4c7eb3f79453b6ebf5e0f24dacb9f348ddc938260c77c006a750": "2986dcf48f19152ead86b85f7a346492b38763793e6d07ab3edfbe35ced693e0",
        "951300c5d798ee032f18f6a63684b9fdb7a5233e0078cd1ab2cea5c50f22c9c1": "5615a83fb29298420845406410cf18f3bf59786189df5bdf502349ee62484cd9",
        "a1090758365cfc25f82592e3035558859857dcb69c17da1d0b2da19bb0e1a062": "a3eee94c99e2c9e7c7714e90e4582667d86a414dbb75048a2f06000f08ebc4db",
        "ac52c56a24f186dcb8e2bdfb92c1cf91fc2b592c135e15b71da7341a842ad774": "4525956dc86ac595218070d481f109dd8cd72ab042197136553723b0a98771fc",
        "63d3db87e53f89188e6723e8b09e0d6b1a2f1173d350c369c6fc9047be01dba2": "63fd82d1bee436988d9ccebf60d87fc7d184a55742ef919b7b054f5ca86b4f39",
        "414c0efeb3fb64ec6d3ae142b2e6e6fef973cdd5f3cc241bc688af4929895ff3": "3ed7878e10448d30301b2621159087c9c36c420dea6764b54dfb6941b5762a64",
        "2aa3144ddeb5fc4dd010348f5f8689b63d5a49083c2dfc0abf5096694fa2d48d": "bfcb5290efb11ee2ef0102ee46a8e620370300004d8a986fcd65993b035ddd09",
        "f9fadfa067b724ade6acdc5c0f101f55c4757ffa9de14f78ead3395c1f56d559": "4a501c24d466ed8e1ad3355a7b874bf2021c69baeb659dd4f961a3f8d6197258",
        "99eb19fdabfbd133372c4ae5b0cb677534395b83f0ed7e410c1aedcf48f75540": "2b7cf6d2d96b1044eb8fadda40abf7bf9f9c11e51ecafd9276f534876c1b6692",
        "fdd7587e4139056c0d08eadc025c65cf9e8b83c76433a3544ec6e2ec18d4c77c": "0e9da49c64458ed347a57722030207d1927c02c5ed162303e1d7ff6b9afab9bf",
        "d3ce16111f7dcfb2dd3d0748e71e6b134005fc17c8360755b9a52bc9d77b5f7d": "0d89a4a03931a58cd8383a2f9a400e9a81177b10e9823eef17c28df40ad144ec",
        "3b97ab532bd4363b54dfd7725b1b67ee2709492728af2cfd64d7050a27f183ce": "a4f9038d615c32b26d0c0ff9ce65cc03162175e4a62e2e979615fe11cb5111bd",
        "83feab097694f0f16fe4b7fcb200ff33241b9a6674d2bd7b21e1312dcb2e20b1": "a1fece2a34daaad5be7ceb409660ae99c72d8c4f42781c04368b3230ac2925a5",
        "3141b3d102fd193beca6d0a73c352d804d27edfd98d52deaa296ac59bab4dfe7": "cda2a1a8109bdfe942a254a3bf7b9584182061318fdb83cf279388855529609a",
        "38d50cb6bb409e006d57ccc018b6ea92d5aeb701316a9167d9f1796ee862c128": "0589f61ac0080d872211360549a8e1f47fb917aba7951bff26af6d91faa0668c",
        "02542a897d3a99c8452932c53cf4e290aa087a82cbfb06a80ae627e1bd7fb2bd": "713e74f9aef787d0bf7b41362bdb3b6cb2e9ad8ecc779f0bd9992ca92f934d18",
        "767b0c9418ce0550fafd036118f4bc3abab816f502e40b7008ed544b93f3d747": "d3a6e20a7659e6ae930e0b6ae4713abcd54ad2dc1e240e2131c9d0ec19b852ca",
        "62af56ce03419a6f521ddf91a4f11fb197c28a15328445c0bba7084d6d8db60d": "2f7d624cafce7751d0c4b066d7968e4ce1a2f8670013329a3ea966ec9286a760",
        "1bc94afb4c06c9de8a3e39c1214cfc5a91498915679ef96325aab0b0c5b56c81": "84ac7ebcd85fd7287a4d96dc2e93ffb8163773bf9f4b7793654f6b3b1d5fa141",
        "2968fa238783a96bd5471c5b03dc52ef8b24f36b18c2e61fc800788f91ffc5e7": "09e8008c636b37c687aeb3b0b3e54a7e47779b5ea4632f28c3893c1d68dc610d",
        "b9151f4c9a9671da6ffefd17f5492c3987cea42efde46b52f2ebc642514aac1e": "9464a4daa4eac917b5ce7d774b56dbc0df0e813fe19105c54d90d7f053d9ae27",
        "f879ffe10ecde5e2c3486f30ef0b66779968e530033fbdf5a609c6febfcb8b3d": "dc8a76000e214cba735d326cf30d68df37d4550f6a0675b394697f2d5c3a0383",
        "97d19b0a6fbea578e7f58087dabd6906a731cca193f606a86f9baa55f355c255": "5bb3d03be2e60921cc5929038208f19da69088d9facbed4511811bf1e81ee215",
        "7e1309ee8ffdb4817688097bd82e3a83af163a98533e3503aa97d4457f96a98b": "9715444505ab3d05e83c8ce40ecd9c8af22b83e470ba40702a95e89d6d589aa8",
        "f5bdd3939b7b3afb49c751559dfd331af8c6d48dbb55b9b333ead3a264e99e04": "3cbb329eed5aca7f46f22466a805baf25eab67a74246b87d7e346033fba8675d",
        "8f153ac93bb5f1f2db9e9fb7db943c56585828b1bf443c70a82b090d057dd3cb": "04838f0beab71fc04fdda13b87e4d2c17bf8df8d34201fd29d0d7443a2d966b4",
        "1bc21afb5eac6e9dabc21662e99fb71f6b904623e7b2fda22965d9d79af37e80": "0560227e240f5236c9f93b342a3129fc9e933e7c7d6d7f530c7d61cf2ea955d4",
        "43641602244530c24dd99810b30364f8e40f55de3fd4aa20d3e532cb3e404c60": "c91a146d6530d587f96adfbd9ffc889524038d85def81837452b068bfc31e4e1",
        "98e52b6c11cc25f147ae3450f83427daa953104020bf4d6522a591f762204110": "c915d67a88bcea2d20c9189a2d1aab874de50b18cd4114880bc6233e3a370226",
        "a108b372dc1b6116d03cf49f2f50925459c1d340ee506219de9d7637927b2bcd": "dda7f714024235a466371f56c6782bcf13fe05c707cc567caa43d0aab5c64e89",
        "45e725094bfcdfc4d8685c8d91b31a680a5ef37c6f4f04ecfc5de9b973876cb3": "6892ded434821a4caa14647b8af0df360912654df108157c0dabd781eb197683",
        "14b764ef8e5da2d95c391e6880d2f2c39bf5b820dc0a2296f855b343e1a53ef0": "49e337cbadd0f81723017115eff86a75097311f268f91bf041151659639054dc",
        "b3b08f8847351082039c9fdf946d23e04bd3cbd9e5bf1760b654ce373a8f632a": "5c3f7f8db04ba80d3de6e4e0f1c94b32ce1de7b4b68b9a8aff6fed90ebf7f3e3",
        "a37bad9a1c01ac75cc46db58e13e55a3de0e91619342cebd8dc6ffba03a59f4b": "4bbedb8813a253d89087921244bb7ddccbd611ee695b97465af411f4e40a32f0",
        "a3419255b74d63a2d0adafc160fa0a566ab6c24229a5d6828d8d232e8c49557b": "acd1a9736df8d3670e187c5963d441492995571581bfbf4572b013cb432967f9",
        "0cb348eabb47eacb242fa9f4b450d61d2854cfd585219e465dd039b0918a61cf": "8b0da1a9b85ff9f72f5a3355f9a1263045f194d9f8dff1d7655c8cee95812fc2",
        "c1664dbf1ddf4d14b71f9ae792e3bebadef03b50a9aba1cd735ae7dda175abb1": "5bf9149d76ae5eef3011c9b1e3c855c2ffab4d443d8e2f067373604bf7928bc9",
        "07e398f73bae56dd01d5f1de6ec020c8d2955087375fab98ba0c83c691597b47": "e210135682fa112357e5505f9a3dd2c69ac15cf6b12f568fafc6785b5be01313",
        "ddb3fcf1220e77528235d791a677f543cfaa4e046841a872ba63d21e7d3d75ac": "5b715a2e86576198b44933e7a81a2bb16601f06238f0747cbc82bc033a24b912",
        "bb67824cc4ef5aed6c24618a9a5663b1062be6e383c05a1c64af4e26ae2b024d": "eadd2a83f68bc07e84559d941abafc20f333737fcdaada39598560d0f1ddd4e3",
        "07741d3447c3b6148693f5359e513d619643d3c16ab50b304757ea8603c8781a": "98c4795007ee8a743f17c98de65125c5bfef714a2b30c9bc70b6fa40f206d5e5",
        "136ca2e139aa19664407d9f78d34ab059379d47ed3e4b7d72acec522f4acf5b4": "7a38d21768b29ad027eb47cfd5cf1773bc7ea0bb1e17d7482f9e973678c6f8fc",
        "e5ae526a38a7bdc7146eccc4eb84d35ddb18bedf53cfad4d249547a2ca1af32c": "68bbc3a343a86a918f704b50423342cc640c3ccd2e136223348e2e24dbbf92a3",
        "681b189a3ab1d50645682e95680b9b9d213eae5d1eb2c2d5b782788364c7fa7f": "9f67eef2b6eee0aa0c3678e1048b9f7572ed8197cba0c9bc69a29861edaa94c0",
        "50ffa66fe5d4177cb3484b3ae3b1b97a2ecb3cf53385114d5236b75110f7a4a7": "b1d138b07ab55b15265ad6604d90faeb941b2d900ddedc2c7238c1d529f9a4da",
        "1ec3a3a9cbb62d182cf00ae918a687ca9b3cfdd221bb5324b5b31247e959013d": "09ad762c43bea19d71578f970d5016d9d9cb1019cc34bf07ed95b7396ca445fe",
        "ed722428a1ef9da9746cbbc8aad9fce75a0bf60e64dc5326594dc3b6555d9548": "dcbc2051e80f3889678f7f8dcbeb33000e9590255e7fc1cd670a6afca342bcbd",
        "5312e0dc7aef1000e10ae04a5b23ad0633100d01c5f245edacd6b22cf7b9407e": "49442d22a9b6a36c2fc3e987d432941ac1387c4068678200d31c14f7570822c9",
        "6a6ccd0cc725c53867285c7381ad2ab96238ac183dedc9e6c1d2fb32a8b3917f": "3b7e8b496d77639708a0096d72e377e6f71e5e7f47c01cc739ebaa9c9e24b04b",
        "18c68facb07ac885b016b6acbbdcbbc7e6b5317917dcfb7686ddbb46be7eebf6": "1b2a4bc8d92315a9019944c276156c1981f09190a30a035457e49e0b0d9e5b60",
        "b37e7c9c9408904da1a2734bd141af11d162562d0f7a225e477e2f4ab5406fd7": "64e5618f5d37421ca7ae04288da12d414bfbcece13440548fdfec46c07c55c35",
        "6c753c03b86dc17ec594f6a596e7fd79f73eb47283e1558df7a5d8931d87f3c6": "fbcef91391aa13f43cce719d3e29d6b75c64fd0e42eca92dc096ce89d7422c86",
        "250d9aea60ff4a28935161bec6f3eabac6e4a9f39d6265688d4abbd30fcb969d": "ed49df223adbb64929be404e7aa14fca2202f8f9032599cad262bc28d87d9ec4",
        "166eb2687d797e7803400703577705c767ad39854cc81dc0f840f4f895a87fbf": "cdca23316c3e63e7c97c9df549efda2e705989e0b160ce5e21b7c0d73ad10855",
        "53a1207cae9fa287b93864f97436e60ef8698b893687c57dae20ab95d5961a25": "3af21e7f2c3a6f424a8574df54462342bede8d2188c189854d5bb94caca8fc2c",
        "0ef3983ee48b424c0085e38f15576313df6d29fee8c589ea054dfc7c8cd1d279": "fcb82a7f5c566d3c0e3a056521cbdb9b5674230c26743c06326913adb642e71d",
        "a32bac0e47e0b793ab4d5d14313c3cd2096130af8a2b6b4887615be515066352": "f4fff4c9d9278c09e0dbc9b36bf66e09c855a0c26757acefcb25bf7c2ef40e4a",
        "fa2d431dc4590defa43876602818b640a09ea73ec16f4c7b618cb85f68be2c65": "0a1bb1cc3161d2d609af79c3d98c417422925cab382134ac0fa8fc99392b5583",
        "66b1075b6ae4442b644d8c234845b3ee869134b5b0f075096d7ef2f399be6f54": "ad96478fb37049d78b2b0d1e0d156b970c1a2ec8399052ebfbe101ed85290d18",
        "90c492094ca49f0e529e42ed6b75f56e6d4720a0536404633fc8b5532d0c59ff": "f66820f141a4333dbf596154776475e2551ad851ce7290a7b3f5821fd6454c1e",
        "920bf99b00751600e76126d0619a590f4b692f88c9603acc36a63f8e4effe9e2": "3b0870dc75329be032946817ea4c118992ca776970ef249afe1269c30299ffe6",
        "a937e3f476a5b7e0c0c4fb82e4c2269fb605e51b1c7af5c18e14c8f3cf713726": "0380e7cb4793db05495af9fd06a268bf610995bfcfd719df8f18f0ca65be5f6f",
        "c10a5775706e14b5b56e88953e630fa76e6109687054160674860d9660a9fba6": "db20c5663a58940507892247a1267a0fa548e27194bfac0d7a171ac60434c9a0",
        "b7549503ec6cbdc9025ffa1a55c25d11e034ed6f6dab0755a936c14e8d85c835": "cb5d1433b5f582a2f350a27034c729b05402cea440c3b8b5f9c9a3a33bd72f92",
        "942e0d2a79eab06bc45bdfba886803de42f12bd79e8c7fc2f7042135f027324f": "68a9adc6cb9ca43f34b8f856a8eb6d4dbcd918431a245a1bc6f0221faa8f8a1f",
        "84caea3e034ce5929fdecdee21beccb31f2ccb4f0c61c61dc23666c10cc21769": "4546f1ebdb9196ed961365f338258823aafd187a657bac13d08f9376db2da9b0",
        "c56d1a44dba155e1a4c9559367885bd4520169cd91bd98213bc2196c362a79bf": "7e27509a46c3fc03742ac4a6589b415596582dc65542b0e9937663ace207a2fe",
        "aec97b9aa600909fa5fe4fc17eed0fe743ef37f714b9babc7b321f400ab1f235": "1f891317803797c73c23694ba9c9a45a8ef064c9da9553c4a0d1f55fc333ae19",
        "c8d104166b5c512961efe7ed448effa9222a5cde4cef5385ae6d3e5501a02977": "4bf8b95b8eb961b7d7293e9c97a5dff01c9d1d0442457e239405baa94e12d974",
        "1b4ae80e6da50b6e1d723cca607157645c9940b61a2f1f93a679e853a7ea786c": "650bfe4c453414afa2aeb6c60653506f9429ce4ffb5da533ab18a2cf7c732153",
        "c906b3524e956e84896fe14c03393c125dd7c744ea6ac18292d6efb1b9f9ce9d": "1f041edaf7f3cc7287be4a2738d6095996f114456e031fc6d4a3f496a1569724",
        "06fd76b38acc9a46dba4a34ab9ad9640efbedaa1780fe1fb8e98f66bfb3e486c": "56efd56f6e0e9c8b04b14664a8f973ec37378d3f2cda89bdb5acd72fc221af4b",
        "19ecea866c1f09fc952d51a072c8fddc26e0b835d40c4e1119b8f0ae9334654f": "7409d5e1afb39af1ad39b008168aa5ee16e8e1eeef2548d2eb22d5d53a341cba",
        "2cb7b315f0ff46f5300dc3c7982f7de1dcdd3f15cd75f16b598016ffcf6f0330": "cead0d56dd01e7d113c8af14ec5d4a2f4b4d803331ac4ab6f8879215ac32653c",
        "033be673f1c7a66320176e99d7d3c6aceb1aca928397f99fad6e8ae604dfb917": "555303996b4f9a38b2933d559035b0ac6cdcb9332e725d2ac9c9bd6453b17033",
        "143415759267dbf5c0d189bf6a24836e1402700e80674b22a8888be082f7f861": "7c84ea9a520667c1165df24f4aa78e7a0c8c7c967d98f28f7c5ffe4b2129652a",
        "28818bcfd5638c2b064c4aefc0635b566921107fd55176aadc98b2c3f9d52f67": "df1f4db4ca38cfaceb913cfb429f4e77b3930fc5f1a1a24aabfc4eb462c48773",
        "129de16a516ac2781c606448be20a3f5fd417d19dd167eda474ad23df5e11cf7": "6e3ce7273c8bcb83853a98d208749ae566b1be225ea336b5fbd8f02b76e2ceb9",
        "292dc4b5f933c62ac0fe1c51a1788598923e56581868e206100c0de63d7d802d": "308f04225adefc8dfb06be9426c8a1940a961347ccb0870acb34715e40339923",
        "5b17110f0de759fa9624186137d0bb5ecec0e3b1c611dcf10fc65b8d10897eb3": "f1a4aad0c572d2c59d6dbdbdeb7aec55c2f525f50902f40482be3b387930a4b7",
        "9d689a3f30e75b37a9bde41faf7b19f7b3e9bd84e65daf1e33ed53517ae4742b": "1fb1d37853ebdab3fc4da058fcb5a8e3e9a689ad57d8e10a2ac781ac855a7e91",
        "fed6449c448c8291b3d74463e077f803022ce5a75fafd1dda606ed1549fa19f7": "8ba6350aaad7916d2ec4b83d7989bc6eb660599a0cf6b9206e3e4eadef38b838",
        "9812ed30337bd7a9c309c1868358a242314caafe0ef8dda58c59f815e455b227": "28d53ae9b3a40dd918b93da71ea1c944e077a503188dc059f9e603cb40a62680",
        "671a0708ab6c5f9bec67bf08cd66af97da4bf5de10371c5b78afcdce86905a02": "718f944b3a483e78815089f88fb37f9b44da401d4cea6505f0f9d18ab7645f4d",
        "80dc2f0197d9d26c4e6c085c3813c0e2a0704921decaf58dc04548c2a7492d3f": "ce4cefa252c2d518bea44e889022e46e0b51529b521352e56f91d55046050f69",
        "d1c3a8b09736b3806361442d8d93cbf307a69e561ebf0459713d85adcbed763e": "c6e3db848c37231cbf39220e7c002f12a7f85297557d0cdea4ebb09124193b76",
        "5411fb119ac33b3955187712105f676f942c0fba513ab381814fadd1d216beb4": "6cc4653f3c8a6c0a9c986fefd8593e11d63fdba27788f6eabdfed2771607c116",
        "1550c07825379a15b941a31b9dd3dd49a65d3b732293d394064af264a39dd009": "d57f1beb9bda8906f2180b08691a76b7d35a20a71437d63867f1a5df1e752403",
        "934e18019a824359250af4aa0a4f1104b3c64b7a9bd10308ea17fd3802dd27f5": "b52bde581410b8706c8f7af8e062ac8da9b8ef85f584a8d45f413e2693be7b20",
        "1db4e12c5e710ff6ba3f69aad9e4d51ccd15da110b360f8088bc76423b6199d7": "09a2a727d876247d539d0416b15375e4f8cf672d915dee4c589ab8ff18150da4",
        "19145df8833212c838f5d9dbf90587a7ac076fa2e8b792074d29d70d5bf29bb3": "855c4c0cdaa06b9cee1a56dd5fb2c9c2ce70dd50287eee2e8e2d83f477d96c38",
        "47037f9ed2237a30b5224d8071fc21226324f99057dad5769a32324326b98d19": "a88cd89d9a58262bc63d608842a807ab6783da1e52b1ec225f8f88716267e26e",
        "e05021205d0f0c4adfd373ea2f6c26615c728aecc693abe98ecec2f05057d053": "54c38faecad67992f242a863f8aeed96881d5b3661ee350b287752684f370f3a",
        "0d33e29896e02bcf4a3a3963abd4400ed52e2fb61a5ac9b1285f974040dee6cc": "74a86505612b1c1dbb31f901cf8ea53952e02e575297806af6881d21a9dc628c",
        "814560e7d80cd8d83fe89cec67c72197f6554cfcdd6814a7f006081e4819ec4a": "8fb10ad328c244f5b0903689c87351fe1e90448ca5735ae4e78f7178436e8939",
        "a47be7cdd04629d312e4f296a64011dec7428b0ce1d500fc31e06d84fcd2eb8f": "ebd3bc5a042c1fa479b54bc5c8040e3d6115cdef1eafeb264a384f9424a1895d",
        "776b6a931307b31e8c70ecdc912c5813cca7e970707f4e397d0da2ae6d27023f": "7bb4a55c96d7f6232c21fc742d155250c5d1c22e0cf0a8eb8b332a5f525adbef",
        "61ff74eac811ca89cb2d6ce826e9a445d63f7468d99ad813809b5b137f6b6203": "df86038f02e6d3a5c155f7efafd5a5d01a4dc02688ee3a6d26b32f20a4cc1a88",
        "790d5000e81be76c359ada45ba9e554a334c05f4cce76e58a79c56bc74bfc65d": "9b48c2b1e7265edaac39b71a280aabcda91e7fe873112aa2b55316003eb3c278",
        "ddb4d565ad0c951a85332cf1f8f2ed239e757aa354b66624589c6f8e0e420406": "9c76ecaa804a70475f95d3dbf03dd3d970c152d8270e5a4245e5526cfeb716c4",
        "7b9f380118d155bd91028fa587cf149813373eeabe1b82c87661092d012bba6c": "471abee33ccaf136cb65e6f312c6824e44f6311d0185992b91113f0496ea741f",
        "fcda7bbfd78624cdb9beef126a63098ce859130fc4bb19ff777835c084001000": "251d35bf21476fa8e7ce4bd773f1493f505e7a2360a50af7f0e3c76d385d5212",
        "9d23c4bec12e6a31589a21d649fa8e4d779c8bcd16274079e6d4289eed12bc0e": "675cbc513452d1ce9ebe78c3857fe995f696c914d563224a710de4c0ee385c43",
        "1b10014b3a688e64ac3978b0e9ed60b6df08b445c48f29387323473868c39cf4": "51586dc5a9806916e7f46cc8baf2b78d6618dbc36830e7fd5dae83d67939faeb",
        "a4676bd86cee8c4ae39f3f3053048e4752fb97f5861056535ee326159cf41c13": "99ce197f7d026f23a18185103b8ff988ee3d627cf61bbfadfd92291e0fa5da47",
        "023a0144865d622f220ae3169db92787799a54e4434be1a0034a029cc5a828f6": "3ca5be941ff0d508e303c18dee4a54ae18e35951c52153c58c96836b508d5d09",
        "dbf03a06254a31a7a5065a7049f8859de803271700b12803bdf216ab7c68f13f": "3067fe2b95dd4ed0ca8735e85306ac00d8a7d4ce82ae1bb9f21fcd810afe6eba",
        "1139b03fcc8cd1137e94f17b3b018329935155dbd60e20b3c89df76d68bdd768": "a942803d8b4847553c8b4a1a5d2c83e793a09c57fb30ebf9607303b25cf5edff",
        "26b36b79e2a2dd6c7029b31cbc9dd1614e0db8b040657f9327c25c672f408371": "da2060ba2db56b0c5acd2bef4556419097bf139a3cf9fc9f55693a45b904dcf4",
        "8738d7c65499296857432385f90735ad990bf05bc8ee77343bbd2c60589eb377": "45552ebe6603eb154d05bcd72f1702a0d3b90db8a5930f5a43659274b8d425a1",
        "61cf8dbf464861e332590e49825810a88eaf546fe16010a128c3c1d568b9e17c": "86f058edb5e9f731688419d650ddf5ffb3f2f19bd34d118e48fb354925075a79",
        "29bb67f2c0fd2feb953e938c351a31fb14c05ac965bd5fa05cb37770ba52f22d": "622748da833228b783580db40800ac778b527e080bdebf261ce1c43f15762805",
        "707b2398c1c86f7d6f98b83d73881367a06f3c5f43a302a5a19eecfe5a1a97a3": "fc2dea92f413b74599ad3db1169aec1eabbf1c773e46caf95823f20de9a5679e",
        "168849f2fb3d0dce3e10d2950ec7fe1e19988ca0d62527e029f1e63278863798": "b8ef3bcf6ccb59ad8efbcb24e15b60115e71da453c87e439300c80fba1d151aa",
        "80315c4085000cb18ea3cfa941555e1e4ebc43d733d96995f73fbc1bf5d0c18f": "f9e25e74d66ceb5f066eccd3383bdfc22ba8776e7d5a2746ac9d3b2badd8d2c2",
        "d28896c2adca04a5e745fa3b69a6375ee2b6c5c8b0dca7b48a180d37c34da8ed": "7158cb9c6e61919d5f9ff5550f68ab3aba234cfc8f2f30f5f82be857e416eb18",
        "491876d1a3466b9aaad01e1d6db091e3d3d94c7581201b5db275689e6ceaa5f5": "0440c83d5c86c9b5522ff2f89e2ac15d9bddfbfa0ba8356fbe812d3ca35a2b1a",
        "0530cd1ec10bff92c1fa60676007b8b7296713da7c3c42bfb48702315070564e": "06f8e1902b5812c88bccfe3ff3d5bcd5697ee374c6e05aac9c6e7de42b8d159b",
        "6f6db5e1e9369862f3d9dc1a61e92406cfd91ed24f5596eb391d270c8da54b8d": "43c94c8aa51b9689089e2f5c34c51d238bb9c1b6a5495796147cce9efb264f0c",
        "a42a59d8a51db68d8f10aed301ebc6f43d30e340e512b85cd3817fd9fa23eef2": "85d726181a532c227cc85dede517abcd2b21dd5818788f73156f475879e78c57",
        "bc77b2b869760e971bb3a802b37970307429d0d2e20f5549695b47518908509d": "5fc8558930fa63c2d69119ddca66745360c4082c50711ea4895ef21f6c867fce",
        "965d183c5903ecc2ec12d43bd7db09fcaca13782d69952dc4f5675712bcc11ea": "13b66d062123768dd0357fa6097e16fd1f29ef88a6ff67d800c71bf9b030a7cc",
        "8cd5d519be5ece34bab10df20843f57a76a8b732f14055e01b5d4d649728025b": "f69b0d2374e6adc0f6187a60472dd363bcd84fed4f7b2cc0a20db1063da64044",
        "e341ade7471967cfba21e234584ebe5ee36bd54fd2a1cd1acb6314eac54611ce": "313dfa314ddc5c29128e2b65cbddc2daae9e7a5cace0b17519fe73d3879364f9",
        "85b5d4949f1ea44df436bec9590b8fd98e4b5f6e8edf0e89a0c9317350472c51": "96b484b6363cc3282f18561642ec003ed508c41a91ad9aa6ecdc6ff4a2218d85",
        "26ef506f558d810bd34dde43ad1cf6aead8b61cbbf7ca92084e281de8f2b70d6": "70181e9a32f2cde25324911cdde9c7ce95b0e25583ada4f80ee91d28c1e60f40",
        "76e838d06358990fe02fbf9cf64ed32d52abece23e265217b4c0e010216d6fc7": "e5360cfba4fcb9b5ee55eaf921de99fb3d089e792f8f8d04a3bc07d11b6d81ef",
        "e24a648d2e41d47832ee82425b91129cf8bae623d64faa5ef615057c2344b657": "529fec259df614ec52c52cd0c2172106ae307cbd87f059cbe869c7bbec9a2326",
        "9fa88ae65cdef42d51e100e9900b39157ff8342d376ddcdc560882817a785e5d": "81cf4f2795ba01333ae18a34acfeba17e5e81da67876f9071204c1cce97cb51a",
        "0870b28ad99c66b795385d393cda6ae4e121f464b9d89d525c7881db136a3368": "a4d89d922727cd58bb21b1e3f8a9a8bbe35b420a8fcb7836b96133ac1faf5502",
        "87a0baf03f89b79701ed80ceea871c70fcade495a0ed2e8a231da135e8fd39c0": "dcf360f66c185a087aa80491835ac81f81cdbd5a2b6cebb7c18b9b69fcce3d59",
        "1184627a61779e0469b119b45824f47e273e534dafa8ce0393dee993adb772af": "ada7119572f1b2deb5b9eca9397628ee1fdeb2b22e4b06ce53e1b1e89f6be9e6",
        "e3b55bc9a25a55dbc514786db005e96de0ffad9c7d7765539fdcae19c0af983f": "ac885585f69433a9c7094bc120bebb622df98799050af6d1bc2a07fe28f09ada",
        "74bf720eb2a0682328ef5c98aeb7bb15f01c3100991388140423c24a5042ab2d": "929f722c9bfcf3a325453844283ca2a6929883192bfba70c1805c3d478cba116",
        "ed112ea666ab7e558eba01b86400d62f78ee8bc709dd14d2fb1a55c37ab7b48a": "4a4bd3753ad349a9fe1217e234b135bc0c4aca9be86beb395c9b1911014dbe07",
        "756f1d4ad3631aa104553f7aa8bae887143080045dc8286d5cc44b20d0ee0e77": "9f50993623b7bc0e8146d9db331e327361493f558c1c5b9bac5ef24732defceb",
        "5cdce46064c90618dc258d0963813251906acb9b1a4a39a68b80f16dd1f5d4b4": "1a00a0cd283671f8831cccf4f516c3a23e6c6d0a8fcf936e4a965fa6a79498e0",
        "507fd3b97c69ca53534b00bc2b6e748e05e1fb6e64406e5a257f6ab0ed4c90fb": "684ce5f16adea8d1544a683913e385ade9da665dbcc48687c83bab01cb308f99",
        "6012509393875a10456219bcd833b9614cf3fc47e19184634a9861bbc1698381": "648f63ef122131f17259020e54337405ce8ea3f8035c6e2916a2e6f021939cd5",
        "7807d360fcfb68d2d51ef7a31129c933dcd9a80bd9a74505b4c76a62b8e213cb": "697ef1ca6d984c08e9bfcbf64c2f01cefa92db29c3a2430407bf45aa8b98621e",
        "fbd30eaac1ad8822ac6aebb388e3ed2850bb136aedb1a3ac1f8bda8cbaf5f682": "fe2e2759148a46768fcea1bf0ee0bb92d8a83cb816cc60c2ec9b7ee97c617bab",
        "e7bd27e35f9fcd2f060b46bf8b7d94a7ccde550e9fa913ce7ff740d31a79e9c2": "4e2786ac71b71f7f09d90a5749cb3a9c3425dea761904599271ece8ffd97f097",
        "8564227413ae7a7858a858457951c6c3169652027a193d45923f20cb5268257b": "6e705249a9d260bb2775c018b855a9d89786bee9bf56411bec692d2cb6fade8a",
        "69b81a0ca40b39e0cba871d26c7ff2f929b05c3265c448b64c2c436220990e22": "12cc17263370cf3f6b3b72e4d859cf38b12f24955ca29699b4cf43844bcce354",
        "adb09bbc8c885a087ce4ea10e07a36c608f0a11241ac9757e59fc491fcbdaf80": "515a5b973d6daba6a34e44f2ed6496d7df986acb27225683f737044406886ad3",
        "c2c9bff3b513c80d03c1cc7d5ba40b4c00d2bdaba450430979a366c8e0d8547d": "43033c86b370b1229a6b15e66da7ef4f334c5c0de5bc8fe86ee92838066b2aa9",
        "53c106bdb61426b0e31a46b6d036861bddd1e74ea1f80a5461f5dddad145f6a8": "b9d28e61bb1b6bceee588907a3f24773077df0119ffd02c22c42617522b6805e",
        "3c181bb96feaea9382aae01ddef0f060cd8e963cb77528c6f07bf5992788663a": "553f0f0179c5c77a5bba515223d6695f3e604ac4f31bec3407e15dfcb249839f",
        "baa3d2374adc7ac42ec255ad1d5046ce13104ccf90dc859bc0512a7a7ff0c8cd": "781f7ce44f8bd0f01fb071e6879ec252a7c6619af685e7021b27ce2a6325c060",
        "56819fd9afa5c32005e1d6b068547fed0064f5bd3e1a40b9798ad8009261a42b": "ddb004abf6f9b2cb897848008b2db2a253182ba1d3297fea2fad27bc92f0c978",
        "3b0da052115fa52a16ade10df37c749ef18e82e466a3c0aafdd228f018898263": "a09b1f595225fea42cde51534bc36f205c825720730907aa20735c0bc022730e",
        "5c127322401dc0e3524258ccdecb7d97afcc3ff230db1f55b36858ee4ef4cf80": "e3fa7cad70652d439699f91164a1b456ec8be9efc527cb6d471c5b9f0c58b081",
        "9641df7fc9df2936a11bafbb8cb1f86461a8cf21e86fb60d77bc5c9525643185": "874b228a4f5a5860097ebde56940d49f2b2dd66666e644a1a8cbdbbf1a3163ce",
        "d6b18258000993b1b1541133c793b172b98b9522b4e1e885c33af543e77362ff": "dd6de9d8bb6c2655fd87edbd1aefdca59d44d1f59b35fb76aa78a8e22978b97a",
        "10f222540a02be1151ea4ee260d72adc3eb9017c9f4e443b13ad041dbb36b997": "6df03103589778bd3ea840f902f3055c1c89c2b294bcfcfca42ac5b13028defa",
        "9354a987d74847c5ee41b17abb257cc853f95da1ec8d2ce5e78ab844aa30fc19": "5f82bc6ed17158ae65df9968960fd3afa016d3a7518093d3798a52fb494a53fb",
        "d10e728e473e9dc5f4af8f27b338819bc11690646dec7bc5545bbea39d64b134": "0e90b8964bf3a64c2be4b66e0c4f30c5b3636f1e83d1b94258618cb28563b946",
        "dfb64b9aeca4676554649796be4c1639c706fb69c6d086cd4718503196bac660": "724a92fc3bb14fb7a99df3ccd3cf3511fe6de9e6e77028a08010a57e2fe7a2ef",
        "871efc1b4addf767c43f5b5bceb5aeb9ca8840d9dae1fa8bf7198ddb2f8b1f1f": "3e640728e6a978a50ef99d0b2538571b739fa55f7016d06cb65864f958caa77f",
        "b5767865d19dfbddebc7eef023ad2475d206f9b2b578e83224ab856ec295aecd": "a6cdc7f5e33cddd2d2a67b67568a7f9bea14fd2458267d998f178edd43f3168f",
        "36067fe7badd670faa0e4d0e02b45d4d2dee92bcb2aed9f003c61a71b68d636c": "e7666059261daf4e72379c63317b3763204c0982f6b6ac51ca2ba356922c2b13",
        "203dce28d955e60967b5f9e722dfe4dd04d55fa4111199fead7d3675c90cb29a": "c6f6608222dd4fa26d9fba8206b62a85513b649a91a7d177fc56f0b2edd4c74c",
        "55858cd7f7556d868787937362ff9cb5d912c0a918836a6ca453f0dcc7bfd5a7": "71771b1210f17f56fa8250de7725377ddc67de59f5b3f3c49c864c46f9361eca",
        "87f115fdf70c85877c7ddf40945faf59b6c303488fd4b07e67c1258b88756c36": "ca8a044508997fb6e18bb106e1086f438061cff8f87a19b8434356ea51af8527",
        "b52b01b2353518781c59c25ec601336e681456bb5ed9aa7b061812ae770197ee": "2ab5a911de2e40c565ed7f6b062394d3e476709563a1a79bf88f6d0774f01419",
        "3b2737b1ccc733851374bc718f5a10df1ba823f4d4b51974124838e9ecea19b5": "22dce861218ed571a7759b1985992072d91f09794e520ed41c359655c461c41f",
        "0ce9fc94ceaca1a1c7da7c20fdda4823771489d1f4432760e9aa663cc7db62f2": "6d790016ccdff14b6e4d50ff261bf5106f64ebb319ae5d02fa7f8c9ea788eb15",
        "45be74685478e2f244c0e1c8383ca098183f2b9f2a1909eafe7e994e9b5e5288": "a7a4fa437f43c00655a710fb2298e50f43bb64a9e33f7fb1169b5caa8d713735",
        "f2e0972c8840e765d35848d92fe299e947cdc24ee5952377ed7de620e161757d": "9424e7d994d9928abb1d6abdf2a92e5404723747a1487130ad91931d761e65b3",
        "fc1ea162640e193e8860884d4ddbc5d4bef7e9bd7296be31ccb453e557340770": "48c153db09ccc2f3e5341632d6f09ab5e47e0dfde9b5ebdb11d167c25dd8ff02",
        "209a7db1662f97a1211a730f0fc7273e32bb05d6c367602f301f5bd02731d9ed": "9b46d5d308ad3124a500d57083b6cf0cf0452f73bb6fc47d06bdaf5b37345461",
        "9153994aaa540cf6c13d880f003cf0ab87c96fb124cadd1d5aa04ebcae4dd99e": "c405233660eb4b57955a4846b1d40f5b9270e9d5dbbba782da3bcb8153f41f1b",
        "4c6eace98f5ca037552729fdf5b86a14081e6e0dd858519441d6b3a4d935633a": "4c4ef4b4ec1b3f0b6763e9755bffa6d8b7f106c6d6ae867b4ade5ee326e7c952",
        "9e1c778900dd17376118ea06d106b425d83db95d5542c20e60bc184d7247c58f": "69fd7cad3d9d67067e038ef3484570bcd540ea9a01073eecde9045194a80022f",
    ]

    let preset: AlchemyLibrary.Preset

    private static let keys = Set("""
    SOn SVAOn SNsOn SAdOn SSpOn SGrOn SKeyTrk SStereo SAmp SPan STunCrs STunFin SPos SStrtch SFilMix
    SAdVol SAdSym SAdPVar SAdNOsc SAdPtch SAdAmp SAdPan SVAVol SVASym SVAPhas SVAUnis SVANOsc SVASync
    SNsVol SNsHp SNsLp SSpVol SGrVol SGrSize SGrDens F1Type F2Type F1Res F2Res F1Drive F2Drive FSerMix
    MorAll MorLinMd EPXfade MorAllX MorAllY AhdAttck AhdHold AhdDecay AhdSustn AhdRelse LfoRate LfoPhase
    ArpRate ArpMode Amp Volume ComPhat BEnhPhat ExtraData
    PerSrcVc PlayMode S1PlayMd S2PlayMd S3PlayMd S4PlayMd
    NmVoices S1NmVoc S2NmVoc S3NmVoc S4NmVoc NmViPho3 NmViPho4 NmViPad1 NmViPad2
    Priority S1Priori S2Priori S3Priori S4Priori PortMode S1PortMd S2PortMd S3PortMd S4PortMd
    Porto S1Porta S2Porta S3Porta S4Porta
    PbUp S1PbUp S2PbUp S3PbUp S4PbUp PbDown S1PbDown S2PbDown S3PbDown S4PbDown
    PbDownLk S1PbDLk S2PbDLk S3PbDLk S4PbDLk
    F1On F2On F1FxMix F2FxMix TuneCrs TuneFine MorLock MorTimeX MorTimeY MorPtchX MorPtchY
    F1EfxRot F2EfxRot EfxMastA EfxMastB EfxMastC EfxMastD
    SAEfxRot SBEfxRot SCEfxRot SDEfxRot
    F1Ver F2Ver SF1Ver SF2Ver SF3Ver F1Fat F2Fat SF1Fat SF2Fat SF3Fat DelF1Fat DelF2Fat
    MorAddX MorAddY MorSpecX MorSpecY MorFiltX MorFiltY S1MorOn S2MorOn S3MorOn S4MorOn
    SSpE1On SSpEfT1 SSpE2On SSpEfT2 SSpEP1 SSpEP2 SSpEP3 SSpEP4 SSpEP5 SSpEP6 SSpEP7 SSpEP8
    SGrMode SAdMode SSpMode SGrRTim SGrRPan SGrTaps SGrSpac SF1On SF2On SF3On SF1Type SF2Type
    SF3Type SF1Res SF2Res SF3Res SF1Drv SF2Drv SF3Drv AhdSync LfoBiPol LfoSync
    ArpShuff ArpSustn ArpOct ArpKVel ArpSplit ArpLatch ArpCur ArpSync ArpTrig ArpQuant
    NumEffects EffectRack EffectSlot EffectType AcoQual AcoVar AcoSize
    FilCut FilRes FilDrive FilMix FilType FilVer FilFat
    DelSync DelMono DelF1On DelF2On DelF1Typ DelF2Typ DelF1Ver DelF2Ver
    Slt1On Slt2On Slt3On Slt4On Slt5On Slt6On Slt7On Slt8On
    Slt9On Slt10On Slt11On Slt12On Slt13On Slt14On Slt15On Slt16On
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    private static let cutoffs: Set<String> = ["F1Cut", "F2Cut", "SF1Cut", "SF2Cut", "SF3Cut"]

    // Logic can append a modulation route to a cutoff. Preserve both
    // numeric components, independent of route count. An unmodulated
    // scalar has zero offset. A two-value native pair stays distinct.
    static func cutoffSignature(_ value: Substring) -> String {
        let parts = value.split(separator: " ", omittingEmptySubsequences: false)
        switch parts.count {
        case 1: return String(value) + " 0.0000"
        case 3: return parts.prefix(2).joined(separator: " ")
        default: return "raw|" + value
        }
    }

    // The arpeggiator stores an unrelated vector under the same key.
    // Preserve the entire master row and its indented modulation tree,
    // including modulation of route depth. A missing row is never a match.
    static func masterPan(_ lines: [String]) -> [String]? {
        let sections = lines.indices.filter { lines[$0] == "<master>" }
        guard sections.count == 1, let start = sections.first else { return nil }
        let master = lines[(start + 1)...].prefix { !$0.hasPrefix("<") }
        let rows = master.indices.filter { lines[$0].hasPrefix("Pan = ") }
        guard rows.count == 1, let index = rows.first else { return nil }
        let routes = master[(index + 1)...].prefix { $0.hasPrefix("  ") }
        return [lines[index]] + routes
    }

    // LegacyMapN points into the first rack. N does not reliably identify
    // the current effect type. Require the exact ordered mapping, including
    // unused entries, and never re-create it from the effects in the rack.
    static func legacyEffectSlots(_ lines: [String]) -> [Int]? {
        let sections = lines.indices.filter { lines[$0] == "<effects>" }
        guard sections.count == 1, let start = sections.first else { return nil }
        let effects = lines[(start + 1)...].prefix { !$0.hasPrefix("<") }
        let keys = lines.indices.filter { lines[$0].hasPrefix("LegacyMap") }
        guard keys.count == 22, let first = keys.first else { return nil }
        var occupied = Set<Int>()
        for index in effects.indices where lines[index] == "EffectRack = 0" {
            guard effects.indices.contains(index + 1), lines[index + 1].hasPrefix("EffectSlot = "),
                  let slot = Int(lines[index + 1].dropFirst("EffectSlot = ".count)),
                  (0..<16).contains(slot), occupied.insert(slot).inserted else { return nil }
        }
        var slots = [Int]()
        for (offset, index) in keys.enumerated() {
            let prefix = "LegacyMap" + String(offset + 1) + " = "
            guard index == first + offset, effects.indices.contains(index),
                  let slot = Int(lines[index].dropFirst(prefix.count)), lines[index] == prefix + String(slot),
                  slot == -1 || occupied.contains(slot) else { return nil }
            slots.append(slot)
        }
        return slots
    }

    // Compare repeated rows in file order. The nth EffectRack, EffectSlot
    // and EffectType identify one effect, and each slot has five bypasses.
    // Logic migrates modulation routes, LFO attack/delay and some effect values.
    // Those require an independent migrated fingerprint.
    private static func collect(_ lines: [String]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        result["Pan"] = masterPan(lines)
        var occurrence = [String: Int]()
        for row in lines {
            guard let split = row.range(of: " = ") else { continue }
            let key = String(row[..<split.lowerBound])
            if cutoffs.contains(key) {
                result[key, default: []].append(cutoffSignature(row[split.upperBound...]))
            } else if keys.contains(key) {
                result[key, default: []].append(String(row[split.upperBound...]))
            } else if key == "Eq3LoBw" {
                // Scalar EQ rows may migrate. Preserve the position
                // of a recognised two-value row even among repeated effects.
                occurrence[key, default: 0] += 1
                if AlchemyPatch.Field.pairedRows.contains(row) {
                    result[key, default: []].append("\(occurrence[key, default: 0])|\(row[split.upperBound...])")
                }
            }
        }
        return result
    }

    /// Five v166 browser files use double spaces between points. Logic
    /// exports tab-terminated rows. Translate only the trusted installed
    /// vector rows, retaining every digit, header, loop and map mode.
    static func curveRows(_ lines: [String], legacy: Bool) -> [String]? {
        var rows = [String]()
        for (index, line) in lines.enumerated() {
            if legacy && line.hasPrefix("MsgTrig = ") {
                // Only z_Legacy uses the old trigger indices. Built-in
                // settings and independent exports use native indices.
                switch line {
                case "MsgTrig = 0": rows.append("MsgTrig = 1")
                case "MsgTrig = 1": rows.append("MsgTrig = 2")
                default: return nil
                }
            } else if line == "<mseg>" || line == "<modmap>" || line.hasPrefix("MsgTrig = ")
                || line.hasPrefix("MsgSync = ") || line.hasPrefix("MsgSnap = ")
                || line.hasPrefix("MsgLoop = ") || line.hasPrefix("MsgLoopS = ")
                || line.hasPrefix("MsgLoopE = ") || line.hasPrefix("MmpMode = ")
                || line.hasPrefix("MmpSnapX = ") || line.hasPrefix("MmpSnapY = ") {
                rows.append(line)
            } else if line.hasPrefix("MsegEnv = ") || line.hasPrefix("MmpMap = ") {
                guard lines.indices.contains(index + 3) else { return nil }
                rows.append(line)
                for row in lines[(index + 1)...(index + 3)] {
                    rows.append(legacy ? row.replacingOccurrences(of: "  ", with: "\t") : row)
                }
            }
        }
        return rows
    }

    // Logic replaces the first map on these exact
    // revisions. Preserve the MSEGs and any intervening maps verbatim.
    static func installedCurves(_ rows: [String], revision: String) throws -> [String] {
        let count: Int
        let appendCopy: Bool
        let originalShape: String
        let savedAxis: String
        let midpoint = "0.50000000\t0.50000000\t"
        switch revision {
        case flyingThroughClouds:
            // Logic retains the eleven installed maps. The final three
            // additions have the same shape but distinct routing indices.
            guard measuredSounds[revision] != nil, let first = rows.firstIndex(of: "<modmap>"),
                  rows[first...].count == 88,
                  AlchemyLibrary.digest(Data(rows[first...].joined(separator: "\n").utf8))
                    == "54210e5c5d2990af8c8de0b4b4a7b58289f31eb080c8ea9791ef2e1319111cb3"
            else { throw Failure.invalidPreset }
            let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0",
                          "MmpMap = 2 2", "0.00000000\t1.00000000\t"]
            var result = rows
            result.append(contentsOf: header + ["0.01552683\t0.98447317\t", midpoint])
            for _ in 0..<3 {
                result.append(contentsOf: header + ["0.02473634\t0.97526366\t", midpoint])
            }
            return result
        case europaX12:
            // Logic replaces map one, repeats that replacement as map
            // seven and appends a different eighth map. Keep maps 2–6.
            guard measuredSounds[revision] != nil, let first = rows.firstIndex(of: "<modmap>"),
                  rows[first...].count == 48,
                  AlchemyLibrary.digest(Data(rows[first...].joined(separator: "\n").utf8))
                    == "18b6bf844fd2a1601a620750db936013d80f7f7be3197212cfd4bbcf7e1b6835"
            else { throw Failure.invalidPreset }
            let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0",
                          "MmpMap = 2 2", "0.00000000\t1.00000000\t"]
            let replacement = header + ["0.00000006\t0.99999994\t", midpoint]
            var result = rows
            result.replaceSubrange(first..<(first + 8), with: replacement)
            result.append(contentsOf: replacement)
            result.append(contentsOf: header + ["0.02473634\t0.97526366\t", midpoint])
            return result
        case iceFracturesKit, icelandicChoirKit:
            // Both kits ship the same nine maps. Logic appends the new map
            // for Ice Fractures but replaces map one for Icelandic Choir.
            guard measuredSounds[revision] != nil, let first = rows.firstIndex(of: "<modmap>"),
                  rows[first...].count == 72,
                  AlchemyLibrary.digest(Data(rows[first...].joined(separator: "\n").utf8))
                    == "958a01d5e1f1eaf316d9cbf7673f1ebc0fda3f13db3439a7e3e1f479aa6ad864"
            else { throw Failure.invalidPreset }
            let saved = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2",
                         "0.00000000\t1.00000000\t", "0.06364095\t0.93635905\t", midpoint]
            if revision == iceFracturesKit { return rows + saved }
            var result = rows
            result.replaceSubrange(first..<(first + 8), with: saved)
            return result
        case rockPercussion:
            appendCopy = true
            count = 1
            originalShape = "0.89999998\t0.50000000\t"
            savedAxis = "0.00014585\t0.99985415\t"
        case caughtInADeepThought, dreamyBells:
            appendCopy = true
            count = 11
            originalShape = "0.63366336\t0.50000000\t"
            savedAxis = "0.04090464\t0.95909536\t"
        case dreamtimePluck, monetsGarden, springBoing:
            appendCopy = false
            count = 1
            originalShape = midpoint
            savedAxis = "0.00000006\t0.99999994\t"
        case beneathTheWaves:
            appendCopy = false
            count = 4
            originalShape = midpoint
            savedAxis = "0.27659574\t0.72340429\t"
        case jupiterRed, lusciousAmbientPatterns:
            appendCopy = false
            count = 1
            originalShape = midpoint
            savedAxis = "0.01625782\t0.98374218\t"
        case orientalNights:
            appendCopy = false
            count = 2
            originalShape = midpoint
            savedAxis = "0.01552683\t0.98447317\t"
        case glidingSynthLead, happySplashes:
            appendCopy = true
            count = 1
            originalShape = midpoint
            savedAxis = revision == happySplashes ? "0.02473634\t0.97526366\t" : "0.01625782\t0.98374218\t"
        default: return rows
        }
        let axis = "0.00000000\t1.00000000\t"
        let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2", axis]
        let original = revision == happySplashes
            ? Array(header.dropLast()) + ["0.03144654\t1.00000000\t", "1.00000000\t1.00000000\t", midpoint]
            : header + [axis, originalShape]
        let saved = header + [savedAxis, midpoint]
        let starts = rows.indices.filter { rows[$0] == "<modmap>" }
        guard measuredSounds[revision] != nil, starts.count == count, let first = starts.first else {
            throw Failure.invalidPreset
        }
        let end = starts.dropFirst().first ?? rows.endIndex
        guard rows[first..<end].elementsEqual(original) else { throw Failure.invalidPreset }
        var result = rows
        // Rock Percussion keeps its original curve and routes to a new map.
        if revision != rockPercussion { result.replaceSubrange(first..<end, with: saved) }
        if appendCopy { result.append(contentsOf: saved) }
        return result
    }

    // SHA-256 of the ordered installed ZnLoopXE rows joined by LF. Only
    // measured revisions with identical input rows and a native sound pin
    // qualify. The native export is always compared without conversion.
    private static let pebbleSnare = "305265a3935e0c133208686e836a79e890112995193fbdc410ee7453baee4d91"
    private static let taTaArps = "1e24d57c81b50027d41f4e4efc19a2726f7071e04a9ea2eaff4b4363775ab17e"
    private static let legacyCrossfadeRows: [String: String] = [
        pebbleSnare: "b8f73606501496b10144e8339c761cfd1180e25254f24bdf86c52db6dad1567e",
        taTaArps: "fba7ff066cb74b12348b353809c4480e33038de663032626b486d63359d69fc6",
        knockingPercussion: "35797e520a79e6b3b606e9731363ab440128f7a829904400879d2b9ccd73e112",
        positronicConsciousness: "3e691a88c16c34380777250c5118a891a04d50690550ddccdc52cb6ce4b9920c",
        carrierWave: "7d43b5764d697755692f10a7d832ade0edb3e56f5806759f32ca67ec45f6c054",
        arcadia: "7014b2b84eaa55066cfee4e186d1c0d724b21a23a6fc3a79f5716e7eabe45fb9",
        quicksilverMultiSFX: "ad4b849cb3b47eac37923a89af7fc3d2fcbbc24a5fb148a8667063f39905ce02",
        seaweedCrossfades: "0395bd0386db38cac7f3c39f9141e8fabf2c4af0425579eedb33e1e64a3a5bdb",
        hybridCrossfades: "567ba6b776367f7847063a957a9699a3b1dc97d27a79c7ad350dc4055537f53d",
        mirrorCrossfades: "9342a73e76060e7f9a07e7bdf1e495863bb6a966a057e9d07741c8a7f724097d",
        melodiousCrossfades: "b60f4d8bd85e76c2d28bbf8df56eb27aeffafde4fe7dfc6854aa08853cfea8b2",
        bellVox: "e6d74c8fbb1014edaf6f6fe9bcbee2a9e6ce469584d9384e0d46a2b6aa6c3b41",
        staccatoArps: "c02a3046f3ca4e931504dc073fe71d9fc12dd72711170b65411a294f5fd4963d",
    ]

    static func migratedCrossfades(_ lines: [String], revision: String) throws -> [String] {
        guard let expected = legacyCrossfadeRows[revision] else { return lines }
        let prefix = "ZnLoopXE = "
        let indices = lines.indices.filter { lines[$0].hasPrefix(prefix) }
        let rows = indices.map { lines[$0] }.joined(separator: "\n")
        guard measuredSounds[revision] != nil || controlsRecallSound(revision: revision) != nil,
              AlchemyLibrary.digest(Data(rows.utf8)) == expected else {
            throw Failure.invalidPreset
        }
        var result = lines
        for index in indices {
            guard let value = UInt8(lines[index].dropFirst(prefix.count)) else { throw Failure.invalidPreset }
            if value > 1 { result[index] = prefix + "1" }
        }
        return result
    }

    init(_ preset: AlchemyLibrary.Preset, home: URL) throws {
        guard let hash = AlchemyInstalledRevisions.digest(origin: preset.origin, category: preset.category,
                                                         name: preset.name),
              AlchemyLibrary.digest(preset.data) == hash,
              let text = String(data: preset.data, encoding: .utf8) else { throw Failure.invalidPreset }
        self.preset = preset
        expectedSound = Self.measuredSounds[hash] ?? Self.crossfadeLoss[hash]
        // Logic's English settings button renames these two root entries.
        // The catalog name and exact bytes above still identify the file.
        if preset.origin == "bundled", preset.category.isEmpty {
            guard expectedSound != nil else { throw Failure.invalidPreset }
            switch preset.name {
            case "#default": settingName = "User Default"
            case "#init": settingName = "User Initialize"
            default: throw Failure.invalidPreset
            }
        } else {
            settingName = preset.name
        }
        vinylWarpLoops = hash == "a02cf7f98cb773d546775ed9e39bd518b75705114a15380542c982c105a3c354"
        expandsWarpLoops = hash == Self.icarus
        mixedWarpLoops = hash == Self.crowGirls
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let legacy = preset.origin == "factory" && preset.category.hasPrefix("z_Legacy/")
        guard let legacySlots = Self.legacyEffectSlots(lines) else { throw Failure.invalidPreset }
        self.legacySlots = legacySlots
        guard let curves = Self.curveRows(lines, legacy: legacy) else { throw Failure.invalidPreset }
        self.curves = try Self.installedCurves(curves, revision: hash)
        guard let steps = AlchemyFactorySteps(lines) else { throw Failure.invalidPreset }
        self.steps = steps
        guard let markers = AlchemyFactoryMarkers(lines) else { throw Failure.invalidPreset }
        self.markers = markers
        // Logic extends Bell Vox's C3 and C6 mallet loops to the final
        // marker in both exported tables. These times are not whole frames.
        if hash == Self.bellVox {
            guard expectedSound != nil, markers.zones.count == 36,
                  markers.zones[2].warp.times.suffix(2).elementsEqual([4.23628139, 4.23630381]),
                  markers.zones[5].warp.times.suffix(2).elementsEqual([4.50439930, 4.50442171])
            else { throw Failure.invalidPreset }
            exactLoopEnds = [2: 4.23630381, 5: 4.50442171]
        } else if hash == Self.reservoirTank {
            // Zone 28 reaches the final marker in both native tables.
            guard expectedSound != nil, markers.zones.count == 53,
                  markers.zones[27].warp.times == [0, 0.01160998, 0.32657596, 4.86172342, 4.86174583]
            else { throw Failure.invalidPreset }
            exactLoopEnds = [27: 4.86174583]
        } else {
            exactLoopEnds = [:]
        }
        let playbackRows = try Self.migratedCrossfades(lines, revision: hash)
        guard let playback = AlchemyFactoryMap(playbackRows, installed: true) else { throw Failure.invalidPreset }
        self.playback = playback
        var performanceRows = lines
        // The fourth XY caption on this revision loses its leading space.
        // Preserve every other label and the native export verbatim.
        if hash == Self.quicksilverMultiSFX {
            let indices = lines.indices.filter { lines[$0] == "_XyPad2y =  Ring Mod Freq" }
            guard expectedSound != nil, indices.count == 1, let index = indices.first else {
                throw Failure.invalidPreset
            }
            performanceRows[index] = "_XyPad2y = Ring Mod Freq"
        }
        // Logic removes one leading space from the fourth macro label
        // in this factory revision. Never trim observed captions.
        if hash == Self.landOfSnowAndIce {
            let indices = lines.indices.filter { lines[$0] == "Cont4Lbl =  FX Pitch" }
            guard expectedSound != nil, indices.count == 1, let index = indices.first else {
                throw Failure.invalidPreset
            }
            performanceRows[index] = "Cont4Lbl = FX Pitch"
        }
        guard let performance = AlchemyFactoryPerformance(performanceRows, installed: true) else {
            throw Failure.invalidPreset
        }
        self.performance = performance
        // Logic clears the installed gain flag for these three revisions.
        // Change only the installed expectation, never the observed copy.
        var compatibilityRows = lines
        if [Self.powerDrone, Self.didgeridooFour, Self.cloudChamber].contains(hash) {
            let indices = lines.indices.filter { lines[$0].hasPrefix("LegAdGai = ") }
            guard expectedSound != nil, indices.count == 1, let i = indices.first,
                  lines[i] == "LegAdGai = 1" else { throw Failure.invalidPreset }
            compatibilityRows[i] = "LegAdGai = 0"
        }
        guard let compatibility = AlchemyFactoryCompatibility(compatibilityRows, installed: true) else { throw Failure.invalidPreset }
        self.compatibility = compatibility
        guard let gain = AlchemySpectralGain(lines, installed: true) else { throw Failure.invalidPreset }
        self.spectralGain = gain
        var expected = Self.collect(lines)
        try Self.migrateFilterResonance(in: &expected, revision: hash)
        try Self.migrateRackResonance(in: &expected, revision: hash)
        // Siren's Call drops a disabled rack mix route. The measured
        // fingerprint also binds the fourth route Logic adds to F1Cut.
        if hash == "55858cd7f7556d868787937362ff9cb5d912c0a918836a6ca453f0dcc7bfd5a7" {
            let mix = "FilMix = 1.0000 0.0000 1"
            let route = ["  Type = 0", "  Id = 0", "  ModMap = 0", "  Depth = 1.0000", "FilType = 28"]
            guard expectedSound != nil, expected["FilMix"] == ["1.0000 0.0000 1"],
                  expected["FilVer"] == ["0.000"], let index = lines.firstIndex(of: mix),
                  lines.dropFirst(index + 1).starts(with: route) else { throw Failure.invalidPreset }
            expected["FilMix"] = ["1.0000"]
        }
        // Only this revision exceeds the master limit in the stored
        // device voice counts. Logic preserves the four source counts.
        if hash == Self.impactAtmosphere {
            guard expectedSound != nil, expected["NmVoices"] == ["4"],
                  expected["NmViPho3"] == ["4"], expected["NmViPho4"] == ["5"],
                  expected["NmViPad1"] == ["5"], expected["NmViPad2"] == ["8"]
            else { throw Failure.invalidPreset }
            for key in ["NmViPho4", "NmViPad1", "NmViPad2"] { expected[key] = ["4"] }
        }
        try Self.migrateSourceResonance(in: &expected, revision: hash)
        // Logic snaps only the global pattern in this installed revision.
        // Keep the four source values exact and never round native reads.
        if hash == Self.rainOnWindscreen {
            guard expectedSound != nil,
                  var positions = expected["ArpCur"],
                  positions == ["0.0450", "0.0000", "0.0000", "0.0000", "0.0000"]
            else { throw Failure.invalidPreset }
            positions[0] = "0.0667"
            expected["ArpCur"] = positions
        }
        // Vocal Percussion, Fractal Chimes and Serpent Singers migrate the master pan
        // source from ID 8 to 11. Require the complete original route
        // and an independently measured sound for each exact revision.
        if hash == "0032ec8e13d58705a74a1ad4a2532f3ae665bab711c809dee7ac4d7e61812bb2"
            || hash == "046d7a7613faf799bed889c096b99eda3df7c36ce5e6b3d165fc99baaf56ae5b"
            || hash == "023a0144865d622f220ae3169db92787799a54e4434be1a0034a029cc5a828f6" {
            guard expectedSound != nil, var pan = expected["Pan"],
                  pan == ["Pan = 0.0000 0.0000 1", "  Type = 5", "  Id = 8", "  ModMap = 0", "  Depth = 1.0000"]
            else { throw Failure.invalidPreset }
            pan[2] = "  Id = 11"
            expected["Pan"] = pan
        }
        controls = expected
        guard controls["Pan"] != nil, controls["SOn"]?.count == 4, controls.count >= 50 else { throw Failure.invalidPreset }
        let decoder = AlchemySampleReadback.Decoder()
        let reader = AlchemyFactoryMedia(home: home, decoder: decoder)
        var sources = [String]()
        var zones = [[String]]()
        var paths = [String]()
        for row in lines {
            if row.hasPrefix("SFile = ") {
                let name = AlchemyFactoryMedia.migrated(String(row.dropFirst("SFile = ".count)))
                sources.append(name)
                zones.append([])
                if !name.isEmpty { paths.append(name) }
            } else if row.hasPrefix("ZnFile = ") {
                guard !zones.isEmpty else { throw Failure.invalidPreset }
                let name = AlchemyFactoryMedia.migrated(String(row.dropFirst("ZnFile = ".count)))
                zones[zones.count - 1].append(name)
                if !name.isEmpty { paths.append(name) }
            }
        }
        guard sources.count == 4, paths.count <= 256 else { throw Failure.invalidPreset }
        var records = [String: Data]()
        for (i, key) in AlchemyPatch.sourceIDs.enumerated() {
            if let record = try reader.identity(source: sources[i], zones: zones[i]) {
                records[key] = record
            } else if !sources[i].isEmpty || zones[i].contains(where: { !$0.isEmpty }) {
                throw Failure.invalidPreset
            }
        }
        zoneRates = try zones.joined().map { try reader.zoneRate($0) }
        guard zoneRates.count == markers.zones.count else { throw Failure.invalidPreset }
        try reader.verify(paths: paths, revision: hash)
        // Two other morph modes retain all five warp points only on
        // these verified revisions. Use each zone’s own media for slices.
        let migratedMorph = controls["MorAll"] == ["3"]
            || (hash == Self.chrysalis && controls["MorAll"] == ["1"])
            || (hash == Self.pluckedThenBowed && controls["MorAll"] == ["5"])
        morphSlices = legacy && migratedMorph
            ? try zip(zones.joined(), markers.zones).map { try reader.morphSlices($0, zone: $1) } : nil
        self.decoder = decoder
        self.paths = paths
        media = records
    }

    // Factory bytes and native Save A Copy As exports differ. Associate
    // each failed revision with its exact pre-reopen sound. Never classify
    // by display name, disabled loop mode or a partial set of controls.
    private static let crossfadeLoss = [
        "bf98259cc146a6354d6722f268f0bebabcb7997cc0722b55ffb7d574f2bf303e":
            "a18ce40d26886d18fa6a2ceacdf61349ad8bfc214d91a47c3d6ee72000b1a7f1",
        "96007849bc5b2d905d1068061dd5234692aeb6c6105168397dd1e94c6693b374":
            "02047e75a86c0272f10eea5e954eea3baea06f838cd0cf24ef1776141cf75355",
        "0f4aa10d55d7cf29766109b260366aa94ad399296c6aa2ed654c99bca0a0fe9f":
            "7ad10e1214701fd8d542e0ee57a30e38085044111bef4fb28121d7f692117df4",
        "e39f2c1b80380fd29a2b9793cda31bc620afd77360b96aad09d3bed490b4be20":
            "6aec548df41dea4219fe2fff7abe36bb6386ad31731863d9cf0865ec5a44dff7",
        "1258f9c446a004da6de1fe0354b7a8c461e45d6b7c48abfb5d872a55308e811f":
            "a7293a6e486e965297c95ef8486107f3a49715b85f0bd3ab0a873c272236b8a1",
        "6ad46d2ba316e91fd9b53eba5dc115e5f9c5fc2da1310b720956276c89279b3d":
            "86837aabe3c5061288030dc4e5fabb76ddff3efed3929880c732494ced4cdf6b",
        "94edc9b5825ea621f1b9268a0a2150df5da2f019e5c5f8ead0527ff5880f3015":
            "601ab902056891df5e2bf2ed86a14df5bb19a46c92250a922afa0511c33bad4b",
        "ff33a07f2bc2795f5e88d01ab11917b41ad77b39418756c2589ec7ea52a3dcb9":
            "2a934388889b49ae76f3352f0fd434d04681dd82a5a78cea47b07d59a8fbf56d",
        "cc20863bfc0c77645895535988e9c61cae95e203b086a16917e743fd33d991c0":
            "de5e34606704fa503dfdeb106e2a2811cead373f61cb30f4ddc1b120d196acd2",
        "f6ee91716cb682ad636ddc5858612b3d06d7b482fff2ca5f1253399b8ebf1367":
            "1576a27107929dd89eac35b369c12e86207bd6623ac8c9c1b7de7bea9d719ffb",
        "4964b8d2238877f97761ab57dc7ed003cffa82d55de95e0a256c0dd29c83c64b":
            "87aff37290349fd8b97191433efdb840bf1954387a610a59812226a644a9e20e",
        "1e24d57c81b50027d41f4e4efc19a2726f7071e04a9ea2eaff4b4363775ab17e":
            "74070c748694db95cd4c79a97c207351abc60810d8418101f03580b78d7f20d7",
        "a02cf7f98cb773d546775ed9e39bd518b75705114a15380542c982c105a3c354":
            "6736709552e7bfc9543d97a015e05fbc6968018a99798413e940a740cb2b2209",
        "4bd48db71cbbb5a69011bec53de75ff5173a02078e2c1761c93def0338f942ca":
            "9c23b4d46ec492c8adfeea98a11b7989f7af49a916044d4c1afe6249433ba9c7",
        "17de0eabfa7048a562b6344cac5b59348c27a3c9f85f7a9f259d2b66dd2a9ec1":
            "7150881519d7ed05022b0052b3936d71a539d5b8c9bf9088c91fe8e4156aacb9",
        "305265a3935e0c133208686e836a79e890112995193fbdc410ee7453baee4d91":
            "f52642cb816ced741e2647f9b7d31d73f1fee959f00feddd7d77160f2a707b25",
        "70e8929208ee23801f7b906fdb6d9faec838f6b78aa1efda015d49eaa36e3dbc":
            "f7a2b162cde55738292834a08703eaa57929e584977c632777b08a43a031b7a8",
        "0032ec8e13d58705a74a1ad4a2532f3ae665bab711c809dee7ac4d7e61812bb2":
            "3e651fbe1c5596877a69fc36821a6eba8a4189bd2bc356af520ebb6f07eb64ed",
        "de05727aef9370d984081d8ba3cd8341793dbfda609e31883f612c6f0892f1d6":
            "5ed74d697d6ad1fbf9317736e8ebcc2e47281f6b8968b23475ad6283629d7ab5",
        "66ccf5418dd17fa0d52032c6bcf28eec6daadc587fa3e1a0f068cb04dcfc5f2f":
            "371137402b54050ba09080db84259ff738b0727e3b2467a85b382a9e8c96df83",
        "e73db286f2f6f94efe637ade3b47e6acd5c1f8072cf8833c7b1e5f9bd3bec787":
            "19981770fb3e6247c24eca8ae07da84136517db1829303778bdb5bfcaeab8460"
    ]

    // Editor construction can clear a zone crossfade. Only these exact
    // factory revisions have a separate Controls-view recall path.
    static func controlsRecallSound(revision: String) -> String? {
        switch revision {
        case "6ad46d2ba316e91fd9b53eba5dc115e5f9c5fc2da1310b720956276c89279b3d",
             "0032ec8e13d58705a74a1ad4a2532f3ae665bab711c809dee7ac4d7e61812bb2",
             "cc20863bfc0c77645895535988e9c61cae95e203b086a16917e743fd33d991c0",
             "ff33a07f2bc2795f5e88d01ab11917b41ad77b39418756c2589ec7ea52a3dcb9",
             "94edc9b5825ea621f1b9268a0a2150df5da2f019e5c5f8ead0527ff5880f3015",
             "bf98259cc146a6354d6722f268f0bebabcb7997cc0722b55ffb7d574f2bf303e",
             "96007849bc5b2d905d1068061dd5234692aeb6c6105168397dd1e94c6693b374",
             "0f4aa10d55d7cf29766109b260366aa94ad399296c6aa2ed654c99bca0a0fe9f",
             "e39f2c1b80380fd29a2b9793cda31bc620afd77360b96aad09d3bed490b4be20",
             "1258f9c446a004da6de1fe0354b7a8c461e45d6b7c48abfb5d872a55308e811f",
             "f6ee91716cb682ad636ddc5858612b3d06d7b482fff2ca5f1253399b8ebf1367",
             "a02cf7f98cb773d546775ed9e39bd518b75705114a15380542c982c105a3c354",
             "1e24d57c81b50027d41f4e4efc19a2726f7071e04a9ea2eaff4b4363775ab17e",
             "305265a3935e0c133208686e836a79e890112995193fbdc410ee7453baee4d91",
             "70e8929208ee23801f7b906fdb6d9faec838f6b78aa1efda015d49eaa36e3dbc",
             "de05727aef9370d984081d8ba3cd8341793dbfda609e31883f612c6f0892f1d6",
             "4964b8d2238877f97761ab57dc7ed003cffa82d55de95e0a256c0dd29c83c64b",
             "17de0eabfa7048a562b6344cac5b59348c27a3c9f85f7a9f259d2b66dd2a9ec1",
             "4bd48db71cbbb5a69011bec53de75ff5173a02078e2c1761c93def0338f942ca",
             "66ccf5418dd17fa0d52032c6bcf28eec6daadc587fa3e1a0f068cb04dcfc5f2f",
             "e73db286f2f6f94efe637ade3b47e6acd5c1f8072cf8833c7b1e5f9bd3bec787":
            return crossfadeLoss[revision]
        default:
            return nil
        }
    }

    var controlsRecallSound: String? {
        Self.controlsRecallSound(revision: AlchemyLibrary.digest(preset.data))
    }

    static func losesCrossfadeOnReopen(revision: String) -> Bool {
        crossfadeLoss[revision] != nil
    }

    var losesCrossfadeOnReopen: Bool {
        Self.losesCrossfadeOnReopen(revision: AlchemyLibrary.digest(preset.data))
    }

    static func losesCrossfadeOnReopen(_ copy: AlchemyPatch) -> Bool {
        crossfadeLoss.values.contains(copy.soundFingerprint)
    }

    var hasSliceEvidence: Bool {
        guard let morphSlices else { return true }
        return morphSlices.count == markers.zones.count && morphSlices.allSatisfy { $0 != nil }
    }

    func mediaUnchanged() -> Bool {
        do { try decoder.renew(); return true }
        catch { return false }
    }

    // Only these measured revisions expand warp loops to whole sample
    // frames. Slice times are a separate projection of the original media.
    private func matchesWarp(_ source: AlchemyFactoryMarkers.Zone, _ result: AlchemyFactoryMarkers.Zone,
                             index: Int) -> Bool {
        // Old Vinyl Piano Mallet expands the first 13 loops. Preserve
        // both final zones exactly, including their fractional times.
        guard expandsWarpLoops || mixedWarpLoops || (vinylWarpLoops && index < 13) else {
            return source.warp == result.warp
        }
        guard expectedSound != nil, let rate = zoneRates[index], rate == 44100, source.start == 2, source.end == 3,
              source.warp.offsets == result.warp.offsets else { return false }
        var times = source.warp.times
        if mixedWarpLoops && index >= 10 {
            // Crow Girls has ten CAF zones followed by twelve WAV zones.
            // The WAV warp starts match their independently decoded loop
            // starts. End positions differ from the slices by these exact
            // frame counts in both native exports. No tolerance on either.
            let endOffsets = [-1, 1, 1, -1, -1, -1, 1, 1, 1, 1, -1, 0]
            guard endOffsets.indices.contains(index - 10),
                  let slices = morphSlices?[index], slices.times.count == 4 else { return false }
            times[source.start] = slices.times[1]
            times[source.end] = ((slices.times[2] * rate).rounded() + Double(endOffsets[index - 10])) / rate
        } else {
            times[source.start] = floor(times[source.start] * rate) / rate
            times[source.end] = ceil(times[source.end] * rate) / rate
        }
        return times == result.warp.times
    }

    func matchesPlayback(in lines: [String]) -> Bool {
        AlchemyFactoryMap(lines, installed: false) == playback
    }

    func matchesControls(in patch: AlchemyPatch) -> Bool {
        let observed = Self.collect(patch.lines)
        guard observed == controls, Self.legacyEffectSlots(patch.lines) == legacySlots,
              AlchemyFactorySteps(patch.lines, sections: patch.sections) == steps,
              Self.curveRows(patch.lines, legacy: false) == curves,
              AlchemyFactoryPerformance(patch.lines, installed: false) == performance,
              AlchemyFactoryCompatibility(patch.lines) == compatibility,
              spectralGain.matchesNative(patch.lines),
              matchesPlayback(in: patch.lines),
              let native = AlchemyFactoryMarkers(patch.lines) else { return false }
        if let morphSlices {
            if let expectedSound, patch.soundFingerprint != expectedSound { return false }
            guard markers.zones.count == native.zones.count, morphSlices.count == native.zones.count else {
                return false
            }
            for (index, source) in markers.zones.enumerated() {
                let result = native.zones[index]
                guard source.start == result.start, source.end == result.end,
                      source.warp.times.count == 5, matchesWarp(source, result, index: index),
                      source.slices.times.isEmpty, let slices = morphSlices[index],
                      slices.matches(result.slices) else { return false }
            }
            return true
        }
        return markers.matches(native, rates: zoneRates, exactLoopEnds: exactLoopEnds)
    }

    func matches(_ observation: AlchemySampleReadback.Observation) -> Bool {
        let patch = observation.patch
        guard patch.samplePaths == paths, matchesControls(in: patch), mediaUnchanged() else { return false }
        if let expectedSound, patch.soundFingerprint != expectedSound { return false }
        return observation.sourceDigests == media.mapValues(AlchemyLibrary.digest)
    }

    #if DEBUG
    var identity: [String: [String]] { controls }
    static func nativeIdentity(_ patch: AlchemyPatch) -> [String: [String]] { collect(patch.lines) }
    #endif
}
