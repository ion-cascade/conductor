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
              let strip = leftStrip(in: inspectors[0], runtime: runtime),
              case .success(let controls) = AXHelpers.childrenResult(strip, runtime: runtime) else { return nil }
        // The name field remains current even when the strip description retains the old name.
        var names = [AXUIElement]()
        var groups = [AXUIElement]()
        for node in controls {
            guard let role = AXHelpers.getRole(node, runtime: runtime) else { return nil }
            if role == kAXTextFieldRole && AXHelpers.getDescription(node, runtime: runtime) == "name" {
                names.append(node)
            } else if role == kAXGroupRole && AXHelpers.getDescription(node, runtime: runtime) == "Alchemy" {
                groups.append(node)
            }
        }
        guard names.count == 1,
              (AXHelpers.getAttribute(names[0], kAXValueAttribute, runtime: runtime) as String?)?.utf8.elementsEqual(name.utf8) == true,
              groups.count == 1, case .success(let buttons) = AXHelpers.childrenResult(groups[0], runtime: runtime) else { return nil }
        let open = buttons.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXButtonRole
                && AXHelpers.getDescription($0, runtime: runtime) == "open"
        }
        guard open.count == 1, physical.currentIndex(retaining: rail) == index else { return nil }
        return Self(physical: physical, index: index, name: name, strip: strip, group: groups[0], openButton: open[0], rail: rail)
    }

    // Keep the same five-level, 300-node Inspector census as Retro Synth.
    // Read each role with its children when possible. Never batch AXHelp,
    // descend past the limit, or reuse a tree from another target check.
    static func leftStrip(in inspector: AXUIElement, runtime: AXHelpers.Runtime) -> AXUIElement? {
        var pending = [(inspector, 0)]
        var seen = [AXUIElement]()
        var items = [AXUIElement]()
        var cursor = 0
        while cursor < pending.count {
            let (node, depth) = pending[cursor]
            cursor += 1
            if seen.contains(where: { CFEqual($0, node) }) { continue }
            guard seen.count < 300, !Task.isCancelled else { return nil }
            seen.append(node)
            let role: String?
            let children: Result<[AXUIElement], AXHelpers.AXStatusError>
            if depth < 5, runtime.attributeValuesResult != nil {
                let pair = AXHelpers.getNonHelpAttributes(node, [kAXRoleAttribute, kAXChildrenAttribute], runtime: runtime)
                guard case .success(let rawRole) = pair[0] else { return nil }
                role = rawRole as? String
                children = pair[1].flatMap { AXHelpers.projectChildrenStatus(.success, $0) }
            } else {
                role = AXHelpers.getRole(node, runtime: runtime)
                children = depth == 5 ? .success([]) : AXHelpers.childrenResult(node, runtime: runtime)
            }
            guard let role else { return nil }
            if role == "AXLayoutItem" { items.append(node) }
            switch children {
            case .success(let nodes):
                guard pending.count + nodes.count <= 600 else { return nil }
                pending += nodes.map { ($0, depth + 1) }
            case .failure(let error) where error.isDefinitiveAbsence: break
            case .failure: return nil
            }
        }
        var found: AXUIElement?
        for node in items {
            let help: Result<String?, AXHelpers.AXStatusError> =
                AXHelpers.getAttributeResult(node, kAXHelpAttribute, runtime: runtime)
            switch help {
            case .success(let text):
                if text?.hasPrefix("Left inspector channel strip.") == true {
                    guard found == nil else { return nil }
                    found = node
                }
            case .failure(let error) where error.isDefinitiveAbsence: break
            case .failure: return nil
            }
        }
        return found
    }

    func isCurrent() -> Bool {
        guard let renewed = Self.acquire(physical: physical, index: index, name: name, rail: rail) else { return false }
        return CFEqual(strip, renewed.strip) && CFEqual(group, renewed.group) && CFEqual(openButton, renewed.openButton)
    }

}
