import Compression
import Foundation
import PDFKit
import UIKit
import Vision

// MARK: - Pure-Swift Zero-Dependency ZIP Reader (Central Directory + Store/Deflate via Apple Compression)

enum MiniZipArchive {
    struct Entry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private static func readU16(_ bytes: [UInt8], _ off: Int) -> UInt16 {
        UInt16(bytes[off]) | (UInt16(bytes[off + 1]) << 8)
    }

    private static func readU32(_ bytes: [UInt8], _ off: Int) -> UInt32 {
        UInt32(bytes[off])
            | (UInt32(bytes[off + 1]) << 8)
            | (UInt32(bytes[off + 2]) << 16)
            | (UInt32(bytes[off + 3]) << 24)
    }

    static func parseEntries(in data: Data) -> [Entry] {
        let bytes = [UInt8](data)
        let n = bytes.count
        guard n >= 22 else { return [] }

        // Locate End of Central Directory signature 0x06054b50 from tail
        let minPos = max(0, n - 65557)
        var eocdPos: Int? = nil
        var i = n - 22
        while i >= minPos {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdPos = i
                break
            }
            i -= 1
        }
        guard let eocd = eocdPos else { return [] }

        let totalEntries = Int(readU16(bytes, eocd + 10))
        let cdOffset = Int(readU32(bytes, eocd + 16))
        guard cdOffset >= 0 && cdOffset < n else { return [] }

        var entries: [Entry] = []
        var pos = cdOffset
        for _ in 0..<totalEntries {
            guard pos + 46 <= n,
                  bytes[pos] == 0x50, bytes[pos + 1] == 0x4B,
                  bytes[pos + 2] == 0x01, bytes[pos + 3] == 0x02 else { break }
            let method = readU16(bytes, pos + 10)
            let compSize = Int(readU32(bytes, pos + 20))
            let uncompSize = Int(readU32(bytes, pos + 24))
            let nameLen = Int(readU16(bytes, pos + 28))
            let extraLen = Int(readU16(bytes, pos + 30))
            let commentLen = Int(readU16(bytes, pos + 32))
            let localOff = Int(readU32(bytes, pos + 42))
            guard pos + 46 + nameLen <= n else { break }
            let nameData = Data(bytes[(pos + 46)..<(pos + 46 + nameLen)])
            let name = String(data: nameData, encoding: .utf8) ?? ""
            entries.append(Entry(
                name: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOff
            ))
            pos += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    static func extract(_ entry: Entry, from data: Data) -> Data? {
        let bytes = [UInt8](data)
        let off = entry.localHeaderOffset
        guard off >= 0, off + 30 <= bytes.count,
              bytes[off] == 0x50, bytes[off + 1] == 0x4B,
              bytes[off + 2] == 0x03, bytes[off + 3] == 0x04 else { return nil }
        let nameLen = Int(readU16(bytes, off + 26))
        let extraLen = Int(readU16(bytes, off + 28))
        let payloadStart = off + 30 + nameLen + extraLen
        let payloadEnd = payloadStart + entry.compressedSize
        guard payloadStart >= 0, payloadEnd <= bytes.count, entry.compressedSize >= 0 else { return nil }

        if entry.compressionMethod == 0 {
            return Data(bytes[payloadStart..<payloadEnd])
        }
        guard entry.compressionMethod == 8 else { return nil }
        let dstCap = max(entry.uncompressedSize + 64, 4096)
        guard dstCap <= 32 * 1024 * 1024 else { return nil } // Safety cap 32 MB per XML entry

        var dst = [UInt8](repeating: 0, count: dstCap)
        let decodedSize: Int = bytes[payloadStart..<payloadEnd].withUnsafeBufferPointer { srcBuf in
            guard let base = srcBuf.baseAddress else { return 0 }
            return compression_decode_buffer(&dst, dstCap, base, srcBuf.count, nil, COMPRESSION_ZLIB)
        }
        guard decodedSize > 0 else { return nil }
        return Data(dst.prefix(decodedSize))
    }

    static func extractText(named targetName: String, from data: Data, entries: [Entry]? = nil) -> String? {
        let list = entries ?? parseEntries(in: data)
        guard let entry = list.first(where: { $0.name == targetName }),
              let raw = extract(entry, from: data) else { return nil }
        return String(data: raw, encoding: .utf8)
    }
}

// MARK: - Office (.docx / .xlsx / .pptx) & ZIP Offline Text + Table Extractor

enum OfficeDocumentExtractor {
    static func extractText(from url: URL, ext: String, maxChars: Int = 24000) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        switch ext.lowercased() {
        case "docx":
            return String(extractDocx(data: data).prefix(maxChars))
        case "xlsx":
            return String(extractXlsx(data: data).prefix(maxChars))
        case "pptx":
            return String(extractPptx(data: data).prefix(maxChars))
        case "zip":
            let entries = MiniZipArchive.parseEntries(in: data)
            let listing = entries.prefix(80).map { e -> String in
                let kb = e.uncompressedSize > 0 ? String(format: "%.1f KB", Double(e.uncompressedSize) / 1024.0) : ""
                return "- \(e.name)\(kb.isEmpty ? "" : " (\(kb))")"
            }.joined(separator: "\n")
            return listing.isEmpty ? "" : "压缩包内文件目录（共 \(entries.count) 项）：\n\(listing)"
        default:
            return ""
        }
    }

