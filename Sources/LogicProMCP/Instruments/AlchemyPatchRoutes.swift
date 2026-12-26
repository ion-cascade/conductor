import CoreFoundation
import Foundation

extension AlchemyPatch {
    struct Modulator: Equatable, Sendable {
        let type: Int
        let index: Int

        var rawName: String { "native.\(type).\(index)" }

        var name: String {
            switch type {
            case 1: return "lfo.\(index + 1)"
            case 2: return "envelope.\(index + 1)"
            case 3 where (0..<16).contains(index): return "mseg.\(index + 1)"
            case 4 where (0..<16).contains(index): return "sequencer.\(index + 1)"
            case 7 where (0..<16).contains(index): return "envelope_follower.\(index + 1)"
            case 6 where index < 8: return "macro.\(index + 1)"
            default: return rawName
            }
        }
    }

    /// A modulated parameter has a base value, offset, count, and ordered
    /// groups. A Depth row can itself be modulated. Never flatten, reorder,
    /// or reassign those children when editing a parent.
    struct Route: Sendable {
        let source: Modulator
        let map: Int
        var depth: String
        let offset: String?
        var children: [Route]

        static func scalar(_ value: String, key: String) throws -> (text: String, offset: String?, count: Int) {
            let tokens = value.components(separatedBy: " ")
            guard tokens.count == 1 || tokens.count == 3,
                  let text = tokens.first, let number = Double(text), (0...1).contains(number) else {
                throw Failure.unsupportedLayout(key)
            }
            if tokens.count == 1 { return (text, nil, 0) }
            guard let offset = Double(tokens[1]), offset.isFinite,
                  let count = Int(tokens[2]), (1...64).contains(count) else {
                throw Failure.unsupportedLayout(key)
            }
            return (text, tokens[1], count)
        }

        static func read(_ lines: [String], at next: inout Int, count: Int, level: Int) throws -> [Self] {
            guard count > 0 else { return [] }
            guard level <= 8 else { throw Failure.unsupportedLayout("route_depth") }
            let indent = String(repeating: "  ", count: level)
            func readValue(_ key: String, at line: Int) throws -> String {
                let prefix = "\(indent)\(key) = "
                guard lines.indices.contains(line), lines[line].hasPrefix(prefix) else {
                    throw Failure.unsupportedLayout(key)
                }
                return String(lines[line].dropFirst(prefix.count))
            }
            func readIndex(_ key: String, at line: Int) throws -> Int {
                let text = try readValue(key, at: line)
                guard let number = Int(text), (0...65535).contains(number), String(number) == text else {
                    throw Failure.unsupportedLayout(key)
                }
                return number
            }
            var routes: [Self] = []
            for _ in 0..<count {
                let type = try readIndex("Type", at: next)
                let index = try readIndex("Id", at: next + 1)
                let map = try readIndex("ModMap", at: next + 2)
                let value = try scalar(readValue("Depth", at: next + 3), key: "Depth")
                next += 4
                let nested = try read(lines, at: &next, count: value.count, level: level + 1)
                routes.append(Self(source: Modulator(type: type, index: index), map: map,
                                   depth: value.text, offset: value.offset, children: nested))
            }
            return routes
        }

        /// These raw sources occur in native depth paths but have no verified
        /// creation semantics. Match only an existing row. Do not infer a
        /// missing LFO, envelope or other module from its numeric ID.
        func matchesDepthSource(_ name: String, sources: [String: Modulator], destination: String) -> Bool {
            if let bound = sources[name] { return source == bound }
            guard name == source.rawName else { return false }
            switch source.type {
            case 5: return [1, 3, 6, 7, 12, 13, 14, 16].contains(source.index)
            case 8: return destination.hasPrefix("arp.") && (0...6).contains(source.index)
            default: return false
            }
        }

