import CoreFoundation
import Foundation

extension AlchemyPatch {
    enum Kind: Sendable {
        case steps(count: Int, ties: Bool)
        case toggle
        case tracking
        case midi
        case normalized(Int)
        case oscillator
        case index([Int])
        case mode([String])

        static let waves = ["saw": "Saw", "square": "Square", "sine": "Sine", "triangle": "Triangle"]
        static let waveRoot = "Alchemy/Libraries/WaveOsc/Basic/"

        var unit: String {
            switch self {
            case .steps(_, let ties): return ties ? "boolean_steps" : "normalized_steps_3dp"
            case .midi: return "midi_0_127"
            case .tracking: return "key_tracking"
            case .toggle: return "bool"
            case .normalized: return "normalized"
            case .oscillator: return "waveform"
            case .index: return "native_index"
            case .mode: return "native_mode"
            }
        }

        var choices: [Any]? {
            switch self {
            case .oscillator: return Self.waves.keys.sorted()
            case .tracking: return [false, true, "2"]
            case .index(let allowed): return allowed
            case .mode(let allowed): return allowed
            default: return nil
            }
        }

        func encode(_ input: Any, id: String) throws -> String {
            switch self {
            case let .steps(count, ties):
                guard let values = input as? [Any], values.count == count else { throw Failure.invalidValue(id) }
                return try values.map { value in
                    let kind = ties ? Kind.toggle : .normalized(3)
                    return try kind.encode(value, id: id) + (ties ? "     " : " ")
                }.joined()
            case .oscillator:
                guard let name = input as? String, let wave = Self.waves[name] else {
                    throw Failure.invalidValue(id)
                }
                return Self.waveRoot + wave + ".raw"
            case .mode(let allowed):
                // Keep the 1.17 string representation so values can round-trip unchanged.
                guard let value = input as? String, allowed.contains(value) else { throw Failure.invalidValue(id) }
                return value
            case .midi: return try Kind.index(Array(0...127)).encode(input, id: id)
            case .tracking:
                if input as? String == "2" { return "2" }
                return try Kind.toggle.encode(input, id: id)
            case .toggle:
                guard let number = input as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
                    throw Failure.invalidValue(id)
                }
                return number.boolValue ? "1" : "0"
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
        let key: String
        let kind: Kind
        let range: Range<Int>
        let modulatable: Bool
        var text: String
        var offset: String?
        var routes: [Route]

        var decoded: Any {
            switch kind {
            case .steps(_, let ties):
                let entries = text.split(separator: " ")
                if ties { return entries.map { $0 == "1" } }
                return entries.compactMap { Double($0) }
            case .tracking:
                if text == "2" { return "2" }
                return text == "1"
            case .toggle: return text == "1"
            case .normalized: if let number = Double(text) { return number }
            case .index, .midi: if let number = Int(text) { return number }
            case .oscillator:
                if let match = Kind.waves.first(where: { Kind.waveRoot + $0.value + ".raw" == text }) {
                    return match.key
                }
                return (text as NSString).lastPathComponent
            case .mode: return text
            }
            return NSNull()
        }

        var rendered: [String] {
            if case .steps = kind { return [key + text] }
            var row = "\(key) = \(text)"
            if !routes.isEmpty { row += " \(offset ?? "0.0000") \(routes.count)" }
            return [row] + routes.flatMap { $0.rendered(indent: "  ") }
        }

        init(_ lines: [String], index: Int, key: String, kind: Kind, modulatable: Bool) throws {
            let value = String(lines[index].dropFirst(key.count + 3))
            var next = index + 1
            self.key = key
            self.kind = kind
            self.modulatable = modulatable
            self.routes = []
            self.offset = nil
            self.text = value
            switch kind {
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
            case .toggle:
                guard value == "0" || value == "1" else { throw Failure.unsupportedLayout(key) }
            case .index:
                guard Int(value) != nil else { throw Failure.unsupportedLayout(key) }
            case .oscillator:
                guard !value.isEmpty else { throw Failure.unsupportedLayout(key) }
            case .normalized:
                let components = try Route.scalar(value, key: key)
                self.text = components.text
                self.offset = components.offset
                self.routes = try Route.read(lines, at: &next, count: components.count, level: 1)
            case .mode:
                guard let number = Int(value), number >= 0, String(number) == value else {
                    throw Failure.unsupportedLayout(key)
                }
            }
            if next < lines.count, lines[next].hasPrefix("  "), !lines[next].allSatisfy(\.isWhitespace) {
                throw Failure.unsupportedLayout(key)
            }
            self.range = index..<next
        }
    }
}
