import ApplicationServices
import Darwin
import Foundation

/// Reject symlinks, hard links and nonregular files at each picker boundary.
enum AlchemyAnalysisFile {
    static func revision(of url: URL) -> String? {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { return nil }
        return AlchemyLibrary.revision(info)
    }
}

extension AlchemyNative {
    enum AnalysisMode: String {
        case additive = "Additive"
        case spectral = "Spectral"
        case combined = "Add+Spec"
    }

    // Engine controls occupy the source section. Import popups are in the
    // final section. Never search the intervening modulation and FX banks.
    static func analysisSourceRows(_ rows: Range<Int>) -> Range<Int> { rows.prefix(320) }

    static func analysisRows(_ rows: Range<Int>, label: String) -> Range<Int> {
        if label.hasPrefix("Formant Synth On ") || label.hasPrefix("Source On ") || label == "VA Phase A:" { return analysisSourceRows(rows) }
        return rows.suffix(128)
    }

    // Custom recall can replay further layer edits. Keep it single-window,
    // along with modes that lack a two-editor import check.
    static func permitsAnalysisImport(peerCount: Int, direct: Bool, source: String,
                                      mode: AnalysisMode, formant: Bool?) -> Bool {
        peerCount == 0 || (peerCount == 1 && direct && source == "a" && mode == .combined && formant == nil)
    }

    /// Use the named Controls file chooser independently of the graphical
    /// editor tab. Never infer a successful import from panel dismissal.
    func importAnalysis(_ input: AlchemySampleReadback.AdditiveInput, source: String, mode: AnalysisMode, formant: Bool? = nil,
                        directImport: Bool = false, userPreset: AlchemyLibrary.Preset? = nil) async throws {
        let sample = input.sample
        let original = try viewTitle()
        guard Self.permitsAnalysisImport(peerCount: peers.count, direct: directImport, source: source,
                                         mode: mode, formant: formant),
              AlchemyPatch.sourceIDs.contains(source), holdsTarget(), try presetName() == "Manual",
              (original == "Controls" || Self.editorZoomTitles.contains(original)), let revision = AlchemyAnalysisFile.revision(of: sample.url)
        else { throw Failure.unavailable("combined_context") }
        try AlchemySampleExpectation.withVerifiedInput(sample) {}
        controlsRestored = false
        let controls = CombinedControls(self)
        do {
            if original != "Controls" { try await switchView(from: original, to: "Controls") }
            try await controls.prepare(mode, formant: formant, startedInControls: original == "Controls")
            guard AlchemyAnalysisFile.revision(of: sample.url) == revision,
                  try presetName() == "Manual" else { throw Failure.unavailable("combined_input_changed") }
            if source != "a" {
                try await controls.switchSource(source, to: true)
                guard AlchemyAnalysisFile.revision(of: sample.url) == revision, try presetName() == "Manual" else {
                    throw Failure.unavailable("combined_input_changed")
                }
            }
            try await controls.choose("Source \(source.uppercased()) File:", from: "", to: "Import Audio")
            filePanelRestored = false
            do {
                try await AlchemyPanel.complete(app: app, editor: editor, host: identity, url: sample.url,
                    saving: false, runtime: runtime, peers: peers, target: slot.name, audio: true,
                    rebind: { self.rebindControls($0) }, selectedPreset: userPreset, permitted: {
                        self.holdsTarget(panel: true) && AlchemyAnalysisFile.revision(of: sample.url) == revision
                    })
                submitted = true
                filePanelRestored = true
            } catch let error as AlchemyPanel.Failure {
                submitted = submitted || error.submitted
                filePanelRestored = error.uiRestored
                throw Failure.unavailable(error.reason)
            }
        } catch {
            if filePanelRestored, holdsTarget() {
                try? await controls.restore(original)
            }
            throw error
        }
        try await controls.restore(original)
    }

    /// Edit the current analysis or an independent VA layer in place. Loading the whole patch would
    /// reanalyze the existing sound even though its audio was not edited.
    enum LayerEdit {
        case enabled(String, Bool)
        case synthesis(String, Bool)
        case phase(from: Int, to: Int)
        case sliders([AlchemyPatch.AnalysisSlider])
    }

