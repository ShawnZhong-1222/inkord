package com.zhshly01.inkord

import org.json.JSONArray
import org.json.JSONObject

data class CalendarMark(
    val id: String,
    val date: String,       // YYYY-MM-DD
    val title: String,
    val kind: String,       // "holiday" | "off" | "workday" | "event"
    val badge: String,      // "休" | "班" | "工" | "行"
    val note: String = "",
    val source: String = "导入行事历",
    val updatedAt: Long = System.currentTimeMillis()
) {
    val effectiveBadge: String
        get() {
            val b = badge.trim()
            if (b.isNotEmpty()) return b.take(2)
            return when (kind) {
                "holiday", "off" -> "休"
                "workday" -> "班"
                else -> "行"
            }
        }

    val kindLabel: String
        get() = when (kind) {
            "holiday" -> "法定休假"
            "off" -> "调休/补休"
            "workday" -> "调班上班"
            else -> "重要日程"
        }

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("date", date)
        put("title", title)
        put("kind", kind)
        put("badge", effectiveBadge)
        put("note", note)
        put("source", source)
        put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(o: JSONObject): CalendarMark? {
            val date = AndroidCalendarScheduleImporter.normalizeDate(o.optString("date", o.optString("day", ""))) ?: return null
            val title = o.optString("title", o.optString("name", o.optString("summary", ""))).trim()
            if (title.isEmpty()) return null
            val note = o.optString("note", o.optString("description", "")).trim()
            val kind = AndroidCalendarScheduleImporter.normalizeKind(o.optString("kind", o.optString("type", "")), title, note)
            val badgeRaw = o.optString("badge", "").trim()
            val badge = if (badgeRaw.isNotEmpty()) badgeRaw.take(2) else AndroidCalendarScheduleImporter.defaultBadge(kind, title)
            val src = o.optString("source", "导入行事历").trim().ifEmpty { "导入行事历" }
            val stableKey = "${date}_${kind}_${title}"
            val compactDate = date.replace("-", "")
            val id = o.optString("id", "").ifBlank {
                "cal_${stableKey.hashCode() and 0x7fffffff}_$compactDate"
            }
            return CalendarMark(
                id = id,
                date = date,
                title = title,
                kind = kind,
                badge = badge,
                note = note,
                source = src,
                updatedAt = o.optLong("updatedAt", System.currentTimeMillis())
            )
        }
    }
}

object AndroidCalendarScheduleImporter {
    fun normalizeDate(raw: String): String? {
        val s = raw.trim().replace('/', '-').replace('.', '-')
        val parts = s.split('-')
        if (parts.size == 3) {
            val y = parts[0].toIntOrNull()
            val m = parts[1].toIntOrNull()
            val d = parts[2].toIntOrNull()
            if (y != null && m != null && d != null && y in 2000..2100 && m in 1..12 && d in 1..31) {
                return "%04d-%02d-%02d".format(y, m, d)
            }
        }
        val digits = s.filter { it.isDigit() }
        if (digits.length >= 8) {
            val y = digits.substring(0, 4).toIntOrNull() ?: 0
            val m = digits.substring(4, 6).toIntOrNull() ?: 0
            val d = digits.substring(6, 8).toIntOrNull() ?: 0
            if (y in 2000..2100 && m in 1..12 && d in 1..31) {
                return "%04d-%02d-%02d".format(y, m, d)
            }
        }
        return null
    }

    fun normalizeKind(raw: String, title: String = "", note: String = ""): String {
        return when (raw.trim().lowercase()) {
            "holiday", "statutory", "法定", "法定节假日", "节假日", "法定休假" -> "holiday"
            "off", "rest", "leave", "调休", "补休", "周休日", "连休", "休假", "休" -> "off"
            "workday", "work", "duty", "shift", "调班", "上班", "补班", "正常上班", "班" -> "workday"
            "event", "milestone", "note", "trip", "meeting", "行程", "日程", "开工", "出差", "会议" -> "event"
            else -> {
                val hay = "$title $note"
                when {
                    title.contains("调班") || title.contains("补班") || title.contains("正常上班") -> "workday"
                    title.contains("开工") -> "event"
                    title.contains("调休") || title.contains("补休") || title.contains("周休日") || title.contains("连休") -> "off"
                    title.contains("法定") || title.contains("除夕") || title.contains("春节") || title.contains("元旦") ||
                        title.contains("清明") || title.contains("劳动节") || title.contains("端午") ||
                        title.contains("国庆") || title.contains("中秋") -> "holiday"
                    hay.contains("调班") || hay.contains("补班") || hay.contains("正常上班") -> "workday"
                    hay.contains("调休") || hay.contains("补休") -> "off"
                    else -> "event"
                }
            }
        }
    }

    fun defaultBadge(kind: String, title: String): String = when (kind) {
        "holiday", "off" -> "休"
        "workday" -> "班"
        else -> when {
            title.contains("开工") -> "工"
            title.contains("出差") -> "差"
            title.contains("会") -> "会"
            else -> "行"
        }
    }

    fun makeMark(
        rawDate: String,
        rawTitle: String,
        rawKind: String = "",
        rawBadge: String = "",
        rawNote: String = "",
        rawSource: String = "导入行事历"
    ): CalendarMark? {
        val date = normalizeDate(rawDate) ?: return null
        val title = rawTitle.trim()
        if (title.isEmpty()) return null
        val note = rawNote.trim()
        val kind = normalizeKind(rawKind, title, note)
        val badge = rawBadge.trim().ifEmpty { defaultBadge(kind, title) }.take(2)
        val src = rawSource.trim().ifEmpty { "导入行事历" }
        val stableKey = "${date}_${kind}_${title}"
        val compactDate = date.replace("-", "")
        val id = "cal_${stableKey.hashCode() and 0x7fffffff}_$compactDate"
        return CalendarMark(id = id, date = date, title = title, kind = kind, badge = badge, note = note, source = src)
    }