    static func extractDocx(data: Data) -> String {
        let entries = MiniZipArchive.parseEntries(in: data)
        guard let xml = MiniZipArchive.extractText(named: "word/document.xml", from: data, entries: entries) else {
            return ""
        }
        var out: [String] = []
        // Replace tables with Markdown tables first, then paragraphs
        let working = xml.replacingOccurrences(of: "\r\n", with: "").replacingOccurrences(of: "\n", with: "")

        // Split by top-level <w:tbl>...</w:tbl> and paragraphs
        if let tokenRegex = try? NSRegularExpression(pattern: #"<w:tbl\b[\s\S]*?</w:tbl>|<w:p\b[\s\S]*?</w:p>"#) {
            let ns = working as NSString
            let matches = tokenRegex.matches(in: working, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let chunk = ns.substring(with: m.range)
                if chunk.hasPrefix("<w:tbl") {
                    let mdTable = parseDocxTable(chunk)
                    if !mdTable.isEmpty { out.append(mdTable) }
                } else {
                    let line = extractWordTextRuns(chunk).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !line.isEmpty { out.append(line) }
                }
                if out.joined(separator: "\n").count > 26000 { break }
            }
        }
        return out.joined(separator: "\n\n")
    }

    private static func parseDocxTable(_ tblXML: String) -> String {
        guard let rowRx = try? NSRegularExpression(pattern: #"<w:tr\b[\s\S]*?</w:tr>"#),
              let cellRx = try? NSRegularExpression(pattern: #"<w:tc\b[\s\S]*?</w:tc>"#) else { return "" }
        let ns = tblXML as NSString
        var rows: [[String]] = []
        for rm in rowRx.matches(in: tblXML, range: NSRange(location: 0, length: ns.length)) {
            let rStr = ns.substring(with: rm.range)
            let rns = rStr as NSString
            var cells: [String] = []
            for cm in cellRx.matches(in: rStr, range: NSRange(location: 0, length: rns.length)) {
                let cStr = rns.substring(with: cm.range)
                let txt = extractWordTextRuns(cStr)
                    .replacingOccurrences(of: "|", with: "｜")
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                cells.append(txt)
            }
            if !cells.isEmpty { rows.append(cells) }
        }
        return formatMarkdownTable(rows)
    }

    private static func extractWordTextRuns(_ xml: String) -> String {
        guard let rx = try? NSRegularExpression(pattern: #"<w:t(?:\s[^>]*)?>([\s\S]*?)</w:t>"#) else { return "" }
        let ns = xml as NSString
        let parts = rx.matches(in: xml, range: NSRange(location: 0, length: ns.length)).map { m in
            decodeXMLEntities(ns.substring(with: m.range(at: 1)))
        }
        return parts.joined()
    }

    static func extractXlsx(data: Data) -> String {
        let entries = MiniZipArchive.parseEntries(in: data)
        var sharedStrings: [String] = []
        if let ssXML = MiniZipArchive.extractText(named: "xl/sharedStrings.xml", from: data, entries: entries),
           let siRx = try? NSRegularExpression(pattern: #"<si\b[\s\S]*?</si>"#),
           let tRx = try? NSRegularExpression(pattern: #"<t(?:\s[^>]*)?>([\s\S]*?)</t>"#) {
            let ns = ssXML as NSString
            for m in siRx.matches(in: ssXML, range: NSRange(location: 0, length: ns.length)) {
                let si = ns.substring(with: m.range)
                let sns = si as NSString
                let val = tRx.matches(in: si, range: NSRange(location: 0, length: sns.length))
                    .map { decodeXMLEntities(sns.substring(with: $0.range(at: 1))) }
                    .joined()
                sharedStrings.append(val)
            }
        }

        let sheets = entries
            .filter { $0.name.hasPrefix("xl/worksheets/sheet") && $0.name.hasSuffix(".xml") }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        var blocks: [String] = []
        guard let rowRx = try? NSRegularExpression(pattern: #"<row\b[\s\S]*?</row>"#),
              let cellRx = try? NSRegularExpression(pattern: #"<c\b([^>]*)>([\s\S]*?)</c>"#),
              let valRx = try? NSRegularExpression(pattern: #"<v>([\s\S]*?)</v>"#),
              let isRx = try? NSRegularExpression(pattern: #"<t(?:\s[^>]*)?>([\s\S]*?)</t>"#) else { return "" }

        for (sIdx, sheetEntry) in sheets.prefix(8).enumerated() {
            guard let raw = MiniZipArchive.extract(sheetEntry, from: data),
                  let xml = String(data: raw, encoding: .utf8) else { continue }
            let ns = xml as NSString
            var tableRows: [[String]] = []
            for rm in rowRx.matches(in: xml, range: NSRange(location: 0, length: ns.length)).prefix(120) {
                let rStr = ns.substring(with: rm.range)
                let rns = rStr as NSString
                var cols: [String] = []
                for cm in cellRx.matches(in: rStr, range: NSRange(location: 0, length: rns.length)) {
                    let attrs = rns.substring(with: cm.range(at: 1))
                    let body = rns.substring(with: cm.range(at: 2))
                    let bns = body as NSString
                    var cellVal = ""
                    if attrs.contains("t=\"s\""),
                       let vm = valRx.firstMatch(in: body, range: NSRange(location: 0, length: bns.length)),
                       let idx = Int(bns.substring(with: vm.range(at: 1))),
                       sharedStrings.indices.contains(idx) {
                        cellVal = sharedStrings[idx]
                    } else if attrs.contains("t=\"inlineStr\"") {
                        cellVal = isRx.matches(in: body, range: NSRange(location: 0, length: bns.length))
                            .map { decodeXMLEntities(bns.substring(with: $0.range(at: 1))) }
                            .joined()
                    } else if let vm = valRx.firstMatch(in: body, range: NSRange(location: 0, length: bns.length)) {
                        cellVal = decodeXMLEntities(bns.substring(with: vm.range(at: 1)))
                    }
                    cols.append(cellVal.replacingOccurrences(of: "|", with: "｜").trimmingCharacters(in: .whitespacesAndNewlines))
                }
                if cols.contains(where: { !$0.isEmpty }) {
                    tableRows.append(cols)
                }
            }
            if !tableRows.isEmpty {
                blocks.append("### 工作表 \(sIdx + 1)\n" + formatMarkdownTable(tableRows))
            }
        }
        return blocks.joined(separator: "\n\n")
    }

    static func extractPptx(data: Data) -> String {
        let entries = MiniZipArchive.parseEntries(in: data)
        let slides = entries
            .filter { $0.name.hasPrefix("ppt/slides/slide") && $0.name.hasSuffix(".xml") }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard let pRx = try? NSRegularExpression(pattern: #"<a:p\b[\s\S]*?</a:p>"#),
              let tRx = try? NSRegularExpression(pattern: #"<a:t>([\s\S]*?)</a:t>"#) else { return "" }

        var blocks: [String] = []
        for (idx, entry) in slides.prefix(80).enumerated() {
            guard let raw = MiniZipArchive.extract(entry, from: data),
                  let xml = String(data: raw, encoding: .utf8) else { continue }
            let ns = xml as NSString
            var lines: [String] = []
            for pm in pRx.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
                let pStr = ns.substring(with: pm.range)
                let pns = pStr as NSString
                let txt = tRx.matches(in: pStr, range: NSRange(location: 0, length: pns.length))
                    .map { decodeXMLEntities(pns.substring(with: $0.range(at: 1))) }
                    .joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !txt.isEmpty { lines.append(txt) }
            }
            if !lines.isEmpty {
                blocks.append("=== 第 \(idx + 1) 页幻灯片 ===\n" + lines.joined(separator: "\n"))
            }
        }
        return blocks.joined(separator: "\n\n")
    }

    static func formatMarkdownTable(_ rows: [[String]]) -> String {
        guard let first = rows.first, !first.isEmpty else { return "" }
        let colCount = max(1, rows.map(\.count).max() ?? first.count)
        func pad(_ r: [String]) -> [String] {
            r.count >= colCount ? Array(r.prefix(colCount)) : (r + Array(repeating: "", count: colCount - r.count))
        }
        var lines: [String] = []
        lines.append("| " + pad(first).joined(separator: " | ") + " |")
        lines.append("|" + Array(repeating: "---", count: colCount).joined(separator: "|") + "|")
        for r in rows.dropFirst() {
            lines.append("| " + pad(r).joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n")
    }

    static func decodeXMLEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#10;", with: "\n")
    }
}

// MARK: - PDF Table-of-Contents (Outline) Extractor

struct PDFOutlineEntry: Equatable {
    let title: String
    let page: Int
    let level: Int
}

enum PDFOutlineExtractor {
    static func extractOutline(from url: URL, password: String? = nil, filter: String = "", limit: Int = 120) -> (totalPages: Int, locked: Bool, items: [PDFOutlineEntry]) {
        guard let doc = PDFDocument(url: url) else { return (0, false, []) }
        if doc.isLocked {
            if let pw = password, !pw.isEmpty {
                _ = doc.unlock(withPassword: pw)
            }
            if doc.isLocked {
                return (doc.pageCount, true, [])
            }
        }
        guard let root = doc.outlineRoot else {
            return (doc.pageCount, false, [])
        }
        var items: [PDFOutlineEntry] = []
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        func walk(_ node: PDFOutline, level: Int) {
            if items.count >= limit { return }
            if level > 0, let label = node.label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
                var pageNum = 0
                if let page = node.destination?.page {
                    pageNum = doc.index(for: page) + 1
                } else if let action = node.action as? PDFActionGoTo, let page = action.destination.page {
                    pageNum = doc.index(for: page) + 1
                }
                if q.isEmpty || label.lowercased().contains(q) {
                    items.append(PDFOutlineEntry(title: label, page: pageNum, level: level))
                }
            }
            for i in 0..<node.numberOfChildren {
                if items.count >= limit { break }
                if let child = node.child(at: i) {
                    walk(child, level: level + 1)
                }
            }
        }

        walk(root, level: 0)
        return (doc.pageCount, false, items)
    }
}

// MARK: - Layout-Aware Vision OCR (Scanned PDFs + Tables + Images / Diagrams)

enum VisionDocumentOCR {
    struct BoxedRun {
        let text: String
        let minX: CGFloat
        let maxX: CGFloat
        let midY: CGFloat   // Vision normalized Y (0 = bottom, 1 = top)
        let height: CGFloat
    }

    /// Clusters Vision bounding boxes into visual rows & columns so tables keep `| col1 | col2 |` structure!
    static func formatLayoutAwareText(from runs: [BoxedRun]) -> String {
        guard !runs.isEmpty else { return "" }
        // Sort top-to-bottom (higher midY first)
        let sorted = runs.sorted { $0.midY > $1.midY }

        var rows: [[BoxedRun]] = []
        for run in sorted {
            if var lastRow = rows.last, let anchor = lastRow.first {
                let tol = max(0.012, min(anchor.height, run.height) * 0.65)
                if abs(anchor.midY - run.midY) <= tol {
                    lastRow.append(run)
                    rows[rows.count - 1] = lastRow
                    continue
                }
            }
            rows.append([run])
        }

        var lines: [String] = []
        for row in rows {
            let ordered = row.sorted { $0.minX < $1.minX }
            if ordered.count == 1 {
                lines.append(ordered[0].text)
                continue
            }
            // Detect whether horizontal gaps indicate table columns
            var cells: [String] = [ordered[0].text]
            var hasTableGap = false
            for idx in 1..<ordered.count {
                let prev = ordered[idx - 1]
                let cur = ordered[idx]
                let gap = cur.minX - prev.maxX
                if gap > 0.035 {
                    hasTableGap = true
                    cells.append(cur.text)
                } else {
                    cells[cells.count - 1] += " " + cur.text
                }
            }
            if hasTableGap && cells.count >= 2 {
                lines.append("| " + cells.map { $0.replacingOccurrences(of: "|", with: "｜") }.joined(separator: " | ") + " |")
            } else {
                lines.append(cells.joined(separator: " "))
            }
        }
        return lines.joined(separator: "\n")
    }

    static func recognizeStructuredText(from cgImage: CGImage) async -> String {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.recognitionLanguages = ["zh-Hans", "en-US"]
                req.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([req])
                    let runs: [BoxedRun] = (req.results ?? []).compactMap { obs in
                        guard let cand = obs.topCandidates(1).first else { return nil }
                        let box = obs.boundingBox
                        return BoxedRun(
                            text: cand.string.trimmingCharacters(in: .whitespacesAndNewlines),
                            minX: box.minX,
                            maxX: box.maxX,
                            midY: box.midY,
                            height: box.height
                        )
                    }.filter { !$0.text.isEmpty }
                    cont.resume(returning: formatLayoutAwareText(from: runs))
                } catch {
                    cont.resume(returning: "")
                }
            }
        }
    }

    static func ocrImageData(_ data: Data) async -> String {
        guard let img = UIImage(data: data), let cg = img.cgImage else { return "" }
        return await recognizeStructuredText(from: cg)
    }

    static func ocrImageFile(at url: URL) async -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        return await ocrImageData(data)
    }

    /// Renders a PDF page at high DPI and runs layout-preserving Vision OCR (for scanned PDFs, charts, pinout tables!)
    static func ocrPDFPage(at url: URL, pageNumber: Int, password: String? = nil) async -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        if doc.isLocked, let pw = password, !pw.isEmpty {
            _ = doc.unlock(withPassword: pw)
        }
        guard !doc.isLocked, pageNumber >= 1, pageNumber <= doc.pageCount,
              let page = doc.page(at: pageNumber - 1) else { return "" }

        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 10 && bounds.height > 10 else { return "" }
        let maxSide: CGFloat = 2000
        let scale = min(2.2, maxSide / max(bounds.width, bounds.height))
        let targetSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)

        let rendered: UIImage = UIGraphicsImageRenderer(size: targetSize).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            let cg = ctx.cgContext
            cg.translateBy(x: 0, y: targetSize.height)
            cg.scaleBy(x: scale, y: -scale)
            cg.translateBy(x: -bounds.minX, y: -bounds.minY)
            page.draw(with: .mediaBox, to: cg)
        }
        guard let cgImage = rendered.cgImage else { return "" }
        return await recognizeStructuredText(from: cgImage)
    }
}
