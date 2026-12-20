import AppKit
import Darwin
import LogicProMCP

// AppKit can stop the outer CFRunLoop when a CLI first presents a panel.
// Swift's async entry point treats that stop as process completion. Keep
// the server lifetime tied to its own exit code and only dispatch AppKit
// events once a native file drag needs them.
Task {
    exit(await LogicProMCPMain.exitCode(arguments: CommandLine.arguments))
}
while true {
    if AlchemyEventLoop.requested {
        NSApplication.shared.run()
    } else {
        CFRunLoopRun()
    }
}
