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
        repo.showPixelStudio = false
        when {
            path.startsWith("/menu") -> repo.selectedTab = InkTab.KITCHEN
            path.startsWith("/wiki/chat") -> repo.selectedTab = InkTab.AI
            path.contains("#calendar") -> { repo.todaySubTab = 2; repo.selectedTab = InkTab.TODAY }
            path.contains("#reminders") -> { repo.todaySubTab = 1; repo.selectedTab = InkTab.TODAY }
            path.startsWith("/wiki/today") -> { repo.todaySubTab = 0; repo.selectedTab = InkTab.TODAY }
            path.contains("#sync") -> repo.showAccountCenter = true
            path.startsWith("/wiki/personal") || path.startsWith("/wiki/life") -> repo.selectedTab = InkTab.LEDGER
            path.startsWith("/wiki") -> repo.selectedTab = InkTab.WIKI
        }
    }
}
