import Foundation
import WebKit

// Polyscias full-native Gate1 (2026-11-25): migration-only reader of the Build99 Web storage.
//
// Build99 (Capacitor 8.0.2, no server config) stored everything in localStorage of the origin capacitor://localhost inside the
// app's default (persistent) WKWebsiteDataStore. After an ordinary update of the same app (same bundle ID, same data container)
// that storage is still there. This reader opens it the only supported way - through WebKit itself - and returns every
// key/value raw:
// - it registers a handler for the `capacitor` scheme that serves ONE minimal empty page for capacitor://localhost and nothing
//   else, so none of the old app's code runs (the old reader deletes in-progress saves it cannot read, and boot code prunes keys);
// - it only enumerates localStorage; it never calls setItem/removeItem/clear;
// - it reports, per value, the UTF-16 length and an FNV-1a checksum computed on the JavaScript string, so a lossy hand-over
//   (e.g. a lone surrogate) is detected instead of being migrated silently;
// - it asks WKWebsiteDataStore whether any localStorage record exists, so an empty read is never mistaken for a fresh install.
// It is used once, before the native store is committed. It is not a fallback for any daily feature.

struct PolysciasLegacyWebStoreReader: PolysciasLegacyStoreReader {
    func read() async throws -> PolysciasLegacyRead {
        try await PolysciasLegacyWebReadSession().read()
    }
}

enum PolysciasLegacyReaderError: Error {
    case navigationFailed(String)
    case scriptFailed(String)
    case malformedResult
}

@MainActor
final class PolysciasLegacyWebReadSession: NSObject, WKNavigationDelegate, WKURLSchemeHandler {
    static let pagePath = "/__polyscias_legacy_reader__.html"
    private static let page = Data("<!doctype html><html><head><meta charset=\"utf-8\"><title>Polyscias migration</title></head><body></body></html>".utf8)
    private static let script = """
    const out = { origin: location.origin, length: localStorage.length, entries: [], checks: [] };
    for (let i = 0; i < localStorage.length; i++) {
      const key = localStorage.key(i);
      const value = localStorage.getItem(key);
      out.entries.push([key, value]);
      let hash = 0x811c9dc5;
      for (let j = 0; j < value.length; j++) { hash ^= value.charCodeAt(j); hash = Math.imul(hash, 0x01000193); }
      out.checks.push([key, value.length, hash >>> 0]);
    }
    return JSON.stringify(out);
    """

    private var webView: WKWebView?
    private var navigation: CheckedContinuation<Void, Error>?
    private(set) var recordDisplayNames: [String] = []

    func read() async throws -> PolysciasLegacyRead {
        let dataStore = WKWebsiteDataStore.default()
        let records = await dataStore.dataRecords(ofTypes: [WKWebsiteDataTypeLocalStorage])
        recordDisplayNames = records.map(\.displayName).sorted()
        PolysciasMigrationDiagnostics.shared.recordDisplayNames = recordDisplayNames

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.setURLSchemeHandler(self, forURLScheme: "capacitor")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        self.webView = webView
        defer {
            webView.navigationDelegate = nil
            webView.stopLoading()
            self.webView = nil
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            navigation = continuation
            webView.load(URLRequest(url: URL(string: "capacitor://localhost\(Self.pagePath)")!))
        }

        let raw: Any?
        do { raw = try await webView.callAsyncJavaScript(Self.script, arguments: [:], in: nil, contentWorld: .page) }
        catch { throw PolysciasLegacyReaderError.scriptFailed(String(describing: error)) }
        guard let text = raw as? String, let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let origin = object["origin"] as? String, let length = object["length"] as? Int,
              let entryList = object["entries"] as? [[Any]], let checkList = object["checks"] as? [[Any]] else {
            throw PolysciasLegacyReaderError.malformedResult
        }
        var entries: [String: String] = [:]
        for pair in entryList {
            guard pair.count == 2, let key = pair[0] as? String, let value = pair[1] as? String else { throw PolysciasLegacyReaderError.malformedResult }
            entries[key] = value
        }
        var checks: [String: PolysciasLegacyValueCheck] = [:]
        for item in checkList {
            guard item.count == 3, let key = item[0] as? String, let count = item[1] as? Int, let hash = (item[2] as? NSNumber)?.uint32Value else {
                throw PolysciasLegacyReaderError.malformedResult
            }
            checks[key] = PolysciasLegacyValueCheck(utf16Length: count, fnv1a: hash)
        }
        PolysciasMigrationDiagnostics.shared.reads += 1
        // Presence is decided from the observation made BEFORE this page was ever opened (PolysciasLegacyMigration presenceProbe);
        // what WebKit lists now may include a record this page created itself. Passed on for diagnostics and unit-level use only.
        return PolysciasLegacyRead(origin: origin, entries: entries, reportedCount: length, sourceChecks: checks,
                                   legacyRecordPresent: !records.isEmpty)
    }

    /// Observation of old data that does not open any page (r2/r3, 2026-11-25). Simulator S1 showed fetchDataRecords returning
    /// no localStorage record for capacitor://localhost even with old data present, so WebKit's own file is checked as well.
    static func observePresence() async -> PolysciasLegacyPresence {
        let records = await WKWebsiteDataStore.default().dataRecords(ofTypes: [WKWebsiteDataTypeLocalStorage])
        let files = legacyLocalStorageFilesPresent()
        PolysciasMigrationDiagnostics.shared.presenceBeforeRead = ["files": files.map { $0 ? "yes" : "no" } ?? "unknown", "records": records.isEmpty ? "none" : records.map(\.displayName).joined(separator: ",")]
        return PolysciasLegacyPresence(files: files, records: !records.isEmpty)
    }

    /// WebKit's localStorage file for capacitor://localhost: true / false / nil = unknown (PolysciasLegacyPresenceScanner, r5).
    nonisolated static func legacyLocalStorageFilesPresent() -> Bool? {
        PolysciasLegacyPresenceScanner.scan(library: FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first)
    }

    // MARK: WKURLSchemeHandler - serves the one empty page, nothing from the old app bundle.

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.host == "localhost", url.path == Self.pagePath else {
            let response = HTTPURLResponse(url: urlSchemeTask.request.url ?? URL(string: "capacitor://localhost/")!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didFinish()
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/html; charset=utf-8", "Content-Length": "\(Self.page.count)"])!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(Self.page)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        self.navigation?.resume(); self.navigation = nil
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        self.navigation?.resume(throwing: PolysciasLegacyReaderError.navigationFailed(String(describing: error))); self.navigation = nil
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.navigation?.resume(throwing: PolysciasLegacyReaderError.navigationFailed(String(describing: error))); self.navigation = nil
    }
}

/// Counters for the Simulator verification export (no user data in here).
final class PolysciasMigrationDiagnostics {
    static let shared = PolysciasMigrationDiagnostics()
    var reads = 0
    var recordDisplayNames: [String] = []
    var presenceBeforeRead: [String: String] = [:]
}
