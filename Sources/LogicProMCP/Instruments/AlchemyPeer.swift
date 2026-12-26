import ApplicationServices
import Foundation

/// Only pre-existing unlinked Alchemy editors with distinct owners may
/// coexist with a target. Never adopt, raise or close one of these peers.
@MainActor
final class AlchemyPeer {
    private(set) var window: AXUIElement
    let owner: String
    private var initialLayout: AlchemyNative.EditorLayout?

    // Capture only at acquisition. Identity checks create short-lived peers
    // and folder sheets can replace window handles without changing owners.
    func captureLayout(ax: AXHelpers.Runtime) {
        initialLayout = measuredLayout(ax: ax)
    }

    func layoutRestored(ax: AXHelpers.Runtime) -> Bool {
        guard let initialLayout else { return false }
        return measuredLayout(ax: ax) == initialLayout
    }

    private func measuredLayout(ax: AXHelpers.Runtime) -> AlchemyNative.EditorLayout? {
        try? AlchemyNative.stableLayout {
            guard case .success(let children) = AXHelpers.childrenResult(window, runtime: ax) else { return nil }
            let views = children.filter {
                AXHelpers.getRole($0, runtime: ax) == "AXMenuButton" &&
                    AXHelpers.getDescription($0, runtime: ax) == "view"
            }
            guard views.count == 1, let title = AXHelpers.getTitle(views[0], runtime: ax),
                  let origin = AXHelpers.getPosition(window, runtime: ax),
                  let size = AXHelpers.getSize(window, runtime: ax) else { return nil }
            return AlchemyNative.EditorLayout(title: title, origin: origin, size: size)
        }
    }

    init(_ window: AXUIElement, excluding target: String, ax: AXHelpers.Runtime) throws {
        guard AXHelpers.getRole(window, runtime: ax) == kAXWindowRole,
              let name = AXHelpers.getTitle(window, runtime: ax), !name.isEmpty,
              name != target, name != "Alchemy", name != "Logic Pro",
              (AXHelpers.getAttribute(window, kAXDocumentAttribute, runtime: ax) as String?) == nil,
              case .success(let children) = AXHelpers.childrenResult(window, runtime: ax)
        else { throw AlchemyNative.Failure.unavailable("other_editor_or_dialog") }
        guard Self.identifiesEditor(children, owner: name, allowSettingsMenu: false, ax: ax) else {
            throw AlchemyNative.Failure.unavailable("other_editor_or_dialog")
        }
        self.window = window
        self.owner = name
    }

    /// One fresh pass per ownership check. An unreadable text or checkbox
    /// could hide a duplicate owner, instrument or link control.
    static func identifiesEditor(_ children: [AXUIElement], owner: String, allowSettingsMenu: Bool,
                                 ax: AXHelpers.Runtime) -> Bool {
        guard !owner.isEmpty, owner != "Alchemy" else { return false }
        var hasOwner = false
        var hasInstrument = false
        var link: AXUIElement?
        for child in children {
            guard let role = AXHelpers.getRole(child, runtime: ax),
                  role != kAXSheetRole, allowSettingsMenu || role != kAXMenuRole else { return false }
            if role == kAXStaticTextRole {
                guard let label: String = AXHelpers.getAttribute(child, kAXValueAttribute, runtime: ax) else {
                    return false
                }
                if label == "Alchemy" {
                    guard !hasInstrument else { return false }
                    hasInstrument = true
                } else if label.utf8.elementsEqual(owner.utf8) {
                    guard !hasOwner else { return false }
                    hasOwner = true
                }
            } else if role == kAXCheckBoxRole {
                guard let description = AXHelpers.getDescription(child, runtime: ax) else { return false }
                if description == "link" {
                    guard link == nil else { return false }
                    link = child
                }
            }
        }
        guard hasOwner, hasInstrument, let link,
              case .success(.some(false)) = AXValueExtractors.extractButtonStateResult(link, runtime: ax)
        else { return false }
        return true
    }

    /// A folder sheet may recreate every floating AX window. Reconcile
    /// the entire set before accepting any replacement. Never interact
    /// with a peer, including during cleanup.
    static func reconcile(_ peers: [AlchemyPeer], in editors: [AXUIElement],
                          target: String, previousTarget: AXUIElement, ax: AXHelpers.Runtime,
                          confirm: (AXUIElement) throws -> Bool) throws {
        guard editors.count == peers.count + 1,
              Set(peers.map(\.owner)).count == peers.count,
              editors.indices.allSatisfy({ i in !editors[..<i].contains { CFEqual($0, editors[i]) } })
        else { throw AlchemyPanel.Refusal("editor_peer_count_changed") }

        // A recreated AX window may have a new identity. A surviving
        // identity must never migrate to or from another track.
        let targets = editors.filter { AXHelpers.getTitle($0, runtime: ax)?.utf8.elementsEqual(target.utf8) == true }
        guard targets.count == 1, let candidate = targets.first,
              !peers.contains(where: { CFEqual($0.window, candidate) }) else {
            throw AlchemyPanel.Refusal("panel_editor_changed")
        }
        let others = editors.filter { !CFEqual($0, candidate) }
        let observed = try others.map { try AlchemyPeer($0, excluding: target, ax: ax) }
        let matches = try peers.map { peer in
            let owners = observed.filter { $0.owner.utf8.elementsEqual(peer.owner.utf8) }
            guard owners.count == 1, let match = owners.first,
                  !CFEqual(previousTarget, match.window),
                  !peers.contains(where: { $0 !== peer && CFEqual($0.window, match.window) }) else {
                throw AlchemyPanel.Refusal("editor_peer_owner_changed")
            }
            return match.window
        }
        // The slot check needs the new peer identities. Roll them back
        // synchronously if the target cannot be independently confirmed.
        let original = peers.map(\.window)
        for (peer, window) in zip(peers, matches) { peer.window = window }
        do {
            guard try confirm(candidate) else { throw AlchemyPanel.Refusal("panel_editor_changed") }
        } catch {
            for (peer, window) in zip(peers, original) { peer.window = window }
            throw error
        }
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
