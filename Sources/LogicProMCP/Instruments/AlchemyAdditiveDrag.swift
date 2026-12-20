import AppKit
import ApplicationServices
import Darwin
import Foundation

@MainActor
package enum AlchemyEventLoop {
    package private(set) static var requested = false

    static func begin() {
        guard !requested else { return }
        requested = true
        if !NSApplication.shared.isRunning { CFRunLoopStop(CFRunLoopGetMain()) }
    }
}

/// Logic 13.0.1 keeps the host toolbar fixed when the Advanced editor scales.
/// Validate both the menu setting and the native dimensions before a drag.
struct AlchemyAdditiveDrag: Equatable {
    let editor: CGRect
    let start: CGPoint
    let destination: CGPoint
    let panelFrame: CGRect

    init?(source: String, editor: CGRect, primaryTop: CGFloat, screens: [CGRect], zoom: Int = 100, spectral: Bool = false) {
        guard [50, 75, 100, 125, 150, 175, 200].contains(zoom),
              let index = AlchemyPatch.sourceIDs.firstIndex(of: source) else { return nil }
        let scale = CGFloat(zoom) / 100
        guard editor.width == 4 + (1150 * scale).rounded(), editor.height == 144 + 740 * scale,
              primaryTop.isFinite, editor.origin.x.isFinite, editor.origin.y.isFinite else { return nil }
        func flip(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
        }
        let visible = screens.filter { $0.contains(flip(editor)) }
        guard visible.count == 1, let screen = visible.first else { return nil }
        let x: CGFloat = (index.isMultiple(of: 2) ? 183 : 413) + (spectral ? 30 : 0)
        let y: CGFloat = index < 2 ? 57 : 159
        let destination = CGPoint(x: editor.minX + 2 + (x * scale).rounded(),
                                  y: editor.minY + 144 + (y * scale).rounded())
        let row = editor.minY + 144 + (47 * scale).rounded()
        let options = [
            CGPoint(x: editor.minX - 105, y: row),
            CGPoint(x: editor.maxX + 105, y: row),
            CGPoint(x: editor.minX - 20, y: row),
            CGPoint(x: editor.maxX + 20, y: row),
            CGPoint(x: destination.x, y: editor.minY - 20),
            CGPoint(x: destination.x, y: editor.maxY + 20)
        ]
        func panel(_ point: CGPoint) -> CGRect {
            flip(CGRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32))
        }
        guard let start = options.first(where: { screen.contains(panel($0)) }) else { return nil }
        self.editor = editor
        self.start = start
        self.destination = destination
        self.panelFrame = panel(start)
    }

    static func matchesPointer(_ observed: CGPoint?, expected: CGPoint) -> Bool {
        guard let observed else { return false }
        return abs(observed.x - expected.x) <= 1 && abs(observed.y - expected.y) <= 1
    }

    /// This synchronous boundary deliberately has no suspension between the
    /// final authority claim, the conservative submission flag and mouse-up.
    @MainActor
    func drop(active: Bool, expected: CGPoint?, permitted: () -> Bool, claim: () -> Bool,
              submitting: () -> Void, release: () -> Void) throws {
        guard active, expected == destination, permitted(), claim() else {
            throw AlchemyNative.Failure.unavailable("additive_drop_context")
        }
        submitting()
        release()
    }

    /// Pin the original, validated Music file. Never hand AppKit a substitute
    /// URL or follow a symlink inserted during the drag.
    static func interruption(started: Bool, active: Bool, delivered: Bool?) -> (uncertain: Bool, unresolved: Bool) {
        let unresolved = active || (started && delivered == nil)
        return (unresolved || delivered == true, unresolved)
    }

    static func revision(of url: URL) -> String? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { return nil }
        return AlchemyLibrary.revision(info)
    }
}

