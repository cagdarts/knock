import CoreServices
import Foundation

/// Watches the files in which Claude Code records its sessions. No hook reports a turn you
/// interrupted, so without this the icon would go on saying that something is working.
/// The system wakes us when a file changes. It only runs while a session is working.
final class Records {
    private let changed: () -> Void
    private var stream: FSEventStreamRef?

    init(changed: @escaping () -> Void) { self.changed = changed }

    func watch(_ isOn: Bool) {
        if isOn, stream == nil { start() } else if !isOn, let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private func start() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/sessions").resolvingSymlinksInPath()
        // Lives as long as the app, like its owner.
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let call: FSEventStreamCallback = { _, info, _, _, _, _ in
            Unmanaged<Records>.fromOpaque(info!).takeUnretainedValue().changed()
        }
        guard let stream = FSEventStreamCreate(nil, call, &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                               1, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)) else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        self.stream = stream
    }
}
