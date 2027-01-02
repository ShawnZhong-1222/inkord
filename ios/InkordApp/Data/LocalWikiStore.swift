import Combine
import Foundation
import PDFKit

// MARK: - Local Multi-Format Knowledge Base Models (Markdown + PDF / Office / TXT / Images)

struct WikiNote: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var folder: String
    var tags: [String]
    var content: String        // Markdown/text body, OR extracted text / user notes for binary attachments
    var pinned: Bool
    var createdAt: Int64
    var updatedAt: Int64
    var fileName: String
    var fileExt: String?       // e.g. "md", "pdf", "docx", "xlsx", "pptx", "txt"
    var fileSize: Int64?       // bytes on disk
    var isAttachment: Bool?    // true for PDF/Word/Excel/PPT/Images/binary files

    var resolvedExt: String {
        let e = (fileExt ?? URL(fileURLWithPath: fileName).pathExtension).lowercased()
        return e.isEmpty ? "md" : e
    }

    var isBinaryDocument: Bool {
        if let flag = isAttachment { return flag }
        return !["md", "markdown", "txt"].contains(resolvedExt)
    }

    var formatBadge: String {
        switch resolvedExt {
        case "md", "markdown": return "MD"
        case "txt": return "TXT"
        case "pdf": return "PDF"
        case "doc", "docx": return "WORD"
        case "xls", "xlsx", "csv": return "EXCEL"
        case "ppt", "pptx": return "PPT"
        case "png", "jpg", "jpeg", "heic", "webp": return "图片"
        case "zip", "rar", "7z": return "压缩包"
        default: return resolvedExt.uppercased()
        }
    }

    var formatSystemImage: String {
        switch resolvedExt {
        case "md", "markdown": return "doc.text"
        case "txt": return "doc.plaintext"
        case "pdf": return "doc.richtext.fill"
        case "doc", "docx": return "doc.fill"
        case "xls", "xlsx", "csv": return "tablecells.fill"
        case "ppt", "pptx": return "play.rectangle.fill"
        case "png", "jpg", "jpeg", "heic", "webp": return "photo.fill"
        default: return "paperclip.circle.fill"
        }
    }

    var formattedFileSize: String {
        guard let bytes = fileSize, bytes > 0 else { return "" }
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.1f KB", Double(bytes) / 1024.0) }
        return String(format: "%.2f MB", Double(bytes) / (1024.0 * 1024.0))
    }
}

struct WikiSearchHit: Identifiable, Equatable {
    var id: String { note.id }
    let note: WikiNote
    let score: Int
    let snippet: String
    var matchedPages: [Int] = []
}

struct PDFPageMatch: Equatable {
    let pageNumber: Int
    let snippet: String
}

struct WikiBackupBundle: Codable {
    let version: String
    let exportedAt: Int64
    let notes: [WikiNote]
}

private struct WikiIndexMeta: Codable {
    let id: String
    var title: String
    var folder: String
    var tags: [String]
    var pinned: Bool
    var createdAt: Int64
    var updatedAt: Int64
    var fileName: String
    var fileExt: String?
    var fileSize: Int64?
    var isAttachment: Bool?
    var previewText: String?
}

private struct WikiIndexFile: Codable {
    var seeded: Bool
    var items: [WikiIndexMeta]
    var customFolders: [String]?
}

// MARK: - Disk Storage Engine (Documents/InkordWiki/*)

enum LocalWikiDisk {
    static let editableTextExts: Set<String> = ["md", "markdown", "txt"]

    static var defaultDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("InkordWiki", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func indexURL(in dir: URL) -> URL {
        dir.appendingPathComponent(".inkord-wiki-index.json")
    }

    static func sanitizeFileName(title: String, id: String, ext: String = "md") -> String {
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = title.components(separatedBy: illegal).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned.isEmpty ? "未命名文件" : String(cleaned.prefix(40))
        let suffix = String(id.prefix(6))
        let cleanExt = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(base)-\(suffix).\(cleanExt.isEmpty ? "md" : cleanExt)"
    }

    static func fileSizeBytes(at url: URL) -> Int64 {
        let vals = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(vals?.fileSize ?? 0)
    }

    /// Extract searchable plain text from PDF, Office (.docx/.xlsx/.pptx), ZIP, or UTF-8/GBK text files offline
    static func extractSearchableText(from url: URL, ext: String) -> String {
        let lower = ext.lowercased()
        if lower == "pdf" {
            if let doc = PDFDocument(url: url), !doc.isLocked {
                var chunks: [String] = []
                let limit = min(doc.pageCount, 30)
                for i in 0..<limit {
                    if let s = doc.page(at: i)?.string, !s.isEmpty {
                        chunks.append(s)
                    }
                    if chunks.joined().count > 12000 { break }
                }
                return String(chunks.joined(separator: "\n").prefix(12000))
            }
            return ""
        }
        if ["docx", "xlsx", "pptx", "zip"].contains(lower) {
            return OfficeDocumentExtractor.extractText(from: url, ext: lower, maxChars: 24000)
        }
        if editableTextExts.contains(lower) || ["csv", "json", "ics", "yaml", "yml", "xml", "log", "html"].contains(lower) {
            if let data = try? Data(contentsOf: url), let decoded = decodeText(data) {
                return String(decoded.prefix(30000))
            }
        }
        return ""
    }

    private static func decodeText(_ data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8.replacingOccurrences(of: "\u{FEFF}", with: "")
        }
        let gbkEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let gbk = String(data: data, encoding: gbkEnc) {
            return gbk
        }
        return String(data: data, encoding: .isoLatin1)
    }

