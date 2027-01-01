import Cocoa
import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// Implements all 13 host bridge operations matching Folio.cs.
final class BridgeHandler {
    let dataDir: URL
    let shelfDir: String?
    let resourcesURL: URL?
    let keychain: KeychainStore
    let aiService: AIService
    var bookBase: String

    private var knowledge: KnowledgeStore?
    private let pathsLock = NSLock()
    private var paths: [String: String] = [:]
    private let pendingLock = NSLock()
    private var pending: [String: CancellableOperation] = [:]
    private var initialPath: String?
    private var initialized = false

    weak var hostWindow: NSWindow?
    var sendToWeb: (([String: Any]) -> Void)?
    var onAppearanceChange: ((Bool) -> Void)?

    init(
        initialPath: String? = nil,
        dataDir: URL? = nil,
        resourcesURL: URL? = Bundle.main.resourceURL,
        bookBase: String = "folio://app/books/",
        keychain: KeychainStore = KeychainStore(),
        aiService: AIService = AIService()
    ) {
        self.initialPath = initialPath
        self.resourcesURL = resourcesURL
        self.bookBase = bookBase
        self.keychain = keychain
        self.aiService = aiService

        if let explicitDir = dataDir {
            self.dataDir = explicitDir
        } else if let envDir = ProcessInfo.processInfo.environment["FOLIO_DATA_DIR"], !envDir.isEmpty {
            self.dataDir = URL(fileURLWithPath: envDir)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.dataDir = appSupport.appendingPathComponent("ZhiyeFolio")
        }

        self.shelfDir = Self.resolveShelfDir()
        try? FileManager.default.createDirectory(at: self.dataDir, withIntermediateDirectories: true)
    }

    private static func resolveShelfDir() -> String? {
        guard let raw = ProcessInfo.processInfo.environment["FOLIO_CFA_DIR"],
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: raw, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return URL(fileURLWithPath: raw).standardizedFileURL.path
    }

    private var listFileURL: URL {
        dataDir.appendingPathComponent("library.txt")
    }

    private func notesStore() throws -> KnowledgeStore {
        if let existing = knowledge {
            return existing
        }
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let dbPath = dataDir.appendingPathComponent("knowledge.sqlite3").path
        let store = try KnowledgeStore(path: dbPath)
        knowledge = store
        return store
    }

    func closeStore() {
        knowledge?.close()
        knowledge = nil
    }

    func cancelAllPending() {
        pendingLock.lock()
        let ops = Array(pending.values)
        pending.removeAll()
        pendingLock.unlock()
        for op in ops {
            op.cancel()
        }
    }

    func bookURL(for id: String) -> URL? {
        pathsLock.lock()
        let path = paths[id]
        pathsLock.unlock()
        guard let path else { return nil }
        return URL(fileURLWithPath: path)
    }

    @discardableResult
    func register(file: String?) -> String {
        guard let file, !file.isEmpty else { return "" }
        let standardized = URL(fileURLWithPath: file).standardizedFileURL.path
        guard standardized.lowercased().hasSuffix(".pdf"),
              FileManager.default.fileExists(atPath: standardized)
        else { return "" }
        let digest = SHA256.hash(data: Data(standardized.uppercased().utf8))
        let hex = digest.map { String(format: "%02X", $0) }.joined()
        let id = String(hex.prefix(24))
        pathsLock.lock()
        paths[id] = standardized
        pathsLock.unlock()
        return id
    }

    private func isInShelf(_ filePath: String) -> Bool {
        guard let shelf = shelfDir else { return false }
        let parent = (filePath as NSString).deletingLastPathComponent
        return parent.caseInsensitiveCompare(shelf) == .orderedSame
    }

    private func booksPayload(selected: String) -> [String: Any] {
        pathsLock.lock()
        let snapshot = paths
        pathsLock.unlock()

        let persistedLines = snapshot.values.filter { !isInShelf($0) }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try? persistedLines.joined(separator: "\n").write(to: listFileURL, atomically: true, encoding: .utf8)

        let list: [[String: Any]] = snapshot.map { (id, fullPath) in
            let url = URL(fileURLWithPath: fullPath)
            let name = url.deletingPathExtension().lastPathComponent
            let folder = url.deletingLastPathComponent().lastPathComponent
            return [
                "id": id,
                "name": name,
                "folder": folder,
                "cfa": isInShelf(fullPath),
            ]
        }
        return [
            "selected": selected,
            "books": list,
        ]
    }

