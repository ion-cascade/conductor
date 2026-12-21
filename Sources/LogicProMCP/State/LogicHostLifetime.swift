import Darwin
import Foundation

/// A project URL can survive a restart. AX elements and edit authority cannot.
struct LogicHostIdentity: Equatable, Sendable {
    let pid: pid_t
    let seconds: UInt64
    let microseconds: UInt64

    static func read(_ pid: pid_t) -> Self? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return Self(pid: pid, seconds: info.pbi_start_tvsec, microseconds: info.pbi_start_tvusec)
    }

    var exited: Bool {
        if let live = Self.read(pid) { return live != self }
        // Permission or observation failures are not evidence that Logic exited.
        return pid > 0 && kill(pid, 0) == -1 && errno == ESRCH
    }
}

actor LogicHostLifetime {
    private var previous: LogicHostIdentity?
    private var retiring: Task<Void, Never>?
    private let retire: @Sendable () async -> Void

    init(retire: @escaping @Sendable () async -> Void) {
        self.retire = retire
    }

    func reconcile() async {
        while let retiring { await retiring.value }
        if let previous, !previous.exited { return }
        await observe(ProcessUtils.currentHostIdentity(), previousExited: previous != nil)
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
