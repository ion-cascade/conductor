/// Compare the positions and exact contents of the installed factory patterns.
/// An empty arpeggiator bank still carries a step count. The trailing, hidden
/// sequencer is part of the native file even though it cannot be edited.
struct AlchemyFactorySteps: Equatable {
    private let rows: [String]

    init?(_ lines: [String], sections existing: [AlchemyPatch.Section]? = nil) {
        guard let sections = existing ?? (try? AlchemyPatch.indexedSections(lines)),
              AlchemyPatch.activeSequencers(lines, sections) > 0 else { return nil }
        let arps = sections.filter { $0.kind == "arp" }
        guard arps.count == 1, let arp = arps.first,
              let sources = arp.fields["ArpSourc"], sources.count == 1, let source = sources.first,
              (0...4).contains(where: { lines[source] == "ArpSourc = \($0)" }),
              let starts = arp.fields["arpNumSteps"], starts.count == 80,
              arp.fields["ArpDefault"] == starts.map({ $0 + 1 }) else { return nil }
        var result = [lines[source]]
        for section in sections where section.kind == "arp" || section.kind == "seq" {
            var fields = [String: AlchemyPatch.Field]()
            do {
                try AlchemyPatch.bindSteps(lines, section, into: &fields)
            } catch { return nil }
            if section.kind == "arp" {
                for row in starts {
                    let count = lines[row + 1] == "ArpDefault = 1" ? 2 : 11
                    result += lines[row..<(row + count)]
                }
            } else {
                guard let rows = section.fields["SeqNStep"], rows.count == 1,
                      let row = rows.first else { return nil }
                result += lines[row..<(row + 5)]
            }
        }
        rows = result
    }
}
