import ApplicationServices
import Foundation

/// A selected physical Arrange header corroborates its Inspector. The native
/// instrument group and its Open button are retained independently of any editor.
struct AlchemySlot {
    let physical: AXTrackBinding.Binding
    let index: Int
    let name: String
    let strip: AXUIElement
    let group: AXUIElement
    let openButton: AXUIElement
    private let rail: AXUIElement?

    func matches(_ observed: String?) -> Bool {
        observed?.utf8.elementsEqual(name.utf8) == true
    }

    static func unique(_ names: [Int: String]?, index: Int, name: String) -> Bool {
        guard let names, index >= 0, names[index]?.utf8.elementsEqual(name.utf8) == true else { return false }
        return names.allSatisfy { key, other in
            !other.isEmpty && (key == index || other != name)
        }
    }

    private static func verifiedHeaders(_ headers: [AXUIElement], index: Int, name: String,
                                        runtime: AXHelpers.Runtime) -> Bool {
        var names = [Int: String]()
        for (offset, element) in headers.enumerated() {
            guard AXValueExtractors.extractSelectedState(element, runtime: runtime) == (offset == index),
                  case .success(let observed?) = AXValueExtractors.extractTrackNameResult(from: element, runtime: runtime)
            else { return false }
            names[offset] = observed
        }
        return unique(names, index: index, name: name)
    }

    static func acquire(physical: AXTrackBinding.Binding, index: Int, name: String) -> Self? {
        // Keep only the rail identity. The initial binding still comes from
        // the ordinary verified reader. Never reuse a previous list of rows.
        let rail = physical.exposure == nil && ProcessInfo.processInfo.environment["LOGIC_MCP_LOGIC13_TRACKS"] == "1"
            ? AXLogicProElements.logic13PrimaryTrackRail(in: physical.window, runtime: physical.runtime.ax) : nil
        return acquire(physical: physical, index: index, name: name, rail: rail)
    }

    private static func acquire(physical: AXTrackBinding.Binding, index: Int, name: String,
                                rail: AXUIElement?) -> Self? {
        let runtime = physical.runtime.ax
        guard physical.currentIndex(retaining: rail) == index,
              case .read(let headers) = AXLogicProElements.allTrackHeadersVerifiedRead(
                in: physical.window, runtime: physical.runtime, retaining: rail),
              headers.indices.contains(index), CFEqual(headers[index], physical.header),
              verifiedHeaders(headers, index: index, name: name, runtime: runtime),
              case .success(let rootChildren) = AXHelpers.childrenResult(physical.window, runtime: runtime) else { return nil }
        let inspectors = rootChildren.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXGroupRole
                && AXHelpers.getDescription($0, runtime: runtime) == "Inspector"
        }
        guard inspectors.count == 1,
              let nodes = try? RetroSynthSlot.descendants(inspectors[0], runtime: runtime, maximumDepth: 5, capacity: 300) else { return nil }
        let strips = nodes.filter {
            AXHelpers.getRole($0, runtime: runtime) == "AXLayoutItem"
                && (AXHelpers.getAttribute($0, kAXHelpAttribute, runtime: runtime) as String?)?.hasPrefix("Left inspector channel strip.") == true
        }
        guard strips.count == 1, case .success(let controls) = AXHelpers.childrenResult(strips[0], runtime: runtime) else { return nil }
        // The name field remains current even when the strip description retains the old name.
        let names = controls.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXTextFieldRole
                && AXHelpers.getDescription($0, runtime: runtime) == "name"
        }
        guard names.count == 1,
              (AXHelpers.getAttribute(names[0], kAXValueAttribute, runtime: runtime) as String?)?.utf8.elementsEqual(name.utf8) == true else { return nil }
        let groups = controls.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXGroupRole
                && AXHelpers.getDescription($0, runtime: runtime) == "Alchemy"
        }
        guard groups.count == 1, case .success(let buttons) = AXHelpers.childrenResult(groups[0], runtime: runtime) else { return nil }
        let open = buttons.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXButtonRole
                && AXHelpers.getDescription($0, runtime: runtime) == "open"
        }
        guard open.count == 1, physical.currentIndex(retaining: rail) == index else { return nil }
        return Self(physical: physical, index: index, name: name, strip: strips[0], group: groups[0], openButton: open[0], rail: rail)
    }

    func isCurrent() -> Bool {
        guard let renewed = Self.acquire(physical: physical, index: index, name: name, rail: rail) else { return false }
        return CFEqual(strip, renewed.strip) && CFEqual(group, renewed.group) && CFEqual(openButton, renewed.openButton)
    }

}
