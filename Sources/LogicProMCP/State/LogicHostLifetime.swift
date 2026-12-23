import Darwin
import Foundation

/// A project URL can survive a restart. AX elements and edit authority cannot.
struct LogicHostIdentity: Equatable, Sendable {
    let pid: pid_t
    let seconds: UInt64
    let microseconds: UInt64

    private static func processInfo(_ pid: pid_t) -> proc_bsdinfo? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        // Include exited children awaiting collection. With arg 0 Darwin
        // hides them even though kill(pid, 0) still reports success.
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 1, &info, size) == size else { return nil }
        return info
    }

    static func read(_ pid: pid_t) -> Self? {
        guard let info = processInfo(pid), info.pbi_status != SZOMB else { return nil }
        return Self(pid: pid, seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
    }

    // An action requires positive identity evidence. An inaccessible
    // process is insufficient for an action or for declaring an exit.
    func matches(_ candidate: pid_t?) -> Bool {
        candidate == pid && Self.read(pid) == self
    }

    var exited: Bool {
        if let info = Self.processInfo(pid) {
            return info.pbi_status == SZOMB || info.pbi_start_tvsec != seconds
                || info.pbi_start_tvusec != microseconds
        }
        // Permission or observation failures are not evidence that Logic exited.
        return pid > 0 && kill(pid, 0) == -1 && errno == ESRCH
    }
}

actor LogicHostLifetime {
    private var previous: LogicHostIdentity?
    private var retiring: Task<Void, Never>?
    private let retire: @Sendable () async -> Void

    private let identify: @Sendable () -> LogicHostIdentity?

    init(identify: @escaping @Sendable () -> LogicHostIdentity? = { ProcessUtils.currentHostIdentity() },
         retire: @escaping @Sendable () async -> Void) {
        self.identify = identify
        self.retire = retire
    }

    @discardableResult
    func reconcile() async -> LogicHostIdentity? {
        while let retiring { await retiring.value }
        if let previous, !previous.exited { return previous }
        await observe(identify(), previousExited: previous != nil)
        while let retiring { await retiring.value }
        return previous
    }

    func observe(_ current: LogicHostIdentity?, previousExited: Bool) async {
        while let retiring { await retiring.value }
        guard let prior = previous else { previous = current; return }
        guard current != prior, current != nil || previousExited else { return }
        previous = current
        // A second caller must never validate a token halfway through retirement.
        let task = Task {
            await retire()
            retiring = nil
        }
        retiring = task
        await task.value
    }
}
