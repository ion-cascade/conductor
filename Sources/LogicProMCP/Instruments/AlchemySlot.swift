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

    static func acquire(physical: AXTrackBinding.Binding, index: Int, name: String) -> Self? {
        let runtime = physical.runtime.ax
        guard physical.currentIndex() == index,
              case .read(let headers) = AXLogicProElements.allTrackHeadersVerifiedRead(
                in: physical.window, runtime: physical.runtime),
              headers.indices.contains(index), CFEqual(headers[index], physical.header),
              headers.enumerated().allSatisfy({
                  AXValueExtractors.extractSelectedState($0.element, runtime: runtime) == ($0.offset == index)
              }),
              headers.enumerated().filter({
                  AXValueExtractors.extractTrackState(from: $0.element, index: $0.offset, runtime: runtime).name == name
              }).count == 1,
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
              (AXHelpers.getAttribute(names[0], kAXValueAttribute, runtime: runtime) as String?) == name else { return nil }
        let groups = controls.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXGroupRole
                && AXHelpers.getDescription($0, runtime: runtime) == "Alchemy"
        }
        guard groups.count == 1, case .success(let buttons) = AXHelpers.childrenResult(groups[0], runtime: runtime) else { return nil }
        let open = buttons.filter {
            AXHelpers.getRole($0, runtime: runtime) == kAXButtonRole
                && AXHelpers.getDescription($0, runtime: runtime) == "open"
        }
        guard open.count == 1, physical.currentIndex() == index else { return nil }
        return Self(physical: physical, index: index, name: name, strip: strips[0], group: groups[0], openButton: open[0])
    }

    func isCurrent() -> Bool {
        guard let renewed = Self.acquire(physical: physical, index: index, name: name) else { return false }
        return CFEqual(strip, renewed.strip) && CFEqual(group, renewed.group) && CFEqual(openButton, renewed.openButton)
    }

}
