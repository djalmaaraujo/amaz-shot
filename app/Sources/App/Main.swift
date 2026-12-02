import AppKit

@main
@MainActor
enum AmazshotMain {
    static let delegate = AppDelegate()

    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if let first = arguments.first, !first.hasPrefix("-psn"), !first.hasPrefix("-NS"), !first.hasPrefix("-Apple") {
            CLIClient.run(arguments)
        }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