    fun parse(rawText: String, fileExtension: String = "", defaultSource: String = "导入行事历"): List<CalendarMark> {
        val cleaned = rawText.removePrefix("\uFEFF").trim()
        if (cleaned.isEmpty()) return emptyList()
        val ext = fileExtension.lowercase()
        if (ext == "ics" || cleaned.contains("BEGIN:VEVENT")) {
            return parseIcs(cleaned, defaultSource)
        }
        if (ext == "json" || cleaned.startsWith("{") || cleaned.startsWith("[")) {
            val parsed = parseJson(cleaned, defaultSource)
            if (parsed.isNotEmpty()) return parsed
        }
        return parseCsv(cleaned, defaultSource)
    }

    private fun parseJson(text: String, defaultSource: String): List<CalendarMark> {
        val out = mutableListOf<CalendarMark>()
        runCatching {
            if (text.startsWith("[")) {
                val arr = JSONArray(text)
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    if (!o.has("source")) o.put("source", defaultSource)
                    CalendarMark.fromJson(o)?.let { out.add(it) }
                }
            } else {
                val obj = JSONObject(text)
                val rootSrc = obj.optString("source", defaultSource).ifBlank { defaultSource }
                val arr = obj.optJSONArray("events") ?: obj.optJSONArray("marks") ?: obj.optJSONArray("items")
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        if (!o.has("source") || o.optString("source").isBlank()) o.put("source", rootSrc)
                        CalendarMark.fromJson(o)?.let { out.add(it) }
                    }
                }
            }
        }
        return out
    }

    private fun parseIcs(text: String, defaultSource: String): List<CalendarMark> {
        val unfolded = text
            .replace("\r\n ", "")
            .replace("\r\n\t", "")
            .replace("\n ", "")
            .replace("\n\t", "")
            .replace("\r\n", "\n")
        val lines = unfolded.split("\n")
        var calName = defaultSource
        var inEvent = false
        var dtStart = ""
        var summary = ""
        var desc = ""
        var category = ""
        val out = mutableListOf<CalendarMark>()
        for (rawLine in lines) {
            val line = rawLine.trim()
            if (!inEvent && line.uppercase().startsWith("X-WR-CALNAME:")) {
                val n = line.substring("X-WR-CALNAME:".length).trim()
                if (n.isNotEmpty()) calName = n
                continue
            }
            if (line.equals("BEGIN:VEVENT", ignoreCase = true)) {
                inEvent = true; dtStart = ""; summary = ""; desc = ""; category = ""
                continue
            }
            if (line.equals("END:VEVENT", ignoreCase = true)) {
                makeMark(dtStart, summary, category, "", desc, calName)?.let { out.add(it) }
                inEvent = false
                continue
            }
            if (!inEvent) continue
            val colon = line.indexOf(':')
            if (colon <= 0) continue
            val k = line.substring(0, colon).uppercase()
            val v = line.substring(colon + 1).replace("\\n", " ").replace("\\,", ",").trim()
            when {
                k.startsWith("DTSTART") -> dtStart = v
                k.startsWith("SUMMARY") -> summary = v
                k.startsWith("DESCRIPTION") -> desc = v
                k.startsWith("CATEGORIES") -> category = v
            }
        }
        return out
    }

    private fun parseCsv(text: String, defaultSource: String): List<CalendarMark> {
        val lines = text.replace("\r\n", "\n").split("\n").map { it.trim() }.filter { it.isNotEmpty() }
        val out = mutableListOf<CalendarMark>()
        lines.forEachIndexed { idx, line ->
            val cols = splitCsvRow(line)
            if (cols.size < 2) return@forEachIndexed
            if (idx == 0 && (cols[0].lowercase().contains("date") || cols[0].contains("日期"))) return@forEachIndexed
            val date = cols[0]
            val title = cols[1]
            val kind = cols.getOrElse(2) { "" }
            val badge = cols.getOrElse(3) { "" }
            val note = cols.getOrElse(4) { "" }
            val src = cols.getOrElse(5) { "" }.ifBlank { defaultSource }
            makeMark(date, title, kind, badge, note, src)?.let { out.add(it) }
        }
        return out
    }

    private fun splitCsvRow(line: String): List<String> {
        val res = mutableListOf<String>()
        val cur = StringBuilder()
        var inQ = false
        for (ch in line) {
            when {
                ch == '"' -> inQ = !inQ
                (ch == ',' || ch == '\t') && !inQ -> { res.add(cur.toString().trim()); cur.clear() }
                else -> cur.append(ch)
            }
        }
        res.add(cur.toString().trim())
        return res
    }

    fun exportJson(marks: List<CalendarMark>, source: String? = null): String {
        val root = JSONObject().apply {
            put("format", "inkord-calendar-v1")
            put("source", source ?: marks.firstOrNull()?.source ?: "墨序行事历")
            put("exportedAt", InkFmt.todayString())
            put("events", JSONArray().apply {
                marks.forEach { m ->
                    put(JSONObject().apply {
                        put("date", m.date)
                        put("title", m.title)
                        put("kind", m.kind)
                        put("badge", m.effectiveBadge)
                        put("note", m.note)
                        put("source", m.source)
                    })
                }
            })
        }
        return root.toString(2)
    }
}
