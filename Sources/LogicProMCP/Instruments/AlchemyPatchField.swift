import CoreFoundation
import Foundation

extension AlchemyPatch {
    enum Kind: Sendable {
        case toggle
        case normalized(Int)
        case oscillator
        case index([Int])
        case readOnly

        static let waves = ["saw": "Saw", "square": "Square", "sine": "Sine", "triangle": "Triangle"]
        static let waveRoot = "Alchemy/Libraries/WaveOsc/Basic/"

        var unit: String {
            switch self {
            case .toggle: return "bool"
            case .normalized: return "normalized"
            case .oscillator: return "waveform"
            case .index: return "native_index"
            case .readOnly: return "read_only"
            }
        }

        var choices: [Any]? {
            switch self {
            case .oscillator: return Self.waves.keys.sorted()
            case .index(let allowed): return allowed
            default: return nil
            }
        }

        func encode(_ input: Any, id: String) throws -> String {
            switch self {
            case .oscillator:
                guard let name = input as? String, let wave = Self.waves[name] else {
                    throw Failure.invalidValue(id)
                }
                return Self.waveRoot + wave + ".raw"
            case .readOnly:
                throw Failure.unavailable(id)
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
            case .toggle: return text == "1"
            case .normalized: if let number = Double(text) { return number }
            case .index: if let number = Int(text) { return number }
            case .oscillator:
                if let match = Kind.waves.first(where: { Kind.waveRoot + $0.value + ".raw" == text }) {
                    return match.key
                }
                return (text as NSString).lastPathComponent
            case .readOnly: return text
            }
            return NSNull()
        }

        var rendered: [String] {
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
            case .readOnly: break
            }
            if next < lines.count, lines[next].hasPrefix("  "), !lines[next].allSatisfy(\.isWhitespace) {
                throw Failure.unsupportedLayout(key)
            }
            self.range = index..<next
        }
    }
}
