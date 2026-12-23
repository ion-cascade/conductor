import Foundation

extension AlchemyPatch {
    /// User-supplied IDs are looked up before resolving any file. A subsetting
    /// must belong to the installed build and match the measured revision.
    enum Part {
        static let revisions: [String: String] = [
            "Arp/Bouncing.arp": "c7ace3fbd72326debc469d896af59f2a248ceb270ec26ae407dc461ace21f73a",
            "Arp/Building Up.arp": "b73fd273b51ea2c206980f744698875a544ee1d087766788d11b7adcc8cb9464",
            "Arp/Down Up 16 Notes.arp": "7047706662d91f63f06f32c796158110641c338a2ba6e9725eb9e7f61c018e75",
            "Arp/Downbeat Emphasis.arp": "cadb4fd3fc32cb6a5e8925bb8eb3f1875a9c8622322d210d35920f15ec76ce86",
            "Arp/Every 4th Tied.arp": "731f5714d688e06186e7c19a7d1c927742928ec8a5cd07d3b3aba9c07f0e147b",
            "Arp/Falling Pattern.arp": "48c35e5c2bb6d2a44e90fd975edddab745b13a5d20b66d8fb3dae8fe17712478",
            "Arp/Marching Beat.arp": "e0440ba645945ebfee36fad9456d5d198720a14c6d279f667f6c96a7603416de",
            "Arp/Offbeat Rhythm.arp": "0cc0ec4d34ba7a3e0a4543ccd7a92a7478a9d9570fe656312570e5d0c4cb2346",
            "Arp/Pulsing Suspense.arp": "81d41537358777ad7da6e074b21d1fe35f55ab51d3861970f1e796a59945edfe",
            "Arp/Pumping Groove.arp": "b66b02977654f51794e205a047dd575032b76887249e5a7afd6e9ad55943316e",
            "Arp/Ramp Down 16 Notes.arp": "8aee1a989af79b1cfc850d27aa7e0f47762f023f371262486cca4780c41de81f",
            "Arp/Ramp Down 8 Notes.arp": "4450fa6501f6622a27a31944cb156a9170c4538eec6eb737c8dcce46f052aed7",
            "Arp/Ramp Up 16 Notes.arp": "25886445bd29aa604cc807cba353753fe263c9727f26e857c0a856ba21f8c3cc",
            "Arp/Ramp Up 8 Notes.arp": "7c3212b4af5a5e032cd60a32cdf1031b3f8b16ecb5101db828f11d6395f5e3cb",
            "Arp/Rising Tied.arp": "6f59c04eaa4fc753ab683aa283f4df5d9b79a5e1b5530b9c2b0c20ff629d9768",
            "Arp/Rolling Groove.arp": "26e2c0c2e1b8fd9e73411ee51cf389aeb54d7e3ad7d5eb92c335db8857983a14",
            "Arp/Skipping.arp": "0f52f937854b792502054d12d59469c5bef43f6909bb87a49a482d9668bb9322",
            "Arp/Syncopated.arp": "3c8db9306fda81fe42432b09aa0c3d798065119b03cf1ded96328681fd9befec",
            "Arp/Tied Groove.arp": "7d687e821a7e75b1faaecb77ddd5ff991a054118afa5896858ebadca42bd8292",
            "Arp/Tied Offbeats.arp": "232c2446b4b3a38ec4312c250f74d8fd261e9fd1ab175a6d98fba61979b3269a",
            "Arp/Up Down 16 Notes.arp": "f95b0d20271df88ec039ca06e9ba527bd7c21e2a603367b1196995369d26e0c5",
            "ClassicReverb/Cathedral.cvb": "f2a83b7b8b78a259874cf07e35254cfd3a12c8edb822a6b70883dc15a722de69",
            "ClassicReverb/Drum Room.cvb": "f7184699ba8b07d5e226aa44c6cea9dccddf20a8670d5d31f66a2af8eb38154d",
            "ClassicReverb/Echo Chamber.cvb": "3b3c7cba6df3a02cf7b502deb39d947c0b2c7c6075a5f480425d5e8c1283b969",
            "ClassicReverb/Muffled Echo.cvb": "6a7f6dab9f0ace3c10fd80b3e74884ec64d9eb4c0a21d50f2dd382a04a0495a3",
            "ClassicReverb/Small Bright Room.cvb": "eaebbb1a7bcec2c812593c50e8047691e9df3b963e78354419a702e9a3405613",
            "Compressor/Extreme.vcp": "16843e422f339463ac0935cf024f6386405317007905479861501505e6fcc314",
            "Compressor/Light Compression.vcp": "be66c978dc084bbdb7fe27c474ebcc9bba9233266947e7db645c0698841473a0",
            "Compressor/Medium Compression.vcp": "10ef005bd0c1461f1d06593bba77163749390d123447c0bd3f27c6eb4b64760b",
            "Compressor/Punchy Attack.vcp": "042acd3424e30f035fdf3d130d303b9e12302e6d87f02acb7fbfef1a6fc24a68",
            "Compressor/Squashed.vcp": "57213f7fedca24292025c9651b988a2c1cc85065c37affa40f93afc0f3e6ff8f",
            "Delay/Bandpass Ping Pong.dly": "d7f915607faaedbd449ce699b972c15de66884e9bfafdf9ce2bed3d04ad72ac1",
            "Delay/Mono Degrade.dly": "4c7198dd6fe2e5604d48a16e990af21bac4a0276c1a97f5fec6ac4d4d02769fd",
            "Delay/Resonant Feedback.dly": "e369b052a08d2624e7d72850b1cac0525901ff7b7febb30c63fe2c6f2dce54e9",
            "Delay/Slapback.dly": "df845a60526f4f8e18aaccb14b85e6e0c46bfd1aae244569fde80b06aa63b972",
            "Delay/Syncopated Resonance.dly": "4f924aa994b5f5b1d071ffcba20de7c183ef497474b254e081d6a8e0b12ba3f0",
            "ModFx/Big Chorus.mfx": "c9b9a17dea53109bf068eea25dcb9b428d6d09ad2983d23368328e423c1d6510",
            "ModFx/Extra Width.mfx": "db193ca9d3713c0450aa2ec8daaf704b61d55333a579187ecc63cb2d9eeb7cc9",
            "ModFx/Mono Vibrato.mfx": "f2037d8508229cfb7ad4ae5ccfe7ce04a53a71bdab9ad8797a233c2cf9060e2a",
            "ModFx/Springy Feedback.mfx": "44b1ed2c23cd25979009c821395975e8557b7ec0a3cbbdac2f1034a976081b39",
            "ModFx/Subtle Chorus.mfx": "562da06ff5178ffc541c1dcc32cbebf37cd8022765057b3bf5d71f5483b886e3",
            "Phaser/Fast Vibrato.phs": "5aad5bda5811bb390a4f01d2ce3fde52ba4c51300b8e197e92cbcfebd968391f",
            "Phaser/Light Synced Phaser.phs": "63c247f78d74605d15ae181a1b5e64e1bcd7350441e34a382f8c04507a886377",
            "Phaser/Robotic Vocal.phs": "a7cd35e1769115b5ea4a7f16cdf6097699adda47f0218c177f0eebc37973a6a1",
            "Phaser/Subtle Evolving.phs": "57d58ec4e2723fd2692cdf01a8905062b505b85a748eab11054e33a78846b31d",
            "Phaser/Subtle Vibrato.phs": "0da23ac2f11a80cee8c781e02fd41a2eb102012c11259314f8743bcaa2c00aa1",
        ]

