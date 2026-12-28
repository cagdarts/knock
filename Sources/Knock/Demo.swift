import AppKit

/// Launch flags for scripts/screenshots.sh.
///   --demo              made-up sessions; reads and changes nothing on this Mac
///   --show              opens the list at launch
///   --backdrop <image>  puts the list in the middle of the screen, over a piece of that image
enum Demo {
    static let isOn = CommandLine.arguments.contains("--demo")
    static let showsList = CommandLine.arguments.contains("--show")
    static let backdrop = CommandLine.arguments.firstIndex(of: "--backdrop")
        .flatMap { CommandLine.arguments.dropFirst($0 + 1).first }.flatMap(NSImage.init(contentsOfFile:))

    private static var window: NSWindow?

    static func showBackdrop(under list: NSWindow, around body: NSRect) {
        guard let backdrop else { return }
        let window = NSWindow(contentRect: body.insetBy(dx: -70, dy: -56), styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(list.level.rawValue - 1)
        window.contentView = NSView()
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.contents = backdrop
        window.contentView?.layer?.contentsGravity = .resizeAspectFill
        window.orderFrontRegardless()
        self.window = window
    }
}
