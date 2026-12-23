@preconcurrency import ApplicationServices
import Darwin
import Foundation

/// This is a second check at the UI boundary. The caller owns the library
/// policy, private export directory and independent verification of the file.
struct AlchemyPanelFile {
    let url: URL
    let saving: Bool
    private let folder: stat
    private let source: stat?

    init(url: URL, saving: Bool, audio: Bool = false) throws {
        let parent = url.deletingLastPathComponent()
        var directory = stat(), file = stat()
        guard Self.local(url), !audio || !saving, url.pathExtension.lowercased() == (audio ? "wav" : "acp"),
              !url.deletingPathExtension().lastPathComponent.isEmpty,
              url.path.utf8.count <= 4096, url.path.rangeOfCharacter(from: .controlCharacters) == nil,
              !url.pathComponents.contains(".."), !url.pathComponents.contains("."),
              parent.path.withCString({ lstat($0, &directory) }) == 0,
              directory.st_mode & S_IFMT == S_IFDIR else { throw AlchemyPanel.Refusal("invalid_acp_path") }
        if saving {
            // fileExists follows symlinks. A dangling symlink is a collision too.
            guard Self.vacant(url) else { throw AlchemyPanel.Refusal("acp_destination_occupied") }
            source = nil
        } else {
            guard url.path.withCString({ lstat($0, &file) }) == 0,
                  file.st_mode & S_IFMT == S_IFREG, file.st_nlink == 1, file.st_size > 0,
                  FileManager.default.isReadableFile(atPath: url.path) else {
                throw AlchemyPanel.Refusal("acp_source_unavailable")
            }
            source = file
        }
        self.url = url
        self.saving = saving
        self.folder = directory
    }

    var navigationPath: String {
        saving ? url.deletingLastPathComponent().path + "/" : url.path
    }

    func sameFolder() -> Bool {
        var directory = stat()
        return url.deletingLastPathComponent().path.withCString({ lstat($0, &directory) }) == 0 &&
            directory.st_mode & S_IFMT == S_IFDIR && directory.st_dev == folder.st_dev &&
            directory.st_ino == folder.st_ino
    }

    func unchanged() -> Bool {
        guard sameFolder() else { return false }
        guard let source else { return Self.vacant(url) }
        var file = stat()
        return url.path.withCString({ lstat($0, &file) }) == 0 &&
            file.st_mode & S_IFMT == S_IFREG && file.st_nlink == 1 &&
            AlchemyLibrary.revision(file) == AlchemyLibrary.revision(source)
    }

    var validPresetSize: Bool {
        guard let source else { return false }
        return source.st_size > 0 && source.st_size <= Int64(AlchemyLibrary.maximumPresetBytes)
    }

    // Use the revision captured before the panel opened for staged inputs.
    // Exports get their own revision after Save A Copy As has retired.
    func presetBytes() throws -> Data {
        guard let source, url.pathExtension.lowercased() == "acp", unchanged() else {
            throw AlchemyLibrary.Failure.stalePreset
        }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw AlchemyLibrary.Failure.stalePreset }
        defer { close(fd) }
        let data = try AlchemyLibrary.bytes(fd, maximum: AlchemyLibrary.maximumPresetBytes,
                                            version: AlchemyLibrary.revision(source), failure: .stalePreset)
        guard unchanged() else { throw AlchemyLibrary.Failure.stalePreset }
        return data
    }

    func matches(_ selection: [URL]) -> Bool {
        guard !selection.isEmpty, selection.allSatisfy(Self.local) else { return false }
        var exact = 0
        for selected in selection {
            if !saving, let id = try? selected.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
               let expected = try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
               id.isEqual(expected) {
                exact += 1
                continue
            }
            // AppKit supplies file-reference URLs. Paths, names and a matching
            // Where popup cannot prove the selected directory or file.
            var relation = FileManager.URLRelationship.other
            do {
                try FileManager.default.getRelationship(&relation, ofDirectoryAt: selected,
                    toItemAt: saving ? url.deletingLastPathComponent() : url)
            } catch { return false }
            switch relation {
            case .contains: continue
            case .same where saving: exact += 1
            default: return false
            }
        }
        return exact == 1
    }

    static func local(_ url: URL) -> Bool {
        url.isFileURL && (url.host == nil || url.host == "" || url.host == "localhost")
            && url.query == nil && url.fragment == nil && url.user == nil && url.password == nil && url.port == nil
    }

    private static func vacant(_ url: URL) -> Bool {
        var info = stat()
        return url.path.withCString { lstat($0, &info) == -1 && errno == ENOENT }
    }
}

