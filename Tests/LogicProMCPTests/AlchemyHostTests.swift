import Darwin
import MCP
import Testing
@testable import LogicProMCP

struct AlchemyHostTests {
    @Test func processBirthIsStable() throws {
        let host = try #require(LogicHostIdentity.read(getpid()))
        #expect(!host.exited)
        #expect(LogicHostIdentity.read(0) == nil)
        #expect(LogicHostIdentity(pid: host.pid, seconds: host.seconds + 1, microseconds: host.microseconds).exited)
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

    @Test func closeAfterVerifiedEditOnly() throws {
        let contract = try #require(OperationRegistry.parameterContracts[.pluginsEditAlchemyPatch])
        #expect(contract.params["close_editor"] == .enforced(.boolean, .bool(false)))
        #expect(!contract.required.flatMap { $0 }.contains("close_editor"))
        var args: [String: Value] = ["project_ref": .string("p"), "target_ref": .string("t"),
            "instrument_ref": .string("i"), "expected_snapshot": .string("s"),
            "changes": .object(["master.pan": .double(0.5)])]
        #expect(AlchemyRequest("edit_alchemy_patch", args)?.close == false)
        args["close_editor"] = .bool(true)
        #expect(AlchemyRequest("edit_alchemy_patch", args)?.close == true)
        args["close_editor"] = .string("yes")
        #expect(AlchemyRequest("edit_alchemy_patch", args) == nil)
        args["close_editor"] = nil
        args["open_editor"] = .bool(true)
        #expect(AlchemyRequest("edit_alchemy_patch", args) == nil)
    }
}
