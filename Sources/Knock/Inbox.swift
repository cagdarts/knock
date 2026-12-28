import Foundation
import KnockCore

/// The folder hooks write to. The kernel wakes us when a file lands, so waiting costs nothing.
final class Inbox {
    private let folder: URL
    private let events: URL
    private var source: DispatchSourceFileSystemObject?
    private let receive: ([(HookEvent, Date)]) -> Void

    init(receive: @escaping ([(HookEvent, Date)]) -> Void) throws {
        let files = FileManager.default
        folder = files.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Knock")
        events = folder.appending(path: "events")
        self.receive = receive

        try files.createDirectory(at: events, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Left from a run that did not quit cleanly.
        for file in try files.contentsOfDirectory(at: events, includingPropertiesForKeys: nil) { try? files.removeItem(at: file) }
        setBlocked(false)

        try HookScript.write(to: folder)

        let descriptor = open(events.path, O_EVTONLY)
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.drain() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source

        // From here on, hooks deliver.
        try Data("\(ProcessInfo.processInfo.processIdentifier)\n".utf8).write(to: folder.appending(path: "pid"), options: .atomic)
    }

    func stop() {
        try? FileManager.default.removeItem(at: folder.appending(path: "pid"))
        setBlocked(false)
        source?.cancel()
    }

    /// While this file exists, hooks also report finished tool calls.
    func setBlocked(_ blocked: Bool) {
        let flag = folder.appending(path: "blocked")
        if blocked {
            if !FileManager.default.fileExists(atPath: flag.path) { try? Data().write(to: flag) }
        } else {
            try? FileManager.default.removeItem(at: flag)
        }
    }

    private func drain() {
        let files = (try? FileManager.default.contentsOfDirectory(at: events, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let batch = files.filter { $0.pathExtension == "event" }.compactMap { file -> (HookEvent, Date)? in
            defer { try? FileManager.default.removeItem(at: file) }
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now
            guard let data = try? Data(contentsOf: file), let event = HookEvent(file: data) else { return nil }
            return (event, date)
        }
        if !batch.isEmpty { receive(batch.sorted { $0.1 < $1.1 }) }
    }
}
