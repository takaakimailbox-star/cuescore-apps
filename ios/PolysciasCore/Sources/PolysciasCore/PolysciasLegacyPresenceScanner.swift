import Foundation

// Polyscias full-native Gate1 r5 (2026-11-25, after Codex's presence review): does the app container hold WebKit's localStorage
// file for the Build99 origin capacitor://localhost? Three answers, never two:
//   true  - a matching file was found (current layout: Library/WebKit/<bundle>/WebsiteData/Default/<h>/<h>/origin naming
//           "capacitor" and "localhost" next to LocalStorage/localstorage.sqlite3; older layout: capacitor_localhost_0.localstorage)
//   false - the scan completed without any error and found none (including: Library/WebKit does not exist)
//   nil   - unknown: the Library URL is unavailable, Library/WebKit exists but could not be listed completely, or an `origin`
//           file could not be read. Unknown is never recorded as "no old data" (the migration fails safely instead).
// Only file names and the small `origin` files are read; WebKit's database is never opened.

public enum PolysciasLegacyPresenceScanner {
    public static func scan(library: URL?, fileManager: FileManager = .default) -> Bool? {
        guard let library else { return nil }
        let webKit = library.appendingPathComponent("WebKit", isDirectory: true)
        var isDirectory: ObjCBool = false
        if !fileManager.fileExists(atPath: webKit.path, isDirectory: &isDirectory) {
            // Absent only if the Library itself can be listed (otherwise "not found" may just mean "not allowed").
            return (try? fileManager.contentsOfDirectory(atPath: library.path)) == nil ? nil : false
        }
        guard isDirectory.boolValue else { return nil }
        var incomplete = false
        guard let walker = fileManager.enumerator(at: webKit, includingPropertiesForKeys: [.isDirectoryKey], options: [],
                                                  errorHandler: { _, _ in incomplete = true; return true }) else { return nil }
        let capacitor = Data("capacitor".utf8), localhost = Data("localhost".utf8)
        for case let url as URL in walker {
            let name = url.lastPathComponent
            if name == "capacitor_localhost_0.localstorage" { return true }
            guard name == "origin" else { continue }
            guard let bytes = try? Data(contentsOf: url) else { incomplete = true; continue }
            guard bytes.range(of: capacitor) != nil, bytes.range(of: localhost) != nil else { continue }
            let database = url.deletingLastPathComponent().appendingPathComponent("LocalStorage/localstorage.sqlite3")
            if fileManager.fileExists(atPath: database.path) { return true }
            // The origin is the Build99 origin but its database is not visible: it may be unreadable rather than absent.
            let storage = url.deletingLastPathComponent().appendingPathComponent("LocalStorage", isDirectory: true)
            if fileManager.fileExists(atPath: storage.path), (try? fileManager.contentsOfDirectory(atPath: storage.path)) == nil { incomplete = true }
        }
        return incomplete ? nil : false
    }
}