    static func loadAll(in directory: URL? = nil) -> [WikiNote] {
        let dir = directory ?? defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let idxURL = indexURL(in: dir)

        var index: WikiIndexFile
        if let data = try? Data(contentsOf: idxURL),
           let decoded = try? JSONDecoder().decode(WikiIndexFile.self, from: data) {
            index = decoded
        } else {
            index = WikiIndexFile(seeded: false, items: [])
        }

        // First-time seed with a concise local guide
        if !index.seeded && index.items.isEmpty {
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            let welcomeId = "welcome-local-wiki-v4"
            let welcomeTitle = "欢迎使用墨序本地知识库"
            let welcomeFile = sanitizeFileName(title: welcomeTitle, id: welcomeId, ext: "md")
            let welcomeContent = """
            # 欢迎使用墨序本地知识库

            墨序知识库完全存储在你的 iPhone 本机，无需连接服务器即可随时阅读、预览、编辑与全文搜索。

            ## 支持全部常见文档格式
            - **Markdown / TXT**：原生渲染、交互式勾选清单、随时编辑。
            - **PDF / Word / Excel / PPT / 图片**：支持一键导入或直接放入「文件」App →「我的 iPhone」→「墨序」→ `InkordWiki`，支持苹果原生 **QuickLook** 高清预览，PDF 自动提取离线文本供搜索与 AI 阅读。
            - **AI 中心联动**：在底部正中 **AI** 标签页配置 API Key 后，墨序 Agent 可直接帮你搜索、整理与撰写知识库笔记。

            ## 快速体验清单
            - [ ] 点击这段待办前面的方框直接打勾
            - [ ] 点击知识库右上角「＋」试试新建笔记或导入 PDF / Office 文档
            """
            let dest = dir.appendingPathComponent(welcomeFile)
            try? welcomeContent.write(to: dest, atomically: true, encoding: .utf8)
            index.seeded = true
            index.items = [
                WikiIndexMeta(
                    id: welcomeId,
                    title: welcomeTitle,
                    folder: "使用指南",
                    tags: ["墨序", "本地化"],
                    pinned: true,
                    createdAt: now,
                    updatedAt: now,
                    fileName: welcomeFile,
                    fileExt: "md",
                    fileSize: fileSizeBytes(at: dest),
                    isAttachment: false,
                    previewText: nil
                )
            ]
            saveIndex(index, in: dir)
        }

        var notes: [WikiNote] = []
        var trackedFiles = Set<String>()
        var keptMeta: [WikiIndexMeta] = []

        for var meta in index.items {
            guard !trackedFiles.contains(meta.fileName) else { continue }
            let fileURL = dir.appendingPathComponent(meta.fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            let ext = (meta.fileExt ?? fileURL.pathExtension).lowercased()
            let resolvedExt = ext.isEmpty ? "md" : ext
            let isAttach = meta.isAttachment ?? !editableTextExts.contains(resolvedExt)
            let size = fileSizeBytes(at: fileURL)
            meta.fileExt = resolvedExt
            meta.fileSize = size
            meta.isAttachment = isAttach

            let bodyText: String
            if !isAttach, let data = try? Data(contentsOf: fileURL), let text = decodeText(data) {
                bodyText = text
            } else {
                bodyText = meta.previewText ?? ""
            }

            trackedFiles.insert(meta.fileName)
            keptMeta.append(meta)
            notes.append(WikiNote(
                id: meta.id,
                title: meta.title,
                folder: meta.folder,
                tags: meta.tags,
                content: bodyText,
                pinned: meta.pinned,
                createdAt: meta.createdAt,
                updatedAt: meta.updatedAt,
                fileName: meta.fileName,
                fileExt: resolvedExt,
                fileSize: size,
                isAttachment: isAttach
            ))
        }

        // Auto-discover ANY file dropped into Documents/InkordWiki (MD, TXT, PDF, Word, Excel, PPT, Images, etc.)
        var indexDirty = keptMeta.count != index.items.count
        if let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for f in files {
                let isDir = (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir { continue }
                let fname = f.lastPathComponent
                guard !fname.hasPrefix("."), !trackedFiles.contains(fname) else { continue }

                let ext = f.pathExtension.lowercased()
                let resolvedExt = ext.isEmpty ? "dat" : ext
                let isAttach = !editableTextExts.contains(resolvedExt)
                let modDate = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                let ts = Int64(modDate.timeIntervalSince1970 * 1000)
                let size = fileSizeBytes(at: f)

                let extracted = extractSearchableText(from: f, ext: resolvedExt)
                let fallbackTitle = f.deletingPathExtension().lastPathComponent
                let inferredTitle = (!isAttach && !extracted.isEmpty)
                    ? inferTitle(from: extracted, fallbackFileName: fallbackTitle)
                    : (fallbackTitle.isEmpty ? fname : fallbackTitle)

                let id = UUID().uuidString.lowercased()
                let folder = isAttach ? "文档资料" : "导入"
                let meta = WikiIndexMeta(
                    id: id,
                    title: inferredTitle,
                    folder: folder,
                    tags: [resolvedExt.uppercased()],
                    pinned: false,
                    createdAt: ts,
                    updatedAt: ts,
                    fileName: fname,
                    fileExt: resolvedExt,
                    fileSize: size,
                    isAttachment: isAttach,
                    previewText: isAttach ? extracted : nil
                )
                keptMeta.append(meta)
                notes.append(WikiNote(
                    id: id,
                    title: inferredTitle,
                    folder: folder,
                    tags: [resolvedExt.uppercased()],
                    content: extracted,
                    pinned: false,
                    createdAt: ts,
                    updatedAt: ts,
                    fileName: fname,
                    fileExt: resolvedExt,
                    fileSize: size,
                    isAttachment: isAttach
                ))
                indexDirty = true
            }
        }

        if indexDirty {
            index.items = keptMeta
            saveIndex(index, in: dir)
        }

        return sortNotes(notes)
    }

    @discardableResult
    static func upsert(
        id: String? = nil,
        title: String,
        folder: String,
        tags: [String],
        content: String,
        pinned: Bool? = nil,
        in directory: URL? = nil
    ) -> WikiNote {
        let dir = directory ?? defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var existing = loadAll(in: dir)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名笔记" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFolder = folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未分类" : folder.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTags = Array(Set(tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()

        let note: WikiNote
        if let id, let idx = existing.firstIndex(where: { $0.id == id }) {
            let old = existing[idx]
            if old.isBinaryDocument {
                // Keep original binary file intact; update metadata & notes/extracted text
                let size = fileSizeBytes(at: dir.appendingPathComponent(old.fileName))
                note = WikiNote(
                    id: old.id,
                    title: cleanTitle,
                    folder: cleanFolder,
                    tags: cleanTags,
                    content: content,
                    pinned: pinned ?? old.pinned,
                    createdAt: old.createdAt,
                    updatedAt: now,
                    fileName: old.fileName,
                    fileExt: old.resolvedExt,
                    fileSize: size,
                    isAttachment: true
                )
                existing[idx] = note
                persistIndex(from: existing, in: dir)
                return note
            } else {
                let ext = old.resolvedExt
                let targetFile = sanitizeFileName(title: cleanTitle, id: old.id, ext: ext)
                if targetFile != old.fileName {
                    try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.fileName))
                }
                let dest = dir.appendingPathComponent(targetFile)
                try? content.write(to: dest, atomically: true, encoding: .utf8)
                note = WikiNote(
                    id: old.id,
                    title: cleanTitle,
                    folder: cleanFolder,
                    tags: cleanTags,
                    content: content,
                    pinned: pinned ?? old.pinned,
                    createdAt: old.createdAt,
                    updatedAt: now,
                    fileName: targetFile,
                    fileExt: ext,
                    fileSize: fileSizeBytes(at: dest),
                    isAttachment: false
                )
                existing[idx] = note
            }
        } else {
            let newId = (id?.isEmpty == false ? id! : UUID().uuidString.lowercased())
            let targetFile = sanitizeFileName(title: cleanTitle, id: newId, ext: "md")
            let dest = dir.appendingPathComponent(targetFile)
            try? content.write(to: dest, atomically: true, encoding: .utf8)
            note = WikiNote(
                id: newId,
                title: cleanTitle,
                folder: cleanFolder,
                tags: cleanTags,
                content: content,
                pinned: pinned ?? false,
                createdAt: now,
                updatedAt: now,
                fileName: targetFile,
                fileExt: "md",
                fileSize: fileSizeBytes(at: dest),
                isAttachment: false
            )
            existing.insert(note, at: 0)
        }

        persistIndex(from: existing, in: dir)
        return note
    }

    /// Import ANY file format (PDF, Word, Excel, PPT, TXT, MD, CSV, Images, ZIP, etc.) into local Wiki disk
    @discardableResult
    static func importFile(
        from sourceURL: URL,
        folder: String = "文档资料",
        in directory: URL? = nil
    ) -> WikiNote? {
        let dir = directory ?? defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let ext = sourceURL.pathExtension.lowercased()
        let resolvedExt = ext.isEmpty ? "dat" : ext
        let baseTitle = sourceURL.deletingPathExtension().lastPathComponent
        let cleanTitle = baseTitle.isEmpty ? sourceURL.lastPathComponent : baseTitle

        // Load existing BEFORE writing to disk so auto-discovery never duplicates the newly imported file!
        var existing = loadAll(in: dir)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let targetFolder = folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "文档资料" : folder.trimmingCharacters(in: .whitespacesAndNewlines)

        // Editable text formats (.md / .markdown / .txt)
        if editableTextExts.contains(resolvedExt),
           let data = try? Data(contentsOf: sourceURL),
           let text = decodeText(data) {
            let title = resolvedExt == "txt" ? cleanTitle : inferTitle(from: text, fallbackFileName: cleanTitle)
            let newId = UUID().uuidString.lowercased()
            let targetFile = sanitizeFileName(title: title, id: newId, ext: resolvedExt)
            let dest = dir.appendingPathComponent(targetFile)
            try? text.write(to: dest, atomically: true, encoding: .utf8)
            let note = WikiNote(
                id: newId,
                title: title,
                folder: targetFolder,
                tags: [resolvedExt.uppercased()],
                content: text,
                pinned: false,
                createdAt: now,
                updatedAt: now,
                fileName: targetFile,
                fileExt: resolvedExt,
                fileSize: fileSizeBytes(at: dest),
                isAttachment: false
            )
            existing.insert(note, at: 0)
            persistIndex(from: existing, in: dir)
            return note
        }

        // Binary / Office / PDF / Image / Arbitrary file -> copy raw bytes to Documents/InkordWiki
        let newId = UUID().uuidString.lowercased()
        let targetFile = sanitizeFileName(title: cleanTitle, id: newId, ext: resolvedExt)
        let dest = dir.appendingPathComponent(targetFile)
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
        } catch {
            return nil
        }

        let extracted = extractSearchableText(from: dest, ext: resolvedExt)
        let size = fileSizeBytes(at: dest)
        let note = WikiNote(
            id: newId,
            title: cleanTitle,
            folder: targetFolder,
            tags: [resolvedExt.uppercased()],
            content: extracted,
            pinned: false,
            createdAt: now,
            updatedAt: now,
            fileName: targetFile,
            fileExt: resolvedExt,
            fileSize: size,
            isAttachment: true
        )
        existing.insert(note, at: 0)
        persistIndex(from: existing, in: dir)
        return note
    }