    // Only a direct edit of the sole Add+Spec owner can use the two-window
    // path. Labels are resolved by AlchemyPatch, never supplied by the caller.
    static func permitsPeerEdit(_ edit: LayerEdit, combinedSource: String?) -> Bool {
        guard combinedSource == "a" else { return false }
        switch edit {
        case .synthesis(let source, _): return source == combinedSource
        case .sliders(let sliders):
            return !sliders.isEmpty && sliders.allSatisfy { $0.label.hasSuffix(" A:") }
        case .phase, .enabled: return false
        }
    }

    func editAnalysisLayer(_ edit: LayerEdit, combinedSource: String? = nil) async throws {
        let allowPeer = Self.permitsPeerEdit(edit, combinedSource: combinedSource)
        try await runAnalysisControls(allowPeer: allowPeer) { try await $0.apply(edit) }
    }

    /// Keep a single view through multi-step replay. Each operation must
    /// resolve its own live table because toggles can replace its rows.
    func withAnalysisControls(_ operation: @MainActor (CombinedControls) async throws -> Void) async throws {
        try await runAnalysisControls(allowPeer: false, operation)
    }

    private func runAnalysisControls(allowPeer: Bool,
                                     _ operation: @MainActor (CombinedControls) async throws -> Void) async throws {
        let original = try viewTitle()
        guard peers.isEmpty || (allowPeer && peers.count == 1), holdsTarget(),
              original == "Controls" || Self.editorZoomTitles.contains(original)
        else { throw Failure.unavailable("layer_context") }
        let controls = CombinedControls(self)
        controlsRestored = false
        do {
            if original != "Controls" { try await switchView(from: original, to: "Controls") }
            try controls.rememberScroll()
            try await operation(controls)
        } catch {
            if holdsTarget() { try? await controls.restore(original) }
            throw error
        }
        try await controls.restore(original)
    }

    @MainActor final class CombinedControls {
        let native: AlchemyNative
        private var previousFormant: (enabled: Bool, mode: String)?
        var previousMode: (prior: String, requested: String)?
        var scroll: Double?
        var ax: AXHelpers.Runtime { native.runtime.ax }
        init(_ native: AlchemyNative) { self.native = native }

        func apply(_ edit: LayerEdit) async throws {
            switch edit {
            case .sliders(let changes): try await applySliders(changes)
            case .synthesis(let source, let enabled):
                try await switchControl("Formant Synth On \(source.uppercased()):", to: enabled)
            case .enabled(let source, let enabled): try await switchSource(source, to: enabled)
            case .phase(let prior, let target): try await setPhase(from: prior, to: target)
            }
        }

        func table() throws -> (AXUIElement, AXUIElement) {
            guard native.holdsTarget() else { throw Failure.unavailable("combined_view") }
            return try editorTable()
        }

        func inspectVisibleTable(_ retained: AXUIElement) throws {
            guard native.canInspectVisiblePage(), CFEqual(try editorTable().0, retained) else {
                throw Failure.unavailable("controls_table_changed")
            }
        }

