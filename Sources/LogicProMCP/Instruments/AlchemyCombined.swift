import ApplicationServices
import Foundation

extension AlchemyNative {
    /// Use Logic's Controls file chooser. The editor drop grid has no
    /// combined cell. Never infer a successful import from panel dismissal.
    func importCombined(_ input: AlchemySampleReadback.AdditiveInput) async throws {
        let sample = input.sample
        let original = try viewTitle()
        guard peers.isEmpty, holdsTarget(), try presetName() == "Manual",
              original.hasSuffix("%"), let revision = AlchemyAdditiveDrag.revision(of: sample.url)
        else { throw Failure.unavailable("combined_context") }
        try AlchemySampleExpectation.withVerifiedInput(sample) {}
        controlsRestored = false
        let controls = CombinedControls(self)
        do {
            try await switchView(from: original, to: "Controls")
            try await controls.prepare()
            guard AlchemyAdditiveDrag.revision(of: sample.url) == revision,
                  try presetName() == "Manual" else { throw Failure.unavailable("combined_input_changed") }
            try await controls.choose("Source A File:", from: "", to: "Import Audio")
            filePanelRestored = false
            do {
                try await AlchemyPanel.complete(app: app, editor: editor, pid: pid, url: sample.url,
                    saving: false, runtime: runtime, target: slot.name, audio: true,
                    rebind: { self.rebindControls($0) }, permitted: {
                        self.holdsTarget(panel: true) && AlchemyAdditiveDrag.revision(of: sample.url) == revision
                    })
                submitted = true
                filePanelRestored = true
            } catch let error as AlchemyPanel.Failure {
                submitted = error.submitted
                filePanelRestored = error.uiRestored
                throw Failure.unavailable(error.reason)
            }
            try await Task.sleep(for: .seconds(1))
        } catch {
            if filePanelRestored, holdsTarget() {
                try? await controls.restore(original)
            }
            throw error
        }
        try await controls.restore(original)
    }

    @MainActor private final class CombinedControls {
        let native: AlchemyNative
        var previousMode: String?
        var scroll: Double?
        var ax: AXHelpers.Runtime { native.runtime.ax }
        init(_ native: AlchemyNative) { self.native = native }

        func table() throws -> (AXUIElement, AXUIElement) {
            guard native.holdsTarget(), try native.viewTitle() == "Controls" else {
                throw Failure.unavailable("combined_view")
            }
            let areas = try native.children(native.editor).filter { AXHelpers.getRole($0, runtime: ax) == kAXScrollAreaRole }
            guard areas.count == 1, let area = areas.first else { throw Failure.unavailable("combined_area") }
            let children = try native.children(area)
            let tables = children.filter { AXHelpers.getRole($0, runtime: ax) == kAXTableRole }
            let bars = children.filter { AXHelpers.getRole($0, runtime: ax) == kAXScrollBarRole }
            guard tables.count == 1, bars.count == 1 else { throw Failure.unavailable("combined_table") }
            return (tables[0], bars[0])
        }

        func position(_ value: Double) async throws {
            let (_, bar) = try table()
            guard OperationTraceContext.claimDeadlineEffect("alchemy_controls_scroll", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("combined_scroll") }
            _ = AXHelpers.setAttribute(bar, kAXValueAttribute, NSNumber(value: value), runtime: ax)
            try await Task.sleep(for: .milliseconds(160))
        }

