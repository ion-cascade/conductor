import Darwin
import Foundation
import MCP
import Testing
@testable import LogicProMCP

struct AlchemyHostTests {
    @Test(arguments: [true, false])
    func sessionAcquisitionDistinguishesExitFromMissingWindow(exitDuringRead: Bool) async throws {
        // A real macOS process lifetime, without closing Logic or depending on
        // timing. The child exits normally when the window probe closes stdin.
        let child = Process()
        let input = Pipe()
        child.executableURL = URL(fileURLWithPath: "/bin/cat")
        child.standardInput = input
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        defer {
            if child.isRunning {
                input.fileHandleForWriting.closeFile()
                child.waitUntilExit()
            }
        }
        let host = try #require(LogicHostIdentity.read(child.processIdentifier))
        let registry = TargetRegistry()
        let cache = StateCache()
        let monitor = LogicHostLifetime {
            await registry.bumpProjectEpoch()
            await cache.retireLogicHost()
        }
        await monitor.observe(host, previousExited: false)
        let path = "/tmp/Conductor Host Test.logicx"
        await cache.updateProject(ProjectInfo(name: "Host Test", filePath: path))
        let descriptor = TargetDescriptor(trackIndex: -1, trackName: "", projectName: "Host Test",
                                          projectFilePath: path, projectEpoch: 0)
        let project = await registry.bind(kind: .project, descriptor: descriptor, fingerprint: path)
        let track = await registry.bind(kind: .track, descriptor: .init(trackIndex: 0, trackName: "Lead"),
                                        fingerprint: "Lead")
        var runtime = StatePoller.Runtime(hasVisibleWindow: {
            if exitDuringRead {
                input.fileHandleForWriting.closeFile()
                child.waitUntilExit()
            }
            return false
        })
        runtime.hostLifetime = monitor
        let poller = StatePoller(axChannel: AccessibilityChannel(), cache: cache, runtime: runtime)
        let context = OperationTraceContext(mutationGateAcquired: true, ownsGate: { true })
        do {
            _ = try await OperationTraceContext.$current.withValue(context) {
                try await poller.acquireSessionPopulation(request: .init(domains: [.tracks]), targetRegistry: nil)
            }
            #expect(!exitDuringRead)
        } catch let failure as SessionPopulationObservation.NavigationAcquisitionError {
            guard case SessionPopulationObservation.AcquisitionError.hostExited = failure.cause else {
                throw failure
            }
            #expect(exitDuringRead)
        }
        #expect(host.exited == exitDuringRead)
        #expect(await registry.currentProjectEpoch == (exitDuringRead ? 1 : 0))
        #expect(await (registry.resolve(project) == nil) == exitDuringRead)
        #expect(await (registry.resolve(track) == nil) == exitDuringRead)
        #expect(await cache.getHasDocument() == !exitDuringRead)
        #expect(await cache.getProject().filePath == (exitDuringRead ? nil : path))
    }


    @Test func inspectionReportsHostExitWithoutInvitingReplay() async throws {
        let effects = SessionPopulationObservation.UIEffects(
            navigationPerformed: true, restoration: "restored", changed: ["mixer"], attempted: ["mixer"]
        )
        let result = await ProjectDispatcher.handle(
            command: "inspect_session", params: ["domains": .array([.string("tracks")])],
            router: ChannelRouter(), cache: StateCache(), cleanupAuditFileReader: .unavailable,
            acquireSessionPopulation: { _ in
                throw SessionPopulationObservation.NavigationAcquisitionError(
                    cause: SessionPopulationObservation.AcquisitionError.hostExited, effects: effects
                )
            })
        let body = try #require(sharedJSONObject(sharedToolText(result)))
        #expect(body["error"] as? String == "readback_unavailable")
        #expect(body["reason"] as? String == "logic_host_exited")
        for key in ["write_attempted", "ui_restored", "safe_to_retry"] {
            #expect(body[key] as? Bool == false)
        }
        let ui = try #require(body["ui_effects"] as? [String: Any])
        #expect(ui["restoration"] as? String == "not_restored")
        #expect(ui["attempted"] as? [String] == ["mixer"])
        #expect(body["project"] == nil)
    }

    @Test func processBirthIsStable() throws {
        let host = try #require(LogicHostIdentity.read(getpid()))
        #expect(!host.exited)
        #expect(host.matches(getpid()))
        #expect(!host.matches(nil))
        #expect(!host.matches(0))
        #expect(!LogicHostIdentity(pid: host.pid, seconds: host.seconds + 1, microseconds: host.microseconds).matches(host.pid))
        #expect(LogicHostIdentity.read(0) == nil)
        #expect(LogicHostIdentity(pid: host.pid, seconds: host.seconds + 1, microseconds: host.microseconds).exited)
    }

