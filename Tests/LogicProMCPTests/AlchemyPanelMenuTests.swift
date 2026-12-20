@preconcurrency import ApplicationServices
import Testing
@testable import LogicProMCP

@MainActor @Test(arguments: [
    "dismissed", "delayed", "still_open", "cancel_failed", "focus_lost", "target_lost",
    "unreadable_role", "replaced", "ambiguous", "never_observed", "already_closed",
])
func alchemyPanelMenuRequiresObservedDismissalAndRetainedOwnership(outcome: String) async throws {
    let b = FakeAXRuntimeBuilder()
    let app = b.element(0), editor = b.element(1), button = b.element(2)
    let menu = b.element(3), other = b.element(4)
    b.setRole(button, kAXPopUpButtonRole)
    b.setRole(menu, kAXMenuRole)
    b.setRole(other, kAXMenuRole)
    b.setAttribute(app, kAXFocusedWindowAttribute, outcome == "focus_lost" ? other : editor)
    b.setChildren(editor, [button])
    let ax = b.makeAXRuntime(appElement: app, setAttributeHandler: nil, performActionHandler: { element, action in
        b.setAttribute(app, "attempts", (b.attributeValue(app, "attempts") as? Int ?? 0) + 1)
        guard CFEqual(element, menu), action == kAXCancelAction else { return false }
        if outcome == "dismissed" { b.setChildren(editor, [button]) }
        return outcome != "cancel_failed"
    })
    let owner = AlchemySettingsMenu()
    #expect(owner.restored)
    owner.begin()
    #expect(!owner.restored)
    if outcome != "never_observed" {
        b.setChildren(editor, [button, menu])
        let observed = try owner.visible(in: editor, ax: ax)
        owner.retain(try #require(observed))
    }
    switch outcome {
    case "replaced": b.setChildren(editor, [button, other])
    case "ambiguous": b.setChildren(editor, [button, menu, other])
    case "already_closed": b.setChildren(editor, [button])
    case "unreadable_role": b.removeAttribute(menu, kAXRoleAttribute)
    default: break
    }
    await owner.recover(in: editor, app: app, ax: ax, pause: {
        if outcome == "delayed" { b.setChildren(editor, [button]) }
    }, permitted: { outcome != "target_lost" })
    let attempts = b.attributeValue(app, "attempts") as? Int ?? 0
    let shouldCancel = ["dismissed", "delayed", "still_open", "cancel_failed"].contains(outcome)
    #expect(attempts == (shouldCancel ? 1 : 0))
    #expect(owner.restored == ["dismissed", "delayed", "already_closed"].contains(outcome))
}
