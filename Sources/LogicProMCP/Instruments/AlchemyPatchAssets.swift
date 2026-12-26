import Foundation

// Names exposed by the Alchemy resources in Logic 13.0.1 build 7801.111.1.
// Only identifiers from this closed catalogue can be serialized as paths.
extension AlchemyPatch {
    enum Asset: String, Sendable {
        case oscillator = "WaveOsc"
        case lfo = "WaveLfo"
        case noise = "WaveNoise"
        case window = "Window"
        case formant = "Formant"
        case amplitude = "OscillatorAmp"
        case pitch = "OscillatorPitch"
        case pan = "OscillatorPan"
        case spectral = "SpectralAmplitude"

        var acceptsEmpty: Bool {
            self == .amplitude || self == .pitch || self == .pan
        }

        var names: [String] {
            switch self {
            case .amplitude: return ["Default", "Brightness", "Fifths", "FiveMul", "Fundamental", "Octaves", "OddEven"]
            case .pitch: return ["Default", "1245-1346", "Dbl-Odds", "Harmonic", "Unison", "UnisonWide"]
            case .pan: return ["Default", "Brightness", "OddEven", "Unison", "UnisonWide"]
            case .spectral: return ["Off", "Fmt 1", "Fmt 2", "Fmt 3"]
            case .oscillator: return [
                "Basic/Saw",
                "Basic/Sine",
                "Basic/Square",
                "Basic/Triangle",
                "Complex/Big and Dirty",
                "Complex/Buzz",
                "Complex/Dark 1",
                "Complex/Dark 2",
                "Complex/Dense",
                "Complex/Drive Edge",
                "Complex/Eighties Notch",
                "Complex/Grind",
                "Complex/Harmonic Edge",
                "Complex/Impossibly Thin",
                "Complex/Metallic 01",
                "Complex/Metallic 02",
                "Complex/Metallic 03",
                "Complex/Metallic 04",
                "Complex/Metallic 05",
                "Complex/Metallic 06",
                "Complex/Metallic 07",
                "Complex/Metallic 08",
                "Complex/Metallic 09",
                "Complex/Metallic 10",
                "Complex/Noisy Hum",
                "Complex/Noisy Ringer",
                "Complex/Not Vox",
                "Complex/Notch Ringer",
                "Complex/Plastic Voice",
                "Complex/Saw Edge",
                "Complex/Small Ringer",
                "Complex/Soft Edge",
                "Complex/Soft Metal",
                "Complex/Square Edge",
                "Complex/Square Heavy",
                "Complex/Thin Plastic",
                "Complex/Thin Wave 01",
                "Complex/Thin Wave 02",
                "Complex/Thin Wave 03",
                "Complex/Thin Wave 04",
                "Complex/Thin Wave 05",
                "Complex/Thin Wave 06",
                "Complex/Thin Wave 07",
                "Complex/Thin Wave 08",
                "Complex/Thin Wave 09",
                "Complex/Thin Wave 10",
                "Complex/Thin Wave 11",
                "Complex/Thin Wave 12",
                "Complex/Thin Wave 13",
                "Complex/Thin Wave 14",
                "Complex/Thin Wave 15",
                "Complex/Thin Wave 16",
                "Complex/Thin Wave 17",
                "Complex/Toy Piano",
                "Complex/Ultra Thin",
                "Pulse/Pulse - 25 Arp",
                "Pulse/Pulse - 50 Arp",
                "Pulse/Pulse - 50 Cs5",
                "Pulse/Pulse - Bi-Sine",
                "Pulse/Pulse - Bi-Sq 16",
                "Pulse/Pulse - DC",
                "Pulse/Pulse - Triangle",
                "Saw/Saw - Arp",
                "Saw/Saw - Basic Mg",
                "Saw/Saw - Bl - Sine",
                "Saw/Saw - Bl",
                "Saw/Saw - Cs5",
                "Saw/Saw - DC",
                "Saw/Saw - Eml",
                "Saw/Saw - Mg",
                "Saw/Saw - Vintage 1",
                "Saw/Saw - Vintage 2",
                "Sine/Sine - Add12",
                "Sine/Sine - Add1248",
                "Sine/Sine - Add18",
                "Sine/Sine - AddP32",
                "Sine/Sine - Arp",
                "Sine/Sine - DC",
                "Sine/Sine - FM1006",
                "Sine/Sine - FM7006",
                "Sine/Sine - Mg",
                "Sine/Sine - Power 1p5",
                "Sine/Sine - Power4",
                "Sine/Sine - Root 1",
                "Sine/Sine - Vocal 1",
                "Sine/Sine - Vocal 2",
                "Sine/Triangle - Arp",
                "Sine/Triangle - Asym 4",
                "Sine/Triangle - Eml",
                "Square/Square - Arp",
                "Square/Square - Bl Saw",
                "Square/Square - Bl",
                "Square/Square - Cs5",
                "Square/Square - DC",
                "Square/Square - Eml",
                "Square/Square - Jp4",
                "Square/Square - Mg",
                "Square/Square - Smooth",
                "Square/Square - Vintage",
            ]
            case .lfo: return [
                "Basic/Ramp Down",
                "Basic/Ramp Up",
                "Basic/Random Glide",
                "Basic/Random Hold",
                "Basic/Sine",
                "Basic/Square",
                "Basic/Triangle",
                "Complex/Disrupted Cycle",
                "Complex/Noisy Pattern",
                "Complex/Odd Beat 1",
                "Complex/Odd Beat 2",
                "Complex/Pattern 01",
                "Complex/Pattern 02",
                "Complex/Pattern 03",
                "Complex/Pattern 04",
                "Complex/Pattern 05",
                "Complex/Pattern 06",
                "Complex/Pattern 07",
                "Complex/Pattern 08",
                "Complex/Pattern 09",
                "Complex/Ramp Up Twice",
                "Complex/Random Clicks",
                "Complex/Random Cloud",
                "Complex/Random Shapes 1",
                "Complex/Random Shapes 2",
                "Complex/Random Square",
                "Complex/Random Sweeps",
                "Complex/Undulating",
                "Random Patterns/Gate 1",
                "Random Patterns/Random 16 Step 01",
                "Random Patterns/Random 16 Step 02",
                "Random Patterns/Random 16 Step 03",
                "Random Patterns/Random 16 Step 04",
                "Random Patterns/Random 16 Step 05",
                "Random Patterns/Random 16 Step 06",
                "Random Patterns/Random 16 Step 07",
                "Random Patterns/Random 32 Step 01",
                "Random Patterns/Random 32 Step 02",
                "Random Patterns/Random 32 Step 03",
                "Serial-Angular/Saw 2 Serial",
                "Serial-Angular/Saw 4 Serial",
                "Serial-Angular/Saw Square Serial",
                "Serial-Angular/Square 2 Serial",
                "Serial-Angular/Square 3 Ramp Down",
                "Serial-Angular/Square 4 Ramp Down",
                "Serial-Angular/Square 4 Serial",
                "Serial-Angular/Square 5 Ramp Down",
                "Serial-Angular/Square 8 Ramp Down",
                "Serial-Angular/Square 8 Ramp Up",
                "Serial-Angular/Square Odd Time",
                "Serial-Angular/Square Ramp UpDown",
                "Serial-Angular/Square Saw Serial",
                "Serial-Smooth/Pattern 12",
                "Serial-Smooth/Sine 3 Ramp Down",
                "Serial-Smooth/Sine 4 Ramp Down",
                "Serial-Smooth/Sine 5 Ramp Down",
                "Serial-Smooth/Sine 8 Ramp Down",
                "Serial-Smooth/Sine Speed Flux",
                "Serial-Smooth/Sine Tri Serial",
                "Serial-Smooth/Sine on Sine 1",
                "Serial-Smooth/Sine on Sine 2",
                "Serial-Smooth/Tri Ramp Up Down",
                "Ultra High Frequency/UHF Angular",
                "Ultra High Frequency/UHF Sine Buzz",
                "Ultra High Frequency/UHF Sine Clusters",
                "Ultra High Frequency/UHF Sine Flux",
                "Ultra High Frequency/UHF Sine Sweep 1",
                "Ultra High Frequency/UHF Sine Sweep 2",
                "Ultra High Frequency/UHF Sine Sweep 3",
                "Ultra High Frequency/UHF Sine Waves 1",
                "Ultra High Frequency/UHF Sine Waves 2",
                "Ultra High Frequency/UHF Sine Wobbles",
            ]
            case .noise: return [
                "Brown",
                "Carpet",
                "Crinkle",
                "Fan",
                "Fire",
                "Hair",
                "Liquid",
                "Ocean",
                "Pink",
                "Radio",
                "Straw",
                "Vinyl",
                "White",
            ]
            case .window: return [
                "Hann",
                "Needle",
                "Ramp Down",
                "Ramp Up",
                "Rectangle",
                "Trapezoid",
                "Triangle",
                "Tukey",
            ]
            case .formant: return [
                "Band Pass",
                "Comb Brass",
                "Comb Iron",
                "Comb Neg",
                "Comb Pos",
                "Comb Steel",
                "Comb Tin",
                "High Pass",
                "Low Pass",
                "Notch",
                "Off",
                "Parallel BP",
                "Parallel HP",
                "Parallel LP",
                "Parallel Peak",
                "Peak",
                "Vowel1 A",
                "Vowel1 E",
                "Vowel1 I",
                "Vowel1 O",
                "Vowel1 U",
                "Vowel2 A",
                "Vowel2 E",
                "Vowel2 I",
                "Vowel2 O",
                "Vowel2 U",
                "Vowel3 A",
                "Vowel3 E",
                "Vowel3 I",
                "Vowel3 O",
                "Vowel3 U",
            ]
            }
        }