    @MainActor @Test(arguments: ["ready", "changed", "unobserved", "refused", "unconfirmed", "preference"])
    func openRequiresConfirmedPressAndCurrentHost(scenario: String) throws {
        let host = try #require(LogicHostIdentity.read(getpid()))
        var checks = 0
        var presses = 0
        var readyChecks = 0
        var owned = false
        do {
            let acknowledged = try AlchemyNative.pressOpen(identity: host, currentPID: {
                checks += 1
                if scenario == "unobserved" { return nil }
                return scenario == "changed" && checks == 2 ? 0 : getpid()
            }, ready: {
                readyChecks += 1
                return scenario != "refused"
            }, press: {
                presses += 1
                return scenario == "ready"
            })
            try AlchemyNative.requireOpenEvidence(acknowledged: acknowledged, declinedPreference: scenario == "preference")
            owned = true
        } catch let failure as AlchemyNative.AcquisitionFailure {
            #expect(scenario == "unconfirmed")
            #expect(failure.reason == "editor_open_unconfirmed")
            #expect(!failure.uiRestored)
        } catch AlchemyNative.Failure.unavailable(let reason) {
            #expect(["changed", "unobserved", "refused"].contains(scenario))
            #expect(reason == "open_editor_authority")
        }
        #expect(readyChecks == (scenario == "unobserved" ? 0 : 1))
        #expect(presses == (["ready", "unconfirmed", "preference"].contains(scenario) ? 1 : 0))
        #expect(owned == (scenario == "ready" || scenario == "preference"))
    }

    private var report: [String: Any] {
        ["state": "A", "success": true, "verified": true, "instrument_ref": "alc_new",
         "parameters": Dictionary(uniqueKeysWithValues: (1...3400).map { ("control.\($0)", $0) })]
    }

    @MainActor @Test func publishOnlyAfterEncodingAndHostCheck() throws {
        let host = try #require(LogicHostIdentity.read(getpid()))
        var events = [String]()
        let answer = try PluginsDispatcher.finishAlchemyResponse(report, host: host, currentPID: {
            events.append("check")
            return getpid()
        }, targetCurrent: { events.append("target"); return true }) { events.append("publish") }
        #expect(events == ["check", "target", "check", "publish"])
        guard case .object(let body)? = answer.structuredContent,
              case .object(let parameters)? = body["parameters"] else {
            Issue.record("Missing structured controls")
            return
        }
        #expect(parameters.count == 3400)
        #expect(body["instrument_ref"] == .string("alc_new"))

        for candidate: pid_t? in [nil, 0] {
            do {
                _ = try PluginsDispatcher.finishAlchemyResponse(report, host: host, currentPID: { candidate }, targetCurrent: { false }) {
                    Issue.record("Published a stale reference")
                }
                Issue.record("Accepted an unobserved host")
            } catch AlchemyNative.Failure.unavailable(let reason) {
                #expect(reason == "instrument_host")
                #expect(!host.exited)
            }
        }
        var invalid = report
        invalid["unencodable"] = Double.nan
        do {
            _ = try PluginsDispatcher.finishAlchemyResponse(invalid, host: host, currentPID: {
                Issue.record("Checked host before encoding succeeded")
                return getpid()
            }, targetCurrent: { false }) { Issue.record("Published an unusable reference") }
            Issue.record("Accepted a failed encoding")
        } catch AlchemyNative.Failure.unavailable(let reason) {
            #expect(reason == "alchemy_response_unavailable")
        }
    }

    @MainActor @Test func peerMovementDuringEncodingInvalidatesRestoration() throws {
        let host = try #require(LogicHostIdentity.read(getpid()))
        for restored in [true, false] {
            for peerHeld in [true, false] {
                var result = report
                result["ui_restored"] = restored
                var events: [String] = []
                do {
                    _ = try PluginsDispatcher.finishAlchemyResponse(result, host: host, currentPID: { getpid() },
                        peerLayoutsCurrent: { events.append("peers"); return peerHeld },
                        targetCurrent: { events.append("target"); return true }) { events.append("publish") }
                    #expect(!restored || peerHeld)
                    #expect(events == (restored ? ["peers", "target", "publish"] : ["target", "publish"]))
                } catch AlchemyNative.Failure.unavailable(let reason) {
                    #expect(restored && !peerHeld)
                    #expect(reason == "target_changed")
                    #expect(events == ["peers"])
                }
            }
        }
    }