        private func editorTable() throws -> (AXUIElement, AXUIElement) {
            guard try native.viewTitle() == "Controls" else {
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

        func match(_ row: AXUIElement, in table: AXUIElement, name: String, role: String) throws -> AXUIElement? {
            matchNodes(try cellElements(row, in: table), name: name, role: role)
        }

        private func matchNodes(_ nodes: [AXUIElement], name: String, role: String) -> AXUIElement? {
            guard nodes.count == (role == kAXSliderRole ? 3 : 2),
                  (AXHelpers.getAttribute(nodes[0], kAXValueAttribute, runtime: ax) as String?) == name,
                  AXHelpers.getRole(nodes[0], runtime: ax) == kAXStaticTextRole,
                  role != kAXSliderRole || AXHelpers.getRole(nodes[1], runtime: ax) == kAXGroupRole,
                  let last = nodes.last, AXHelpers.getRole(last, runtime: ax) == role else { return nil }
            return last
        }

        static func importRows(mode: [Int], formant: [Int]) throws -> (mode: Int, formant: Int) {
            guard mode.count == 1, formant.count == 1, mode[0] != formant[0] else {
                throw Failure.unavailable("combined_control")
            }
            return (mode[0], formant[0])
        }

        func control(_ name: String, role: String = kAXPopUpButtonRole,
                     requireFormant: Bool = false) async throws -> AXUIElement {
            try await locate(name, role: role, requireFormant: requireFormant).button
        }

        private enum LookupFailure: Error { case staleFormantRole }

        // After import and reconnect Logic can expose checkboxes as generic
        // buttons. That role can only request a new lookup, never a press.
        static func needsFormantRefresh(mode: [Int], checkboxes: [Int], buttons: [Int]) -> Bool {
            mode.count == 1 && checkboxes.isEmpty && buttons.count == 1 && mode[0] != buttons[0]
        }

        private struct Location {
            let button: AXUIElement
            let index: Int
            let count: Int
            let formantIndex: Int?
        }

        private func locate(_ name: String, role: String = kAXPopUpButtonRole,
                            requireFormant: Bool = false) async throws -> Location {
            let context = try table()
            let table = context.0
            guard let rows: [AXUIElement] = AXHelpers.getAttribute(table, kAXRowsAttribute, runtime: ax),
                  (1...2048).contains(rows.count) else { throw Failure.unavailable("combined_rows") }
            // Initialized patches expose source switches and VA sliders before the import
            // menus. Always resolve a unique live label and role before use.
            var hits = [Int]()
            var formants = [Int]()
            var buttons = [Int]()
            let formantLabel = "Import Mode Formant:"
            let candidates = AlchemyNative.analysisRows(rows.indices, label: name)
            try await visitVisible(context, rows, candidates) { index, row in
                let nodes = try cellElements(row, in: table)
                if matchNodes(nodes, name: name, role: role) != nil { hits.append(index) }
                if requireFormant, matchNodes(nodes, name: formantLabel, role: kAXCheckBoxRole) != nil {
                    formants.append(index)
                } else if requireFormant, matchNodes(nodes, name: formantLabel, role: kAXButtonRole) != nil {
                    buttons.append(index)
                }
            }
            guard hits.count == 1, let index = hits.first else { throw Failure.unavailable("combined_control") }
            if !buttons.isEmpty {
                guard Self.needsFormantRefresh(mode: hits, checkboxes: formants, buttons: buttons) else {
                    throw Failure.unavailable("combined_control")
                }
                throw LookupFailure.staleFormantRole
            }
            // Center the row using the actual viewport. A fixed offset
            // overshoots early rows such as Source On B after a view switch.
            guard let shown: [AXUIElement] = AXHelpers.getAttribute(table, kAXVisibleRowsAttribute, runtime: ax),
                  !shown.isEmpty, shown.count <= rows.count else { throw Failure.unavailable("combined_viewport") }
            var targets = [index]
            if requireFormant { targets.append(try Self.importRows(mode: hits, formant: formants).formant) }
            let range = try AlchemyNative.viewportRange(rows, shown, equal: { CFEqual($0, $1) })
            if !targets.allSatisfy({ range.dropFirst().dropLast().contains($0) }) {
                let span = Double(max(1, rows.count - shown.count))
                let center = (Double(index) - Double(shown.count - 1) / 2) / span
                try await position(min(1, max(0, center)), revealing: rows[index], using: context)
            }
            guard CFEqual(try self.table().0, table) else { throw Failure.unavailable("combined_visibility") }
            let live = try visibleRows(table, count: rows.count, indices: targets)
            guard targets.allSatisfy({ CFEqual(live[$0], rows[$0]) }),
                  let node = try match(rows[index], in: table, name: name, role: role),
                  let current = try match(rows[index], in: table, name: name, role: role), CFEqual(current, node),
                  (AXHelpers.getAttribute(node, kAXEnabledAttribute, runtime: ax) as Bool?) == true
            else { throw Failure.unavailable("combined_visibility") }
            if requireFormant {
                // Both controls live in the same import section. Never retain
                // their cell children across a scroll or a change of view.
                guard let check = try match(rows[targets[1]], in: table, name: formantLabel, role: kAXCheckBoxRole),
                      (AXHelpers.getAttribute(check, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                      case .success(.some(_)) = AXValueExtractors.extractButtonStateResult(check, runtime: ax)
                else { throw Failure.unavailable("combined_requires_formant") }
            }
            return Location(button: node, index: index, count: rows.count, formantIndex: formants.first)
        }

        func setPhase(from prior: Int, to target: Int) async throws {
            let slider = try await control("VA Phase A:", role: kAXSliderRole)
            func value(_ key: String) -> Double? {
                (AXHelpers.getAttribute(slider, key, runtime: ax) as NSNumber?)?.doubleValue
            }
            guard (0...10000).contains(target), value(kAXMinValueAttribute) == 0,
                  value(kAXMaxValueAttribute) == 10000, value(kAXValueAttribute) == Double(prior),
                  native.holdsTarget(), try native.presetName() == "Manual",
                  OperationTraceContext.claimDeadlineEffect("alchemy_layer_phase", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("combined_phase_context") }
            native.submitted = true
            _ = AXHelpers.setAttribute(slider, kAXValueAttribute, NSNumber(value: target), runtime: ax)
            try await Task.sleep(for: .milliseconds(300))
            guard native.holdsTarget(), value(kAXValueAttribute) == Double(target)
            else { throw Failure.unavailable("combined_phase_readback") }
        }

        /// This first click already changes the sound, even if a subsequent
        /// file picker fails. Check the prior state before claiming the write.
        func switchSource(_ source: String, to enabled: Bool) async throws {
            try await switchControl("Source On \(source.uppercased()):", to: enabled)
        }

        func switchControl(_ name: String, to enabled: Bool) async throws {
            let button = try await control(name, role: kAXCheckBoxRole)
            guard case .success(.some(let prior)) = AXValueExtractors.extractButtonStateResult(button, runtime: ax), prior != enabled,
                  native.holdsTarget(), try native.presetName() == "Manual",
                  OperationTraceContext.claimDeadlineEffect("alchemy_enable_source", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("combined_source_context") }
            native.submitted = true
            _ = AXHelpers.performAction(button, kAXPressAction, runtime: ax)
            try await native.waitForAlchemyLayout(context: "combined_source")
            // Source activation can rebuild the table. If the original row
            // survived, verify its identity, current label and value directly.
            // Otherwise locate it again without repeating the press.
            let (current, _) = try table()
            if let visible: [AXUIElement] = AXHelpers.getAttribute(current, kAXVisibleRowsAttribute, runtime: ax) {
                let matches = try visible.compactMap { try match($0, in: current, name: name, role: kAXCheckBoxRole) }
                if matches.count == 1, let retained = matches.first, CFEqual(retained, button),
                   case .success(.some(let value)) = AXValueExtractors.extractButtonStateResult(retained, runtime: ax), value == enabled,
                   native.holdsTarget() { return }
            }
            let updated = try await control(name, role: kAXCheckBoxRole)
            guard case .success(.some(let value)) = AXValueExtractors.extractButtonStateResult(updated, runtime: ax), value == enabled,
                  native.holdsTarget() else { throw Failure.unavailable("combined_source_enable") }
        }

        func rememberScroll() throws {
            let (_, bar) = try table()
            guard let value: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
                  (0...1).contains(value) else { throw Failure.unavailable("combined_scroll") }
            scroll = value
        }

        private func importLocation(startedInControls: Bool) async throws -> Location {
            do {
                return try await locate("Import Mode:", requireFormant: true)
            } catch LookupFailure.staleFormantRole {
                guard startedInControls, !native.submitted, native.settingPanelsRestored,
                      native.holdsTarget(), try native.presetName() == "Manual",
                      let scroll else { throw Failure.unavailable("combined_control") }
                try Task.checkCancellation()
                let layout = try native.measuredLayout()
                guard layout.title == "Controls" else { throw Failure.unavailable("combined_view") }
                try await position(scroll)
                try await native.switchView(from: "Controls", to: "Editor")
                let zoom = try native.viewTitle()
                guard AlchemyNative.editorZoomTitles.contains(zoom), native.holdsTarget(),
                      try native.presetName() == "Manual" else { throw Failure.unavailable("combined_view") }
                try await native.switchView(from: zoom, to: "Controls")
                guard native.holdsTarget(), try native.presetName() == "Manual",
                      native.restoreControlsWidth(layout, setting: "Manual") else {
                    native.controlsScrollRestored = false
                    throw Failure.unavailable("combined_restore")
                }
                // Discard every old AX element. Do not repeat a mode choice,
                // source activation or file selection on any failure.
                do {
                    return try await locate("Import Mode:", requireFormant: true)
                } catch LookupFailure.staleFormantRole {
                    throw Failure.unavailable("combined_control")
                }
            }
        }

        func prepare(_ requested: AnalysisMode, formant: Bool?, startedInControls: Bool) async throws {
            try rememberScroll()
            let mode = try await importLocation(startedInControls: startedInControls)
            guard let prior: String = AXHelpers.getAttribute(mode.button, kAXValueAttribute, runtime: ax),
                  ["Additive", "Spectral", "Granular", "Sampler", "Add+Spec"].contains(prior)
            else { throw Failure.unavailable("combined_mode") }
            if formant == nil, try !formantControl(mode, expecting: prior).1 {
                throw Failure.unavailable("combined_requires_formant")
            }
            if prior != requested.rawValue {
                previousMode = (prior, requested.rawValue)
                try await choose(mode, name: "Import Mode:", from: prior, to: requested.rawValue)
            }
            let (_, enabled) = try formantControl(mode, expecting: requested.rawValue)
            guard let formant else {
                guard enabled else { throw Failure.unavailable("combined_requires_formant") }
                return
            }
            if enabled != formant {
                previousFormant = (enabled, requested.rawValue)
                try await setFormant(mode, mode: requested.rawValue, to: formant)
            }
        }

        private func formantControl(_ location: Location, expecting mode: String) throws -> (AXUIElement, Bool) {
            let current = try table().0
            guard let index = location.formantIndex else { throw Failure.unavailable("import_formant_unavailable") }
            let rows = try visibleRows(current, count: location.count, indices: [location.index, index])
            guard let popup = try match(rows[location.index], in: current, name: "Import Mode:", role: kAXPopUpButtonRole),
                  (AXHelpers.getAttribute(popup, kAXValueAttribute, runtime: ax) as String?) == mode,
                  let check = try match(rows[index], in: current, name: "Import Mode Formant:", role: kAXCheckBoxRole),
                  (AXHelpers.getAttribute(check, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                  case .success(.some(let enabled)) = AXValueExtractors.extractButtonStateResult(check, runtime: ax)
            else { throw Failure.unavailable("import_formant_unavailable") }
            return (check, enabled)
        }

        private func setFormant(_ location: Location, mode: String, to enabled: Bool) async throws {
            let (check, prior) = try formantControl(location, expecting: mode)
            if prior == enabled { return }
            guard native.holdsTarget(), try native.presetName() == "Manual",
                  OperationTraceContext.claimDeadlineEffect("alchemy_import_formant", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("import_formant_target") }
            _ = AXHelpers.performAction(check, kAXPressAction, runtime: ax)
            try await Task.sleep(for: .milliseconds(250))
            guard try formantControl(location, expecting: mode).1 == enabled
            else { throw Failure.unavailable("import_formant_unverified") }
        }

        func choose(_ name: String, from: String, to: String) async throws {
            let location = try await locate(name)
            try await choose(location, name: name, from: from, to: to)
        }

        // A popup may keep returning children after its row has been rebuilt.
        // Require the same live hierarchy on both sides of the item lookup.
        static func importItem<Node>(menu: Node, equal: (Node, Node) -> Bool,
                                     currentMenu: () throws -> Node?, choices: () throws -> [Node],
                                     enabled: (Node) -> Bool, claim: () -> Bool) throws -> Node {
            func observed() throws -> Node {
                try Task.checkCancellation()
                guard let current = try currentMenu(), equal(current, menu) else {
                    throw Failure.unavailable("combined_menu_unavailable")
                }
                let matches = try choices()
                guard matches.count == 1, let item = matches.first, enabled(item) else {
                    throw Failure.unavailable("combined_choice")
                }
                return item
            }
            let first = try observed()
            let item = try observed()
            guard equal(first, item), let current = try currentMenu(), equal(current, menu),
                  !Task.isCancelled, claim() else { throw Failure.unavailable("combined_choice") }
            return item
        }

        // Bind a synchronously opened popup before the first suspension.
        // Cancellation may retire only that menu on the original live row.
        // A delayed popup can be acquired for normal use after the wait,
        // but its ownership cannot be inferred during cancellation.
        static func presentedMenu<Node>(
            press: Result<Void, AXHelpers.AXActionError>,
            current: () throws -> Node?, equal: (Node, Node) -> Bool,
            pause: @MainActor () async throws -> Void, cancel: (Node) -> Void
        ) async throws -> Node {
            // Logic can return cannotComplete while tracking an open menu.
            // Never press twice or adopt a late menu after an uncertain press.
            let opened: Node?
            switch press {
            case .success:
                opened = try current()
            case .failure(.status(let status)) where status == AXHelpers.AXStatusError(raw: AXError.cannotComplete.rawValue):
                guard let immediate = try current() else { throw Failure.unavailable("combined_menu_unavailable") }
                opened = immediate
            case .failure:
                throw Failure.unavailable("combined_menu_unavailable")
            }
            do {
                try await pause()
                try Task.checkCancellation()
            } catch {
                if let opened, let live = try? current(), equal(opened, live) {
                    cancel(opened)
                }
                throw error
            }
            guard let live = try current(), opened.map({ equal($0, live) }) ?? true else {
                throw Failure.unavailable("combined_menu_unavailable")
            }
            return live
        }

        private func choose(_ location: Location, name: String, from: String, to: String) async throws {
            let button = location.button
            let original = try table().0
            let row = try visibleRows(original, count: location.count, indices: [location.index])[location.index]
            func currentButton() throws -> Bool {
                let live = try table().0
                guard CFEqual(original, live) else { return false }
                let rows = try visibleRows(live, count: location.count, indices: [location.index])
                guard CFEqual(rows[location.index], row),
                      let popup = try match(row, in: live, name: name, role: kAXPopUpButtonRole),
                      CFEqual(popup, button),
                      (AXHelpers.getAttribute(popup, kAXValueAttribute, runtime: ax) as String?) == from,
                      (AXHelpers.getAttribute(popup, kAXEnabledAttribute, runtime: ax) as Bool?) == true
                else { return false }
                return native.holdsTarget() && FocusOwner.permitsSetting(app: native.app, editor: native.editor,
                    project: native.slot.physical.window, peers: native.peers, ax: ax)
            }
            func currentMenu() throws -> AXUIElement? {
                guard try currentButton() else { return nil }
                let menus = try native.children(button)
                guard menus.count == 1, let menu = menus.first,
                      AXHelpers.getRole(menu, runtime: ax) == kAXMenuRole else { return nil }
                return menu
            }
            guard try currentButton(), try native.children(button).isEmpty,
                  OperationTraceContext.claimDeadlineEffect("alchemy_import_menu", rejectTaskCancellationWithoutContext: true)
            else { throw Failure.unavailable("combined_menu") }
            // Do not restore a mode or move a scrollbar beneath an unconfirmed popup.
            native.filePanelRestored = false
            let press = AXHelpers.performActionResult(button, kAXPressAction, runtime: ax)
            func cancelMenu(_ owned: AXUIElement) {
                _ = AXHelpers.performAction(owned, kAXCancelAction, runtime: ax)
                if (try? currentButton()) == true, (try? native.children(button).isEmpty) == true,
                   (try? currentButton()) == true {
                    native.filePanelRestored = true
                }
            }
            let menu = try await Self.presentedMenu(press: press, current: currentMenu, equal: { CFEqual($0, $1) },
                pause: { try await Task.sleep(for: .milliseconds(180)) }, cancel: cancelMenu)
            let item: AXUIElement
            do {
                item = try Self.importItem(menu: menu, equal: { CFEqual($0, $1) }, currentMenu: currentMenu,
                    choices: {
                        try self.native.children(menu).filter {
                            AXHelpers.getRole($0, runtime: self.ax) == kAXMenuItemRole &&
                            AXHelpers.getTitle($0, runtime: self.ax) == to
                        }
                    }, enabled: { (AXHelpers.getAttribute($0, kAXEnabledAttribute, runtime: self.ax) as Bool?) == true },
                    claim: {
                        self.native.holdsTarget() && OperationTraceContext.claimDeadlineEffect(
                            "alchemy_import_choice", rejectTaskCancellationWithoutContext: true)
                    })
            } catch {
                if let live = try? currentMenu(), CFEqual(menu, live) {
                    cancelMenu(menu)
                }
                throw error
            }
            _ = AXHelpers.performAction(item, kAXPressAction, runtime: ax)
            if name == "Import Mode:" {
                // Reacquire only the previously identified row. Never scroll the
                // bank or press the item again while the menu is retiring.
                try await Self.confirmMode(from: from, to: to) {
                    let current = try self.table().0
                    let rows = try self.visibleRows(current, count: location.count, indices: [location.index])
                    guard let popup = try self.match(rows[location.index], in: current, name: name, role: kAXPopUpButtonRole),
                          (AXHelpers.getAttribute(popup, kAXEnabledAttribute, runtime: self.ax) as Bool?) == true
                    else { throw Failure.unavailable("combined_mode_row_changed") }
                    let value: String? = AXHelpers.getAttribute(popup, kAXValueAttribute, runtime: self.ax)
                    guard self.native.holdsTarget() else { throw Failure.unavailable("combined_view") }
                    return value
                }
                native.filePanelRestored = true
            }
        }

        static func confirmMode(from prior: String, to requested: String,
                                pause: (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
                                read: () throws -> String?) async throws {
            for delay in [160, 320, 640] {
                try await pause(delay)
                try Task.checkCancellation()
                let value = try read()
                if value == requested { return }
                guard value == nil || value == prior else { break }
            }
            throw Failure.unavailable("combined_mode_unverified")
        }

        func restore(_ original: String) async throws {
            if let previousFormant {
                let location = try await locate("Import Mode:", requireFormant: true)
                try await setFormant(location, mode: previousFormant.mode, to: previousFormant.enabled)
                if let previousMode {
                    let current = try table().0
                    let rows = try visibleRows(current, count: location.count, indices: [location.index])
                    guard let button = try match(rows[location.index], in: current, name: "Import Mode:", role: kAXPopUpButtonRole)
                    else { throw Failure.unavailable("combined_mode_row_changed") }
                    let refreshed = Location(button: button, index: location.index, count: rows.count, formantIndex: location.formantIndex)
                    try await choose(refreshed, name: "Import Mode:", from: previousMode.requested, to: previousMode.prior)
                }
            } else if let previousMode {
                try await choose("Import Mode:", from: previousMode.requested, to: previousMode.prior)
            }
            if let scroll {
                try await position(scroll)
                let (_, bar) = try table()
                guard let value: Double = AXHelpers.getAttribute(bar, kAXValueAttribute, runtime: ax),
                      abs(value - scroll) < 0.001 else { throw Failure.unavailable("combined_scroll_restore") }
            }
            if original != "Controls" { try await native.switchView(from: "Controls", to: original) }
            guard try native.viewTitle() == original else { throw Failure.unavailable("combined_restore") }
            native.controlsRestored = true
        }
    }
}
