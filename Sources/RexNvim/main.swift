import AppKit
import Foundation
import RexNvimCore

final class RexNvimAppDelegate: NSObject, NSApplicationDelegate {
    private var exitWorkItem: DispatchWorkItem?
    private let config = RexNvimConfig.load()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let cliArgs = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }
        if !cliArgs.isEmpty {
            let targets = cliArgs.compactMap { TargetParser.parse(argument: $0) }
            if !targets.isEmpty {
                RexClient.open(targets: targets, config: config)
            }
        }
        scheduleExit(delay: 0.6)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let targets = urls.compactMap { TargetParser.parse(url: $0) }
        if !targets.isEmpty {
            RexClient.open(targets: targets, config: config)
        }
        scheduleExit(delay: 0.5)
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        if let target = TargetParser.parse(argument: filename) {
            RexClient.open(targets: [target], config: config)
        }
        scheduleExit(delay: 0.5)
        return true
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let targets = filenames.compactMap { TargetParser.parse(argument: $0) }
        if !targets.isEmpty {
            RexClient.open(targets: targets, config: config)
        }
        sender.reply(toOpenOrPrint: .success)
        scheduleExit(delay: 0.5)
    }

    private func scheduleExit(delay: TimeInterval) {
        exitWorkItem?.cancel()
        let item = DispatchWorkItem {
            NSApp.terminate(nil)
        }
        exitWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = RexNvimAppDelegate()
app.delegate = delegate
app.run()