    @MainActor @Test func staleTargetOrHostDuringFinalInspectionCannotPublish() throws {
        let host = try #require(LogicHostIdentity.read(getpid()))
        for targetMatches in [false, true] {
            var inspected = false
            do {
                _ = try PluginsDispatcher.finishAlchemyResponse(report, host: host,
                    currentPID: { inspected ? nil : getpid() },
                    targetCurrent: { inspected = true; return targetMatches }) {
                    Issue.record("Published a stale instrument")
                }
                Issue.record("Reported success after the final context changed")
            } catch AlchemyNative.Failure.unavailable(let reason) {
                #expect(inspected)
                #expect(reason == (targetMatches ? "instrument_host" : "target_changed"))
            }
        }
    }

    @MainActor @Test func exitedChildIsRetiredBeforeCollection() throws {
        // Keep a child alive until its identity has been captured. Closing
        // stdin then lets it exit normally without touching the user's DAW.
        var fds: [Int32] = [-1, -1]
        try #require(pipe(&fds) == 0)
        defer {
            close(fds[0])
            if fds[1] >= 0 { close(fds[1]) }
        }
        var actions: posix_spawn_file_actions_t?
        try #require(posix_spawn_file_actions_init(&actions) == 0)
        defer { posix_spawn_file_actions_destroy(&actions) }
        try #require(posix_spawn_file_actions_adddup2(&actions, fds[0], STDIN_FILENO) == 0)
        try #require(posix_spawn_file_actions_addclose(&actions, fds[1]) == 0)
        var pid: pid_t = 0
        let result = "/bin/cat".withCString { path in
            var args = [UnsafeMutablePointer(mutating: path), nil]
            return posix_spawn(&pid, path, &actions, nil, &args, environ)
        }
        try #require(result == 0)
        defer {
            if fds[1] >= 0 { close(fds[1]); fds[1] = -1 }
            var status: Int32 = 0
            while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        }
        let host = try #require(LogicHostIdentity.read(pid))
        #expect(!host.exited)
        do {
            _ = try PluginsDispatcher.finishAlchemyResponse(report, host: host, currentPID: {
                // The result has been prepared. Exit before publishing, while
                // a cached PID and even kill(pid, 0) still indicate a live host.
                close(fds[1])
                fds[1] = -1
                var event = siginfo_t()
                var status: Int32
                repeat { status = waitid(P_PID, id_t(pid), &event, WEXITED | WNOWAIT) }
                while status == -1 && errno == EINTR
                #expect(status == 0)
                return pid
            }, targetCurrent: { false }) { Issue.record("Published a reference after host exit") }
            Issue.record("Accepted an exited host")
        } catch AlchemyNative.Failure.unavailable(let reason) {
            #expect(reason == "instrument_host")
        }
        #expect(kill(pid, 0) == 0)
        #expect(LogicHostIdentity.read(pid) == nil)
        #expect(host.exited)
        #expect(!host.matches(pid))
    }

