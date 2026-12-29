import AppKit
import KnockCore
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let spinner = SpinnerView(width: 1.3)
    private let model = PanelModel()
    private lazy var panel = Panel(model: model, anchor: item.button)
    private var inbox: Inbox?
    private lazy var records = Records { [weak self] in
        self?.sync()
        self?.refresh()
    }
    private var store = SessionStore(dismissed: UserDefaults.standard.dictionary(forKey: "dismissed") as? [String: Date] ?? [:])

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        menu.autoenablesItems = false
        item.autosaveName = "Knock"
        item.button?.target = self
        item.button?.action = #selector(clickIcon)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.addSubview(spinner)
        item.button?.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(placeSpinner), name: NSView.frameDidChangeNotification, object: item.button)
        model.open = { [weak self] in self?.open($0) }
        model.dismiss = { [weak self] in self?.dismiss($0) }
        model.settings = { [weak self] in self?.showMenu() }
        if Demo.isOn {
            refresh()
            if Demo.showsList { panel.open() }
            return
        }
        do {
            inbox = try Inbox { [weak self] in self?.receive($0) }
        } catch {
            show(error)
        }
        Agent.allCases.forEach(Quiet.begin)
        sync(isLaunch: true)
        refresh()
        // The very first launch: point at what to do next.
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            if !Agent.allCases.contains(where: { HookSettings(agent: $0).isInstalled }) { DispatchQueue.main.async(execute: showMenu) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if Demo.isOn { return }
        Agent.allCases.forEach(Quiet.end)
        inbox?.stop()
    }

    // MARK: Sessions

    private func receive(_ batch: [(HookEvent, Date)]) {
        let before = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.id, $0) })
        for (event, date) in batch { store.apply(event, at: date) }
        sync()
        refresh()
        // A session that starts working is no reason to call you.
        if opensByItself, model.rows.contains(where: { $0.state != .working && (before[$0.id]?.since != $0.since || before[$0.id]?.state != $0.state) }) {
            panel.knock()
        }
    }

    private func sync(isLaunch: Bool = false) {
        if Demo.isOn { return }
        store.sync(claude: LiveSession.claude(), codexNames: LiveSession.codexNames(), isLaunch: isLaunch)
    }

    private func open(_ row: Row) {
        panel.close()
        store.open(row.id)
        refresh()
        // Let the panel go first: a first AppleScript run can wait on a permission prompt.
        DispatchQueue.main.async { Opener.open(row.place) }
    }

    private func dismiss(_ row: Row) {
        store.dismiss(row.id, now: .now)
        if !Demo.isOn { UserDefaults.standard.set(store.dismissed, forKey: "dismissed") }
        refresh()
    }

    private func refresh() {
        let rows = Demo.isOn ? Row.demo(now: .now) : store.rows(now: .now)
        model.rows = rows
        let waiting = rows.filter { $0.state != .working }.count
        let isBlocked = rows.contains { $0.state == .blocked }
        let isWorking = rows.contains { $0.state == .working }
        inbox?.setBlocked(isBlocked)
        if !Demo.isOn { records.watch(isWorking) }
        if panel.isVisible { rows.isEmpty ? panel.close() : panel.place() }

        guard let button = item.button else { return }
        let symbol = NSImage(systemSymbolName: waiting == 0 ? "bubble.left" : "bubble.left.fill", accessibilityDescription: nil)
        let color: NSColor? = isBlocked ? .knock : isWorking ? .knockWorking : nil
        button.image = color.map { symbol?.withSymbolConfiguration(.init(paletteColors: [$0])) } ?? symbol
        button.image?.isTemplate = color == nil
        button.imagePosition = waiting == 0 ? .imageOnly : .imageLeading
        button.appearsDisabled = rows.isEmpty
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)]
        if isBlocked { attributes[.foregroundColor] = NSColor.knock }
        button.attributedTitle = NSAttributedString(string: waiting == 0 ? "" : " \(waiting)", attributes: attributes)
        button.setAccessibilityLabel("Knock, \(waiting) waiting, \(rows.count - waiting) working")
        spinner.isHidden = !isWorking
        spinner.color = waiting == 0 ? .knockWorking : .knockOnFill
        placeSpinner()
    }

    /// In the middle of the bubble, which sits a little above the middle of its image because of the tail.
    @objc private func placeSpinner() {
        guard let button = item.button, let cell = button.cell as? NSButtonCell else { return }
        let image = cell.imageRect(forBounds: button.bounds), size: CGFloat = 6
        let y = button.isFlipped ? image.minY + image.height * 0.42 : image.maxY - image.height * 0.42
        spinner.frame = NSRect(x: image.midX - size / 2, y: y - size / 2, width: size, height: size)
    }

    // MARK: Icon and settings

    @objc private func clickIcon() {
        if panel.isVisible { return panel.close() }
        sync()
        refresh()
        if model.rows.isEmpty || NSApp.currentEvent?.type == .rightMouseUp { showMenu() } else { panel.open() }
    }

    private func showMenu() {
        panel.close()
        guard let button = item.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for agent in Agent.allCases {
            let settings = HookSettings(agent: agent)
            let isInstalled = Demo.isOn || settings.isInstalled
            guard isInstalled || settings.isAgentPresent else { continue }
            let line = add(isInstalled ? "\(agent.name) Connected" : "Connect \(agent.name)", #selector(toggleHooks))
            line.representedObject = agent
            line.state = isInstalled ? .on : .off
        }
        menu.addItem(.sectionHeader(title: "Original Notifications"))
        add("Mute in Terminal", #selector(toggleMute)).state = Quiet.isOn ? .on : .off
        for agent in Agent.allCases where NSWorkspace.shared.urlForApplication(withBundleIdentifier: agent.appID) != nil {
            add("Mute \(agent.appName) App…", #selector(openAppNotifications)).representedObject = agent
        }
        menu.addItem(.separator())
        add("Open List Automatically", #selector(toggleOpensByItself)).state = opensByItself ? .on : .off
        add("Open at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        add("Quit Knock" + (version.map { " \($0)" } ?? ""), #selector(quit))
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector) -> NSMenuItem {
        let line = NSMenuItem(title: title, action: Demo.isOn ? nil : action, keyEquivalent: "")
        line.target = self
        menu.addItem(line)
        return line
    }

    @objc private func toggleHooks(_ sender: NSMenuItem) {
        guard let agent = sender.representedObject as? Agent else { return }
        let settings = HookSettings(agent: agent)
        // Put the agent's own notifications back first, then mute it if it is connected.
        Quiet.end(agent)
        defer { Quiet.begin(agent) }
        do {
            if settings.isInstalled { return try settings.remove() }
            try settings.install()
            if agent == .codex {
                alert("Codex needs your OK", "Codex runs new hooks only after you trust them. Open codex in a terminal, type /hooks and trust the ones from Knock.")
            }
        } catch {
            show(error)
        }
    }

    /// Off unless you turn it on: until then only the icon tells that a session waits.
    private var opensByItself: Bool {
        get { UserDefaults.standard.bool(forKey: "opensByItself") }
        set { UserDefaults.standard.set(newValue, forKey: "opensByItself") }
    }

    @objc private func toggleOpensByItself() { opensByItself.toggle() }

    @objc private func toggleMute() { Quiet.isOn.toggle() }

    /// No app can flip another app's notifications, so go to the macOS page that can.
    @objc private func openAppNotifications(_ sender: NSMenuItem) {
        guard let agent = sender.representedObject as? Agent,
              let page = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(agent.appID)") else { return }
        NSWorkspace.shared.open(page)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            show(error)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func show(_ error: Error) { alert("That did not work", error.localizedDescription) }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
