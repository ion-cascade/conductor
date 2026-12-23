import Foundation
import MCP
import Testing
@testable import LogicProMCP

struct ProjectActiveBounceTests {
    enum Case: CaseIterable, Sendable {
        case active, openRequired, hostReplaced, focusLost, differentPath, denied, legacy
    }

    @Test(arguments: Case.allCases)
    func explicitPCMRechecksCustody(scenario: Case) async throws {
        let dir = try makeExecTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let project = try makeLogicxProject(in: dir, named: "Active")
        let output = dir.appendingPathComponent("Output")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let opened = BoolFlag(), bounced = BoolFlag(), queried = BoolFlag()
        let router = await makeExportRouter(openSideEffect: { opened.set() })
        var options = fastOptions {
            scenario == .differentPath ? dir.appendingPathComponent("Other.logicx").path : project.path
        }
        options.onFirstWrite = { scenario != .denied }
        options.activePCMHost = { path in
            guard path == project.path else { return nil }
            let repeated = queried.isSet
            queried.set()
            if scenario == .openRequired || (repeated && scenario == .focusLost) { return nil }
            return LogicHostIdentity(pid: 100, seconds: repeated && scenario == .hostReplaced ? 2 : 1, microseconds: 0)
        }
        options.driveNativeBounce = { _, _, _ in
            bounced.set()
            return .failure("test_stop_before_ui")
        }
        var params: [String: Value] = [
            "projects": .array([.string(project.path)]), "output_root": .string(output.path),
            "artifacts": .array([.string("bounce")]), "confirmed": .bool(true),
        ]
        if scenario != .legacy {
            params["bounce_settings"] = .object(["format": .string("wav"), "sample_rate": .int(48_000),
                                                  "bit_depth": .int(24), "include_audio_tail": .bool(false)])
        }
        let run = await ProjectExportExecutor.run(params: params, router: router, resume: false, options: options)
        let result = try #require(run.projects.first)
        let shouldOpen = scenario == .openRequired || scenario == .legacy
        let shouldDrive = shouldOpen || scenario == .active
        #expect(queried.isSet == (scenario != .denied && scenario != .legacy))
        #expect(opened.isSet == shouldOpen)
        #expect(result.opened == shouldOpen)
        #expect(result.identityVerified == shouldDrive)
        #expect(bounced.isSet == shouldDrive)
        #expect(run.artifactsVerified == 0)
    }
}
