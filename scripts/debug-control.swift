// Sends a command to a running Debug build of Essentials (`Essentials/Debug/DebugControl.swift`,
// which lists the commands). The app listens only in a simulated run (`--simulate`) or when
// launched with `--debug-control`.
//
// Usage: xcrun swift scripts/debug-control.swift [--pid <pid>] <command> [args…]
//
// Without `--pid` every listening copy of the app carries the command out; with it, only that one.
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
var name = "com.luksanss.Essentials.debug"
if arguments.first == "--pid", arguments.count >= 2 {
    name += "." + arguments[1]
    arguments.removeFirst(2)
}
guard let command = arguments.first else {
    print("usage: debug-control.swift [--pid <pid>] <command> [args…]")
    exit(1)
}
DistributedNotificationCenter.default().postNotificationName(
    Notification.Name(name), object: command,
    userInfo: ["args": Array(arguments.dropFirst())], deliverImmediately: true)
