import ApplicationServices
import Foundation

extension AlchemyNative {
    /// Separate, unpredictable directories for input and readback rule out
    /// accidentally verifying a file supplied to Open. Save A Copy As can also
    /// create a companion directory with samples, retired with its export.
    private func withSettingFile<T>(_ leaf: String, body: (AlchemyPanelFile) async throws -> T) async throws -> T {
        let manager = FileManager.default
        guard let resolved = realpath(manager.temporaryDirectory.path, nil) else {
            throw Failure.unavailable("temporary_directory")
        }
        defer { free(resolved) }
        let parent = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            .appendingPathComponent("Conductor-" + UUID().uuidString, isDirectory: true)
        guard leaf == (leaf as NSString).lastPathComponent, !leaf.isEmpty, !leaf.contains(":"),
              !leaf.hasPrefix("."), leaf.utf8.count < 220,
              leaf.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw Failure.unavailable("unsafe_setting_name")
        }
        try manager.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let url = parent.appendingPathComponent(leaf).appendingPathExtension("acp")
        let reservation = try AlchemyPanelFile(url: url, saving: true)
        defer {
            if reservation.sameFolder() { try? manager.removeItem(at: parent) }
        }
        return try await body(reservation)
    }

    func readback(publishingAnalysisFor: Set<String> = [], reloading: AlchemyPatch? = nil) async throws -> AlchemySampleReadback.Observation {
        let setting = try presetName()
        return try await withSettingFile("Observation") { destination in
            let url = destination.url
            try await transfer(destination)
            guard destination.sameFolder() else { throw Failure.unavailable("readback_changed") }
            let file = try AlchemyPanelFile(url: url, saving: false)
            guard file.validPresetSize else { throw Failure.unavailable("invalid_export_size") }
            let data = try file.presetBytes()
            guard destination.sameFolder(), holdsTarget(),
                  try presetName() == setting else { throw Failure.unavailable("readback_changed") }
            return try AlchemySampleReadback.observe(AlchemyPatch(data: data), exportedAt: url,
                project: URL(string: slot.physical.document), publishingAnalysisFor: publishingAnalysisFor, reloading: reloading)
        }
    }

    func load(_ patch: AlchemyPatch, named name: String, samples: AlchemySampleExpectation,
              inputs: [AlchemyLibrary.Sample] = [], userPreset: AlchemyLibrary.Preset? = nil) async throws {
        let project = URL(string: slot.physical.document)
        let check: @MainActor () -> Bool = {
            samples.permitsLoad(inputs: inputs) {
                try AlchemySampleReadback.observe(patch, exportedAt: nil, project: project)
            }
        }
        // In Controls, Logic 13.0.1 clears the eight automatic macro label
        // flags when loading an Add+Spec pair. Preserve the original ACP and
        // verify the exact settings after returning to the starting view.
        if patch.layeredCombinedSources.count == 2 {
            try await loadInEditor(named: name, keepControlsView: false) { zoom, setting in
                try await loadData(patch.data, named: name, editor: (zoom, setting),
                                   userPreset: userPreset, checkMedia: check)
            }
        } else {
            try await loadData(patch.data, named: name, userPreset: userPreset, checkMedia: check)
        }
    }

    // Logic 13 can silently drop routes and change effect settings on a
    // direct Controls load. Load initialized factory instances in Editor.
    // The crossfade opt-in also finishes in Controls when starting in Editor.
    func loadInstalled(_ selected: AlchemyInstalledPreset, keepControlsView: Bool) async throws {
        try await loadInEditor(named: selected.settingName, keepControlsView: keepControlsView) { zoom, setting in
            guard selected.mediaUnchanged() else { throw AlchemySampleReadback.Failure.identity }
            try await loadData(selected.preset.data, named: selected.preset.name, installed: selected,
                               editor: (zoom, setting))
        }
    }

    func loadFactory(_ preset: AlchemyLibrary.Preset) async throws {
        guard AlchemyFactoryProfile.resolve(preset) != nil else { throw AlchemyLibrary.Failure.invalidPreset }
        try await loadInEditor(named: preset.name, keepControlsView: false) { zoom, setting in
            try await loadData(preset.data, named: preset.name, profile: preset, editor: (zoom, setting))
        }
    }

    nonisolated static func factoryEditorMatches(initial: String, current: String,
                                                 previousSetting: String, currentSetting: String) -> Bool {
        editorZoomTitles.contains(current) && (initial == "Controls" || initial == current)
            && !previousSetting.isEmpty && previousSetting.utf8.elementsEqual(currentSetting.utf8)
    }

    // Returning from Editor can narrow the Controls window. Restore only
    // lost width, never move a window or override a changed height or zoom.
    nonisolated static func narrowedControls(_ original: EditorLayout, _ current: EditorLayout) -> Bool {
        original.title == "Controls" && current.title == "Controls"
            && original.origin == current.origin && original.size.height == current.size.height
            && current.size.width < original.size.width
    }

    func restoreControlsWidth(_ original: EditorLayout, setting: String) -> Bool {
        guard settingPanelsRestored, holdsTarget(), let current = try? measuredLayout() else { return false }
        if current == original { return true }
        var size = original.size
        guard Self.narrowedControls(original, current),
              AXHelpers.isAttributeSettable(editor, kAXSizeAttribute, runtime: runtime.ax) == true,
              let value = AXValueCreate(.cgSize, &size),
              (try? measuredLayout()) == current, (try? presetName()) == setting, holdsTarget(),
              OperationTraceContext.claimDeadlineEffect("alchemy_controls_width", rejectTaskCancellationWithoutContext: true),
              AXHelpers.setAttribute(editor, kAXSizeAttribute, value, runtime: runtime.ax)
        else { return false }
        return holdsTarget() && (try? measuredLayout()) == original && (try? presetName()) == setting && holdsTarget()
    }

    private func loadInEditor(named name: String, keepControlsView: Bool,
                              load: @MainActor (String, String) async throws -> Void) async throws {
        let initial = try measuredLayout()
        let restored = controlsRestored
        let switching = initial.title == "Controls"
        let previous = try presetName()
        if switching { controlsRestored = false }
        do {
            if switching { try await switchView(from: initial.title, to: "Editor") }
            let zoom = try viewTitle()
            guard holdsTarget(), Self.factoryEditorMatches(initial: initial.title, current: zoom,
                previousSetting: previous, currentSetting: try presetName()) else {
                throw Failure.unavailable("controls_recall_view")
            }
            try await load(zoom, previous)
            guard holdsTarget(), try viewTitle() == zoom, try presetName() == name else {
                throw Failure.unavailable("controls_recall_view")
            }
            if switching || keepControlsView {
                controlsRestored = false
                try await switchView(from: zoom, to: "Controls")
                guard holdsTarget(), try viewTitle() == "Controls", try presetName() == name else {
                    throw Failure.unavailable("controls_recall_view")
                }
                controlsRestored = restored && switching && restoreControlsWidth(initial, setting: name)
            }
        } catch {
            // Never submit again or switch an uncertain post-write setting.
            if switching, !submitted, settingPanelsRestored, holdsTarget(),
               (try? presetName()) == previous, let current = try? viewTitle(),
               Self.editorZoomTitles.contains(current) {
                try? await switchView(from: current, to: "Controls")
                controlsRestored = restored && holdsTarget() && (try? measuredLayout()) == initial
            }
            throw error
        }
    }

    private func loadData(_ data: Data, named name: String, installed: AlchemyInstalledPreset? = nil,
                          profile: AlchemyLibrary.Preset? = nil, editor: (zoom: String, setting: String)? = nil,
                          userPreset: AlchemyLibrary.Preset? = nil,
                          checkMedia: @MainActor () -> Bool = { true }) async throws {
        try await withSettingFile(name) { destination in
            let url = destination.url
            try data.write(to: url, options: .withoutOverwriting)
            guard destination.sameFolder() else { throw Failure.unavailable("staged_setting_changed") }
            let file = try AlchemyPanelFile(url: url, saving: false)
            guard try file.presetBytes() == data else { throw Failure.unavailable("staged_setting_changed") }
            if installed != nil || profile != nil || editor != nil {
                // Check again after media validation and staging.
                guard let editor, holdsTarget(),
                      Self.factoryEditorMatches(initial: editor.zoom, current: try viewTitle(),
                          previousSetting: editor.setting, currentSetting: try presetName()) else {
                    throw Failure.unavailable("controls_recall_view")
                }
            }
            try await transfer(file, installed: installed, selected: profile ?? userPreset, checkMedia: checkMedia)
            guard try presetName() == (installed?.settingName ?? name) else { throw Failure.unavailable("loaded_setting_name") }
        }
    }
}
