import Foundation

/// Where AirconBot keeps its login token, status and log: ~/AirconBot.
/// The token is a short code the aircon website gives after you sign in.
/// It is stored only on this Mac and readable only by your user account.
enum TokenProvider {
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("AirconBot", isDirectory: true)
    }
    static var tokenFile: URL { folder.appendingPathComponent("token") }

    static func savedToken() -> String? {
        guard let raw = try? String(contentsOf: tokenFile, encoding: .utf8) else { return nil }
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func save(_ token: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? token.write(to: tokenFile, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenFile.path)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: tokenFile)
    }
}
