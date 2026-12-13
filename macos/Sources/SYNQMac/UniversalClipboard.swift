import AppKit
import CryptoKit
import Foundation
import UniformTypeIdentifiers
import UserNotifications

enum UniversalClipboardCategory: String, Codable, CaseIterable {
    case text
    case image
    case video
    case document
    case other

    var displayLabel: String {
        switch self {
        case .text: return "Text"
        case .image: return "Image"
        case .video: return "Video"
        case .document: return "Document"
        case .other: return "File"
        }
    }
}

struct UniversalClipboardStagedItem {
    let url: URL
    let filename: String
    let mimeType: String
    let category: UniversalClipboardCategory
    let size: Int64
    let isTemporaryStagedFile: Bool
}

enum MacPasteboardExtraction {
    case empty
    case concealed
    case text(text: String, html: String?, contentHash: String)
    case files(items: [UniversalClipboardStagedItem], contentHash: String)
}

enum UniversalClipboardMimeDetector {
    static func detectMimeType(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if !ext.isEmpty, let utType = UTType(filenameExtension: ext), let mime = utType.preferredMIMEType {
            return mime
        }
        switch ext {
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "webp": return "image/webp"
        case "mkv": return "video/x-matroska"
        case "apk": return "application/vnd.android.package-archive"
        case "md": return "text/markdown"
        default: break
        }
        if let magicMime = sniffMagicBytes(at: url) {
            return magicMime
        }
        return "application/octet-stream"
    }

    static func category(for url: URL, mimeType: String) -> UniversalClipboardCategory {
        let lowerMime = mimeType.lowercased()
        let ext = url.pathExtension.lowercased()
        if lowerMime.hasPrefix("image/") || ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "tiff", "bmp", "svg"].contains(ext) {
            return .image
        }
        if lowerMime.hasPrefix("video/") || ["mp4", "mov", "m4v", "mkv", "webm", "avi"].contains(ext) {
            return .video
        }
        if lowerMime == "application/pdf" ||
            lowerMime.hasPrefix("application/vnd.openxmlformats-officedocument") ||
            lowerMime == "application/msword" ||
            lowerMime == "application/rtf" ||
            ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf", "pages", "numbers", "key", "txt", "md", "csv"].contains(ext) {
            return .document
        }
        if lowerMime.hasPrefix("text/") {
            return .document
        }
        return .other
    }

    static func sniffMagicBytes(at url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 16), header.count >= 4 else { return nil }
        let bytes = [UInt8](header)

        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if bytes.starts(with: [0x47, 0x49, 0x46, 0x38]) { return "image/gif" }
        if bytes.starts(with: [0x25, 0x50, 0x44, 0x46]) { return "application/pdf" }
        if bytes.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return "application/zip" }
        if bytes.count >= 12,
           bytes[0...3] == [0x52, 0x49, 0x46, 0x46],
           bytes[8...11] == [0x57, 0x45, 0x42, 0x50] {
            return "image/webp"
        }
        if bytes.count >= 12, bytes[4...7] == [0x66, 0x74, 0x79, 0x70] {
            let brand = String(bytes: bytes[8...11], encoding: .ascii) ?? ""
            if brand == "heic" || brand == "heix" || brand == "mif1" || brand == "msf1" {
                return "image/heic"
            }
            return "video/mp4"
        }
        return nil
    }
}

@MainActor
final class UniversalClipboardCacheManager {
    static let shared = UniversalClipboardCacheManager()

    let incomingRoot: URL
    let outgoingStagingRoot: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let base = caches.appendingPathComponent("SYNQ/Clipboard", isDirectory: true)
        incomingRoot = base.appendingPathComponent("Incoming", isDirectory: true)
        outgoingStagingRoot = base.appendingPathComponent("Outgoing", isDirectory: true)
        try? FileManager.default.createDirectory(at: incomingRoot, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: outgoingStagingRoot, withIntermediateDirectories: true)
    }

    func incomingBatchDirectory(batchID: String) -> URL {
        let sanitized = batchID.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        let dir = incomingRoot.appendingPathComponent(sanitized, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func outgoingStagingDirectory(batchID: String) -> URL {
        let sanitized = batchID.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        let dir = outgoingStagingRoot.appendingPathComponent(sanitized, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func currentCacheSizeBytes() -> Int64 {
        directorySize(incomingRoot) + directorySize(outgoingStagingRoot)
    }

    func clearAll() {
        for root in [incomingRoot, outgoingStagingRoot] {
            if let contents = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
                for item in contents {
                    try? FileManager.default.removeItem(at: item)
                }
            }
        }
    }

    func enforceLimit(maxBytes: Int64, protectedBatchIDs: Set<String> = []) {
        var total = currentCacheSizeBytes()
        guard total > maxBytes else { return }

        var entries: [(url: URL, date: Date, size: Int64)] = []
        for root in [incomingRoot, outgoingStagingRoot] {
            guard let dirs = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey]
            ) else { continue }
            for dir in dirs {
                if protectedBatchIDs.contains(dir.lastPathComponent) { continue }
                let modDate = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                entries.append((dir, modDate, directorySize(dir)))
            }
        }

        entries.sort { $0.date < $1.date }
        for entry in entries {
            guard total > maxBytes else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    private func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  vals.isRegularFile == true else { continue }
            total += Int64(vals.fileSize ?? 0)
        }
        return total
    }
}