        func path(_ name: String) -> String {
            let suffix: String
            switch self {
            case .spectral: return name
            case .pitch, .pan, .amplitude:
                if name == "Default" { return "" }
                suffix = ".csv"
            case .window, .formant: suffix = ".csv"
            case .noise: suffix = ".wav"
            default: suffix = ".raw"
            }
            return "Alchemy/Libraries/" + rawValue + "/" + name + suffix
        }

        func id(_ name: String) -> String {
            if self == .oscillator && name.hasPrefix("Basic/") { return name.dropFirst(6).lowercased() }
            return name
        }

        var identifiers: [String] { names.map(id) }

        func encode(_ input: Any, id parameter: String) throws -> String {
            guard let value = input as? String, let name = names.first(where: { id($0) == value })
            else { throw Failure.invalidValue(parameter) }
            return path(name)
        }

        // These exact saved values occur in the installed bank. Preserve
        // the previous display names without admitting them for edits.
        func storedLabel(_ text: String) -> String? {
            switch (self, text) {
            case (.amplitude, "Fmt htness"): return "Fmt htness"
            case (.pan, "Alchemy/Libraries/OscillatorPan/Doubles.csv"): return "Doubles.csv"
            case (.oscillator, "Alchemy/Libraries/WaveLfo/Complex/Pattern 06.raw"): return "Pattern 06.raw"
            default: return nil
            }
        }

        func decode(_ text: String) -> String {
            if let name = names.first(where: { path($0) == text }) { return id(name) }
            if let label = storedLabel(text) { return label }
            // A filename alone can impersonate a writable ID and cannot
            // distinguish two directories. Keep private paths out of reports.
            return "unverified_sha256_" + AlchemyLibrary.digest(Data(text.utf8))
        }
    }
}
