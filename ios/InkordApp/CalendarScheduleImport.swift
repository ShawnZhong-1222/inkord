import Foundation

// MARK: - Universal Company / Personal Calendar Schedule Importer (JSON / CSV / ICS)

enum CalendarScheduleImporter {

    static func normalizeDate(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let parts = s.split(separator: "-")
        if parts.count == 3,
           let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
           (2000...2100).contains(y), (1...12).contains(m), (1...31).contains(d) {
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        // Compact YYYYMMDD (e.g. ICS DTSTART)
        let digits = s.filter { $0.isNumber }
        if digits.count >= 8 {
            let sub = String(digits.prefix(8))
            let y = Int(sub.prefix(4)) ?? 0
            let m = Int(sub.dropFirst(4).prefix(2)) ?? 0
            let d = Int(sub.dropFirst(6).prefix(2)) ?? 0
            if (2000...2100).contains(y), (1...12).contains(m), (1...31).contains(d) {
                return String(format: "%04d-%02d-%02d", y, m, d)
            }
        }
        return nil
    }

    static func normalizeKind(_ raw: String, title: String = "", note: String = "") -> String {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch k {
        case "holiday", "statutory", "法定", "法定节假日", "节假日", "法定休假":
            return "holiday"
        case "off", "rest", "leave", "调休", "补休", "周休日", "连休", "休假", "休":
            return "off"
        case "workday", "work", "duty", "shift", "调班", "上班", "补班", "正常上班", "班":
            return "workday"
        case "event", "milestone", "note", "trip", "meeting", "行程", "日程", "开工", "出差", "会议":
            return "event"
        default:
            let hay = "\(title) \(note)"
            if title.contains("调班") || title.contains("补班") || title.contains("正常上班") { return "workday" }
            if title.contains("开工") { return "event" }
            if title.contains("调休") || title.contains("补休") || title.contains("周休日") || title.contains("连休") { return "off" }
            if title.contains("法定") || title.contains("除夕") || title.contains("春节") || title.contains("元旦") || title.contains("清明") || title.contains("劳动节") || title.contains("端午") || title.contains("国庆") || title.contains("中秋") { return "holiday" }
            if hay.contains("调班") || hay.contains("补班") || hay.contains("正常上班") { return "workday" }
            if hay.contains("调休") || hay.contains("补休") { return "off" }
            return "event"
        }
    }

    static func defaultBadge(for kind: String, title: String) -> String {
        switch kind {
        case "holiday", "off": return "休"
        case "workday": return "班"
        default:
            if title.contains("开工") { return "工" }
            if title.contains("出差") { return "差" }
            if title.contains("会") { return "会" }
            return "行"
        }
    }

    static func makeMark(
        date rawDate: String,
        title rawTitle: String,
        kind rawKind: String = "",
        badge rawBadge: String = "",
        note rawNote: String = "",
        source rawSource: String = "导入行事历"
    ) -> PCCalendarMark? {
        guard let date = normalizeDate(rawDate) else { return nil }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let note = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = normalizeKind(rawKind, title: title, note: note)
        let badgeClean = rawBadge.trimmingCharacters(in: .whitespacesAndNewlines)
        let badge = badgeClean.isEmpty ? defaultBadge(for: kind, title: title) : String(badgeClean.prefix(2))
        let source = rawSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "导入行事历" : rawSource.trimmingCharacters(in: .whitespacesAndNewlines)
        let stableKey = "\(date)_\(kind)_\(title)"
        let id = "cal_\(stableKey.hashValue & 0x7fffffff)_\(date.replacingOccurrences(of: "-", with: ""))"
        return PCCalendarMark(
            id: id,
            date: date,
            title: title,
            kind: kind,
            badge: badge,
            note: note,
            source: source,
            updated_at: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    /// Parses JSON (array or {source, events/marks}), ICS (VCALENDAR), or CSV into normalized PCCalendarMark entries.
    static func parse(text rawText: String, fileExtension: String? = nil, defaultSource: String = "导入行事历") -> [PCCalendarMark] {
        let cleaned = rawText
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        let ext = (fileExtension ?? "").lowercased()

        if ext == "ics" || cleaned.contains("BEGIN:VEVENT") {
            return parseICS(cleaned, defaultSource: defaultSource)
        }
        if ext == "json" || cleaned.hasPrefix("{") || cleaned.hasPrefix("[") {
            let parsed = parseJSON(cleaned, defaultSource: defaultSource)
            if !parsed.isEmpty { return parsed }
        }
        return parseCSV(cleaned, defaultSource: defaultSource)
    }

    private static func parseJSON(_ text: String, defaultSource: String) -> [PCCalendarMark] {
        guard let data = text.data(using: .utf8),
              let anyObj = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }
        var rootSource = defaultSource
        var rawItems: [[String: Any]] = []
        if let arr = anyObj as? [[String: Any]] {
            rawItems = arr
        } else if let dict = anyObj as? [String: Any] {
            if let s = dict["source"] as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty {
                rootSource = s
            }
            if let evs = dict["events"] as? [[String: Any]] {
                rawItems = evs
            } else if let marks = dict["marks"] as? [[String: Any]] {
                rawItems = marks
            } else if let items = dict["items"] as? [[String: Any]] {
                rawItems = items
            }
        }
        var out: [PCCalendarMark] = []
        for item in rawItems {
            let date = (item["date"] as? String) ?? (item["day"] as? String) ?? ""
            let title = (item["title"] as? String) ?? (item["name"] as? String) ?? (item["summary"] as? String) ?? ""
            let kind = (item["kind"] as? String) ?? (item["type"] as? String) ?? ""
            let badge = (item["badge"] as? String) ?? ""
            let note = (item["note"] as? String) ?? (item["description"] as? String) ?? ""
            let src = (item["source"] as? String) ?? rootSource
            if let m = makeMark(date: date, title: title, kind: kind, badge: badge, note: note, source: src) {
                out.append(m)
            }
        }
        return out
    }

    private static func parseICS(_ text: String, defaultSource: String) -> [PCCalendarMark] {
        // Unfold RFC 5545 folded lines
        let unfolded = text
            .replacingOccurrences(of: "\r\n ", with: "")
            .replacingOccurrences(of: "\r\n\t", with: "")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
        let lines = unfolded.components(separatedBy: "\n")
        var calName = defaultSource
        var inEvent = false
        var dtStart = ""
        var summary = ""
        var desc = ""
        var category = ""
        var out: [PCCalendarMark] = []

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if !inEvent && line.uppercased().hasPrefix("X-WR-CALNAME:") {
                let n = String(line.dropFirst("X-WR-CALNAME:".count)).trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { calName = n }
                continue
            }
            if line.uppercased() == "BEGIN:VEVENT" {
                inEvent = true
                dtStart = ""; summary = ""; desc = ""; category = ""
                continue
            }
            if line.uppercased() == "END:VEVENT" {
                if let m = makeMark(date: dtStart, title: summary, kind: category, note: desc, source: calName) {
                    out.append(m)
                }
                inEvent = false
                continue
            }
            guard inEvent, let colon = line.firstIndex(of: ":") else { continue }
            let keyPart = String(line[..<colon]).uppercased()
            let valPart = String(line[line.index(after: colon)...])
                .replacingOccurrences(of: "\\n", with: " ")
                .replacingOccurrences(of: "\\,", with: ",")
                .trimmingCharacters(in: .whitespaces)
            if keyPart.hasPrefix("DTSTART") {
                dtStart = valPart
            } else if keyPart.hasPrefix("SUMMARY") {
                summary = valPart
            } else if keyPart.hasPrefix("DESCRIPTION") {
                desc = valPart
            } else if keyPart.hasPrefix("CATEGORIES") {
                category = valPart
            }
        }
        return out
    }

    private static func parseCSV(_ text: String, defaultSource: String) -> [PCCalendarMark] {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var out: [PCCalendarMark] = []
        for (idx, line) in lines.enumerated() {
            let cols = splitCSVRow(line)
            if cols.count < 2 { continue }
            if idx == 0 && (cols[0].lowercased().contains("date") || cols[0].contains("日期")) {
                continue
            }
            let date = cols[0]
            let title = cols[1]
            let kind = cols.count > 2 ? cols[2] : ""
            let badge = cols.count > 3 ? cols[3] : ""
            let note = cols.count > 4 ? cols[4] : ""
            let src = cols.count > 5 && !cols[5].isEmpty ? cols[5] : defaultSource
            if let m = makeMark(date: date, title: title, kind: kind, badge: badge, note: note, source: src) {
                out.append(m)
            }
        }
        return out
    }

    private static func splitCSVRow(_ line: String) -> [String] {
        var res: [String] = []
        var cur = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if (ch == "," || ch == "\t") && !inQuotes {
                res.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        res.append(cur.trimmingCharacters(in: .whitespaces))
        return res
    }

    static func exportJSON(marks: [PCCalendarMark], source: String? = nil) -> String {
        let payload: [String: Any] = [
            "format": "inkord-calendar-v1",
            "source": source ?? (marks.first?.source ?? "墨序行事历"),
            "exportedAt": InkordFmt.todayString(),
            "events": marks.map { m in
                [
                    "date": m.date,
                    "title": m.title,
                    "kind": m.kind,
                    "badge": m.effectiveBadge,
                    "note": m.note,
                    "source": m.source
                ]
            }
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