    /// Save raw image bytes (e.g. from AI chat attachment or web download) directly as a local Wiki image item.
    @discardableResult
    static func saveImageData(
        _ data: Data,
        title: String,
        folder: String = "图片资料",
        tags: [String] = ["图片"],
        noteText: String = "",
        in directory: URL? = nil
    ) -> WikiNote? {
        guard !data.isEmpty else { return nil }
        let dir = directory ?? defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var existing = loadAll(in: dir)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "图片_\(InkordFmt.todayString())"
            : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFolder = folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "图片资料"
            : folder.trimmingCharacters(in: .whitespacesAndNewlines)
        let newId = UUID().uuidString.lowercased()
        let targetFile = sanitizeFileName(title: cleanTitle, id: newId, ext: "jpg")
        let dest = dir.appendingPathComponent(targetFile)
        do {
            try data.write(to: dest, options: .atomic)
        } catch {
            return nil
        }

        let cleanTags = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let finalTags = cleanTags.isEmpty ? ["JPG", "图片"] : cleanTags
        let note = WikiNote(
            id: newId,
            title: cleanTitle,
            folder: cleanFolder,
            tags: finalTags,
            content: noteText.trimmingCharacters(in: .whitespacesAndNewlines),
            pinned: false,
            createdAt: now,
            updatedAt: now,
            fileName: targetFile,
            fileExt: "jpg",
            fileSize: fileSizeBytes(at: dest),
            isAttachment: true
        )
        existing.insert(note, at: 0)
        persistIndex(from: existing, in: dir)
        return note
    }

