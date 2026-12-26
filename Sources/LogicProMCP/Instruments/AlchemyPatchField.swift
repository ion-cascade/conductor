import CoreFoundation
import Foundation

extension AlchemyPatch {
    enum Kind: Sendable {
        case curve(count: Int, horizontal: Bool, time: Bool)
        case steps(count: Int, ties: Bool)
        case toggle
        case decimalToggle
        case label(allowEmpty: Bool)
        case tracking
        case midi
        case loopFade
        case groupFade
        case loopPoints(limit: Double)
        case normalized(Int)
        case asset(Asset)
        case index([Int])
        case mode([String])

        var unit: String {
            switch self {
            case .curve(_, _, let time): return time ? "native_time_points" : "normalized_points"
            case .steps(_, let ties): return ties ? "boolean_steps" : "normalized_steps_3dp"
            case .midi: return "midi_0_127"
            case .tracking: return "key_tracking"
            case .label: return "label"
            case .toggle, .decimalToggle: return "bool"
            case .loopPoints: return "loop_seconds"
            case .loopFade, .groupFade: return "seconds_3dp"
            case .normalized: return "normalized"
            case .asset(let type): return type == .oscillator ? "waveform" : type.rawValue
            case .index: return "native_index"
            case .mode: return "native_mode"
            }
        }

        var choices: [Any]? {
            switch self {
            case .asset(let type): return type.identifiers
            case .tracking: return [false, true, "2"]
            case .groupFade: return [0.0, 0.1]
            case .index(let allowed): return allowed
            case .mode(let allowed): return allowed
            default: return nil
            }
        }

