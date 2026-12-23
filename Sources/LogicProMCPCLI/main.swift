import CoreFoundation
import Darwin
import LogicProMCP

// AppKit can stop the outer CFRunLoop when a CLI first presents a panel.
// Swift's async entry point treats that stop as process completion. Keep
// the server lifetime tied to its own exit code.
Task {
    exit(await LogicProMCPMain.exitCode(arguments: CommandLine.arguments))
}
while true { CFRunLoopRun() }