    static func delete(id: String, in directory: URL? = nil) -> Bool {
        let dir = directory ?? defaultDirectory
        var existing = loadAll(in: dir)
        guard let idx = existing.firstIndex(where: { $0.id == id }) else { return false }
        let removed = existing.remove(at: idx)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(removed.fileName))
        persistIndex(from: existing, in: dir)
        return true
    }

    /// Fast native PDFKit full-document search across ALL pages (supports optional password for locked PDFs!)
    static func searchFullPDF(at url: URL, query: String, maxHits: Int = 6, password: String? = nil) -> [PDFPageMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            return []
        }
        if doc.isLocked {
            if let pw = password, !pw.isEmpty { _ = doc.unlock(withPassword: pw) }
            if doc.isLocked { return [] }
        }

        var results: [PDFPageMatch] = []
        var seenPages = Set<Int>()

        func collectMatches(for needle: String) {
            guard !needle.isEmpty, results.count < maxHits else { return }
            let selections = doc.findString(needle, withOptions: [.caseInsensitive])
            for sel in selections {
                if results.count >= maxHits { break }
                guard let page = sel.pages.first else { continue }
                let pageIdx = doc.index(for: page)
                let pageNum = pageIdx + 1
                guard !seenPages.contains(pageNum) else { continue }
                let pageText = page.string ?? ""
                let snippet = extractSnippet(content: pageText, term: needle, windowBefore: 70, windowAfter: 180)
                if !snippet.isEmpty {
                    seenPages.insert(pageNum)
                    results.append(PDFPageMatch(pageNumber: pageNum, snippet: snippet))
                }
            }
        }

        // 1. Exact phrase match first (e.g. "Global reset")
        collectMatches(for: trimmed)

        // 2. If exact phrase didn't hit, scan pages with newline/underscore normalization
        // (catches cross-line wraps like "Global\nreset" and hardware signals like "GLOBAL_RESET")
        if results.isEmpty {
            let normTokens = trimmed
                .lowercased()
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            if !normTokens.isEmpty {
                for idx in 0..<doc.pageCount {
                    if results.count >= maxHits { break }
                    let pageNum = idx + 1
                    guard !seenPages.contains(pageNum),
                          let rawPage = doc.page(at: idx)?.string, !rawPage.isEmpty else { continue }
                    let normalizedPage = rawPage
                        .lowercased()
                        .replacingOccurrences(of: "\r\n", with: " ")
                        .replacingOccurrences(of: "\n", with: " ")
                        .replacingOccurrences(of: "_", with: " ")
                        .replacingOccurrences(of: "-", with: " ")
                    if normTokens.allSatisfy({ normalizedPage.contains($0) }) {
                        seenPages.insert(pageNum)
                        let anchor = normTokens.max(by: { $0.count < $1.count }) ?? normTokens[0]
                        let snippet = extractSnippet(content: rawPage, term: anchor, windowBefore: 70, windowAfter: 180)
                        results.append(PDFPageMatch(pageNumber: pageNum, snippet: snippet))
                    }
                }
            }
        }

        return results.sorted { $0.pageNumber < $1.pageNumber }
    }

    /// Reads an arbitrary page range (1-indexed inclusive) directly from a PDF on disk (with optional password).
    static func readPDFPages(at url: URL, startPage: Int, endPage: Int, maxChars: Int = 9000, password: String? = nil) -> (totalPages: Int, startPage: Int, endPage: Int, locked: Bool, text: String) {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            return (0, 0, 0, false, "")
        }
        if doc.isLocked {
            if let pw = password, !pw.isEmpty { _ = doc.unlock(withPassword: pw) }
            if doc.isLocked { return (doc.pageCount, 0, 0, true, "") }
        }
        let total = doc.pageCount
        let lo = max(1, min(total, startPage))
        let hi = max(lo, min(total, endPage))
        var out = ""
        for p in lo...hi {
            let pageText = (doc.page(at: p - 1)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !pageText.isEmpty {
                out += "=== 第 \(p) / \(total) 页 ===\n\(pageText)\n\n"
            }
            if out.count >= maxChars { break }
        }
        return (total, lo, hi, false, String(out.prefix(maxChars)))
    }

    static func pdfPageCount(at url: URL) -> Int {
        PDFDocument(url: url)?.pageCount ?? 0
    }

    static func search(notes: [WikiNote], query: String, folder: String? = nil, limit: Int = 20, in directory: URL? = nil) -> [WikiSearchHit] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let folderFilter = folder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let terms = trimmedQuery
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !terms.isEmpty else { return [] }
        let dir = directory ?? defaultDirectory
        let scopedNotes = folderFilter.isEmpty ? notes : notes.filter { $0.folder.localizedCaseInsensitiveCompare(folderFilter) == .orderedSame }

        var hits: [WikiSearchHit] = []
        for note in scopedNotes {
            let titleL = note.title.lowercased()
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
            let folderL = note.folder.lowercased()
            let tagsL = (note.tags + [note.resolvedExt, note.formatBadge]).joined(separator: " ").lowercased()
            let bodyL = note.content.lowercased()
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")

            var score = 0
            var matchedAll = true
            for term in terms {
                var termScore = 0
                if titleL.contains(term) { termScore += 12 }
                if tagsL.contains(term) { termScore += 6 }
                if folderL.contains(term) { termScore += 4 }
                if bodyL.contains(term) { termScore += 2 }
                if termScore == 0 {
                    matchedAll = false
                    break
                }
                score += termScore
            }

            // Full-PDF live search across ALL pages (even 500+ page hardware datasheets!)
            var pdfMatches: [PDFPageMatch] = []
            if note.resolvedExt == "pdf" {
                let pdfURL = dir.appendingPathComponent(note.fileName)
                pdfMatches = searchFullPDF(at: pdfURL, query: trimmedQuery, maxHits: 5)
                if !pdfMatches.isEmpty {
                    matchedAll = true
                    score += 10 + min(10, pdfMatches.count * 2)
                }
            }

            guard matchedAll, score > 0 else { continue }
            if note.pinned { score += 1 }

            let snippet: String
            if !pdfMatches.isEmpty {
                snippet = pdfMatches.prefix(3).map { "P\($0.pageNumber): \($0.snippet)" }.joined(separator: "\n")
            } else {
                snippet = extractSnippet(content: note.content, term: terms[0])
            }
            hits.append(WikiSearchHit(
                note: note,
                score: score,
                snippet: snippet,
                matchedPages: pdfMatches.map(\.pageNumber)
            ))
        }

        hits.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.note.updatedAt > $1.note.updatedAt
        }
        return Array(hits.prefix(limit))
    }

    private static func extractSnippet(content: String, term: String, windowBefore: Int = 24, windowAfter: Int = 64) -> String {
        let singleLine = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !singleLine.isEmpty else { return "" }
        if let range = singleLine.range(of: term, options: .caseInsensitive) {
            let start = singleLine.index(range.lowerBound, offsetBy: -windowBefore, limitedBy: singleLine.startIndex) ?? singleLine.startIndex
            let end = singleLine.index(range.upperBound, offsetBy: windowAfter, limitedBy: singleLine.endIndex) ?? singleLine.endIndex
            let prefix = start > singleLine.startIndex ? "…" : ""
            let suffix = end < singleLine.endIndex ? "…" : ""
            return prefix + String(singleLine[start..<end]) + suffix
        }
        return String(singleLine.prefix(windowBefore + windowAfter))
    }

    static func inferTitle(from markdown: String, fallbackFileName: String) -> String {
        for rawLine in markdown.components(separatedBy: .newlines).prefix(12) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("# ") {
                let heading = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !heading.isEmpty { return String(heading.prefix(60)) }
            }
        }
        return fallbackFileName.isEmpty ? "未命名笔记" : fallbackFileName
    }

    private static func sortNotes(_ list: [WikiNote]) -> [WikiNote] {
        list.sorted {
            if $0.pinned != $1.pinned { return $0.pinned && !$1.pinned }
            return $0.updatedAt > $1.updatedAt
        }
    }

    static func loadCustomFolders(in directory: URL? = nil) -> [String] {
        let dir = directory ?? defaultDirectory
        guard let data = try? Data(contentsOf: indexURL(in: dir)),
              let decoded = try? JSONDecoder().decode(WikiIndexFile.self, from: data) else {
            return []
        }
        return decoded.customFolders ?? []
    }

    static func saveCustomFolders(_ folders: [String], in directory: URL? = nil) {
        let dir = directory ?? defaultDirectory
        var index: WikiIndexFile
        if let data = try? Data(contentsOf: indexURL(in: dir)),
           let decoded = try? JSONDecoder().decode(WikiIndexFile.self, from: data) {
            index = decoded
        } else {
            index = WikiIndexFile(seeded: true, items: [], customFolders: [])
        }
        index.customFolders = Array(Set(folders.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != "全部" })).sorted()
        saveIndex(index, in: dir)
    }

    private static func persistIndex(from notes: [WikiNote], in dir: URL) {
        let existingFolders = loadCustomFolders(in: dir)
        var seen = Set<String>()
        var metas: [WikiIndexMeta] = []
        for n in notes {
            guard !seen.contains(n.fileName) else { continue }
            seen.insert(n.fileName)
            metas.append(WikiIndexMeta(
                id: n.id,
                title: n.title,
                folder: n.folder,
                tags: n.tags,
                pinned: n.pinned,
                createdAt: n.createdAt,
                updatedAt: n.updatedAt,
                fileName: n.fileName,
                fileExt: n.resolvedExt,
                fileSize: n.fileSize,
                isAttachment: n.isBinaryDocument,
                previewText: n.isBinaryDocument ? n.content : nil
            ))
        }
        saveIndex(WikiIndexFile(seeded: true, items: metas, customFolders: existingFolders), in: dir)
    }

    private static func saveIndex(_ index: WikiIndexFile, in dir: URL) {
        guard let data = try? JSONEncoder().encode(index) else { return }
        try? data.write(to: indexURL(in: dir), options: .atomic)
    }
}