        func encode(_ input: Any, id: String) throws -> String {
            switch self {
            case let .curve(count, horizontal, time):
                guard let values = input as? [Any], values.count == count else { throw Failure.invalidValue(id) }
                var previous = 0.0
                return try values.enumerated().map { i, raw in
                    guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID()
                    else { throw Failure.invalidValue(id) }
                    let x = number.doubleValue
                    guard x.isFinite, x >= 0, x <= (time ? 1024 : 1),
                          !horizontal || (x >= previous && (i != 0 || x == 0)),
                          !horizontal || i != count - 1 || (time ? x > 0 : x == 1)
                    else { throw Failure.invalidValue(id) }
                    previous = x
                    let locale = Locale(identifier: "en_US_POSIX")
                    guard Double(String(format: "%.8f", locale: locale, x)) == x else { throw Failure.invalidValue(id) }
                    // Logic serializes its Float32 control at eight places.
                    // Project the exact row before writing. Keep all native
                    // snapshot comparisons byte-exact for these controls.
                    let native = Double(Float(x == 0 ? 0 : x))
                    return String(format: "%.8f", locale: locale, native) + "\t"
                }.joined()
            case let .steps(count, ties):
                guard let values = input as? [Any], values.count == count else { throw Failure.invalidValue(id) }
                return try values.map { value in
                    let kind = ties ? Kind.toggle : .normalized(3)
                    return try kind.encode(value, id: id) + (ties ? "     " : " ")
                }.joined()
            case .label(let allowEmpty):
                // ACP is line based. Accept single-line labels from the
                // installed repertoire, including blank XY captions.
                guard let text = input as? String, allowEmpty || !text.isEmpty,
                      text.utf8.count <= 26, text.first != " ", text.last != " ",
                      text.unicodeScalars.allSatisfy({ scalar in
                          scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar)
                              || " #&'+-./".unicodeScalars.contains(scalar))
                      }) else { throw Failure.invalidValue(id) }
                return text
            case .asset(let type): return try type.encode(input, id: id)
            case .mode(let allowed):
                // Keep the 1.17 string representation so values can round-trip unchanged.
                guard let value = input as? String, allowed.contains(value) else { throw Failure.invalidValue(id) }
                return value
            case .midi: return try Kind.index(Array(0...127)).encode(input, id: id)
            case .tracking:
                if input as? String == "2" { return "2" }
                return try Kind.toggle.encode(input, id: id)
            case .decimalToggle:
                return try Kind.toggle.encode(input, id: id) + ".000"
            case .toggle:
                guard let number = input as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                    throw Failure.invalidValue(id)
                }
                return number.boolValue ? "1" : "0"
            case .loopPoints(let limit):
                guard let pair = input as? [NSNumber], pair.count == 2,
                      pair.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite }),
                      pair[0].doubleValue > 0, pair[0].doubleValue < pair[1].doubleValue,
                      pair[1].doubleValue < limit else { throw Failure.invalidValue(id) }
                // The localized formatter rounds to 15 significant digits on macOS.
                let encoded = pair.map { String(format: "%.16f", locale: nil, $0.doubleValue) }
                guard encoded.compactMap(Double.init) == pair.map(\.doubleValue) else { throw Failure.invalidValue(id) }
                return encoded.joined(separator: "\t")
            case .groupFade:
                let encoded = try Kind.normalized(3).encode(input, id: id)
                guard ["0.000", "0.100"].contains(encoded) else { throw Failure.invalidValue(id) }
                return encoded
            case .loopFade:
                guard let value = input as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                      value.doubleValue.isFinite, value.doubleValue > 0 else { throw Failure.invalidValue(id) }
                let text = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value.doubleValue)
                guard Double(text) == value.doubleValue else { throw Failure.invalidValue(id) }
                return text
            case .normalized(let places):
                guard let number = input as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      number.doubleValue.isFinite, (0...1).contains(number.doubleValue) else {
                    throw Failure.invalidValue(id)
                }
                let value = number.doubleValue == 0 ? 0.0 : number.doubleValue
                let text = String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), places, value)
                guard Double(text) == value else { throw Failure.invalidValue(id) }
                return text
            case .index(let allowed):
                guard let number = input as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let index = Int(exactly: number.doubleValue), allowed.contains(index) else {
                    throw Failure.invalidValue(id)
                }
                return String(index)
            }
        }
    }

    struct Field: Sendable {
        // These installed rows contain two values without a route count.
        // Preserve the exact native spelling. Never accept a truncated route
        // as a scalar or infer which member a knob would change.
        static let pairedRows: Set<String> = [
            "SStrtch = 0.0600 0.0800", "SGrDens = 0.6450 0.5000",
            "SAmp = 0.4050 0.0100", "SPan = 0.5000 0.0100", "SPan = 0.5000 0.0320",
            "F1Drive = 0.0350 0.0750", "F2Cut = 0.9950 0.1550", "Eq3LoBw = 0.1350 0.0033",
        ]
        private(set) var nativePair: [Double]?
        private(set) var pairedSuffix: String?

        // Only expose primary edits for measured layouts. The
        // second value is opaque. Preserve its original spelling on write.
        static func pairedSuffixes(_ lines: [String], _ section: Section) -> [String: String] {
            func row(_ key: String) -> String? {
                guard let positions = section.fields[key], positions.count == 1 else { return nil }
                return lines[positions[0]]
            }
            let expected: [String: String]
            if section.kind == "filters" {
                guard row("F1Ver") == "F1Ver = 0", row("F2Ver") == "F2Ver = 0" else { return [:] }
                let files = lines.filter { $0.hasPrefix("SFile = ") }
                switch (row("F1Type"), row("F2Type")) {
                case ("F1Type = 6", "F2Type = 12"):
                    guard files == [
                        "SFile = LOGIC_CONTENT/Samples/Alchemy Samples/Soundscapes/Single Samples/Aqua Sonic Bath 20.wav",
                        "SFile = ", "SFile = ", "SFile = "
                    ] else { return [:] }
                    expected = ["F1Drive": " 0.0750"]
                case ("F1Type = 4", "F2Type = 4"):
                    let prefix = "SFile = LOGIC_CONTENT/Samples/Alchemy Samples/"
                    guard files == [
                        prefix + "Pads/Analog/80s Digital Synth Open Strings/80s Digital Synth Open Strings C0.wav",
                        prefix + "Pads/Analog/80s Digital Synth Alone/80s Digital Synth Alone C1.wav",
                        prefix + "Pads/Digital/Oceaxe Pad/Oceaxe Pad C1.caf",
                        prefix + "Vocals/Choir/Choir Female Ah ff1/Choir Female Ah ff 1 G#3.caf"
                    ] else { return [:] }
                    expected = ["F2Cut": " 0.1550"]
                default: return [:]
                }
            } else {
                guard section.kind == "source", row("SGrOn") == "SGrOn = 1",
                      let file = row("SFile"), file.hasPrefix("SFile = LOGIC_CONTENT/") else { return [:] }
                switch section.ordinal {
                case 3:
                    expected = ["SAmp": " 0.0100", "SPan": " 0.0100"]
                case 1:
                    switch file {
                    case "SFile = LOGIC_CONTENT/Samples/Alchemy Samples/Pads/Digital/FM Voice Breathy/FM Voice Breathy C2.wav":
                        // Logic resets the legacy spectral volume flag when reloading
                        // this layout. Only offer a write on the measured nonlegacy copy.
                        guard AlchemyFactoryCompatibility(lines)?.report["LegSpVol"] == ["0"] else { return [:] }
                        expected = ["SPan": " 0.0320"]
                    case "SFile = LOGIC_CONTENT/Samples/Alchemy Samples/Sound Effects/Synth/Walk On Water.caf":
                        expected = ["SGrDens": " 0.5000"]
                    case "SFile = LOGIC_CONTENT/Samples/Alchemy Samples/Soundscapes/Single Samples/Phone 002 B2.wav":
                        expected = ["SStrtch": " 0.0800"]
                    default: return [:]
                    }
                default: return [:]
                }
            }
            for (key, suffix) in expected {
                guard let line = row(key), line.hasPrefix(key + " = "),
                      let token = line.dropFirst(key.count + 3).split(separator: " ").first,
                      let number = Double(token),
                      let encoded = try? Kind.normalized(4).encode(number, id: key),
                      line == key + " = " + encoded + suffix else { return [:] }
            }
            return expected
        }
        let key: String
        let kind: Kind
        let range: Range<Int>
        let modulatable: Bool
        var text: String
        var offset: String?
        var routes: [Route]

        var decoded: Any {
            switch kind {
            case .loopPoints, .curve: return text.split(separator: "\t").compactMap { Double($0) }
            case .steps(_, let ties):
                let entries = text.split(separator: " ")
                if ties { return entries.map { $0 == "1" } }
                return entries.compactMap { Double($0) }
            case .tracking:
                if text == "2" { return "2" }
                return text == "1"
            case .decimalToggle: return text == "1.000"
            case .toggle: return text == "1"
            case .loopFade, .groupFade, .normalized: if let number = Double(text) { return number }
            case .index, .midi: if let number = Int(text) { return number }
            case .asset(let type): return type.decode(text)
            case .mode, .label: return text
            }
            return NSNull()
        }

        var rendered: [String] {
            if case .curve = kind { return [text] }
            if case .steps = kind { return [key + text] }
            var row = "\(key) = \(text)"
            if let pairedSuffix { return [row + pairedSuffix] }
            if !routes.isEmpty { row += " \(offset ?? "0.0000") \(routes.count)" }
            return [row] + routes.flatMap { $0.rendered(indent: "  ") }
        }

        init(_ lines: [String], index: Int, key: String, kind: Kind, modulatable: Bool, fixedSuffix: String? = nil) throws {
            let value = String(lines[index].dropFirst(key.count + 3))
            var next = index + 1
            self.key = key
            self.kind = kind
            if case .normalized(4) = kind, modulatable, Self.pairedRows.contains(lines[index]) || fixedSuffix != nil,
               lines[index].hasPrefix(key + " = ") {
                nativePair = value.split(separator: " ").compactMap { Double($0) }
            }
            self.modulatable = modulatable && nativePair == nil
            self.routes = []
            self.offset = nil
            self.text = value
            if let fixedSuffix {
                guard nativePair?.count == 2, value.hasSuffix(fixedSuffix) else { throw Failure.unsupportedLayout(key) }
                self.pairedSuffix = fixedSuffix
                self.text = String(value.dropLast(fixedSuffix.count))
            }
            switch kind {
            case .loopPoints:
                let points = lines[index].split(separator: "\t")
                guard points.count == 4 else { throw Failure.unsupportedLayout(key) }
                self.text = points[1...2].joined(separator: "\t")
            case .curve(let count, let horizontal, _):
                self.text = lines[index]
                let points = text.split(separator: "\t", omittingEmptySubsequences: false)
                guard points.count == count + 1, points.last == "" else { throw Failure.unsupportedLayout(key) }
                // Native axes may be offset, coincident or extend beyond one.
                // Preserve them verbatim while enforcing forward order.
                var previous = 0.0
                for token in points.dropLast() {
                    guard let point = Double(token), point.isFinite, !horizontal || point >= previous else {
                        throw Failure.unsupportedLayout(key)
                    }
                    previous = point
                }
            case let .steps(count, ties):
                self.text = String(lines[index].dropFirst(key.count))
                let values = text.split(separator: " ")
                guard (1...128).contains(count), values.count == count, values.allSatisfy({ token in
                    if ties { return token == "0" || token == "1" }
                    guard let number = Double(token) else { return false }
                    return (0...1).contains(number)
                }) else { throw Failure.unsupportedLayout(key) }
            case .midi:
                guard let midi = Int(value), (0...127).contains(midi) else { throw Failure.unsupportedLayout(key) }
            case .tracking:
                guard ["0", "1", "2"].contains(value) else { throw Failure.unsupportedLayout(key) }
            case .decimalToggle:
                guard value == "0.000" || value == "1.000" else { throw Failure.unsupportedLayout(key) }
            case .toggle:
                guard value == "0" || value == "1" else { throw Failure.unsupportedLayout(key) }
            case .index:
                guard Int(value) != nil else { throw Failure.unsupportedLayout(key) }
            case .label:
                // Preserve existing project labels verbatim on unrelated edits.
                break
            case .asset(let asset):
                guard asset.acceptsEmpty || !value.isEmpty else { throw Failure.unsupportedLayout(key) }
            case .loopFade, .groupFade:
                guard let seconds = Double(value), seconds.isFinite, seconds >= 0 else {
                    throw Failure.unsupportedLayout(key)
                }
            case .normalized:
                if nativePair != nil { break }
                let components = try Route.scalar(value, key: key)
                self.text = components.text
                self.offset = components.offset
                self.routes = try Route.read(lines, at: &next, count: components.count, level: 1)
            case .mode(let allowed):
                guard allowed.contains(value) else { throw Failure.unsupportedLayout(key) }
            }
            if next < lines.count, lines[next].hasPrefix("  "), !lines[next].allSatisfy(\.isWhitespace) {
                throw Failure.unsupportedLayout(key)
            }
            self.range = index..<next
        }
    }
}
