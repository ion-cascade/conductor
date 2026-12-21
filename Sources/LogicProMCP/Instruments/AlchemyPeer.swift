import ApplicationServices
import Foundation

/// Only pre-existing unlinked Alchemy editors with distinct owners may
/// coexist with a target. Never adopt, raise or close one of these peers.
@MainActor
final class AlchemyPeer {
    private(set) var window: AXUIElement
    let owner: String

    init(_ window: AXUIElement, excluding target: String, ax: AXHelpers.Runtime) throws {
        guard AXHelpers.getRole(window, runtime: ax) == kAXWindowRole,
              let name = AXHelpers.getTitle(window, runtime: ax), !name.isEmpty,
              name != target, name != "Alchemy", name != "Logic Pro",
              (AXHelpers.getAttribute(window, kAXDocumentAttribute, runtime: ax) as String?) == nil,
              case .success(let children) = AXHelpers.childrenResult(window, runtime: ax)
        else { throw AlchemyNative.Failure.unavailable("other_editor_or_dialog") }
        let labels = children.compactMap { child -> String? in
            guard AXHelpers.getRole(child, runtime: ax) == kAXStaticTextRole else { return nil }
            return AXHelpers.getAttribute(child, kAXValueAttribute, runtime: ax)
        }
        let links = children.filter {
            AXHelpers.getRole($0, runtime: ax) == kAXCheckBoxRole &&
            AXHelpers.getDescription($0, runtime: ax) == "link"
        }
        guard labels.filter({ $0 == "Alchemy" }).count == 1,
              labels.filter({ $0.utf8.elementsEqual(name.utf8) }).count == 1,
              links.count == 1, case .success(.some(false)) = AXValueExtractors.extractButtonStateResult(links[0], runtime: ax),
              children.allSatisfy({ child in
                  guard let role = AXHelpers.getRole(child, runtime: ax) else { return false }
                  return role != kAXSheetRole && role != kAXMenuRole
              }) else { throw AlchemyNative.Failure.unavailable("other_editor_or_dialog") }
        self.window = window
        self.owner = name
    }

    /// A folder sheet may recreate every floating AX window. Reconcile
    /// the entire set before accepting any replacement. Never interact
    /// with a peer, including during cleanup.
    static func reconcile(_ peers: [AlchemyPeer], in editors: [AXUIElement],
                          target: String, ax: AXHelpers.Runtime) throws {
        let others = editors.filter { AXHelpers.getTitle($0, runtime: ax) != target }
        guard editors.count == peers.count + 1, others.count == peers.count else {
            throw AlchemyPanel.Refusal("editor_peer_count_changed")
        }
        let observed = try others.map { try AlchemyPeer($0, excluding: target, ax: ax) }
        let matches = try peers.map { peer in
            let owners = observed.filter { $0.owner.utf8.elementsEqual(peer.owner.utf8) }
            guard owners.count == 1, let match = owners.first else {
                throw AlchemyPanel.Refusal("editor_peer_owner_changed")
            }
            return match.window
        }
        for (peer, window) in zip(peers, matches) { peer.window = window }
    }

    /// Selection and transport checks can outlive the initial window list.
    /// A late editor or dialog invalidates Open, even with a matching title.
    static func canOpen(_ peers: [AlchemyPeer], app: AXUIElement, project: AXUIElement,
                        target: String, ax: AXHelpers.Runtime) -> Bool {
        guard let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: ax),
              let remaining = try? withoutPeers(peers, in: windows, target: target, ax: ax) else { return false }
        let visible = remaining.filter { AXHelpers.getRole($0, runtime: ax) != kAXHelpTagRole }
        return visible.count == 1 && CFEqual(visible[0], project)
            && AXHelpers.getRole(project, runtime: ax) == kAXWindowRole
    }

    static func withoutPeers(_ peers: [AlchemyPeer], in windows: [AXUIElement], target: String,
                             ax: AXHelpers.Runtime) throws -> [AXUIElement] {
        var remaining = windows
        for peer in peers {
            guard let i = remaining.firstIndex(where: { CFEqual($0, peer.window) }),
                  try AlchemyPeer(remaining[i], excluding: target, ax: ax).owner.utf8.elementsEqual(peer.owner.utf8)
            else { throw AlchemyNative.Failure.unavailable("editor_peer_changed") }
            remaining.remove(at: i)
        }
        return remaining
    }
}