// MARK: - Observable Store for SwiftUI & Agent

@MainActor
final class LocalWikiStore: ObservableObject {
    @Published var notes: [WikiNote] = []
    @Published var customFolders: [String] = []
    let directory: URL
    private var observer: NSObjectProtocol?

    init(directory: URL? = nil) {
        self.directory = directory ?? LocalWikiDisk.defaultDirectory
        reload()
        observer = NotificationCenter.default.addObserver(
            forName: .inkordLocalWikiDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reload()
            }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var folders: [String] {
        var set = Set(notes.map(\.folder))
        for f in customFolders where !f.isEmpty && f != "全部" {
            set.insert(f)
        }
        return set.sorted()
    }

    func fileURL(for note: WikiNote) -> URL {
        directory.appendingPathComponent(note.fileName)
    }

    func reload() {
        notes = LocalWikiDisk.loadAll(in: directory)
        customFolders = LocalWikiDisk.loadCustomFolders(in: directory)
    }

    @discardableResult
    func addFolder(_ name: String) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != "全部" else { return nil }
        if !customFolders.contains(clean) {
            customFolders.append(clean)
            LocalWikiDisk.saveCustomFolders(customFolders, in: directory)
        }
        reload()
        return clean
    }

    func renameFolder(from oldName: String, to newName: String) {
        let cleanNew = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanNew.isEmpty, cleanNew != "全部", cleanNew != oldName else { return }
        for n in notes where n.folder == oldName {
            _ = LocalWikiDisk.upsert(
                id: n.id,
                title: n.title,
                folder: cleanNew,
                tags: n.tags,
                content: n.content,
                pinned: n.pinned,
                in: directory
            )
        }
        var updated = customFolders.filter { $0 != oldName }
        if !updated.contains(cleanNew) { updated.append(cleanNew) }
        LocalWikiDisk.saveCustomFolders(updated, in: directory)
        reload()
    }

