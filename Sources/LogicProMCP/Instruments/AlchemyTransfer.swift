import Foundation

extension AlchemyNative {
    /// Separate, unpredictable directories for input and readback rule out
    /// accidentally verifying a file supplied to Open. Save A Copy As can also
    /// create a companion directory with samples, retired with its export.
    private func withSettingFile<T>(_ leaf: String, body: (URL) async throws -> T) async throws -> T {
        let manager = FileManager.default
        guard let resolved = realpath(manager.temporaryDirectory.path, nil) else {
            throw Failure.unavailable("temporary_directory")
        }
        defer { free(resolved) }
        let parent = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            .appendingPathComponent("Conductor-" + UUID().uuidString, isDirectory: true)
        guard leaf == (leaf as NSString).lastPathComponent, !leaf.isEmpty, !leaf.contains(":"),
              !leaf.hasPrefix("."), leaf.utf8.count < 220 else { throw Failure.unavailable("unsafe_setting_name") }
        try manager.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: parent) }
        return try await body(parent.appendingPathComponent(leaf).appendingPathExtension("acp"))
    }

    func readback(publishingAnalysisFor: Set<String> = []) async throws -> AlchemySampleReadback.Observation {
        let setting = try presetName()
        return try await withSettingFile("Observation") { url in
            try await transfer(url, saving: true)
            let file = try AlchemyPanelFile(url: url, saving: false)
            let attributes = try url.resourceValues(forKeys: [.fileSizeKey])
            guard let size = attributes.fileSize, size > 0, size <= AlchemyLibrary.maximumPresetBytes else {
                throw Failure.unavailable("invalid_export_size")
            }
            let data = try Data(contentsOf: url)
            guard file.unchanged(), data.count == size, holdsTarget(),
                  try presetName() == setting else { throw Failure.unavailable("readback_changed") }
            return try AlchemySampleReadback.observe(AlchemyPatch(data: data), exportedAt: url,
                project: URL(string: slot.physical.document), publishingAnalysisFor: publishingAnalysisFor)
        }
    }

    func load(_ patch: AlchemyPatch, named name: String) async throws {
        try await loadData(patch.data, named: name)
    }

    // Only on an initialized instance. Directly loading in Controls drops
    // delay settings, macro labels and routes. Reopening in Editor can
    // instead clear the first loop crossfade.
    func loadForControlsRecall(_ selected: AlchemyInstalledPreset) async throws {
        let initial = try viewTitle()
        let restored = controlsRestored
        if initial == "Controls" {
            controlsRestored = false
            try await switchView(from: initial, to: "Editor")
        }
        let zoom = try viewTitle()
        guard Self.editorZoomTitles.contains(zoom) else {
            throw Failure.unavailable("controls_recall_view")
        }
        try await loadInstalled(selected)
        guard try viewTitle() == zoom, holdsTarget() else {
            throw Failure.unavailable("controls_recall_view")
        }
        controlsRestored = false
        try await switchView(from: zoom, to: "Controls")
        guard try viewTitle() == "Controls", try presetName() == selected.preset.name else {
            throw Failure.unavailable("controls_recall_view")
        }
        controlsRestored = restored && initial == "Controls"
    }

    func loadInstalled(_ selected: AlchemyInstalledPreset) async throws {
        guard selected.mediaUnchanged() else { throw AlchemySampleReadback.Failure.identity }
        try await loadData(selected.preset.data, named: selected.preset.name, installed: selected)
    }

    func loadFactory(_ preset: AlchemyLibrary.Preset) async throws {
        guard AlchemyFactoryProfile.resolve(preset) != nil else { throw AlchemyLibrary.Failure.invalidPreset }
        try await loadData(preset.data, named: preset.name)
    }

    private func loadData(_ data: Data, named name: String, installed: AlchemyInstalledPreset? = nil) async throws {
        try await withSettingFile(name) { url in
            try data.write(to: url, options: .withoutOverwriting)
            guard try Data(contentsOf: url) == data else { throw Failure.unavailable("staged_setting_changed") }
            try await transfer(url, saving: false, installed: installed)
            guard try presetName() == (installed?.settingName ?? name) else { throw Failure.unavailable("loaded_setting_name") }
        }
    }
}