        static var patterns: [String] { revisions.keys.filter { $0.hasPrefix("Arp/") }.sorted() }
        static var effects: [String] { revisions.keys.filter { !$0.hasPrefix("Arp/") }.sorted() }

        static func read(_ id: String) throws -> [String] {
            let directory = "/Applications/Logic Pro.app/Contents/Frameworks/MADSP.framework/Versions/A/Resources/Alchemy/Subsettings"
            guard let revision = revisions[id],
                  let bytes = try? Data(contentsOf: URL(fileURLWithPath: directory).appendingPathComponent(id)),
                  AlchemyLibrary.digest(bytes) == revision, let text = String(data: bytes, encoding: .utf8)
            else { throw Failure.unavailable("subsetting") }
            return text.split(whereSeparator: { $0.isNewline }).map(String.init)
        }
    }

    func addingPart(_ name: String, value: Any, read: (String) throws -> [String] = Part.read) throws -> Self {
        guard let params = value as? [String: Any], let preset = params["preset"] as? String else {
            throw Failure.invalidValue(name)
        }
        func number(_ key: String, _ max: Int) throws -> Int {
            guard let input = params[key],
                  let value = Int(try Kind.index(Array(1...max)).encode(input, id: key)) else {
                throw Failure.invalidValue(key)
            }
            return value - 1
        }
        var rows = lines
        if name == "insert_effect" {
            guard params.count == 3, Part.effects.contains(preset),
                  let rackSection = sections.first(where: { $0.kind == "effects" }),
                  let marker = rackSection.fields["NumEffects"]?.first,
                  let count = Int(lines[marker].dropFirst("NumEffects = ".count)), count < 80
            else { throw Failure.invalidValue(name) }
            let rack = try number("rack", 5), slot = try number("slot", 16)
            let on = "Slt\(slot + 1)On"
            guard let switches = rackSection.fields[on], switches.count == 5,
                  rows[switches[rack]] == on + " = 0",
                  fields["effects.\(rack + 1).\(slot + 1).enabled"] == nil
            else { throw Failure.unavailable("occupied_effect_slot") }
            var insert = marker + 1
            let starts = rackSection.fields["EffectRack"] ?? []
            guard starts.count == count else { throw Failure.unsupportedLayout(name) }
            for (i, start) in starts.enumerated() {
                guard let a = Int(lines[start].dropFirst("EffectRack = ".count)),
                      let b = Int(lines[start + 1].dropFirst("EffectSlot = ".count)) else {
                    throw Failure.unsupportedLayout(name)
                }
                if a * 16 + b > rack * 16 + slot { insert = start; break }
                if i == count - 1 {
                    guard let last = rackSection.fields["LegacyMap1"]?.first, last > start else {
                        throw Failure.unsupportedLayout(name)
                    }
                    insert = last
                }
            }
            var content = try read(preset)
            guard content.count >= 6, content[0] == "EffectRack = 0", content[1] == "EffectSlot = 0"
            else { throw Failure.unsupportedLayout(name) }
            content[0] = "EffectRack = \(rack)"
            content[1] = "EffectSlot = \(slot)"
            rows[marker] = "NumEffects = \(count + 1)"
            rows[switches[rack]] = on + " = 1"
            rows.insert(contentsOf: content, at: insert)
        } else {
            guard name == "insert_pattern", params.count == 2, Part.patterns.contains(preset),
                  let arp = sections.first(where: { $0.kind == "arp" }),
                  let markers = arp.fields["arpNumSteps"], markers.count == 80 else {
                throw Failure.invalidValue(name)
            }
            let start = markers[try number("pattern", 80)]
            guard lines[start + 1] == "ArpDefault = 1" else { throw Failure.unavailable("occupied_pattern") }
            rows.replaceSubrange(start...start + 1, with: try read(preset))
        }
        return try Self(data: Data(rows.joined(separator: newline).utf8))
    }
}