    func deleteFolder(_ name: String) {
        guard name != "全部" && name != "未分类" else { return }
        for n in notes where n.folder == name {
            _ = LocalWikiDisk.upsert(
                id: n.id,
                title: n.title,
                folder: "未分类",
                tags: n.tags,
                content: n.content,
                pinned: n.pinned,
                in: directory
            )
        }
        let updated = customFolders.filter { $0 != name }
        LocalWikiDisk.saveCustomFolders(updated, in: directory)
        reload()
    }

    func moveNote(id: String, toFolder folder: String) {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        let clean = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != "全部" else { return }
        _ = upsertNote(
            id: note.id,
            title: note.title,
            folder: clean,
            tags: note.tags,
            content: note.content,
            pinned: note.pinned
        )
    }

    @discardableResult
    func upsertNote(
        id: String? = nil,
        title: String,
        folder: String,
        tags: [String],
        content: String,
        pinned: Bool? = nil
    ) -> WikiNote {
        let saved = LocalWikiDisk.upsert(
            id: id,
            title: title,
            folder: folder,
            tags: tags,
            content: content,
            pinned: pinned,
            in: directory
        )
        reload()
        return saved
    }

    @discardableResult
    func deleteNote(id: String) -> Bool {
        let ok = LocalWikiDisk.delete(id: id, in: directory)
        if ok { reload() }
        return ok
    }

