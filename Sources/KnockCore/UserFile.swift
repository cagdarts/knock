import Foundation

enum UserFile {
    /// Replaces a settings file in one step. Keeps its permissions, and a symlink stays a symlink.
    static func write(_ text: String, to file: URL) throws {
        let files = FileManager.default
        let target = file.resolvingSymlinksInPath()
        let mode = (try? files.attributesOfItem(atPath: target.path))?[.posixPermissions] ?? 0o600
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: target, options: .atomic)
        try files.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path)
    }
}