@MainActor
extension AlchemyNative {
    private func additiveGeometry(source: String, spectral: Bool) -> AlchemyAdditiveDrag? {
        let ax = runtime.ax
        guard holdsTarget(), (try? presetName()) == "Manual",
              let windows: [AXUIElement] = AXHelpers.getAttribute(app, kAXWindowsAttribute, runtime: ax),
              let front = windows.first(where: { AXHelpers.getRole($0, runtime: ax) != kAXHelpTagRole }),
              CFEqual(front, editor), let controls = try? children(editor),
              !controls.contains(where: { AXHelpers.getRole($0, runtime: ax) == kAXMenuRole }),
              let origin = AXHelpers.getPosition(editor, runtime: ax),
              let size = AXHelpers.getSize(editor, runtime: ax),
              let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let views = controls.filter {
            AXHelpers.getRole($0, runtime: ax) == "AXMenuButton" && AXHelpers.getDescription($0, runtime: ax) == "view"
        }
        guard views.count == 1, let text = AXHelpers.getTitle(views[0], runtime: ax),
              text.last == "%", let zoom = Int(text.dropLast()), String(zoom) + "%" == text else { return nil }
        return AlchemyAdditiveDrag(source: source, editor: CGRect(origin: origin, size: size),
                                  primaryTop: top, screens: NSScreen.screens.map(\.visibleFrame), zoom: zoom, spectral: spectral)
    }

    /// The caller proves the initialized patch and its GUI mode before entry,
    /// then independently reads back the source and its analysis after return.
    func importAdditive(_ input: AlchemySampleReadback.AdditiveInput, source: String, spectral: Bool = false) async throws {
        let sample = input.sample
        guard CGPreflightPostEventAccess(), sample.url.pathExtension.lowercased() == "wav",
              let revision = AlchemyAdditiveDrag.revision(of: sample.url),
              try AlchemyLibrary().sample(path: sample.url.path).data == sample.data,
              AlchemyAdditiveDrag.revision(of: sample.url) == revision,
              let plan = additiveGeometry(source: source, spectral: spectral),
              let hit = runtime.ax.elementAtPosition else { throw Failure.unavailable("additive_preflight") }
        let system = AXUIElementCreateSystemWide()
        let driver = AlchemyAdditiveDriver(plan: plan, file: sample.url, permitted: { [self] in
            guard additiveGeometry(source: source, spectral: spectral) == plan,
                  case .success(let target?) = hit(system, plan.destination), CFEqual(target, editor),
                  AlchemyAdditiveDrag.revision(of: sample.url) == revision else { return false }
            return ProjectScore.foreground(pid, runtime: runtime)
        }, foreground: { [self] in ProjectScore.foreground(pid, runtime: runtime) })
        do {
            try await driver.run { self.submitted = true }
        } catch {
            if driver.uncertain { submitted = true }
            if driver.unresolved { dragRestored = false }
            throw error
        }
    }
}

/// Only a marked down/drag pair inside this temporary source may expose the
/// file. Refuse drops inside the server and never offer move or delete.
@MainActor
private final class AlchemyDragSource: NSView, NSDraggingSource {
    let marker = Int64.random(in: 1...Int64.max)
    var file: URL?
    var icon: NSImage?
    var permitted: (() -> Bool)?
    var down = false
    var started = false
    var active = false
    var result: NSDragOperation?
    private var expiry: Timer?
    private var cancelled = false