    func togglePin(id: String) {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        _ = upsertNote(
            id: note.id,
            title: note.title,
            folder: note.folder,
            tags: note.tags,
            content: note.content,
            pinned: !note.pinned
        )
    }

    func toggleChecklistLine(noteId: String, lineIndex: Int) {
        guard let note = notes.first(where: { $0.id == noteId }), !note.isBinaryDocument else { return }
        var lines = note.content.components(separatedBy: "\n")
        guard lines.indices.contains(lineIndex) else { return }
        let line = lines[lineIndex]
        if let r = line.range(of: "- [ ] ") {
            lines[lineIndex] = line.replacingCharacters(in: r, with: "- [x] ")
        } else if let r = line.range(of: "- [x] ") {
            lines[lineIndex] = line.replacingCharacters(in: r, with: "- [ ] ")
        } else if let r = line.range(of: "- [X] ") {
            lines[lineIndex] = line.replacingCharacters(in: r, with: "- [ ] ")
        } else {
            return
        }
        _ = upsertNote(
            id: note.id,
            title: note.title,
            folder: note.folder,
            tags: note.tags,
            content: lines.joined(separator: "\n"),
            pinned: note.pinned
        )
    }

    func search(query: String, folder: String? = nil, limit: Int = 20) -> [WikiSearchHit] {
        LocalWikiDisk.search(notes: notes, query: query, folder: folder, limit: limit, in: directory)
    }

