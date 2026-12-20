import Foundation
import Testing
@testable import LogicProMCP

private func additivePlan(source: String = "a",
                          editor: CGRect = CGRect(x: 922, y: 275, width: 1154, height: 884),
                          screens: [CGRect] = [CGRect(x: 0, y: 40, width: 2560, height: 1620)]) -> AlchemyAdditiveDrag? {
    AlchemyAdditiveDrag(source: source, editor: editor, primaryTop: 1692, screens: screens)
}

@Test func alchemyAdditiveDragUsesExactAdvancedSourceQuadrants() throws {
    for (source, x, y) in [("a", 1107, 476), ("b", 1337, 476), ("c", 1107, 578), ("d", 1337, 578)] {
        let plan = try #require(additivePlan(source: source))
        #expect(plan.start == CGPoint(x: 817, y: 466))
        #expect(plan.destination == CGPoint(x: x, y: y))
        #expect(plan.panelFrame == CGRect(x: 801, y: 1210, width: 32, height: 32))
    }
    for invalid in ["A", "e", "", "ab", "a "] {
        #expect(additivePlan(source: invalid) == nil)
    }
}

@Test func alchemyAdditiveDragRefusesUnmatchedDimensionsClippingAndSplitDisplays() {
    #expect(additivePlan(editor: CGRect(x: 200, y: 100, width: 1153, height: 884)) == nil)
    #expect(additivePlan(editor: CGRect(x: 200, y: 100, width: 1154, height: 885)) == nil)
    let right = additivePlan(editor: CGRect(x: 120, y: 100, width: 1154, height: 884))
    #expect(right?.start.x == 1379)
    #expect(right?.destination.x == 305)
    #expect(additivePlan(editor: CGRect(x: 200, y: 30, width: 1154, height: 884)) == nil)
    #expect(additivePlan(editor: CGRect(x: 200, y: 800, width: 1154, height: 884)) == nil)
    #expect(additivePlan(screens: []) == nil)
    // The old left-hand origin is on a separate display. Choose the
    // right-hand side on the editor display. A split editor still fails.
    let adjacent = [CGRect(x: 0, y: 0, width: 900, height: 1692),
                    CGRect(x: 900, y: 0, width: 1700, height: 1692)]
    #expect(additivePlan(screens: adjacent)?.start.x == 2181)
    #expect(additivePlan(editor: CGRect(x: 850, y: 275, width: 1154, height: 884), screens: adjacent) == nil)
}

@Test func alchemyAdditiveDragRejectsPointerTakeover() throws {
    let point = try #require(additivePlan()).destination
    #expect(AlchemyAdditiveDrag.matchesPointer(point, expected: point))
    #expect(AlchemyAdditiveDrag.matchesPointer(CGPoint(x: 1106.8, y: 476.1), expected: point))
    #expect(!AlchemyAdditiveDrag.matchesPointer(nil, expected: point))
    #expect(!AlchemyAdditiveDrag.matchesPointer(CGPoint(x: 1107, y: 478), expected: point))
    #expect(!AlchemyAdditiveDrag.matchesPointer(CGPoint(x: 1105, y: 476), expected: point))
}

@MainActor @Test(arguments: ["cancelled", "moved", "target_lost", "deadline", "success"])
func alchemyAdditiveDragOnlySubmitsImmediatelyBeforeAuthorizedRelease(outcome: String) throws {
    let plan = try #require(additivePlan())
    var events = [String]()
    do {
        try plan.drop(active: outcome != "cancelled",
                      expected: outcome == "moved" ? plan.start : plan.destination,
                      permitted: { events.append("check"); return outcome != "target_lost" },
                      claim: { events.append("claim"); return outcome != "deadline" },
                      submitting: { events.append("submit") },
                      release: { events.append("release") })
        #expect(outcome == "success")
    } catch AlchemyNative.Failure.unavailable(let reason) {
        #expect(outcome != "success")
        #expect(reason == "additive_drop_context")
    }
    switch outcome {
    case "cancelled", "moved": #expect(events.isEmpty)
    case "target_lost": #expect(events == ["check"])
    case "deadline": #expect(events == ["check", "claim"])
    default: #expect(events == ["check", "claim", "submit", "release"])
    }
}

@Test func alchemyAdditiveDragInvalidatesReplacedAndLinkedFiles() throws {
    let fm = FileManager.default
    let root = try #require(realpath(fm.temporaryDirectory.path, nil))
    defer { free(root) }
    let folder = URL(fileURLWithPath: String(cString: root)).appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("source.wav")
    let other = folder.appendingPathComponent("other.wav")
    let bytes = Data("fixture".utf8)
    try bytes.write(to: url)
    let before = try #require(AlchemyAdditiveDrag.revision(of: url))
    try bytes.write(to: url, options: .atomic)
    #expect(AlchemyAdditiveDrag.revision(of: url) != before)
    try fm.linkItem(at: url, to: other)
    #expect(AlchemyAdditiveDrag.revision(of: url) == nil)
    try fm.removeItem(at: url)
    try fm.createSymbolicLink(at: url, withDestinationURL: other)
    #expect(AlchemyAdditiveDrag.revision(of: url) == nil)
}

@Test func alchemyAdditiveInterruptionCoversEarlyDropAndUnknownRetirement() {
    let early = AlchemyAdditiveDrag.interruption(started: true, active: false, delivered: true)
    #expect(early.uncertain && !early.unresolved)
    let cancelled = AlchemyAdditiveDrag.interruption(started: true, active: false, delivered: false)
    #expect(!cancelled.uncertain && !cancelled.unresolved)
    let outstanding = AlchemyAdditiveDrag.interruption(started: true, active: true, delivered: nil)
    #expect(outstanding.uncertain && outstanding.unresolved)
    let missing = AlchemyAdditiveDrag.interruption(started: true, active: false, delivered: nil)
    #expect(missing.uncertain && missing.unresolved)
}

@Test func alchemyZoomFollowsTheFixedToolbarAndMeasuredCanvas() throws {
    let screen = CGRect(x: 3008, y: 0, width: 3008, height: 1692)
    for (zoom, width, height) in [(50, 579, 514), (75, 867, 699), (100, 1154, 884), (125, 1442, 1069)] {
        let editor = CGRect(x: 3010, y: 40, width: width, height: height)
        let plan = try #require(AlchemyAdditiveDrag(source: "d", editor: editor, primaryTop: 1692,
                                                    screens: [screen], zoom: zoom))
        #expect(editor.contains(plan.destination))
        #expect(plan.start.x > editor.maxX)
        #expect(screen.contains(plan.panelFrame))
        #expect(AlchemyAdditiveDrag(source: "d", editor: editor, primaryTop: 1692,
                                    screens: [screen], zoom: zoom + 25) == nil)
    }
}
