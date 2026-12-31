// The model's test harness: the app's real model, presentation and settings code, compiled with
// the app's concurrency settings by `run-tests.sh`, on the Debug stand-ins for Úschovna, the
// Compressor, BetterTab's engine and the old apps. Every scenario checks behaviour and wording
// against the design (`design/prototype/Essentials-v1-spec.dc.html`). Nothing here sends,
// encodes, or touches anything outside a temporary folder.
//
// Usage: harness [scenario names…]   (no names: all of them)

import Foundation

// Arguments after the first that starts with "-" are the system's (`-AppleLocale en_US`).
let selected = Set(CommandLine.arguments.dropFirst().prefix { !$0.hasPrefix("-") })

try Files.make()
defer { Files.remove() }

let scenarios = zoneScenarios() + flowScenarios() + queueScenarios() + panelScenarios() + shellScenarios()
    + resultScenarios() + presetScenarios() + convertScenarios()

var failed: [String] = []
var ran = 0
let began = ContinuousClock.now
for (name, scenario) in scenarios where selected.isEmpty || selected.contains(name) {
    let started = ContinuousClock.now
    ran += 1
    do {
        try await scenario()
        print("PASS  \(name)  (\(ContinuousClock.now - started))")
    } catch {
        failed.append(name)
        print("FAIL  \(name): \(error)")
    }
}
Files.remove()
if ran == 0 {
    print("No scenario is called that. They are:\n" + scenarios.map { "  \($0.name)" }.joined(separator: "\n"))
    exit(2)
}
print(failed.isEmpty
    ? "\nAll \(ran) scenarios passed in \(ContinuousClock.now - began)."
    : "\n\(failed.count) of \(ran) failed: \(failed.joined(separator: ", "))")
exit(failed.isEmpty ? 0 : 1)