    func searchFullPDF(note: WikiNote, query: String, maxHits: Int = 8, password: String? = nil) -> [PDFPageMatch] {
        guard note.resolvedExt == "pdf" else { return [] }
        return LocalWikiDisk.searchFullPDF(at: fileURL(for: note), query: query, maxHits: maxHits, password: password)
    }

    func readPDFPages(note: WikiNote, startPage: Int, endPage: Int, maxChars: Int = 9000, password: String? = nil) -> (totalPages: Int, startPage: Int, endPage: Int, locked: Bool, text: String) {
        guard note.resolvedExt == "pdf" else { return (0, 0, 0, false, note.content) }
        return LocalWikiDisk.readPDFPages(at: fileURL(for: note), startPage: startPage, endPage: endPage, maxChars: maxChars, password: password)
    }

    func readOfficeOrZipContent(note: WikiNote) -> String {
        let ext = note.resolvedExt
        guard ["docx", "xlsx", "pptx", "zip"].contains(ext) else { return note.content }
        return OfficeDocumentExtractor.extractText(from: fileURL(for: note), ext: ext, maxChars: 16000)
    }

    func pdfOutline(note: WikiNote, password: String? = nil, filter: String = "") -> (totalPages: Int, locked: Bool, items: [PDFOutlineEntry]) {
        guard note.resolvedExt == "pdf" else { return (0, false, []) }
        return PDFOutlineExtractor.extractOutline(from: fileURL(for: note), password: password, filter: filter)
    }

    func ocrDocument(note: WikiNote, pageNumber: Int = 1, password: String? = nil) async -> String {
        let url = fileURL(for: note)
        if note.resolvedExt == "pdf" {
            return await VisionDocumentOCR.ocrPDFPage(at: url, pageNumber: pageNumber, password: password)
        }
        if ["png", "jpg", "jpeg", "heic", "webp"].contains(note.resolvedExt) {
            return await VisionDocumentOCR.ocrImageFile(at: url)
        }
        return note.content
    }

    func pdfPageCount(note: WikiNote) -> Int {
        guard note.resolvedExt == "pdf" else { return 0 }
        return LocalWikiDisk.pdfPageCount(at: fileURL(for: note))
    }

    func note(byIdOrTitle key: String) -> WikiNote? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = notes.first(where: { $0.id == trimmed }) { return exact }
        if let byTitle = notes.first(where: { $0.title.caseInsensitiveCompare(trimmed) == .orderedSame }) { return byTitle }
        return notes.first(where: { $0.title.localizedCaseInsensitiveContains(trimmed) })
    }

    /// Import ANY document/media files (PDF, Word, Excel, PPT, TXT, MD, CSV, Images, etc.)
    @discardableResult
    func importSingleFile(url: URL, folder: String = "对话附件") -> WikiNote? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let note = LocalWikiDisk.importFile(from: url, folder: folder, in: directory)
        reload()
        return note
    }

    func importFiles(urls: [URL], folder: String = "文档资料") -> Int {
        var count = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if LocalWikiDisk.importFile(from: url, folder: folder, in: directory) != nil {
                count += 1
            }
        }
        if count > 0 { reload() }
        return count
    }

    func importMarkdownFiles(urls: [URL], folder: String = "导入") -> Int {
        importFiles(urls: urls, folder: folder)
    }

    @discardableResult
    func saveImageData(_ data: Data, title: String, folder: String = "图片资料", tags: [String] = ["图片"], noteText: String = "") -> WikiNote? {
        guard let saved = LocalWikiDisk.saveImageData(data, title: title, folder: folder, tags: tags, noteText: noteText, in: directory) else {
            return nil
        }
        reload()
        return saved
    }

    func exportBackupJSON() -> Data? {
        let bundle = WikiBackupBundle(
            version: "4.4.0",
            exportedAt: Int64(Date().timeIntervalSince1970 * 1000),
            notes: notes.filter { !$0.isBinaryDocument }
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(bundle)
    }

    func importBackupJSON(_ data: Data) -> Int {
        guard let bundle = try? JSONDecoder().decode(WikiBackupBundle.self, from: data) else {
            return 0
        }
        var imported = 0
        for n in bundle.notes where !n.isBinaryDocument {
            _ = LocalWikiDisk.upsert(
                id: n.id,
                title: n.title,
                folder: n.folder,
                tags: n.tags,
                content: n.content,
                pinned: n.pinned,
                in: directory
            )
            imported += 1
        }
        if imported > 0 { reload() }
        return imported
    }
}