        /// One-based occurrence among siblings with the same source. The
        /// snapshot binds native order. Never infer a parent from its children.
        static func setDepth(_ value: String, in routes: inout [Route], path: ArraySlice<String>,
                             destination: String, sources: [String: Modulator],
                             occurrences: ArraySlice<Int>? = nil, repeated: Bool = false) throws {
            guard let name = path.first else { throw Failure.invalidValue("via") }
            let matches = routes.indices.filter {
                routes[$0].matchesDepthSource(name, sources: sources, destination: destination)
            }
            let ordinal = occurrences?.first ?? 1
            guard (occurrences != nil || matches.count == 1), matches.indices.contains(ordinal - 1)
            else { throw Failure.routeConflict(destination) }
            let index = matches[ordinal - 1]
            let hasRepeat = repeated || matches.count > 1
            if path.count == 1 {
                // Reject a stale selector if every name is now unique.
                guard occurrences == nil || hasRepeat else { throw Failure.routeConflict(destination) }
                routes[index].depth = value
            } else {
                try setDepth(value, in: &routes[index].children, path: path.dropFirst(),
                             destination: destination, sources: sources,
                             occurrences: occurrences?.dropFirst(), repeated: hasRepeat)
            }
        }

        static func occurrences(_ input: Any, count: Int) throws -> [Int] {
            guard let numbers = input as? [NSNumber], numbers.count == count else {
                throw Failure.invalidValue("occurrences")
            }
            return try numbers.map { number in
                guard CFGetTypeID(number) != CFBooleanGetTypeID(), (1...64).contains(number.intValue),
                      number.doubleValue == Double(number.intValue) else {
                    throw Failure.invalidValue("occurrences")
                }
                return number.intValue
            }
        }

        func rendered(indent: String) -> [String] {
            var amount = depth
            if let offset { amount += " \(offset) \(children.count)" }
            let rows = ["Type = \(source.type)", "Id = \(source.index)", "ModMap = \(map)", "Depth = \(amount)"]
            return rows.map { indent + $0 } + children.flatMap { $0.rendered(indent: indent + "  ") }
        }

        func report(destination: String, sources: [String: Modulator]) -> [String: Any] {
            // A preset can retain a route to a missing module. Keep the native
            // identity visible without inventing a named control or enabling it.
            let unbound = sources[source.name] != source
            var result: [String: Any] = [
                "source": unbound ? source.rawName : source.name, "destination": destination,
                "mod_map": map, "depth_unit": "normalized",
            ]
            result["depth"] = Double(depth)
            if !children.isEmpty {
                result["depth_routes"] = children.map { $0.report(destination: "depth", sources: sources) }
            }
            return result
        }
    }

    var availableSources: [String: Modulator] {
        var result: [String: Modulator] = [:]
        for section in sections where section.kind == "lfo" || section.kind == "ahdsr" {
            let source = Modulator(type: section.kind == "lfo" ? 1 : 2, index: section.ordinal - 1)
            result[source.name] = source
        }
        let banks = sections.filter { $0.kind == "modulators" }
        let envelopes = sections.filter { $0.kind == "mseg" }
        if banks.count == 1, (1...16).contains(envelopes.count),
           let counts = banks[0].fields["MsgNum"], counts.count == 1,
           lines[counts[0]] == "MsgNum = \(envelopes.count)",
           counts[0] < envelopes[0].range.lowerBound,
           zip(envelopes, envelopes.dropFirst()).allSatisfy({ $0.range.upperBound == $1.range.lowerBound - 1 }) {
            for item in envelopes where fields["mseg.\(item.ordinal).levels"] != nil {
                let source = Modulator(type: 3, index: item.ordinal - 1)
                result[source.name] = source
            }
        }
        for index in 0..<Self.activeSequencers(lines, sections)
            where fields["sequencer.\(index + 1).steps.values"] != nil {
            let source = Modulator(type: 4, index: index)
            result[source.name] = source
        }
        for id in Self.followerIDs where fields["envelope_follower.\(id).gain"] != nil {
            result["envelope_follower.\(id)"] = Modulator(type: 7, index: id - 1)
        }
        for index in 0..<8 where fields["performance.macro.\(index + 1)"] != nil {
            let source = Modulator(type: 6, index: index)
            result[source.name] = source
        }
        // Only expose exact native source IDs confirmed by route round trips.
        // A raw route elsewhere in a patch is not permission to create it.
        for index in [0, 5, 11] {
            let source = Modulator(type: 5, index: index)
            result[source.rawName] = source
        }
        // MIDI CC1 drove these native IDs in isolation. Preserve their raw
        // names until the corresponding panel controls are independently proved.
        if fields["performance.mod_wheel_target"] != nil {
            for index in 8...15 {
                let source = Modulator(type: 6, index: index)
                result[source.rawName] = source
            }
        }
        return result
    }

