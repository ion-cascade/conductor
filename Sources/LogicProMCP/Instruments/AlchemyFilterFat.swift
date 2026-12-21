import Foundation

extension AlchemyPatch {
    struct FilterProfile: Sendable {
        let version: Int
        let fatTypes: [Int]
    }

    var filterFatTypes: [String: [Int]] {
        Dictionary(uniqueKeysWithValues: filterProfiles.map { ($0.key + ".fat", $0.value.fatTypes) })
    }

    // Version 0 and version 1 assign different meanings to the type number.
    // Keep the owning section with each switch, including disabled filters.
    static func filterProfile(_ lines: [String], section: Section, stem: String) throws -> FilterProfile? {
        guard section.fields[stem + "Fat"] != nil else { return nil }
        guard let rows = section.fields[stem + "Ver"], rows.count == 1,
              section.fields[stem + "Type"]?.count == 1 else { throw Failure.unsupportedLayout(stem) }
        switch lines[rows[0]] {
        case stem + "Ver = 0":
            return FilterProfile(version: 0, fatTypes: stem.hasPrefix("S") ? [4, 11, 13, 21] : [4, 13, 21])
        case stem + "Ver = 1": return FilterProfile(version: 1, fatTypes: [2])
        default: return nil
        }
    }

    func checkFilterFat(_ changed: Set<String>) throws {
        guard changed.contains(where: { $0.hasSuffix(".fat") || $0.hasSuffix(".type") }) else { return }
        for (id, types) in filterFatTypes {
            let type = String(id.dropLast(3)) + "type"
            guard changed.contains(id) || changed.contains(type), fields[id]?.text == "1" else { continue }
            guard let value = Int(fields[type]?.text ?? ""), types.contains(value) else {
                throw Failure.unavailable(id)
            }
        }
    }
}