        func control(_ name: String, role: String = kAXPopUpButtonRole) async throws -> AXUIElement {
            let (table, _) = try table()
            guard let rows: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
                  (1...2048).contains(rows.count) else { throw Failure.unavailable("combined_rows") }
            // The measured source and import controls are near the end. Use
            // their names and live visibility, never a fixed ordinal or pixel.
            var hits = [(Int, AXUIElement)]()
            for index in rows.indices.suffix(128) {
                try Task.checkCancellation()
                let cells = try native.children(rows[index])
                guard cells.count == 1 else { throw Failure.unavailable("combined_cells") }
                let nodes = try native.children(cells[0])
                guard nodes.count == 2, AXHelpers.getRole(nodes[0], runtime: ax) == kAXStaticTextRole,
                      (AXHelpers.getAttribute(nodes[0], kAXValueAttribute, runtime: ax) as String?) == name,
                      AXHelpers.getRole(nodes[1], runtime: ax) == role else { continue }
                hits.append((index, nodes[1]))
            }
            guard hits.count == 1, let (index, node) = hits.first else { throw Failure.unavailable("combined_control") }
            try await position(min(1, Double(index) / Double(rows.count) + 0.015))
            guard native.holdsTarget(), let visible: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax),
                  visible.contains(where: { CFEqual($0, rows[index]) }),
                  (AXHelpers.getAttribute(node, kAXEnabledAttribute, runtime: ax) as Bool?) == true
            else { throw Failure.unavailable("combined_visibility") }
            return node
        }

        func prepare() async throws {
            let (_, bar) = try table()
            guard let value: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
                  (0...1).contains(value) else { throw Failure.unavailable("combined_scroll") }
            scroll = value
            let formant = try await control("Import Mode Formant:", role: kAXCheckBoxRole)
            guard case .success(.some(true)) = AXValueExtractors.extractButtonStateResult(formant, runtime: ax)
            else { throw Failure.unavailable("combined_requires_formant") }
            let mode = try await control("Import Mode:")
            guard let prior: String = AXHelpers.getAttribute(mode, kAXValueAttribute, runtime: ax),
                  ["Additive", "Spectral", "Granular", "Sampler", "Add+Spec"].contains(prior)
            else { throw Failure.unavailable("combined_mode") }
            if prior != "Add+Spec" {
                previousMode = prior
                try await choose("Import Mode:", from: prior, to: "Add+Spec")
            }
        }

        func choose(_ name: String, from: String, to: String) async throws {
            let button = try await control(name)
            guard (AXHelpers.getAttribute(button, kAXValueAttribute, runtime: ax) as String?) == from,
                  try native.children(button).isEmpty, native.holdsTarget(),
                  OperationTraceContext.claimDeadlineEffect("alchemy_import_menu", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("combined_menu") }
            _ = AXHelpers.performAction(button, kAXPressAction, runtime: ax)
            try await Task.sleep(for: .milliseconds(180))
            let menus = try native.children(button)
            guard menus.count == 1, let menu = menus.first, AXHelpers.getRole(menu, runtime: ax) == kAXMenuRole else {
                throw Failure.unavailable("combined_menu_unavailable")
            }
            let items = try native.children(menu).filter {
                AXHelpers.getRole($0, runtime: ax) == kAXMenuItemRole && AXHelpers.getTitle($0, runtime: ax) == to
            }
            guard items.count == 1, let item = items.first, native.holdsTarget(),
                  (AXHelpers.getAttribute(item, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                  OperationTraceContext.claimDeadlineEffect("alchemy_import_choice", rejectTaskCancellationWithoutContext: true)
            else {
                if native.holdsTarget() { _ = AXHelpers.performAction(menu, kAXCancelAction, runtime: ax) }
                throw Failure.unavailable("combined_choice")
            }
            _ = AXHelpers.performAction(item, kAXPressAction, runtime: ax)
            if name == "Import Mode:" {
                try await Task.sleep(for: .milliseconds(160))
                guard native.holdsTarget(), (AXHelpers.getAttribute(button, kAXValueAttribute, runtime: ax) as String?) == to
                else { throw Failure.unavailable("combined_mode_unverified") }
            }
        }

        func restore(_ original: String) async throws {
            if let previousMode {
                try await choose("Import Mode:", from: "Add+Spec", to: previousMode)
            }
            if let scroll {
                try await position(scroll)
                let (_, bar) = try table()
                guard let value: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
                      abs(value - scroll) < 0.001 else { throw Failure.unavailable("combined_scroll_restore") }
            }
            try await native.switchView(from: "Controls", to: original)
            native.controlsRestored = true
        }
    }
}
