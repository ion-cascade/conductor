import Foundation
import MCP

/// Issue #27 Phase 2 — GUARDED EXECUTION of the export plan that Phase 1
/// (#99, `export_plan`) only described as a dry run.
///
/// The executor re-runs `ProjectExportPlanner` to obtain the authoritative
/// manifest (so the contract a caller reviewed in `export_plan` is the contract
/// that executes), then walks each project artifact through a fail-closed state
/// machine:
///
///   1. `confirmed == true` is mandatory — otherwise NOTHING is opened, bounced,
///      or written, and the run reports `confirmation_required` (State-C-shaped:
///      `success:false`).
///   2. Artifacts the plan reported as already present + verifiable on disk are
///      SKIPPED (idempotent — this is what makes `export_resume` resumable).
///   3. For every artifact that still needs producing: open or verify the active project,
///      read back the OBSERVED front-document identity and require it to match
///      the planned project path (fail closed on mismatch — never bounce the
///      wrong project), trigger the bounce, poll (bounded) for the artifact file
///      to appear, then verify it with `AudioAnalyzer` (exists + non-zero +
///      non-silent + sane duration).
///   4. Honest Contract per artifact:
///        State A — bounce fired AND on-disk verification PASSED.
///        State B — bounce fired but the artifact could not be verified
///                  (never appeared / analyzer warn/fail) — success uncertain.
///        State C — a hard failure (open/identity/bounce route error, or the
///                  plan itself was degraded for this artifact).
///   5. The collision policy from the plan is honoured: under `fail_if_exists`
///      an artifact the plan flagged `would_overwrite` is NEVER overwritten —
///      it fails closed (State C) instead of bouncing over an existing file.
///
/// Every live side effect (open / bounce / close) and every readback
/// (front-document identity, audio analysis, file polling) goes through an
/// injectable seam, so the state machine, the resume/idempotency logic, and the
/// fail-closed gates are fully unit-testable with fake channels, an injected
/// `FileManager`, fixture WAV files, and a stub identity provider — no live
/// Logic required to test the logic.
enum ProjectExportExecutor {
    static let schema = "logic_pro_mcp_export_run.v1"
    static let bounceHelperTimeout: TimeInterval = 300

    /// Bounded poll budget for an artifact file to appear after a bounce fires.
    /// Injectable via `Options` so tests don't actually sleep.
    static let defaultPollAttempts = 60
    static let defaultPollIntervalNanos: UInt64 = 500_000_000

    // MARK: - Injectable seams

    /// Reads the OBSERVED front-document project path from live Logic. Mirrors
    /// the verified-plugin identity gate seam (`FrontDocumentPathProvider`) so
    /// the readback authority is the same one the open/save lifecycle relies on.
    /// Returns nil when no front document can be read.
    typealias IdentityReadback = @Sendable () async -> String?

    /// Analyze an on-disk artifact. Defaults to `AudioAnalyzer.analyzeFile`; the
    /// `policy` carries the output-root containment + non-silence/duration gates.
    typealias ArtifactAnalyzer = @Sendable (_ path: String, _ policy: AudioAnalyzer.AnalysisPolicy) -> AudioAnalyzer.Result

    typealias BounceHelperResult = ProjectExportBounceHelperResult
    typealias BounceToPath = @Sendable (_ artifactPath: String) async -> BounceHelperResult
    /// Late-bound, panel-driven stem export. The drive reports its observed UI
    /// terminal state; on-disk enumeration and audio analysis remain here in
    /// the executor, alongside every other artifact verification.
    typealias StemExportDrive = @Sendable (_ destination: String) async -> ProjectStemExportPanelDriver.Outcome
    typealias BounceHelperProcessRunner = @Sendable (_ executable: String, _ arguments: [String], _ timeout: TimeInterval) -> BoundedProcessRunner.Result
    typealias RunResult = ProjectExportRunResult
    typealias RunProject = ProjectExportRunProject
    typealias RunArtifact = ProjectExportRunArtifact
    typealias ArtifactEvidence = ProjectExportArtifactEvidence

