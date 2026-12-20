import Foundation

extension AlchemyPatch {
    /// Loading an ACP directly re-quantizes both analyses. Reconstruct only a
    /// plain A import whose *entire* predecessor matches Initialize Setting.
    /// Existing edits, other zones and unrecognized fields are never discarded.
    func combinedRecipe(library: AlchemyLibrary, project: URL?) throws -> AlchemyLibrary.Sample? {
        guard hasAnalysis, let synth = sections.first(where: { $0.kind == "source" }),
              synth.fields["SAdOn"]?.contains(where: { lines[$0] == "SAdOn = 1" }) == true,
              synth.fields["SSpOn"]?.contains(where: { lines[$0] == "SSpOn = 1" }) == true,
              let path = samplePaths.first, !path.isEmpty else { return nil }
        let sample = try library.sample(path: path)
        let baseline = try combinedPredecessor()
        guard baseline.isInitialized,
              verifiesAdditiveImport(from: baseline, source: "a", sample: sample, project: project, combined: true)
        else { throw Failure.unsupportedLayout("combined_recipe") }
        return sample
    }

    func combinedPredecessor() throws -> Self {
        guard let i = sections.firstIndex(where: { $0.kind == "source" }),
              sections.indices.contains(i + 1), sections[i + 1].kind == "zone",
              samplePaths.count == 2 else { throw Failure.unsupportedLayout("combined_zone") }
        var rows = lines
        func position(_ section: Section, _ key: String) throws -> Int {
            guard let positions = section.fields[key], positions.count == 1, let index = positions.first
            else { throw Failure.unsupportedLayout(key) }
            return index
        }
        let defaults = [
            "SStereo": "1", "SFile": "", "SAdOn": "0", "SAdMode": "0", "SAdEfT1": "2",
            "SVAOn": "1", "SSpOn": "0", "SSpMode": "0", "SAdPVar": "0.0000",
            "SAdEP1": "1.0000", "SAdEP2": "0.0000", "SFmtAOn": "0", "GpName": "Group"
        ]
        for (key, value) in defaults {
            rows[try position(sections[i], key)] = key + " = " + value
        }
        let zone = sections[i + 1]
        for (key, value) in ["ZnFile": "", "ZnKey": "60", "ZnTunFin": "0.500", "ZnLoopMd": "1"] {
            rows[try position(zone, key)] = key + " = " + value
        }
        for key in ["ZnWarpMk", "ZnSlceMk"] {
            let index = try position(zone, key) + 1
            guard zone.range.contains(index) else { throw Failure.unsupportedLayout(key) }
            rows[index] = "0.0000000000000000\t1.0000000000000000\t1.4923076629638672\t1.5000000000000000\t"
        }
        return try Self(data: Data(rows.joined(separator: newline).utf8))
    }
}