final class ClipboardSyncEngine {
    private(set) var lastReceivedContentHash: String?
    private(set) var lastReceivedAt: TimeInterval = 0
    private(set) var lastSentContentHash: String?
    private(set) var lastSentAt: TimeInterval = 0

    func recordReceived(contentHash: String, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lastReceivedContentHash = contentHash
        lastReceivedAt = now
    }

    func recordSent(contentHash: String, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lastSentContentHash = contentHash
        lastSentAt = now
    }

    func shouldSuppressOutgoing(contentHash: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if let received = lastReceivedContentHash, received == contentHash, (now - lastReceivedAt) < 30.0 {
            return true
        }
        if let sent = lastSentContentHash, sent == contentHash, (now - lastSentAt) < 3.0 {
            return true
        }
        return false
    }

    func reset() {
        lastReceivedContentHash = nil
        lastReceivedAt = 0
        lastSentContentHash = nil
        lastSentAt = 0
    }
}

enum MacPasteboardExtractor {
    private static let extraConcealedTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.AutoGeneratedType",
        "org.nspasteboard.TransientType",
        "com.agilebits.onepassword",
        "de.sophiacom.macpass",
        "com.lastpass.LastPass",
        "net.mactypers.concealed",
        "com.bitwarden.desktop",
        "org.keepassxc.KeePassXC",
    ]

    static func containsSensitiveOrConcealedContent(_ pasteboard: NSPasteboard) -> Bool {
        if pasteboardContainsConcealedType(pasteboard) { return true }
        guard let types = pasteboard.types else { return false }
        return types.contains { extraConcealedTypes.contains($0.rawValue) }
    }

    @MainActor
    static func extract(
        from pasteboard: NSPasteboard,
        settings: SYNQSettings
    ) -> MacPasteboardExtraction {
        if settings.clipboardSensitiveProtectionEnabled && containsSensitiveOrConcealedContent(pasteboard) {
            return .concealed
        }

        // 1. Check Finder / file URLs first (preserves original bytes, filenames, multi-file order)
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            var staged: [UniversalClipboardStagedItem] = []
            var hashInput = Data()

            for rawURL in urls {
                let resolvedURL = rawURL.resolvingSymlinksInPath()
                let didAccess = resolvedURL.startAccessingSecurityScopedResource()
                defer { if didAccess { resolvedURL.stopAccessingSecurityScopedResource() } }

                guard let vals = try? resolvedURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                      vals.isRegularFile == true,
                      FileManager.default.isReadableFile(atPath: resolvedURL.path) else {
                    continue
                }
                let size = Int64(vals.fileSize ?? 0)
                guard size >= 0 else { continue }

                let mimeType = UniversalClipboardMimeDetector.detectMimeType(for: resolvedURL)
                let category = UniversalClipboardMimeDetector.category(for: resolvedURL, mimeType: mimeType)
                guard isCategoryEnabled(category, settings: settings) else { continue }

                staged.append(UniversalClipboardStagedItem(
                    url: resolvedURL,
                    filename: resolvedURL.lastPathComponent,
                    mimeType: mimeType,
                    category: category,
                    size: size,
                    isTemporaryStagedFile: false
                ))
                let modStamp = vals.contentModificationDate?.timeIntervalSince1970 ?? 0
                hashInput.append(Data("\(resolvedURL.path)|\(size)|\(modStamp)\n".utf8))
            }

            if !staged.isEmpty {
                let contentHash = sha256Hex(hashInput)
                return .files(items: staged, contentHash: contentHash)
            }
        }

        // 2. Check native in-app image representations (Screenshot, Browser Copy Image, Preview, etc.)
        if settings.clipboardImagesEnabled, let imageExtraction = extractInAppImage(from: pasteboard) {
            return imageExtraction
        }

        // 3. Check plain / rich text
        if settings.clipboardTextEnabled, let text = pasteboard.string(forType: .string), !text.isEmpty {
            let html = pasteboard.data(forType: .html).flatMap { String(data: $0, encoding: .utf8) }
            let hash = sha256Hex(Data((text + (html ?? "")).utf8))

            if clipboardTextFits(text) {
                return .text(text: text, html: html, contentHash: hash)
            } else {
                // Large text > 32 KiB: stream as a .txt clipboard file
                let batchID = UUID().uuidString.lowercased()
                let dir = UniversalClipboardCacheManager.shared.outgoingStagingDirectory(batchID: batchID)
                let fileURL = dir.appendingPathComponent("Clipboard Text.txt")
                if let data = text.data(using: .utf8), (try? data.write(to: fileURL, options: .atomic)) != nil {
                    let item = UniversalClipboardStagedItem(
                        url: fileURL,
                        filename: "Clipboard Text.txt",
                        mimeType: "text/plain",
                        category: .document,
                        size: Int64(data.count),
                        isTemporaryStagedFile: true
                    )
                    return .files(items: [item], contentHash: hash)
                }
            }
        }

        return .empty
    }

    @MainActor
    private static func extractInAppImage(from pasteboard: NSPasteboard) -> MacPasteboardExtraction? {
        let candidates: [(type: NSPasteboard.PasteboardType, ext: String, mime: String)] = [
            (NSPasteboard.PasteboardType("public.heic"), "heic", "image/heic"),
            (NSPasteboard.PasteboardType("public.heif"), "heif", "image/heif"),
            (.png, "png", "image/png"),
            (NSPasteboard.PasteboardType("public.jpeg"), "jpg", "image/jpeg"),
            (NSPasteboard.PasteboardType("org.webmproject.webp"), "webp", "image/webp"),
            (NSPasteboard.PasteboardType("public.webp"), "webp", "image/webp"),
        ]

        for candidate in candidates {
            if let data = pasteboard.data(forType: candidate.type), !data.isEmpty {
                return stageImageData(data, ext: candidate.ext, mimeType: candidate.mime)
            }
        }

        // Lossless TIFF fallback -> PNG for broad Android compatibility
        if let tiffData = pasteboard.data(forType: .tiff), !tiffData.isEmpty,
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
            return stageImageData(pngData, ext: "png", mimeType: "image/png")
        }

        return nil
    }

    @MainActor
    private static func stageImageData(_ data: Data, ext: String, mimeType: String) -> MacPasteboardExtraction? {
        let batchID = UUID().uuidString.lowercased()
        let dir = UniversalClipboardCacheManager.shared.outgoingStagingDirectory(batchID: batchID)
        let filename = "SYNQ-Clipboard.\(ext)"
        let fileURL = dir.appendingPathComponent(filename)
        guard (try? data.write(to: fileURL, options: .atomic)) != nil else { return nil }
        let hash = sha256Hex(data)
        let item = UniversalClipboardStagedItem(
            url: fileURL,
            filename: filename,
            mimeType: mimeType,
            category: .image,
            size: Int64(data.count),
            isTemporaryStagedFile: true
        )
        return .files(items: [item], contentHash: hash)
    }

    @MainActor
    static func isCategoryEnabled(_ category: UniversalClipboardCategory, settings: SYNQSettings) -> Bool {
        switch category {
        case .text: return settings.clipboardTextEnabled
        case .image: return settings.clipboardImagesEnabled
        case .video: return settings.clipboardVideosEnabled
        case .document: return settings.clipboardDocumentsEnabled
        case .other: return settings.clipboardFilesEnabled
        }
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
enum UniversalClipboardPasteboardWriter {
    @discardableResult
    static func writeFiles(
        _ items: [(url: URL, mimeType: String, category: UniversalClipboardCategory)],
        to pasteboard: NSPasteboard = .general
    ) -> Int {
        pasteboard.clearContents()
        guard !items.isEmpty else { return pasteboard.changeCount }

        if items.count == 1, let single = items.first, single.category == .image {
            let pbItem = NSPasteboardItem()
            pbItem.setString(single.url.absoluteString, forType: .fileURL)
            if let data = try? Data(contentsOf: single.url, options: .mappedIfSafe) {
                if single.mimeType.lowercased() == "image/png" {
                    pbItem.setData(data, forType: .png)
                } else if let img = NSImage(data: data), let tiff = img.tiffRepresentation {
                    pbItem.setData(tiff, forType: .tiff)
                }
            }
            pasteboard.writeObjects([pbItem])
        } else {
            let nsURLs = items.map { $0.url as NSURL }
            pasteboard.writeObjects(nsURLs)
        }
        return pasteboard.changeCount
    }

    static func postCopiedFromAndroidNotification(
        description: String,
        revealURL: URL? = nil,
        notificationsEnabled: Bool
    ) {
        guard notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Copied from Android"
        content.body = description
        content.sound = nil
        if let revealURL {
            content.userInfo = ["revealPath": revealURL.path]
        }
        let request = UNNotificationRequest(
            identifier: "synq.clipboard.\(UUID().uuidString.lowercased())",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                NSLog("Universal Clipboard notification error: %@", error.localizedDescription)
            }
        }
    }
}