    @Test func samePIDNewLifetimeRetiresOnce() async {
        let cache = StateCache()
        let registry = TargetRegistry()
        await cache.updateAXOccluded(true)
        await cache.updateBlockingDialogButtons(["Save"])
        let monitor = LogicHostLifetime {
            await registry.bumpProjectEpoch()
            await cache.retireLogicHost()
        }
        let a = LogicHostIdentity(pid: 12, seconds: 3, microseconds: 4)
        let b = LogicHostIdentity(pid: 12, seconds: 3, microseconds: 5)
        await monitor.observe(a, previousExited: false)
        await monitor.observe(nil, previousExited: false)
        await monitor.observe(a, previousExited: false)
        #expect(await registry.currentProjectEpoch == 0)
        #expect(await cache.getHasDocument())
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<8 {
                group.addTask { await monitor.observe(b, previousExited: true) }
            }
        }
        #expect(await registry.currentProjectEpoch == 1)
        #expect(await !cache.getHasDocument())
        #expect(await !cache.getAXOccluded())
        #expect(await cache.getBlockingDialogButtons() == nil)
        await monitor.observe(nil, previousExited: true)
        await monitor.observe(nil, previousExited: true)
        await monitor.observe(a, previousExited: false)
        #expect(await registry.currentProjectEpoch == 2)
    }

    @MainActor @Test func exitOverridesEncodedRefusalAndUnverifiedWrite() throws {
        let child = Process()
        let input = Pipe()
        child.executableURL = URL(fileURLWithPath: "/bin/cat")
        child.standardInput = input
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        defer {
            if child.isRunning {
                input.fileHandleForWriting.closeFile()
                child.waitUntilExit()
            }
        }
        let host = try #require(LogicHostIdentity.read(child.processIdentifier))
        func response(_ attempted: Bool) -> CallTool.Result {
            let original = toolTextResult(ResourceHandlers.encodeJSONObject([
                "reason": "initialization_required", "ui_restored": true,
                "state": attempted ? "B" : "C", "write_attempted": attempted
            ]))
            return PluginsDispatcher.finishAlchemyFailure(original, host: host,
                operation: "plugin.load_alchemy_preset", attempted: attempted)
        }
        let live = try #require(sharedJSONObject(sharedToolText(response(false))))
        #expect(live["reason"] as? String == "initialization_required")
        #expect(live["ui_restored"] as? Bool == true)
        input.fileHandleForWriting.closeFile()
        child.waitUntilExit()
        for attempted in [false, true] {
            let body = try #require(sharedJSONObject(sharedToolText(response(attempted))))
            #expect(body["reason"] as? String == "logic_host_exited")
            #expect(body["state"] as? String == (attempted ? "B" : "C"))
            #expect(body["write_attempted"] as? Bool == attempted)
            #expect(body["ui_restored"] as? Bool == false)
            #expect(body["safe_to_retry"] as? Bool == false)
        }
    }

    @MainActor @Test func hostLossDuringTargetResolutionIsNotAnOrdinaryRefusal() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/cat")
        let input = Pipe()
        child.standardInput = input
        child.standardOutput = FileHandle.nullDevice
        try child.run()
        defer {
            if child.isRunning {
                input.fileHandleForWriting.closeFile()
                child.waitUntilExit()
            }
        }
        let identity = try #require(LogicHostIdentity.read(child.processIdentifier))
        for exit in [false, true] {
            let response = await PluginsDispatcher.alchemy(command: "get_alchemy_state",
                params: ["project_ref": "prj_qa", "target_ref": "trk_qa"],
                cache: StateCache(), targetRegistry: nil, gate: VerifiedOpGate(),
                liveTrackNames: nil, traceID: nil, initialHost: {
                    if exit {
                        input.fileHandleForWriting.closeFile()
                        child.waitUntilExit()
                    }
                    return identity
                })
            let body = try #require(sharedJSONObject(sharedToolText(response)))
            #expect(body["state"] as? String == "C")
            #expect(body["write_attempted"] as? Bool == false)
            #expect((body["reason"] as? String == "logic_host_exited") == exit)
            if exit {
                #expect(body["safe_to_retry"] as? Bool == false)
                #expect(body["ui_restored"] as? Bool == false)
            }
        }
    }

    @MainActor @Test func hostExitNeverInvitesReplay() throws {
        for attempted in [true, false] {
            let result = PluginsDispatcher.alchemyHostExit(operation: "plugin.edit_alchemy_patch", attempted: attempted)
            guard case .object(let body)? = result.structuredContent else {
                Issue.record("Missing host exit response")
                return
            }
            #expect(body["state"] == .string(attempted ? "B" : "C"))
            #expect(body["reason"] == .string("logic_host_exited"))
            #expect(body["write_attempted"] == .bool(attempted))
            #expect(body["safe_to_retry"] == .bool(false))
            #expect(body["ui_restored"] == .bool(false))
            #expect(body["success"] == .bool(false))
            #expect(body["verified"] == .bool(false))
            if attempted { #expect(body["error"] == nil) }
            else { #expect(result.isError == true) }
        }
    }

    @Test func closeAfterVerifiedWriteIsOptional() throws {
        let cases: [(OperationID, String, [String: Value])] = [
            (.pluginsInitializeAlchemy, "initialize_alchemy", ["confirmed": true]),
            (.pluginsLoadAlchemyPreset, "load_alchemy_preset", ["preset_id": "acp_fixture"]),
            (.pluginsEditAlchemyPatch, "edit_alchemy_patch", ["changes": .object(["master.pan": .double(0.5)])]),
            (.pluginsImportAlchemyAudio, "import_alchemy_audio", ["source": "a", "mode": "sampler", "path": "test.wav"]),
            (.pluginsSaveAlchemyPatch, "save_alchemy_patch", ["name": "Test"])
        ]
        for (id, command, operands) in cases {
            let contract = try #require(OperationRegistry.parameterContracts[id])
            #expect(contract.params["close_editor"] == .enforced(.boolean, .bool(false)))
            #expect(!contract.required.flatMap { $0 }.contains("close_editor"))
            var args: [String: Value] = ["project_ref": "p", "target_ref": "t",
                "instrument_ref": "i", "expected_snapshot": "s"]
            args.merge(operands) { _, value in value }
            #expect(AlchemyRequest(command, args)?.close == false)
            args["close_editor"] = .bool(true)
            #expect(AlchemyRequest(command, args)?.close == true)
            args["close_editor"] = .string("yes")
            #expect(AlchemyRequest(command, args) == nil)
            args["close_editor"] = nil
            args["open_editor"] = .bool(true)
            #expect(AlchemyRequest(command, args) == nil)
        }
        #expect(AlchemyRequest("list_alchemy_presets", ["close_editor": true]) == nil)
    }
}