    /// `@unchecked Sendable` mirrors `AudioAnalyzer.Runtime`: the only
    /// non-Sendable member is `FileManager`, which Apple documents as safe to
    /// share across threads for the read-only `fileExists` use here.
    struct Options: @unchecked Sendable {
        var identityReadback: IdentityReadback
        var activePCMHost: (@Sendable (String) async -> LogicHostIdentity?)? = nil
        var analyze: ArtifactAnalyzer
        var fileManager: FileManager
        var pollAttempts: Int
        var pollIntervalNanos: UInt64
        var sleep: @Sendable (UInt64) async -> Void
        var onFirstWrite: @Sendable () async -> Bool = { true }
        /// Minimum sane duration (seconds) for a produced artifact. A bounce that
        /// yields a sub-tick file is treated as not-verified (State B).
        var minimumDurationSeconds: Double
        /// Live path-directed bounce. nil keeps the legacy router-bounce seam so
        /// the deterministic unit tests never shell out to the UI helper.
        var bounceToPath: BounceToPath?
        var driveNativeBounce: (@Sendable (String, String, ProjectPCMBounceSettings?) async -> BounceHelperResult?)? = nil
        /// Blocking-dialog preflight for the per-project batch open (audit P2 #18).
        /// Defaults to `{ false }` so hermetic unit tests never trip the preflight;
        /// `.live()` wires it to the real AX dialog probe.
        var dialogPresent: @Sendable () -> Bool = { false }
        var pcmDialogDecision: (@Sendable () -> (reason: AXLogicProElements.DialogPresenceReason, windowsReadError: Int32?))?

        /// A transient AX failure and an actual Logic dialog both block writes.
        /// Once an actual dialog is observed, leave its custody to the caller.
        func pcmOpenBlocker(rechecking blocked: @Sendable () -> Bool) async
            -> (reason: AXLogicProElements.DialogPresenceReason, windowsReadError: Int32?)? {
            guard let pcmDialogDecision else { return nil }
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            repeat {
                let decision = pcmDialogDecision()
                if decision.reason.namesAnActualDialog { return decision }
                if decision.reason == .noBlockingWindow, !blocked() { return nil }
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return decision }
                await sleep(125_000_000)
            } while true
        }
        /// nil means the stem panel route is unavailable. The ordinary bounce
        /// seam is intentionally never reused for stems: it would produce the
        /// old project-level artifact behind the word "stem".
        var driveStemExport: StemExportDrive? = nil
        /// Production route: private output namespace plus complete-file
        /// evidence, including exports too short to expose a progress window.
        var driveIsolatedStemExport: (@Sendable (String, Int) async -> ProjectIsolatedStemExportResult)? = nil
        var driveAlignedStemExport: (@Sendable (String, ProjectAlignedStemSettings, [ProjectExportStemSubject], String) async -> ProjectIsolatedStemExportResult)? = nil
        /// Acquire after project-open and before Export. A Boolean captured
        /// before opening a project would outlive the track population it proved.
        var verifyIsolatedSubjectBinding: (@Sendable (String, [ProjectExportStemSubject]) async -> Bool)? = nil

