import AppKit
import KnockCore
import SwiftUI

final class PanelModel: ObservableObject {
    @Published var rows: [Row] = []
    var open: (Row) -> Void = { _ in }
    var dismiss: (Row) -> Void = { _ in }
    var settings: () -> Void = {}
}

/// The list under the icon. It never takes the keyboard on its own, so it can open while you type.
final class Panel: NSPanel {
    static let width: CGFloat = 340
    /// Glass draws its own shadow and needs room for it, or a square edge shows around the corners.
    /// At the top it stops at the menu bar, so the window never covers your other icons.
    private static let margin: NSEdgeInsets = {
        if #available(macOS 26, *) { return NSEdgeInsets(top: 6, left: 40, bottom: 40, right: 40) }
        return NSEdgeInsets()
    }()
    private let host: NSHostingView<PanelView>
    private weak var anchor: NSStatusBarButton?
    private var closing: Timer?
    private var clicks: Any?

    init(model: PanelModel, anchor: NSStatusBarButton?) {
        host = FirstClickView(rootView: PanelView(model: model))
        self.anchor = anchor
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        setAccessibilityLabel("Knock")

        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 16
            glass.contentView = host
            glass.translatesAutoresizingMaskIntoConstraints = false
            let room = NSView()
            room.addSubview(glass)
            contentView = room
            NSLayoutConstraint.activate([
                glass.topAnchor.constraint(equalTo: room.topAnchor, constant: Self.margin.top),
                glass.leadingAnchor.constraint(equalTo: room.leadingAnchor, constant: Self.margin.left),
                glass.widthAnchor.constraint(equalToConstant: Self.width),
            ])
            hasShadow = false
        } else {
            hasShadow = true
            let blur = NSVisualEffectView()
            blur.material = .popover
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = 12
            blur.layer?.masksToBounds = true
            host.autoresizingMask = [.width, .height]
            blur.addSubview(host)
            contentView = blur
        }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    /// You clicked the icon: stays until you click elsewhere or press Escape.
    func open() {
        place()
        makeKeyAndOrderFront(nil)
        closing?.invalidate()
        closing = nil
        clicks = clicks ?? NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, anchor?.window?.frame.contains(NSEvent.mouseLocation) != true else { return }
            close()
        }
    }

    /// A session knocked: shows up without taking focus, and leaves by itself.
    func knock() {
        if isVisible, closing == nil { return place() }
        place()
        orderFrontRegardless()
        closing?.invalidate()
        closing = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            // Still reading it: look again shortly.
            if list.contains(NSEvent.mouseLocation) { timer.fireDate = .now + 2 } else { close() }
        }
    }

    override func close() {
        closing?.invalidate()
        closing = nil
        clicks.map(NSEvent.removeMonitor)
        clicks = nil
        orderOut(nil)
    }

    /// The visible part, on screen.
    private var list: NSRect {
        NSRect(x: frame.minX + Self.margin.left, y: frame.minY + Self.margin.bottom,
               width: frame.width - Self.margin.left - Self.margin.right, height: frame.height - Self.margin.top - Self.margin.bottom)
    }

    /// Under the icon, inside the screen. Without an icon in sight, in the top right corner.
    func place() {
        host.layoutSubtreeIfNeeded()
        let size = NSSize(width: Self.width, height: host.fittingSize.height)
        // Menu bar managers hide an icon by pushing it far to the left, off its menu bar.
        let shown = anchor?.window.flatMap { $0.screen.map(\.frame.maxY) == $0.frame.maxY ? $0 : nil }
        guard let screen = shown?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let icon = shown?.frame ?? NSRect(x: area.maxX, y: area.maxY, width: 0, height: 0)
        let x = min(max(icon.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        var origin = NSPoint(x: x, y: min(icon.minY, area.maxY) - 6 - size.height)
        if Demo.backdrop != nil, let area = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor })?.visibleFrame {
            origin = NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
        }
        setFrame(NSRect(x: origin.x - Self.margin.left, y: origin.y - Self.margin.bottom, width: size.width + Self.margin.left + Self.margin.right,
                        height: size.height + Self.margin.top + Self.margin.bottom), display: true)
        Demo.showBackdrop(under: self, around: list)
    }
}

