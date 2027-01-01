import Cocoa
import Foundation
import WebKit

/// WKWebView subclass suppressing browser-style context menu items (Reload, Back, Forward, etc.).
final class FolioWebView: WKWebView {
    private static let blockedMenuIds: Set<String> = [
        "WKMenuItemIdentifierReload",
        "WKMenuItemIdentifierGoBack",
        "WKMenuItemIdentifierGoForward",
        "WKMenuItemIdentifierOpenLinkInNewWindow",
        "WKMenuItemIdentifierDownloadLinkedFile",
        "WKMenuItemIdentifierInspectElement",
    ]

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        for item in menu.items.reversed() {
            if let id = item.identifier?.rawValue, Self.blockedMenuIds.contains(id) {
                menu.removeItem(item)
            }
        }
        // Collapse leading/trailing or duplicate separators.
        while let first = menu.items.first, first.isSeparatorItem {
            menu.removeItem(first)
        }
        while let last = menu.items.last, last.isSeparatorItem {
            menu.removeItem(last)
        }
    }
}

/// Serves bundled frontend assets (`folio://app/...`) and registered PDFs (`folio://app/books/<id>`)
/// on the same origin with streaming and HTTP Range (206) support.
final class FolioSchemeHandler: NSObject, WKURLSchemeHandler {
    private let appRootURL: URL
    private let bookLookup: (String) -> URL?
    private let ioQueue = DispatchQueue(label: "com.zhiyefolio.reader.scheme", qos: .userInitiated, attributes: .concurrent)
    private let stoppedLock = NSLock()
    private var stoppedTasks = Set<ObjectIdentifier>()