        static func live() -> Options {
            Options(
                identityReadback: { await AppleScriptChannel.currentDocumentPath() },
                activePCMHost: { await ProjectLogic13Bounce.activeHost(for: $0) },
                analyze: { path, policy in AudioAnalyzer.analyzeFile(path: path, policy: policy) },
                fileManager: .default,
                pollAttempts: defaultPollAttempts,
                pollIntervalNanos: defaultPollIntervalNanos,
                sleep: { try? await Task.sleep(nanoseconds: $0) },
                minimumDurationSeconds: 0.05,
                bounceToPath: { artifactPath in await ProjectExportExecutor.runBounceHelper(artifactPath: artifactPath) },
                driveNativeBounce: { path, project, requested in
                    if requested == nil, !(await ProjectLogic13Bounce.isSupported()) { return nil }
                    let settings = requested ?? ProjectPCMBounceSettings(
                        format: .wav, sampleRate: 44_100, bitDepth: 24, includeAudioTail: false)
                    return await ProjectLogic13Bounce.run(path: path, projectPath: project, settings: settings)
                },
                dialogPresent: { AXLogicProElements.dialogPresent() },
                pcmDialogDecision: { AXLogicProElements.dialogPresenceDecision() },
                driveIsolatedStemExport: { destination, count in
                    await ProjectIsolatedStemExport.live(root: destination, expectedCount: count)
                },
                driveAlignedStemExport: { destination, settings, subjects, project in
                    await ProjectIsolatedStemExport.live(root: destination, expectedCount: subjects.count,
                        aligned: (settings, subjects, project))
                }
            )
        }
    }

    // MARK: - Entry point

    /// Execute (or resume) the guarded export. Ordinary known-path artifacts
    /// share the idempotent skip/produce state machine. A late-bound stem is
    /// deliberately excluded from `export_resume`: before Logic exports it,
    /// there is no filename identity to compare or skip safely.
    static func run(
        params: [String: Value],
        router: ChannelRouter,
        resume: Bool,
        options: Options,
        stemSubjects: ProjectExportStemSubjectInventory? = nil
    ) async -> RunResult {
        // (1) Re-run the planner. Caller-facing param errors are surfaced by the
        // dispatcher's planner call BEFORE this executor is reached, so a throw
        // here is unexpected — fail closed with an empty, failed run rather than
        // crash.
        let plan: ProjectExportPlan
        do {
            plan = try ProjectExportPlanner.plan(
                params: params,
                fileManager: options.fileManager,
                stemSubjects: stemSubjects
            )
        } catch {
            return failedRun(
                runID: "export-unplanned",
                mode: resume ? "resume" : "run",
                confirmed: false,
                outputRoot: stringParam(params, "output_root", "outputRoot"),
                collisionPolicy: stringParam(params, "collision_policy", default: "fail_if_exists"),
                reason: "plan_failed: \(error)"
            )
        }

        // (2) confirmed gate — fail closed before ANY mutation.
        let confirmed: Bool
        switch strictBoolParam(params, "confirmed") {
        case .value(let value):
            confirmed = value
        case .missing, .invalid:
            confirmed = false
        }
        guard confirmed else {
            return confirmationRequiredRun(plan: plan, resume: resume)
        }

        // The per-file idempotency contract has no truthful implementation for
        // late-bound stems. Refuse before opening a project or pressing Export.
        guard !(resume && plan.projects.contains { project in
            project.expectedArtifacts.contains { $0.filenamesLateBound == true }
        }) else {
            return unsupportedStemResumeRun(plan: plan)
        }

        let firstWriteNotifier = FirstWriteNotifier(action: options.onFirstWrite)
        var runProjects: [RunProject] = []
        for project in plan.projects {
            let runProject = await execute(
                project: project,
                plan: plan,
                router: router,
                options: options,
                firstWriteNotifier: firstWriteNotifier
            )
            runProjects.append(runProject)
        }

        return aggregate(plan: plan, resume: resume, projects: runProjects)
    }

    // MARK: - Per-project execution

    private static func execute(
        project: ProjectExportPlanProject,
        plan: ProjectExportPlan,
        router: ChannelRouter,
        options: Options,
        firstWriteNotifier: FirstWriteNotifier
    ) async -> RunProject {
        // A degraded/invalid project (bad path, intra-plan collision, would-
        // overwrite under fail_if_exists) never gets opened — every artifact
        // fails closed with the plan's own reason.
        guard project.validationStatus == "valid" else {
            let arts = project.expectedArtifacts.flatMap { artifact in
                subjectScopedArtifacts(
                    failedArtifact(artifact, error: "project_invalid: \(project.validationIssues.joined(separator: ","))"),
                    for: artifact
                )
            }
            return RunProject(
                index: project.index,
                projectPath: project.projectPath,
                displayName: project.displayName,
                observedProjectPath: nil,
                identityVerified: false,
                opened: false,
                artifacts: arts
            )
        }

        let preflightArtifacts = project.expectedArtifacts.map {
            preflightArtifactOutcome($0, plan: plan, options: options)
        }
        let needsOpen = preflightArtifacts.contains { $0 == nil }

        guard needsOpen else {
            let preflightResults = zip(project.expectedArtifacts, preflightArtifacts).reduce(into: [RunArtifact]()) { results, pair in
                let (artifact, preflight) = pair
                guard let preflight else { return }
                results.append(contentsOf: subjectScopedArtifacts(preflight, for: artifact))
            }
            return RunProject(
                index: project.index,
                projectPath: project.projectPath,
                displayName: project.displayName,
                observedProjectPath: nil,
                identityVerified: false,
                opened: false,
                artifacts: preflightResults
            )
        }

        // (3a-pre) audit P2 #18 — dialog preflight for the per-project batch open.
        // The dispatcher checks once before the batch, but a modal (a prior
        // project's save/bounce sheet, a crash dialog) can appear mid-batch;
        // driving `project.open` through it is unsafe. Fail closed for every
        // pending artifact instead — mirrors the project_invalid / open_failed
        // fail-closed shape below.
        let hasExplicitPCM = project.expectedArtifacts.contains { $0.bounceSettings != nil }
        if options.dialogPresent() {
            let decision = hasExplicitPCM
                ? await options.pcmOpenBlocker(rechecking: options.dialogPresent) : nil
            if let decision {
                return blockedProject(decision.reason.namesAnActualDialog
                    ? "blocking_dialog_present: modal Logic dialog or sheet observed before project.open"
                    : "pcm_bounce_not_ready:\(decision.reason.rawValue)")
            }
            if !hasExplicitPCM || options.pcmDialogDecision == nil || options.dialogPresent() {
                return blockedProject("blocking_dialog_present: refused project.open while a modal Logic dialog/sheet is present")
            }
        }
        func blockedProject(_ failure: String) -> RunProject {
            let arts = zip(project.expectedArtifacts, preflightArtifacts).flatMap { pair -> [RunArtifact] in
                let (artifact, preflight) = pair
                if let preflight { return subjectScopedArtifacts(preflight, for: artifact) }
                return subjectScopedArtifacts(
                    failedArtifact(
                        artifact,
                        error: failure
                    ),
                    for: artifact
                )
            }
            return RunProject(
                index: project.index,
                projectPath: project.projectPath,
                displayName: project.displayName,
                observedProjectPath: nil,
                identityVerified: false,
                opened: false,
                artifacts: arts
            )
        }

        // (3a) Open the project (existing open path through the router).
        // #389 known residual (accepted, not fixed): this notify fires BEFORE the
        // open route, so an export boundary is still intent — not observation —
        // if that route dispatches no channel. The arm/commit seam covers routed
        // dispatcher writes, not this injected callback.
        guard await firstWriteNotifier.notify() else {
            let arts = zip(project.expectedArtifacts, preflightArtifacts).flatMap { pair -> [RunArtifact] in
                let (artifact, preflight) = pair
                if let preflight { return subjectScopedArtifacts(preflight, for: artifact) }
                return subjectScopedArtifacts(
                    failedArtifact(artifact, error: "deadline_won_before_project_open"),
                    for: artifact
                )
            }
            return RunProject(
                index: project.index,
                projectPath: project.projectPath,
                displayName: project.displayName,
                observedProjectPath: nil,
                identityVerified: false,
                opened: false,
                artifacts: arts
            )
        }
        // Sending another Open Documents event for the focused instrument
        // invalidates its bindings even when the requested path is unchanged.
        // Mixed deliveries and legacy helpers still use the open route.
        var existing: LogicHostIdentity?
        if hasExplicitPCM, project.expectedArtifacts.count == 1,
           project.expectedArtifacts.first?.kind == "bounce", options.driveNativeBounce != nil {
            existing = await options.activePCMHost?(project.projectPath)
        }
        guard !Task.isCancelled else { return blockedProject("export_cancelled_before_open") }
        if existing == nil {
            let openResult = await router.route(
                operation: "project.open",
                params: ["path": project.projectPath]
            )
            guard openResult.isSuccess else {
                return blockedProject("open_failed: \(openResult.message)")
            }
        }

        // (3b) Identity readback — the OBSERVED front document MUST match the
        // planned project path or we fail closed for every pending artifact
        // (never bounce the wrong project).
        var observedPath = await options.identityReadback()
        if hasExplicitPCM, observedPath == nil {
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            while observedPath == nil, !Task.isCancelled, ContinuousClock.now < deadline {
                await options.sleep(125_000_000)
                observedPath = await options.identityReadback()
            }
        }
        if let existing {
            // Never fall back to opening after an observed change of custody.
            guard let observedPath,
                  AppleScriptChannel.normalizedProjectPathStatic(project.projectPath).utf8.elementsEqual(
                    AppleScriptChannel.normalizedProjectPathStatic(observedPath).utf8),
                  !Task.isCancelled, await options.activePCMHost?(project.projectPath) == existing
            else { return blockedProject("project_identity_mismatch: active PCM project changed") }
        }
        let identityVerified = observedPath.map {
            AppleScriptChannel.projectPathsMatch(project.projectPath, $0)
        } ?? false
        guard identityVerified else {
            let arts = zip(project.expectedArtifacts, preflightArtifacts).flatMap { pair -> [RunArtifact] in
                let (artifact, preflight) = pair
                if let preflight { return subjectScopedArtifacts(preflight, for: artifact) }
                return subjectScopedArtifacts(
                    failedArtifact(
                        artifact,
                        error: observedPath == nil
                            ? "project_identity_mismatch: no front document path could be read"
                            : "project_identity_mismatch: observed=\(observedPath ?? "")"
                    ),
                    for: artifact
                )
            }
            return RunProject(
                index: project.index,
                projectPath: project.projectPath,
                displayName: project.displayName,
                observedProjectPath: observedPath,
                identityVerified: false,
                opened: existing == nil,
                artifacts: arts
            )
        }

        // (3c) Per-artifact production.
        var arts: [RunArtifact] = []
        for (artifact, preflight) in zip(project.expectedArtifacts, preflightArtifacts) {
            if let preflight {
                arts.append(contentsOf: subjectScopedArtifacts(preflight, for: artifact))
                continue
            }
            let produced = await produceArtifacts(
                artifact: artifact,
                projectPath: project.projectPath,
                plan: plan,
                router: router,
                options: options
            )
            arts.append(contentsOf: produced)
        }

        return RunProject(
            index: project.index,
            projectPath: project.projectPath,
            displayName: project.displayName,
            observedProjectPath: observedPath,
            identityVerified: true,
            opened: existing == nil,
            artifacts: arts
        )
    }

    private actor FirstWriteNotifier {
        private let action: @Sendable () async -> Bool
        private var authorization: Bool?

        init(action: @escaping @Sendable () async -> Bool) {
            self.action = action
        }

        func notify() async -> Bool {
            if let authorization { return authorization }
            let result = await action()
            authorization = result
            return result
        }
    }
}
