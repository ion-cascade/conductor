@preconcurrency import ApplicationServices
import Foundation
import MCP
import Testing
@testable import LogicProMCP

struct SessionWindowAccessTests {
    @Test(arguments: [AXError.apiDisabled.rawValue, AXError.cannotComplete.rawValue, AXError.noValue.rawValue])
    func failedWindowReadDisclosesOnlyObservedAccessFailures(status: Int32) async throws {
        let builder = FakeAXRuntimeBuilder()
        let app = builder.element(80100)
        let logic = builder.makeLogicRuntime(appElement: app, attributeValueResultHandler: { _, key in
            guard [kAXWindowsAttribute as String, kAXMainWindowAttribute as String].contains(key) else { return nil }
            return .failure(.init(raw: status))
        }, setAttributeHandler: nil, performActionHandler: nil)
        let channel = AccessibilityChannel(runtime: .axBacked(
            isTrusted: { true }, isLogicProRunning: { true }, hasVisibleWindow: { true },
            logicRuntime: logic, canPostEvents: { false }))
        let cache = StateCache()
        await cache.updateTracks([TrackState(id: 0, name: "Stale track", type: .audio)])
        let gate = LogicMutationGate()
        let poller = StatePoller(axChannel: channel, cache: cache, runtime: .init(hasVisibleWindow: { true }))
        let dependencies = HandlerDependencies(
            router: ChannelRouter(), cache: cache, targetRegistry: TargetRegistry(), poller: poller,
            dialogPresent: { false }, supportBundleExporter: nil, mutationGate: gate,
            liveTrackNames: { [:] }, projectFileReader: .unavailable)
        let handler = try #require(OperationHandlerRegistry.handler(tool: "logic_project", command: "inspect_session"))
        let params: [String: Value] = ["domains": .array([.string("tracks"), .string("strips")])]
        let result = await LogicProServer.runWithDeadline(
            tool: "logic_project", command: "inspect_session", commandParams: params, mutationGate: gate
        ) { await handler(dependencies, params) }
        let body = try #require(sharedJSONObject(sharedToolText(result)))
        for (domain, reason) in [("tracks", "fresh_track_read_unavailable"), ("strips", "fresh_strip_read_unavailable")] {
            let section = try #require(body[domain] as? [String: Any])
            let reasons = try #require(section["reasons"] as? [String])
            #expect(reasons.contains(reason))
            #expect(reasons.contains("accessibility_disabled") == (status == AXError.apiDisabled.rawValue))
            #expect(section["coverage"] as? String == "unavailable")
        }
        #expect(!sharedToolText(result).contains("Stale track"))
        #expect(builder.setCalls.isEmpty && builder.actionCalls.isEmpty)
    }
}