    func applyRoutes(_ input: Any, to edits: inout [String: Field]) throws {
        guard let changes = input as? [[String: Any]], (1...32).contains(changes.count) else {
            throw Failure.invalidValue("routes")
        }
        let sources = availableSources
        var seen = Set<String>()
        for change in changes {
            guard let action = change["action"] as? String, ["add", "set", "remove"].contains(action),
                  let sourceName = change["source"] as? String,
                  let destination = change["destination"] as? String,
                  var field = edits[destination] ?? fields[destination] else {
                throw Failure.invalidValue("routes")
            }
            // A saved route on a destination that cannot accept new routes
            // still owns an independent depth. Resolve the exact existing
            // path for both parent and child edits. Never allow tree changes.
            if !field.modulatable {
                guard action == "set", !field.routes.isEmpty else { throw Failure.invalidValue("routes") }
            }
            if !field.modulatable || change["via"] != nil || change["occurrences"] != nil {
                var keys: Set<String> = ["action", "destination", "source", "depth"]
                var path: [String] = []
                if let via = change["via"] {
                    guard let parents = via as? [String], (1...7).contains(parents.count)
                    else { throw Failure.invalidValue("via") }
                    keys.insert("via")
                    path = parents
                }
                path.append(sourceName)
                var identity = path.joined(separator: "/") + "|" + destination
                var occurrences: [Int]?
                if let input = change["occurrences"] {
                    keys.insert("occurrences")
                    let ordinals = try Route.occurrences(input, count: path.count)
                    identity += "|" + ordinals.map { String($0) }.joined(separator: "/")
                    occurrences = ordinals
                }
                guard action == "set", Set(change.keys) == keys, let inputDepth = change["depth"]
                else { throw Failure.invalidValue("routes") }
                guard seen.insert(identity).inserted else { throw Failure.routeConflict(destination) }
                let depth = try Kind.normalized(4).encode(inputDepth, id: "depth")
                try Route.setDepth(depth, in: &field.routes, path: path[...], destination: destination,
                                   sources: sources, occurrences: occurrences.map { $0[...] })
                edits[destination] = field
                continue
            }
            guard Set(change.keys) == (action == "remove"
                      ? ["action", "source", "destination"] : ["action", "source", "destination", "depth"]) else {
                throw Failure.invalidValue("routes")
            }
            // A native type with no verified creation semantics may still
            // have a measured depth. Resolve only on the bound destination.
            // Never synthesize a modulator from client-supplied integers.
            let source: Modulator
            if let known = sources[sourceName] {
                source = known
            } else if action == "set", sourceName.hasPrefix("native."),
                      let existing = field.routes.first(where: {
                          $0.source.name == sourceName ||
                          ([3, 4].contains($0.source.type) && $0.source.rawName == sourceName)
                      }) {
                source = existing.source
            } else {
                throw Failure.invalidValue("routes")
            }
            guard seen.insert(source.rawName + "|" + destination).inserted else {
                throw Failure.routeConflict(destination)
            }
            let matches = field.routes.indices.filter { field.routes[$0].source == source }
            switch action {
            case "remove":
                guard matches.count == 1, let i = matches.first,
                      field.routes[i].children.isEmpty,
                      field.routes.count > 1 || field.offset.flatMap({ Double($0) }) == 0 else {
                    throw Failure.routeConflict(destination)
                }
                field.routes.remove(at: i)
            case "add", "set":
                guard let inputDepth = change["depth"] else { throw Failure.invalidValue("depth") }
                let depth = try Kind.normalized(4).encode(inputDepth, id: "depth")
                if action == "add" {
                    guard matches.isEmpty, field.routes.count < 6 else { throw Failure.routeConflict(destination) }
                    field.routes.append(Route(source: source, map: 0, depth: depth, offset: nil, children: []))
                } else {
                    guard matches.count == 1, let i = matches.first else { throw Failure.routeConflict(destination) }
                    field.routes[i].depth = depth
                }
            default:
                throw Failure.invalidValue("action")
            }
            edits[destination] = field
        }
    }
}
