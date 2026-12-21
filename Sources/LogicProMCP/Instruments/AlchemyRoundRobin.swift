import Foundation

extension AlchemyPatch {
    /// The result is indexed by note order. The native rows are indexed
    /// by group instead, so a three-way rotation needs an inverse mapping.
    var roundRobinOrders: [String: [Int]] {
        var result = [String: [Int]]()
        for source in Self.sourceIDs {
            if let map = sampleGroups(source) { result[source] = map.order }
        }
        return result
    }

    func settingRoundRobin(_ input: Any) throws -> Self {
        let id = "round_robin"
        guard let args = input as? [String: Any], args.count == 2,
              let source = args["source"] as? String, let order = args["order"] as? [Any],
              let map = sampleGroups(source), map.groups >= 2,
              order.isEmpty || order.count == map.groups else { throw Failure.invalidValue(id) }
        let numbers = Array(1...map.groups)
        let sequence = try order.map { try Kind.index(numbers).encode($0, id: id) }
        guard Set(sequence).count == order.count else { throw Failure.invalidValue(id) }
        try validateSampleGroups(source)
        var rows = lines
        for n in numbers.reversed() {
            let base = map.countRow + (n - 1) * map.width
            guard lines[base + 2] == "GpTrig = 1" else { throw Failure.unavailable(id) }
            if !map.order.isEmpty { rows.remove(at: base + 8) }
            if let position = sequence.firstIndex(of: String(n)) {
                rows[base + 6] = "StType = 1"
                rows.insert("StRRPos = \(position + 1)", at: base + 8)
            } else {
                rows[base + 6] = "StType = 0"
            }
        }
        let result = try Self(data: Data(rows.joined(separator: newline).utf8))
        try result.validateSampleGroups(source)
        guard result.sampleGroups(source)?.order.map(String.init) == sequence else {
            throw Failure.unsupportedLayout(id)
        }
        return result
    }
}
