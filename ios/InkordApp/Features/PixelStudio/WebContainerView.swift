import EventKit
import SwiftUI
import UIKit
import WebKit
import WidgetKit

struct InkordRootView: View {
    @ObservedObject var router: InkordRouter
    @State private var isLoading = false
    @State private var loadError: String?

    var body: some View {
        ZStack(alignment: .top) {
            Color("LaunchBg")
                .ignoresSafeArea()

            WebContainerView(
                router: router,
                isLoading: $isLoading,
                loadError: $loadError
            )

            if isLoading {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(.primary)
                    .frame(height: 2)
                    .padding(.top, 1)
            }

            if let message = loadError {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("暂时无法连接墨序")
                        .font(.headline)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重新加载") {
                        loadError = nil
                        router.reloadCurrent()
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(InkPrimaryButtonStyle())
                }
                .padding(24)
                .frame(maxWidth: 300)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct WebContainerView: UIViewRepresentable {
    @ObservedObject var router: InkordRouter
    @Binding var isLoading: Bool
    @Binding var loadError: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.userContentController.add(context.coordinator, name: "inkordReminders")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = Self.adaptiveSurfaceColor
        webView.scrollView.backgroundColor = Self.adaptiveSurfaceColor
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        let refresh = UIRefreshControl()
        refresh.addTarget(
            context.coordinator,
            action: #selector(Coordinator.handlePullToRefresh(_:)),
            for: .valueChanged
        )
        webView.scrollView.refreshControl = refresh

        context.coordinator.webView = webView
        context.coordinator.lastNavigationNonce = router.navigationNonce
        context.coordinator.lastSyncNonce = router.syncNonce
        webView.load(URLRequest(url: router.targetURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastNavigationNonce != router.navigationNonce {
            context.coordinator.lastNavigationNonce = router.navigationNonce
            webView.load(URLRequest(url: router.targetURL))
        }

        if context.coordinator.lastSyncNonce != router.syncNonce {
            context.coordinator.lastSyncNonce = router.syncNonce
            context.coordinator.syncWidgetSummary(force: false)
        }
    }

    private static var adaptiveSurfaceColor: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.09, green: 0.09, blue: 0.09, alpha: 1.0)
            }
            return UIColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1.0)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: WebContainerView
        weak var webView: WKWebView?
        var lastNavigationNonce: UUID?
        var lastSyncNonce: UUID?
        private var lastSyncAt: Date = .distantPast
        private var isSyncing = false
        private let eventStore = EKEventStore()

        init(parent: WebContainerView) {
            self.parent = parent
        }

        @objc func handlePullToRefresh(_ sender: UIRefreshControl) {
            guard let webView else {
                sender.endRefreshing()
                return
            }
            if webView.url != nil {
                webView.reload()
            } else {
                webView.load(URLRequest(url: parent.router.targetURL))
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                self.parent.isLoading = true
                self.parent.loadError = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.scrollView.refreshControl?.endRefreshing()
            Task { @MainActor in
                self.parent.isLoading = false
                self.parent.loadError = nil
            }
            syncWidgetSummary(force: true)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleError(error, in: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleError(error, in: webView)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "about" || scheme == "blob" || scheme == "data" {
                decisionHandler(.allow)
                return
            }
            if scheme == "inkord" {
                if let resolved = InkordRoute.resolveDeepLink(url) {
                    webView.load(URLRequest(url: resolved))
                }
                decisionHandler(.cancel)
                return
            }
            if let host = url.host?.lowercased(), InkordConfig.allowedHosts.contains(host) {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated, scheme == "http" || scheme == "https" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                if let host = url.host?.lowercased(), InkordConfig.allowedHosts.contains(host) {
                    webView.load(navigationAction.request)
                } else {
                    UIApplication.shared.open(url)
                }
            }
            return nil
        }

        private func handleError(_ error: Error, in webView: WKWebView) {
            webView.scrollView.refreshControl?.endRefreshing()
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                return
            }
            Task { @MainActor in
                self.parent.isLoading = false
                self.parent.loadError = error.localizedDescription
            }
        }

        /// Fetches the sanitized owner-only widget summary inside the authenticated WKWebView
        /// context so HttpOnly session cookies never leave WebKit.
        func syncWidgetSummary(force: Bool) {
            guard let webView,
                  let host = webView.url?.host?.lowercased(),
                  InkordConfig.allowedHosts.contains(host) else {
                return
            }
            if isSyncing { return }
            if !force && Date().timeIntervalSince(lastSyncAt) < 4.0 { return }

            isSyncing = true
            lastSyncAt = Date()

            let script = """
            const res = await fetch('/wiki/widget-summary', {
              method: 'GET',
              credentials: 'same-origin',
              cache: 'no-store',
              headers: { 'X-Ink-Widget': '1' }
            });
            if (!res.ok) return null;
            return await res.text();
            """

            webView.callAsyncJavaScript(
                script,
                arguments: [:],
                in: nil,
                in: .page
            ) { [weak self] result in
                defer { self?.isSyncing = false }
                guard case .success(let value) = result,
                      let jsonString = value as? String,
                      let data = jsonString.data(using: .utf8) else {
                    return
                }
                if InkordStore.save(jsonData: data) {
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }

        // MARK: - Native iOS Reminders (EventKit) Bridge

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "inkordReminders",
                  let host = message.frameInfo.request.url?.host?.lowercased(),
                  InkordConfig.allowedHosts.contains(host),
                  let body = message.body as? [String: Any],
                  let action = body["action"] as? String else {
                return
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                switch action {
                case "sync":
                    await self.syncSystemReminders()
                case "toggle":
                    if let iosId = body["iosId"] as? String, let done = body["done"] as? Bool {
                        await self.toggleSystemReminder(iosId: iosId, done: done)
                    }
                case "create":
                    if let title = body["title"] as? String {
                        let listName = body["listName"] as? String ?? ""
                        let dueDate = body["dueDate"] as? String ?? ""
                        await self.createSystemReminder(title: title, listName: listName, dueDate: dueDate)
                    }
                default:
                    break
                }
            }
        }

        @MainActor
        private func ensureRemindersAccess() async -> Bool {
            do {
                return try await eventStore.requestFullAccessToReminders()
            } catch {
                return false
            }
        }

        @MainActor
        private func syncSystemReminders() async {
            guard await ensureRemindersAccess() else {
                deliverRemindersPayload(["error": "未授予系统提醒事项权限，请前往 iPhone 设置 → 墨序 开启提醒事项访问。"])
                return
            }
            let predicate = eventStore.predicateForReminders(in: nil)
            let fetched: [EKReminder] = await withCheckedContinuation { cont in
                eventStore.fetchReminders(matching: predicate) { list in
                    cont.resume(returning: list ?? [])
                }
            }
            let cutoff = Date().addingTimeInterval(-30 * 86400)
            let fmt = DateFormatter()
            fmt.calendar = Calendar(identifier: .gregorian)
            fmt.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
            fmt.dateFormat = "yyyy-MM-dd"

            var items: [[String: Any]] = []
            for r in fetched {
                if r.isCompleted, let doneAt = r.completionDate, doneAt < cutoff {
                    continue
                }
                var dueStr = ""
                if let comps = r.dueDateComponents, let dt = Calendar.current.date(from: comps) {
                    dueStr = fmt.string(from: dt)
                }
                items.append([
                    "iosId": r.calendarItemIdentifier,
                    "listName": r.calendar?.title ?? "提醒事项",
                    "title": r.title ?? "",
                    "notes": r.notes ?? "",
                    "dueDate": dueStr,
                    "priority": r.priority,
                    "done": r.isCompleted,
                    "doneAt": Int((r.completionDate?.timeIntervalSince1970 ?? 0) * 1000)
                ])
                if items.count >= 250 { break }
            }
            deliverRemindersPayload(["items": items])
        }

        @MainActor
        private func toggleSystemReminder(iosId: String, done: Bool) async {
            guard await ensureRemindersAccess(),
                  let reminder = eventStore.calendarItem(withIdentifier: iosId) as? EKReminder else {
                return
            }
            reminder.isCompleted = done
            reminder.completionDate = done ? Date() : nil
            try? eventStore.save(reminder, commit: true)
        }

        @MainActor
        private func createSystemReminder(title: String, listName: String, dueDate: String) async {
            guard await ensureRemindersAccess() else { return }
            let rem = EKReminder(eventStore: eventStore)
            rem.title = title
            if !listName.isEmpty,
               let cal = eventStore.calendars(for: .reminder).first(where: { $0.title == listName }) {
                rem.calendar = cal
            } else {
                rem.calendar = eventStore.defaultCalendarForNewReminders()
            }
            if dueDate.count == 10 {
                let parts = dueDate.split(separator: "-").compactMap { Int($0) }
                if parts.count == 3 {
                    rem.dueDateComponents = DateComponents(year: parts[0], month: parts[1], day: parts[2])
                }
            }
            try? eventStore.save(rem, commit: true)
        }

        @MainActor
        private func deliverRemindersPayload(_ dict: [String: Any]) {
            guard let webView,
                  let data = try? JSONSerialization.data(withJSONObject: dict),
                  let json = String(data: data, encoding: .utf8) else {
                return
            }
            webView.evaluateJavaScript("window.__inkordIosReminders && window.__inkordIosReminders(\(json));")
        }
    }
}