    func openExternalFiles(_ urls: [URL]) {
        let pdfPaths = urls.map(\.path).filter { $0.lowercased().hasSuffix(".pdf") }
        guard !pdfPaths.isEmpty else { return }
        if !initialized {
            initialPath = pdfPaths.first
            return
        }
        var lastId = ""
        for p in pdfPaths {
            let id = register(file: p)
            if !id.isEmpty { lastId = id }
        }
        let selected = pdfPaths.count == 1 ? lastId : ""
        sendToWeb?([
            "event": "open",
            "library": booksPayload(selected: selected),
        ])
    }

    func triggerPickFromMenu() {
        guard initialized else { return }
        sendToWeb?(["event": "pick"])
    }

    private func field(_ dict: [String: Any], _ key: String) -> String {
        guard let raw = dict[key], !(raw is NSNull) else { return "" }
        if let s = raw as? String { return s }
        if let b = raw as? Bool { return b ? "true" : "false" }
        if let n = raw as? NSNumber { return n.stringValue }
        return String(describing: raw)
    }

    private func boolField(_ dict: [String: Any], _ key: String) -> Bool {
        if let b = dict[key] as? Bool { return b }
        if let n = dict[key] as? NSNumber { return n.boolValue }
        let s = field(dict, key).lowercased()
        return s == "true" || s == "1"
    }

    private func intField(_ dict: [String: Any], _ key: String) -> Int {
        if let n = dict[key] as? Int { return n }
        if let n = dict[key] as? NSNumber { return n.intValue }
        return Int(field(dict, key)) ?? 0
    }

    private func int64Field(_ dict: [String: Any], _ key: String) -> Int64 {
        if let n = dict[key] as? Int64 { return n }
        if let n = dict[key] as? NSNumber { return n.int64Value }
        return Int64(field(dict, key)) ?? 0
    }

    private func replySuccess(id: String, value: Any?) {
        var payload: [String: Any] = ["id": id]
        payload["value"] = value ?? NSNull()
        DispatchQueue.main.async { [weak self] in
            self?.sendToWeb?(payload)
        }
    }

    private func replyError(id: String, error: Error) {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        DispatchQueue.main.async { [weak self] in
            self?.sendToWeb?(["id": id, "error": message])
        }
    }

