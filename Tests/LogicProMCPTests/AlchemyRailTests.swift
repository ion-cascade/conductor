@preconcurrency import ApplicationServices
import Foundation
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

extension AlchemyRailTests {
    @Test(arguments: ["normal", "duplicate", "missingRole", "cycle", "unreadable", "malformed", "deep", "limit"])
    func inspectorRequiresOneVerifiedStripWithFreshChildren(_ scenario: String) throws {
        let builder = FakeAXRuntimeBuilder()
        let root = builder.element(926000)
        let strip = builder.element(926001)
        let other = builder.element(926002)
        builder.setRole(root, kAXGroupRole as String)
        for node in [strip, other] {
            builder.setRole(node, "AXLayoutItem")
            builder.setAttribute(node, kAXHelpAttribute as String, "Left inspector channel strip. Test")
        }
        builder.setChildren(root, scenario == "duplicate" ? [strip, other] : [strip])
        if scenario == "cycle" { builder.setChildren(strip, [root]) }
        if scenario == "limit" { builder.setChildren(root, Array(repeating: strip, count: 600)) }
        if scenario == "deep" {
            var parent = root
            for id in 926010...926014 {
                let child = builder.element(id)
                builder.setRole(child, kAXGroupRole as String)
                builder.setChildren(parent, [child])
                parent = child
            }
            builder.setChildren(parent, [strip])
        }
        let base = builder.makeAXRuntime()
        let runtime = AXHelpers.Runtime(axApp: base.axApp, attributeValue: base.attributeValue,
            setAttributeValue: base.setAttributeValue, children: base.children, performAction: base.performAction,
            childCount: base.childCount, childrenResult: base.childrenResult, attributeValuesResult: { node, keys in
                #expect(keys == [kAXRoleAttribute, kAXChildrenAttribute] as [String])
                if scenario == "unreadable" { return .failure(.init(raw: AXError.cannotComplete.rawValue)) }
                if scenario == "missingRole" { return .success([42 as NSNumber, base.children(node) as NSArray]) }
                let role = base.attributeValue(node, kAXRoleAttribute) ?? NSNull()
                if scenario == "malformed" { return .success([role, ["bad"] as NSArray]) }
                return .success([role, base.children(node) as NSArray])
            })
        let observed = AlchemySlot.leftStrip(in: root, runtime: runtime)
        if scenario == "normal" || scenario == "cycle" {
            let initial = try #require(observed)
            let scalar = try #require(AlchemySlot.leftStrip(in: root, runtime: base))
            #expect(CFEqual(initial, strip))
            #expect(CFEqual(scalar, strip))
            builder.setChildren(root, [other])
            let renewed = try #require(AlchemySlot.leftStrip(in: root, runtime: runtime))
            #expect(CFEqual(renewed, other))
        } else {
            #expect(observed == nil)
        }
        #expect(builder.actionCalls.isEmpty && builder.setCalls.isEmpty)
    }
}