    func cancelOwnedDrag() {
        permitted = nil
        guard active, !cancelled else { return }
        cancelled = true
        // Never send Escape to Logic or whatever took the foreground.
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(getpid())
        }
    }

    func disarm() {
        expiry?.invalidate()
        expiry = nil
        permitted = nil
        file = nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        icon?.draw(in: bounds.insetBy(dx: 2, dy: 2))
    }

    private func ours(_ event: NSEvent) -> Bool {
        event.window === window && bounds.contains(convert(event.locationInWindow, from: nil))
            && event.cgEvent?.getIntegerValueField(.eventSourceUserData) == marker
    }

    override func mouseDown(with event: NSEvent) {
        down = !started && ours(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard down, !started, ours(event), let file, let icon, permitted?() == true else { return }
        started = true
        let item = NSDraggingItem(pasteboardWriter: file as NSURL)
        item.setDraggingFrame(bounds, contents: icon)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = false
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication && permitted != nil ? [.copy, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, willBeginAt point: NSPoint) {
        active = true
        // An AppKit tracking turn can outlive a suspended server task. Keep
        // an independent escape hatch in that mode for this one drag.
        let timer = Timer(timeInterval: 8, target: self, selector: #selector(expire(_:)), userInfo: nil, repeats: false)
        expiry = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    @objc private func expire(_ timer: Timer) {
        if timer === expiry { cancelOwnedDrag() }
    }

    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
        result = operation
        active = false
        disarm()
    }
}

@MainActor
private final class AlchemyAdditiveDriver {
    typealias Failure = AlchemyNative.Failure

    let plan: AlchemyAdditiveDrag
    let file: URL
    let permitted: () -> Bool
    let foreground: () -> Bool
    private var expected: CGPoint?
    private var pressed = false
    private(set) var uncertain = false
    private(set) var unresolved = false
    private let context = OperationTraceContext.current
    private let expiry = ContinuousClock.now.advanced(by: .seconds(8))

    init(plan: AlchemyAdditiveDrag, file: URL,
         permitted: @escaping () -> Bool, foreground: @escaping () -> Bool) {
        self.plan = plan
        self.file = file
        self.permitted = permitted
        self.foreground = foreground
    }

    private var pointer: CGPoint? { CGEvent(source: nil)?.location }

    private var controlsClear: Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.intersection([.maskCommand, .maskControl, .maskShift, .maskAlternate]).isEmpty
            && !CGEventSource.buttonState(.combinedSessionState, button: .right)
            && !CGEventSource.buttonState(.combinedSessionState, button: .center)
    }

    private var ownsPointer: Bool {
        guard let expected else { return false }
        return AlchemyAdditiveDrag.matchesPointer(pointer, expected: expected) && controlsClear
            && CGEventSource.buttonState(.combinedSessionState, button: .left) == pressed
    }

    private func claim(_ stage: String) -> Bool {
        guard CGPreflightPostEventAccess(), foreground(), ownsPointer, !Task.isCancelled,
              context === OperationTraceContext.current, context?.ownsGate() != false,
              context?.cancellationRequested() != true, ContinuousClock.now < expiry else { return false }
        return OperationTraceContext.claimDeadlineEffect(stage, rejectTaskCancellationWithoutContext: true)
    }

    private func ownsPanel(_ panel: NSPanel) -> Bool {
        // A CLI cannot query its own AppKit panel through cross-process
        // Accessibility. Check the front window number and our exact view.
        guard panel.isVisible, panel.frame == plan.panelFrame, panel.windowNumber > 0,
              let source = panel.contentView as? AlchemyDragSource, source.window === panel,
              source.hitTest(CGPoint(x: source.bounds.midX, y: source.bounds.midY)) === source
        else { return false }
        return NSWindow.windowNumber(at: CGPoint(x: panel.frame.midX, y: panel.frame.midY),
                                     belowWindowWithWindowNumber: 0) == panel.windowNumber
    }

    private func event(_ kind: CGEventType, _ point: CGPoint, _ view: AlchemyDragSource) throws -> CGEvent {
        guard let mouse = CGEvent(mouseEventSource: nil, mouseType: kind,
                                  mouseCursorPosition: point, mouseButton: .left) else {
            throw Failure.unavailable("additive_mouse")
        }
        mouse.setIntegerValueField(.eventSourceUserData, value: view.marker)
        return mouse
    }

    // Always let AppKit dispatch mouse tracking outside the operation's
    // main-actor turn. Nested nextEvent calls can block on that same queue.
    private func pause(_ milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
        guard ContinuousClock.now < expiry else { throw Failure.unavailable("additive_timeout") }
    }

    // Pair a down even during cancellation. A cancelled Task.sleep returns
    // immediately and would prevent AppKit from receiving the release.
    private func cleanupTick() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(15)) { continuation.resume() }
        }
    }

    private func retire(_ panel: NSPanel, view: AlchemyDragSource, release: CGEvent) async {
        view.cancelOwnedDrag()
        if view.active { await cleanupTick() }
        if pressed {
            // A paired release may only land back on our own source. Never
            // redirect a moved pointer or release over a foreign window.
            if ownsPanel(panel), ownsPointer {
                release.post(tap: .cghidEventTap)
                expected = plan.start
            } else {
                release.postToPid(getpid())
                expected = nil
            }
            pressed = false
            await cleanupTick()
        }
        for _ in 0..<20 where view.started && view.result == nil {
            await cleanupTick()
        }
    }

    func run(submitting: () -> Void) async throws {
        guard let original = pointer else { throw Failure.unavailable("additive_pointer") }
        expected = original
        guard permitted(), claim("alchemy_additive_panel") else { throw Failure.unavailable("additive_context") }
        let application = NSApplication.shared
        AlchemyEventLoop.begin()
        let policy = application.activationPolicy()
        guard policy != .prohibited || application.setActivationPolicy(.accessory) else {
            throw Failure.unavailable("additive_application")
        }
        defer {
            if policy == .prohibited { _ = application.setActivationPolicy(policy) }
        }
        let panel = NSPanel(contentRect: plan.panelFrame, styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        let view = AlchemyDragSource(frame: CGRect(origin: .zero, size: plan.panelFrame.size))
        panel.isReleasedWhenClosed = false
        defer {
            view.disarm()
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
            if !pressed, !view.active, ownsPointer, expected != original {
                _ = CGWarpMouseCursorPosition(original)
            }
        }
        view.file = file
        view.permitted = { [weak self, weak panel] in
            guard let self, let panel else { return false }
            // AppKit dispatches the marked event outside the request Task.
            // Re-enter only its captured, still-live lease for this callback.
            guard OperationTraceContext.current == nil || OperationTraceContext.current === self.context else { return false }
            return OperationTraceContext.$current.withValue(self.context) {
                self.permitted() && self.ownsPanel(panel) && self.claim("alchemy_additive_session")
            }
        }
        panel.level = .floating
        panel.backgroundColor = .controlBackgroundColor
        view.icon = NSWorkspace.shared.icon(forFile: file.path)
        panel.contentView = view
        let release = try event(.leftMouseUp, plan.start, view)
        guard permitted(), claim("alchemy_additive_show") else { throw Failure.unavailable("additive_panel_context") }
        panel.orderFrontRegardless()
        do {
            try await drag(panel, view: view, submitting: submitting)
        } catch {
            await retire(panel, view: view, release: release)
            (uncertain, unresolved) = AlchemyAdditiveDrag.interruption(
                started: view.started, active: view.active, delivered: view.result.map { !$0.isEmpty }
            )
            throw error
        }
    }

    private func drag(_ panel: NSPanel, view: AlchemyDragSource, submitting: () -> Void) async throws {
        try await pause(400)
        guard NSApplication.shared.isRunning else { throw Failure.unavailable("additive_application") }
        let move = try event(.mouseMoved, plan.start, view)
        guard permitted(), ownsPanel(panel), claim("alchemy_additive_pointer") else {
            throw Failure.unavailable("additive_origin")
        }
        move.post(tap: .cghidEventTap)
        expected = plan.start
        try await pause(40)
        let down = try event(.leftMouseDown, plan.start, view)
        guard permitted(), ownsPanel(panel), claim("alchemy_additive_down") else {
            throw Failure.unavailable("additive_click_context")
        }
        pressed = true
        down.post(tap: .cghidEventTap)
        try await pause(150)
        let threshold = CGPoint(x: plan.start.x + 7, y: plan.start.y)
        let start = try event(.leftMouseDragged, threshold, view)
        guard view.down, permitted(), ownsPanel(panel), claim("alchemy_additive_begin") else {
            throw Failure.unavailable("additive_drag_context")
        }
        start.post(tap: .cghidEventTap)
        expected = threshold
        try await pause(200)
        guard view.started else { throw Failure.unavailable("additive_session") }
        guard view.active else { throw Failure.unavailable("additive_inactive") }
        guard permitted() else { throw Failure.unavailable("additive_target") }
        for i in 1...10 {
            let fraction = CGFloat(i) / 10
            let point = CGPoint(x: plan.start.x + (plan.destination.x - plan.start.x) * fraction,
                                y: plan.start.y + (plan.destination.y - plan.start.y) * fraction)
            let motion = try event(.leftMouseDragged, point, view)
            guard view.active, claim("alchemy_additive_motion") else { throw Failure.unavailable("additive_interrupted") }
            motion.post(tap: .cghidEventTap)
            expected = point
            try await pause(20)
        }
        for _ in 0..<10 {
            try await pause(90)
            guard view.active, foreground(), ownsPointer else { throw Failure.unavailable("additive_hover") }
        }
        let drop = try event(.leftMouseUp, plan.destination, view)
        try plan.drop(active: view.active && view.permitted != nil, expected: expected, permitted: permitted,
                      claim: { claim("alchemy_additive_drop") }, submitting: submitting) {
            pressed = false
            drop.post(tap: .cghidEventTap)
        }
        for _ in 0..<75 {
            try await pause(20)
            if let result = view.result {
                guard result == .generic else { throw Failure.unavailable("additive_drop_refused") }
                return
            }
        }
        throw Failure.unavailable("additive_drop_unconfirmed")
    }
}