    func handleMessage(_ msg: [String: Any]) {
        let id = field(msg, "id")
        let op = field(msg, "op")
        let role = field(msg, "role")

        do {
            switch op {
            case "init":
                if let shelf = shelfDir,
                   let items = try? FileManager.default.contentsOfDirectory(atPath: shelf)
                {
                    for item in items where item.lowercased().hasSuffix(".pdf") {
                        register(file: (shelf as NSString).appendingPathComponent(item))
                    }
                }
                if let saved = try? String(contentsOf: listFileURL, encoding: .utf8) {
                    for line in saved.components(separatedBy: .newlines) {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { register(file: trimmed) }
                    }
                }
                let selectedId = register(file: initialPath)
                initialized = true
                let value: [String: Any] = [
                    "library": booksPayload(selected: selectedId),
                    "hasKey": keychain.hasKey(role: "chat"),
                    "translationKey": keychain.hasKey(role: "translation"),
                    "models": AIService.localModels(),
                    "bookBase": bookBase,
                ]
                replySuccess(id: id, value: value)

            case "notes":
                let offset = max(0, intField(msg, "offset"))
                let rows = try notesStore().page(offset: offset)
                replySuccess(id: id, value: rows)

            case "saveNote":
                guard let note = msg["note"] as? [String: Any] else {
                    throw FolioError("无效的笔记数据。")
                }
                let uid = field(note, "id")
                guard uid.count == 36 else {
                    throw FolioError("无效的笔记编号。")
                }
                let revision = intField(note, "revision")
                let updated = int64Field(note, "updated")
                let jsonData = try JSONSerialization.data(withJSONObject: note)
                guard let payload = String(data: jsonData, encoding: .utf8) else {
                    throw FolioError("笔记序列化失败。")
                }
                try notesStore().save(id: uid, revision: revision, updated: updated, payload: payload)
                replySuccess(id: id, value: true)

            case "saveMarkdown":
                let text = field(msg, "text")
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    let panel = NSSavePanel()
                    panel.title = "导出笔记"
                    panel.nameFieldStringValue = "知页笔记.md"
                    var types: [UTType] = []
                    if let md = UTType(filenameExtension: "md") { types.append(md) }
                    types.append(.plainText)
                    panel.allowedContentTypes = types
                    panel.canCreateDirectories = true

                    let finish: (NSApplication.ModalResponse) -> Void = { resp in
                        guard resp == .OK, let url = panel.url else {
                            self.replySuccess(id: id, value: nil)
                            return
                        }
                        do {
                            try text.write(to: url, atomically: true, encoding: .utf8)
                            self.replySuccess(id: id, value: true)
                        } catch {
                            self.replyError(id: id, error: error)
                        }
                    }
                    if let window = self.hostWindow {
                        panel.beginSheetModal(for: window, completionHandler: finish)
                    } else {
                        finish(panel.runModal())
                    }
                }

            case "appearance":
                let dark = boolField(msg, "dark")
                DispatchQueue.main.async { [weak self] in
                    self?.onAppearanceChange?(dark)
                    self?.replySuccess(id: id, value: nil)
                }

            case "pick":
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    let panel = NSOpenPanel()
                    panel.title = "打开 PDF"
                    panel.allowedContentTypes = [.pdf]
                    panel.allowsMultipleSelection = true
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false

                    let finish: (NSApplication.ModalResponse) -> Void = { resp in
                        guard resp == .OK, !panel.urls.isEmpty else {
                            self.replySuccess(id: id, value: nil)
                            return
                        }
                        var firstId = ""
                        for url in panel.urls {
                            let registered = self.register(file: url.path)
                            if firstId.isEmpty { firstId = registered }
                        }
                        let selected = panel.urls.count == 1 ? firstId : ""
                        self.replySuccess(id: id, value: self.booksPayload(selected: selected))
                    }
                    if let window = self.hostWindow {
                        panel.beginSheetModal(for: window, completionHandler: finish)
                    } else {
                        finish(panel.runModal())
                    }
                }

            case "forget":
                let bid = field(msg, "book")
                pathsLock.lock()
                if let p = paths[bid], !isInShelf(p) {
                    paths.removeValue(forKey: bid)
                }
                pathsLock.unlock()
                replySuccess(id: id, value: booksPayload(selected: ""))

            case "copy":
                let text = field(msg, "text")
                DispatchQueue.main.async { [weak self] in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    self?.replySuccess(id: id, value: nil)
                }

            case "key":
                let rawKey = field(msg, "key")
                let exists = try keychain.saveKey(role: role, rawValue: rawKey)
                replySuccess(id: id, value: exists)

            case "stop":
                let target = field(msg, "target")
                pendingLock.lock()
                let opHandle = pending[target]
                pendingLock.unlock()
                opHandle?.cancel()
                replySuccess(id: id, value: nil)

            case "models", "google", "ai":
                handleAsyncOp(id: id, op: op, msg: msg)

            default:
                replySuccess(id: id, value: nil)
            }
        } catch {
            replyError(id: id, error: error)
        }
    }

    private func handleAsyncOp(id: String, op: String, msg: [String: Any]) {
        let prompt = field(msg, "prompt")
        if prompt.utf16.count > 65_000 {
            replyError(id: id, error: FolioError("内容较长，请缩小选区。"))
            return
        }

        let handle = CancellableOperation()
        let timeout: TimeInterval = (op == "ai") ? 100 : 15
        pendingLock.lock()
        pending[id] = handle
        pendingLock.unlock()
        handle.scheduleTimeout(seconds: timeout)

        let cleanup: () -> Void = { [weak self] in
            handle.finish()
            guard let self else { return }
            self.pendingLock.lock()
            self.pending.removeValue(forKey: id)
            self.pendingLock.unlock()
        }

        if op == "google" {
            let text = field(msg, "text")
            let target = field(msg, "target")
            aiService.googleTranslate(text: text, target: target, cancelHandle: handle) { [weak self] result in
                cleanup()
                switch result {
                case .success(let translated):
                    self?.replySuccess(id: id, value: translated)
                case .failure(let err):
                    self?.replyError(id: id, error: err)
                }
            }
            return
        }

        if op == "models" || field(msg, "mode") == "api" {
            aiService.openAIRequest(msg: msg, prompt: prompt, keychain: keychain, cancelHandle: handle) { [weak self] result in
                cleanup()
                switch result {
                case .success(let value):
                    self?.replySuccess(id: id, value: value)
                case .failure(let err):
                    self?.replyError(id: id, error: err)
                }
            }
            return
        }

        let model = field(msg, "model")
        let dataDir = self.dataDir
        let resourcesURL = self.resourcesURL
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                cleanup()
                return
            }
            do {
                let output = try self.aiService.runCodex(
                    prompt: prompt,
                    model: model,
                    dataDir: dataDir,
                    resourcesURL: resourcesURL,
                    cancelHandle: handle
                )
                cleanup()
                self.replySuccess(id: id, value: output)
            } catch {
                cleanup()
                self.replyError(id: id, error: error)
            }
        }
    }
}