extension AlchemyPanel {
    /// Only the canonical selection is meaningful. Walking visible rows
    /// would accept an unselected match and scale with the user's library.
    func selected(_ panel: AXUIElement, file: AlchemyPanelFile) throws -> Bool {
        let content = try unique(in: controls(panel), role: kAXSplitGroupRole)
        let views = try children(content)
        let browsers = try views.filter { try role($0) == kAXBrowserRole && identifier($0) == "ColumnView" }
        let areas = try views.filter { try role($0) == kAXScrollAreaRole }
        let outlines = try areas.flatMap { try children($0) }.filter {
            try role($0) == kAXOutlineRole && identifier($0) == "ListView"
        }
        if browsers.count == 1 && outlines.isEmpty {
            return try file.matches(columnSelection(browsers[0]))
        }
        guard !file.saving, browsers.isEmpty, outlines.count == 1 else {
            throw Refusal("unverified_panel_view")
        }
        let rows = try array(outlines[0], kAXSelectedRowsAttribute)
        guard rows.count == 1, try role(rows[0]) == kAXRowRole,
              flag(rows[0], kAXSelectedAttribute) else { return false }
        let cells = try children(rows[0]).filter { try role($0) == kAXCellRole }
        let fields = try cells.flatMap { try children($0) }.filter { try role($0) == kAXTextFieldRole }
        guard fields.count == 1, flag(fields[0], kAXSelectedAttribute),
              let selected = try selectedURL(fields[0]) else { return false }
        return file.matches([selected])
    }

    private func columnSelection(_ browser: AXUIElement) throws -> [URL] {
        let columns = try array(browser, kAXColumnsAttribute)
        guard columns.count <= 64 else { throw Refusal("panel_column_limit") }
        var seen: [AXUIElement] = []
        var result: [URL] = []
        for column in columns {
            guard !seen.contains(where: { CFEqual($0, column) }), try role(column) == kAXScrollAreaRole else {
                throw Refusal("ambiguous_panel_column")
            }
            seen.append(column)
            let list = try unique(in: children(column), role: kAXListRole)
            let groups = try array(list, kAXSelectedChildrenAttribute)
            guard groups.count <= 1 else { throw Refusal("ambiguous_panel_selection") }
            if let group = groups.first {
                let field = try unique(in: children(group), role: kAXTextFieldRole)
                guard let item = try selectedURL(field) else { throw Refusal("panel_selection_url") }
                result.append(item)
            }
        }
        return result
    }

    private func selectedURL(_ field: AXUIElement) throws -> URL? {
        let read: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(
            field, kAXURLAttribute, runtime: runtime.ax)
        guard case .success(.some(let value)) = read, CFGetTypeID(value) == CFURLGetTypeID() else {
            throw Refusal("panel_selection_url")
        }
        return value as? URL
    }

    func controls(_ panel: AXUIElement) throws -> [AXUIElement] {
        try children(unique(in: children(panel), role: kAXSplitGroupRole))
    }

    func unique(in elements: [AXUIElement], role name: String, id: String? = nil) throws -> AXUIElement {
        let hits = try elements.filter { element in
            guard try role(element) == name else { return false }
            guard let id else { return true }
            return try identifier(element) == id
        }
        guard hits.count == 1 else { throw Refusal("panel_control_missing_or_ambiguous_" + (id ?? name)) }
        return hits[0]
    }

    func children(_ element: AXUIElement) throws -> [AXUIElement] {
        switch AXHelpers.childrenResult(element, runtime: runtime.ax) {
        case .success(let values) where values.count <= 96: return values
        case .failure(let error) where error.raw == AXError.invalidUIElement.rawValue:
            throw Refusal("retiring_panel_element")
        default: throw Refusal("panel_children_unavailable")
        }
    }

    func array(_ element: AXUIElement, _ key: String) throws -> [AXUIElement] {
        switch AXHelpers.getAXUIElementArrayRead(element, key, runtime: runtime.ax) {
        case .success(.elements(let values)): return values
        case .success(.absent) where key != kAXWindowsAttribute: return []
        case .failure(let error) where error.isDefinitiveAbsence && key != kAXWindowsAttribute: return []
        case .failure(let error) where error.raw == AXError.invalidUIElement.rawValue:
            throw Refusal("retiring_panel_element")
        default: throw Refusal("panel_array_unavailable_" + key)
        }
    }

    func text(_ element: AXUIElement, _ key: String) throws -> String? {
        let read: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(element, key, runtime: runtime.ax)
        switch read {
        case .success(.some(let value)) where CFGetTypeID(value) == CFStringGetTypeID(): return value as? String
        case .success(.none): return nil
        case .failure(let error) where error.isDefinitiveAbsence: return nil
        case .failure(let error) where error.raw == AXError.invalidUIElement.rawValue:
            throw Refusal("retiring_panel_element")
        default: throw Refusal("panel_text_unavailable_" + key)
        }
    }

    func role(_ element: AXUIElement) throws -> String {
        guard let value = try text(element, kAXRoleAttribute) else { throw Refusal("panel_role_unavailable") }
        return value
    }

    func identifier(_ element: AXUIElement) throws -> String? {
        try text(element, kAXIdentifierAttribute)
    }

    func flag(_ element: AXUIElement, _ key: String) -> Bool {
        let read: Result<AnyObject?, AXHelpers.AXStatusError> = AXHelpers.getAttributeResult(element, key, runtime: runtime.ax)
        guard case .success(.some(let value)) = read, CFGetTypeID(value) == CFBooleanGetTypeID() else { return false }
        return (value as? Bool) == true
    }
}
