package com.zhshly01.inkord

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private lateinit var repo: InkordRepository
    private var hasResumed = false

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        repo = InkordRepository(applicationContext)
        handleDeepLink(intent?.data)

        setContent {
            InkordAppRoot(repo = repo)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleDeepLink(intent.data)
    }

    override fun onResume() {
        super.onResume()
        repo.refreshHomeWidget()
        if (!hasResumed) { hasResumed = true; return }
        if (repo.isLoggedIn) {
            lifecycleScope.launch { InkordHubApi.checkAppUpdate(repo, silent = true) }
            if (repo.activeFamily != null) {
                lifecycleScope.launch { InkordHubApi.syncFamilyAll(repo) }
            }
            InkordHubApi.startRealtime(lifecycleScope, repo)
        }
    }

    override fun onStop() {
        super.onStop()
        InkordHubApi.stopRealtime(repo)
    }

    private fun handleDeepLink(uri: Uri?) {
        if (uri == null || !uri.scheme.equals("inkord", ignoreCase = true)) return
        val path = uri.getQueryParameter("path")?.trim() ?: return
        val target = path.substringBefore('#')
        val fragment = path.substringAfter('#', "")
        when {
            target.startsWith("/menu") -> repo.openStudioPanel(InkTab.KITCHEN, fragment.takeIf { it.isNotBlank() })
            target.startsWith("/wiki/chat") || target == "/" -> repo.openStudioPanel(InkTab.AI)
            target.startsWith("/wiki/personal") || target.startsWith("/wiki/life") -> when (fragment) {
                "sync" -> repo.showAccountCenter = true
                "reminders" -> repo.openStudioPanel(InkTab.TODAY, "reminders")
                "ledger-add" -> repo.openStudioPanel(InkTab.LEDGER, "add")
                "stats", "assets" -> repo.openStudioPanel(InkTab.LEDGER, fragment)
                else -> repo.openStudioPanel(InkTab.LEDGER, "list")
            }
            target.startsWith("/wiki/today") || target.startsWith("/wiki/planner") -> repo.openStudioPanel(
                InkTab.TODAY, when (fragment) {
                    "calendar", "reminders" -> fragment
                    "reminder-add" -> "add"
                    else -> "overview"
                }
            )
            target.startsWith("/wiki") -> repo.openStudioPanel(InkTab.WIKI, if (fragment == "new") "new" else null)
        }
    }
}