    init(appRootURL: URL, bookLookup: @escaping (String) -> URL?) {
        self.appRootURL = appRootURL.standardizedFileURL
        self.bookLookup = bookLookup
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let taskKey = ObjectIdentifier(urlSchemeTask as AnyObject)
        stoppedLock.lock()
        stoppedTasks.remove(taskKey)
        stoppedLock.unlock()

        guard let url = urlSchemeTask.request.url,
              url.scheme?.lowercased() == "folio",
              url.host?.lowercased() == "app"
        else {
            respondError(task: urlSchemeTask, key: taskKey, url: urlSchemeTask.request.url, status: 404)
            return
        }

        let rawPath = url.path
        if rawPath.hasPrefix("/books/") {
            let bookId = String(rawPath.dropFirst("/books/".count))
            guard !bookId.isEmpty, !bookId.contains("/"), let pdfURL = bookLookup(bookId) else {
                respondError(task: urlSchemeTask, key: taskKey, url: url, status: 404)
                return
            }
            let rangeHeader = urlSchemeTask.request.value(forHTTPHeaderField: "Range")
            ioQueue.async { [weak self] in
                self?.streamFile(
                    fileURL: pdfURL,
                    mimeType: "application/pdf",
                    cacheControl: "no-store",
                    rangeHeader: rangeHeader,
                    requestURL: url,
                    task: urlSchemeTask,
                    key: taskKey
                )
            }
            return
        }

        let relative = rawPath.isEmpty || rawPath == "/" ? "index.html" : String(rawPath.dropFirst())
        let candidate = appRootURL.appendingPathComponent(relative).standardizedFileURL
        let rootPrefix = appRootURL.path.hasSuffix("/") ? appRootURL.path : appRootURL.path + "/"
        guard candidate.path.hasPrefix(rootPrefix),
              FileManager.default.fileExists(atPath: candidate.path)
        else {
            respondError(task: urlSchemeTask, key: taskKey, url: url, status: 404)
            return
        }

        let mime = Self.mimeType(for: candidate.pathExtension.lowercased())
        let rangeHeader = urlSchemeTask.request.value(forHTTPHeaderField: "Range")
        ioQueue.async { [weak self] in
            self?.streamFile(
                fileURL: candidate,
                mimeType: mime,
                cacheControl: "no-cache",
                rangeHeader: rangeHeader,
                requestURL: url,
                task: urlSchemeTask,
                key: taskKey
            )
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let taskKey = ObjectIdentifier(urlSchemeTask as AnyObject)
        stoppedLock.lock()
        stoppedTasks.insert(taskKey)
        stoppedLock.unlock()
    }

    private func isStopped(_ key: ObjectIdentifier) -> Bool {
        stoppedLock.lock()
        defer { stoppedLock.unlock() }
        return stoppedTasks.contains(key)
    }

    private func clearStopped(_ key: ObjectIdentifier) {
        stoppedLock.lock()
        stoppedTasks.remove(key)
        stoppedLock.unlock()
    }

    private func respondError(task: WKURLSchemeTask, key: ObjectIdentifier, url: URL?, status: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isStopped(key) else {
                self?.clearStopped(key)
                return
            }
            let targetURL = url ?? URL(string: "folio://app/")!
            let response = HTTPURLResponse(
                url: targetURL,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "0"]
            )!
            task.didReceive(response)
            task.didFinish()
            self.clearStopped(key)
        }
    }

    private func streamFile(
        fileURL: URL,
        mimeType: String,
        cacheControl: String,
        rangeHeader: String?,
        requestURL: URL,
        task: WKURLSchemeTask,
        key: ObjectIdentifier
    ) {
        guard !isStopped(key) else {
            clearStopped(key)
            return
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let totalSize = (attrs[.size] as? NSNumber)?.int64Value,
              let handle = try? FileHandle(forReadingFrom: fileURL)
        else {
            respondError(task: task, key: key, url: requestURL, status: 404)
            return
        }
        defer { try? handle.close() }

        var start: Int64 = 0
        var end: Int64 = max(0, totalSize - 1)
        var statusCode = 200
        var headers: [String: String] = [
            "Content-Type": mimeType,
            "Cache-Control": cacheControl,
            "Accept-Ranges": "bytes",
        ]

        if let rangeHeader, let parsed = Self.parseByteRange(rangeHeader, totalSize: totalSize) {
            start = parsed.start
            end = parsed.end
            statusCode = 206
            headers["Content-Range"] = "bytes \(start)-\(end)/\(totalSize)"
        }

        let contentLength = totalSize == 0 ? 0 : (end - start + 1)
        headers["Content-Length"] = String(contentLength)

        if contentLength > 0 {
            do {
                try handle.seek(toOffset: UInt64(start))
            } catch {
                respondError(task: task, key: key, url: requestURL, status: 500)
                return
            }
        }

        let response = HTTPURLResponse(
            url: requestURL,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!

        var aborted = false
        DispatchQueue.main.sync { [weak self] in
            guard let self, !self.isStopped(key) else {
                aborted = true
                return
            }
            task.didReceive(response)
        }
        if aborted {
            clearStopped(key)
            return
        }

        if contentLength > 0 {
            var remaining = contentLength
            let chunkSize = 256 * 1024
            while remaining > 0 {
                if isStopped(key) {
                    clearStopped(key)
                    return
                }
                let toRead = Int(min(Int64(chunkSize), remaining))
                guard let data = try? handle.read(upToCount: toRead), !data.isEmpty else {
                    break
                }
                remaining -= Int64(data.count)
                DispatchQueue.main.sync { [weak self] in
                    guard let self, !self.isStopped(key) else {
                        aborted = true
                        return
                    }
                    task.didReceive(data)
                }
                if aborted {
                    clearStopped(key)
                    return
                }
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isStopped(key) else {
                self?.clearStopped(key)
                return
            }
            task.didFinish()
            self.clearStopped(key)
        }
    }

    private static func parseByteRange(_ header: String, totalSize: Int64) -> (start: Int64, end: Int64)? {
        guard totalSize > 0, header.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = String(header.dropFirst("bytes=".count)).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty {
            guard let suffix = Int64(parts[1]), suffix > 0 else { return nil }
            let start = max(0, totalSize - suffix)
            return (start, totalSize - 1)
        }
        guard let start = Int64(parts[0]), start >= 0, start < totalSize else { return nil }
        let end: Int64
        if parts[1].isEmpty {
            end = totalSize - 1
        } else if let parsedEnd = Int64(parts[1]) {
            end = min(parsedEnd, totalSize - 1)
        } else {
            return nil
        }
        guard start <= end else { return nil }
        return (start, end)
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "wasm": return "application/wasm"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "pdf": return "application/pdf"
        case "bcmap", "pfb", "icc": return "application/octet-stream"
        default: return "application/octet-stream"
        }
    }
}

/// Manages WKWebView configuration, WebView2-compatible JS bridge shim, and navigation lockdown.
final class WebViewController: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static let appIndexURL = URL(string: "folio://app/index.html")!
    static let bookBaseURL = "folio://app/books/"

    let webView: FolioWebView
    let bridge: BridgeHandler
    private let schemeHandler: FolioSchemeHandler

    init(
        appRootURL: URL,
        bridge: BridgeHandler,
        websiteDataStore: WKWebsiteDataStore? = nil
    ) {
        self.bridge = bridge
        self.bridge.bookBase = Self.bookBaseURL
        self.schemeHandler = FolioSchemeHandler(appRootURL: appRootURL) { [weak bridge] id in
            bridge?.bookURL(for: id)
        }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = websiteDataStore ?? .default()
        config.setURLSchemeHandler(self.schemeHandler, forURLScheme: "folio")
        config.preferences.setValue(false, forKey: "developerExtrasEnabled")

        let contentController = WKUserContentController()
        let shimSource = """
        (function() {
          if (!window.chrome) window.chrome = {};
          const listeners = new Set();
          window.chrome.webview = {
            postMessage(msg) {
              window.webkit.messageHandlers.folio.postMessage(msg);
            },
            addEventListener(type, fn) {
              if (type === 'message' && typeof fn === 'function') listeners.add(fn);
            },
            removeEventListener(type, fn) {
              if (type === 'message') listeners.delete(fn);
            }
          };
          Object.defineProperty(window, '__folioReceive', {
            value(payload) {
              const event = { data: payload };
              for (const fn of [...listeners]) {
                try { fn(event); } catch (e) { console.error(e); }
              }
            },
            configurable: false,
            enumerable: false,
            writable: false
          });
          if (typeof crypto !== 'undefined' && typeof crypto.randomUUID !== 'function' && typeof crypto.getRandomValues === 'function') {
            crypto.randomUUID = function() {
              const b = new Uint8Array(16);
              crypto.getRandomValues(b);
              b[6] = (b[6] & 0x0f) | 0x40;
              b[8] = (b[8] & 0x3f) | 0x80;
              const h = [...b].map(x => x.toString(16).padStart(2, '0')).join('');
              return h.slice(0,8) + '-' + h.slice(8,12) + '-' + h.slice(12,16) + '-' + h.slice(16,20) + '-' + h.slice(20);
            };
          }
        })();
        """
        contentController.addUserScript(
            WKUserScript(source: shimSource, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        config.userContentController = contentController

        self.webView = FolioWebView(frame: .zero, configuration: config)
        super.init()

        contentController.add(self, name: "folio")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.setValue(false, forKey: "drawsBackground")

        bridge.sendToWeb = { [weak self] payload in
            self?.postToWeb(payload)
        }
    }

    func loadApp() {
        webView.load(URLRequest(url: Self.appIndexURL))
    }

    func teardown() {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "folio")
    }

    private func postToWeb(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8)
        else { return }
        // Escape U+2028/U+2029 so JS evaluation is always syntactically valid.
        let safeJson = json
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        webView.evaluateJavaScript("window.__folioReceive(\(safeJson))", completionHandler: nil)
    }

    // MARK: - WKScriptMessageHandler
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "folio",
              message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.absoluteString == Self.appIndexURL.absoluteString,
              let dict = message.body as? [String: Any]
        else { return }
        bridge.handleMessage(dict)
    }

    // MARK: - WKNavigationDelegate
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if let url = navigationAction.request.url, url.absoluteString == Self.appIndexURL.absoluteString {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    // MARK: - WKUIDelegate
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }
}