/// The panel is usually not the active window, and the first click should already count.
private final class FirstClickView: NSHostingView<PanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    private static let most = 8

    var body: some View {
        VStack(spacing: 0) {
            if model.rows.count > Self.most {
                ScrollView { list }.frame(height: CGFloat(Self.most) * RowView.height)
            } else {
                list
            }
            HStack {
                Spacer()
                Button("Settings") { model.settings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
        }
        .padding(6)
        .frame(width: Panel.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var list: some View {
        TimelineView(.everyMinute) { time in
            VStack(spacing: 0) {
                ForEach(model.rows, id: \.id) { row in
                    // The first working one, below those that wait for you.
                    if row.state == .working, row.id != model.rows[0].id, row.id == model.rows.first(where: { $0.state == .working })?.id {
                        Divider().padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    RowView(row: row, now: max(time.date, .now), open: { model.open(row) }, dismiss: { model.dismiss(row) })
                }
            }
        }
    }
}

private struct RowView: View {
    static let height: CGFloat = 48
    let row: Row
    let now: Date
    let open: () -> Void
    let dismiss: () -> Void
    @State private var isHovered = false
    private var canDismiss: Bool { isHovered && row.state == .done }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                mark.frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.title).font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 8)
                        Text("\(row.source) · \(Phrase.age(since: row.since, now: now))")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .layoutPriority(1)
                            .opacity(canDismiss ? 0 : 1)
                    }
                    Text(row.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: Self.height)
            .background(RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(isHovered ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if canDismiss {
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: Self.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Don't show")
                .accessibilityLabel("Don't show \(row.title)")
            }
        }
        .onHover { isHovered = $0 }
        .help(row.project)
        .accessibilityLabel("\(row.title), \(row.detail), \(row.source)")
    }

    /// Orange: blocked on you. Green: done. Yellow, turning: working.
    @ViewBuilder private var mark: some View {
        switch row.state {
        case .blocked: Circle().fill(Color(nsColor: .knock))
        case .done: Circle().fill(Color(nsColor: .knockDone))
        case .working: Spinner().alignmentGuide(.firstTextBaseline) { $0[.bottom] }
        }
    }
}

/// A turning arc. Core Animation turns it, so it costs the app nothing. It moves in 12 steps:
/// a smooth turn makes macOS redraw the glass on every frame, about 10% of a core.
private struct Spinner: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { SpinnerView(width: 2) }
    func updateNSView(_ view: NSView, context: Context) {}
}

final class SpinnerView: NSView {
    var color = NSColor.knockWorking { didSet { needsDisplay = true } }
    private let arc = CAShapeLayer()

    init(width: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        arc.fillColor = nil
        arc.lineWidth = width
        arc.lineCap = .round
        arc.strokeEnd = 0.7
        layer?.addSublayer(arc)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        arc.frame = bounds
        arc.path = CGPath(ellipseIn: bounds.insetBy(dx: 0.5, dy: 0.5), transform: nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        turn.values = (0..<12).map { -2 * Double.pi * Double($0) / 12 }
        turn.calculationMode = .discrete
        turn.duration = 1.1
        turn.repeatCount = .infinity
        turn.isRemovedOnCompletion = false
        arc.add(turn, forKey: "turn")
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { arc.strokeColor = color.cgColor }
    /// Clicks are for what is under it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension NSColor {
    /// Something is blocked on you. In the menu bar icon it wins over the yellow of working.
    static let knock = pair(dark: (1, 0.55, 0.16), light: (0.85, 0.40, 0))
    static let knockDone = pair(dark: (0.22, 0.82, 0.40), light: (0.13, 0.62, 0.27))
    static let knockWorking = pair(dark: (1, 0.84, 0.10), light: (0.80, 0.62, 0))
    /// The spinner in a filled icon.
    static let knockOnFill = pair(dark: (0, 0, 0), light: (1, 1, 1))

    private static func pair(dark: (CGFloat, CGFloat, CGFloat), light: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let (red, green, blue) = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        }
    }
}
