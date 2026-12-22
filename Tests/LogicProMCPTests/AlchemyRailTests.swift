@preconcurrency import ApplicationServices
import Testing
@testable import LogicProMCP

struct AlchemyRailTests {
    @Test(arguments: ["same", "reordered", "replaced", "duplicate", "detached", "wrongParent", "wrongRole"])
    func primaryRailRequiresTheSameUniquePathAndFreshRows(scenario: String) throws {
        let b = FakeAXRuntimeBuilder()
        func node(_ id: Int, _ role: String, _ description: String = "") -> AXUIElement {
            let element = b.element(id)
            b.setRole(element, role)
            b.setAttribute(element, kAXDescriptionAttribute as String, description)
            return element
        }
        let window = node(925000, kAXWindowRole as String, "Project")
        let tracks = node(925001, kAXGroupRole as String, "Tracks")
        let inner = node(925002, kAXGroupRole as String, "Tracks")
        let split = node(925003, kAXSplitGroupRole as String)
        let second = node(925004, kAXSplitGroupRole as String)
        let scroll = node(925005, kAXScrollAreaRole as String)
        let rail = node(925006, kAXGroupRole as String, "Tracks header")
        let other = node(925007, kAXGroupRole as String, "Tracks header")
        let a = node(925008, kAXLayoutItemRole as String)
        let z = node(925009, kAXLayoutItemRole as String)
        let path = [window, tracks, inner, split, second, scroll, rail]
        for (parent, child) in zip(path, path.dropFirst()) { b.setChildren(parent, [child]) }
        b.setChildren(rail, [a, z])
        let runtime = b.makeLogicRuntime()
        func read() -> [AXUIElement]? {
            guard case .read(let rows) = AXLogicProElements.allTrackHeadersVerifiedRead(
                in: window, runtime: runtime, retaining: rail) else { return nil }
            return rows
        }
        let original = try #require(read())
        try #require(original.count == 2 && CFEqual(original[0], a) && CFEqual(original[1], z))
        switch scenario {
        case "same": break
        case "reordered": b.setChildren(rail, [z, a])
        case "replaced": b.setChildren(scroll, [other])
        case "duplicate": b.setChildren(scroll, [rail, other])
        case "detached": b.setChildren(second, [])
        case "wrongParent": b.setAttribute(rail, kAXParentAttribute as String, split)
        default: b.setRole(scroll, kAXGroupRole as String)
        }
        if scenario == "same" || scenario == "reordered" {
            let fresh = try #require(read())
            #expect(fresh.count == 2 && CFEqual(fresh[0], scenario == "same" ? a : z))
        } else {
            #expect(read() == nil)
        }
        #expect(b.actionCalls.isEmpty && b.setCalls.isEmpty)
    }
}
