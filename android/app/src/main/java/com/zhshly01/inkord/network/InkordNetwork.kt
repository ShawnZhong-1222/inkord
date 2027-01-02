package com.zhshly01.inkord

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest

// MARK: - HTTP Helper

object InkordNetwork {
    data class HttpResult(val code: Int, val body: String) {
        fun json(): JSONObject? = runCatching { JSONObject(body) }.getOrNull()
    }

    suspend fun request(
        urlStr: String,
        method: String = "GET",
        headers: Map<String, String> = emptyMap(),
        bodyJson: String? = null,
        timeoutMs: Int = 25000
    ): HttpResult = withContext(Dispatchers.IO) {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = timeoutMs
            readTimeout = timeoutMs
            doInput = true
            headers.forEach { (k, v) -> setRequestProperty(k, v) }
            if (bodyJson != null) {
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                doOutput = true
            }
        }
        try {
            if (bodyJson != null) {
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(bodyJson) }
            }
            val code = conn.responseCode
            val stream = if (code in 200..399) conn.inputStream else conn.errorStream
            val text = if (stream != null) BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() } else ""
            HttpResult(code, text)
        } finally {
            conn.disconnect()
        }
    }
}
