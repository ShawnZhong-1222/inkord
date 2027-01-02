package com.zhshly01.inkord

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.zip.ZipInputStream
import kotlin.math.min
import kotlin.math.roundToInt

// MARK: - Office XML Offline Extractor (Zero Dependency via java.util.zip)

object AndroidOfficeExtractor {
    fun extractFromStream(input: InputStream, ext: String, maxChars: Int = 18000): String {
        val low = ext.lowercase(Locale.US)
        if (low in setOf("md", "markdown", "txt", "csv", "json", "ics", "yaml", "yml", "log", "xml", "html")) {
            return input.bufferedReader(Charsets.UTF_8).use { it.readText() }.take(maxChars)
        }
        if (low !in setOf("docx", "xlsx", "pptx", "zip")) return ""
        val entries = linkedMapOf<String, String>()
        val listing = mutableListOf<String>()
        runCatching {
            ZipInputStream(input).use { zis ->
                while (true) {
                    val entry = zis.nextEntry ?: break
                    val name = entry.name
                    listing.add(name)
                    if (!entry.isDirectory && (name == "word/document.xml" || name == "xl/sharedStrings.xml" ||
                            (name.startsWith("xl/worksheets/sheet") && name.endsWith(".xml")) ||
                            (name.startsWith("ppt/slides/slide") && name.endsWith(".xml")))) {
                        entries[name] = zis.readBytes().toString(Charsets.UTF_8)
                    }
                    zis.closeEntry()
                }
            }
        }
        return when (low) {
            "docx" -> extractDocx(entries["word/document.xml"] ?: "").take(maxChars)
            "xlsx" -> extractXlsx(entries).take(maxChars)
            "pptx" -> extractPptx(entries).take(maxChars)
            "zip" -> "压缩包文件目录（共 ${listing.size} 项）：\n" + listing.take(80).joinToString("\n") { "- $it" }
            else -> ""
        }
    }

    private fun decodeXml(s: String): String = s
        .replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
        .replace("&quot;", "\"").replace("&apos;", "'").replace("&#39;", "'")

    private fun extractDocx(xml: String): String {
        if (xml.isBlank()) return ""
        val cleaned = xml.replace("\r", "").replace("\n", "")
        val out = mutableListOf<String>()
        val tokenRx = Regex("""<w:tbl\b[\s\S]*?</w:tbl>|<w:p\b[\s\S]*?</w:p>""")
        val tRx = Regex("""<w:t(?:\s[^>]*)?>([\s\S]*?)</w:t>""")
        for (m in tokenRx.findAll(cleaned)) {
            val chunk = m.value
            if (chunk.startsWith("<w:tbl")) {
                val rows = Regex("""<w:tr\b[\s\S]*?</w:tr>""").findAll(chunk).map { rm ->
                    Regex("""<w:tc\b[\s\S]*?</w:tc>""").findAll(rm.value).map { cm ->
                        tRx.findAll(cm.value).joinToString("") { decodeXml(it.groupValues[1]) }.replace("|", "｜").trim()
                    }.toList()
                }.filter { it.isNotEmpty() }.toList()
                if (rows.isNotEmpty()) out.add(formatMdTable(rows))
            } else {
                val line = tRx.findAll(chunk).joinToString("") { decodeXml(it.groupValues[1]) }.trim()
                if (line.isNotEmpty()) out.add(line)
            }
        }
        return out.joinToString("\n\n")
    }

    private fun extractXlsx(entries: Map<String, String>): String {
        val shared = mutableListOf<String>()
        entries["xl/sharedStrings.xml"]?.let { ss ->
            val tRx = Regex("""<t(?:\s[^>]*)?>([\s\S]*?)</t>""")
            Regex("""<si\b[\s\S]*?</si>""").findAll(ss).forEach { m ->
                shared.add(tRx.findAll(m.value).joinToString("") { decodeXml(it.groupValues[1]) })
            }
        }
        val sheets = entries.keys.filter { it.startsWith("xl/worksheets/sheet") }.sorted()
        val blocks = mutableListOf<String>()
        val rowRx = Regex("""<row\b[\s\S]*?</row>""")
        val cellRx = Regex("""<c\b([^>]*)>([\s\S]*?)</c>""")
        val vRx = Regex("""<v>([\s\S]*?)</v>""")
        val tRx = Regex("""<t(?:\s[^>]*)?>([\s\S]*?)</t>""")
        sheets.take(6).forEachIndexed { sIdx, key ->
            val xml = entries[key] ?: return@forEachIndexed
            val rows = mutableListOf<List<String>>()
            rowRx.findAll(xml).take(100).forEach { rm ->
                val cols = cellRx.findAll(rm.value).map { cm ->
                    val attrs = cm.groupValues[1]
                    val body = cm.groupValues[2]
                    val v = when {
                        attrs.contains("t=\"s\"") -> vRx.find(body)?.groupValues?.get(1)?.toIntOrNull()?.let { shared.getOrNull(it) } ?: ""
                        attrs.contains("t=\"inlineStr\"") -> tRx.findAll(body).joinToString("") { decodeXml(it.groupValues[1]) }
                        else -> vRx.find(body)?.groupValues?.get(1)?.let { decodeXml(it) } ?: ""
                    }
                    v.replace("|", "｜").trim()
                }.toList()
                if (cols.any { it.isNotEmpty() }) rows.add(cols)
            }
            if (rows.isNotEmpty()) blocks.add("### 工作表 ${sIdx + 1}\n" + formatMdTable(rows))
        }
        return blocks.joinToString("\n\n")
    }

    private fun extractPptx(entries: Map<String, String>): String {
        val slides = entries.keys.filter { it.startsWith("ppt/slides/slide") }.sorted()
        val tRx = Regex("""<a:t>([\s\S]*?)</a:t>""")
        return slides.take(60).mapIndexedNotNull { idx, key ->
            val xml = entries[key] ?: return@mapIndexedNotNull null
            val lines = Regex("""<a:p\b[\s\S]*?</a:p>""").findAll(xml).map { pm ->
                tRx.findAll(pm.value).joinToString("") { decodeXml(it.groupValues[1]) }.trim()
            }.filter { it.isNotEmpty() }.toList()
            if (lines.isEmpty()) null else "=== 第 ${idx + 1} 页幻灯片 ===\n" + lines.joinToString("\n")
        }.joinToString("\n\n")
    }

    private fun formatMdTable(rows: List<List<String>>): String {
        val cols = rows.maxOfOrNull { it.size } ?: return ""
        fun pad(r: List<String>) = if (r.size >= cols) r.take(cols) else r + List(cols - r.size) { "" }
        val lines = mutableListOf<String>()
        lines.add("| " + pad(rows.first()).joinToString(" | ") + " |")
        lines.add("|" + List(cols) { "---" }.joinToString("|") + "|")
        rows.drop(1).forEach { lines.add("| " + pad(it).joinToString(" | ") + " |") }
        return lines.joinToString("\n")
    }
}
