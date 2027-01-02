import Combine
import Foundation
import Security
import SwiftUI

// MARK: - Keychain v5 Token Store

enum KeychainHubTokenStore {
    private static let service = "com.zhshly01.inkord.hub.v5"
    private static let account = "bearer"

    static func save(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var attrs = query
        attrs[kSecValueData as String] = Data(trimmed.utf8)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else {
            return nil
        }
        return str
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Hub v5 Data Models

struct HubUser: Codable, Equatable, Identifiable {
    let id: String
    let username: String
    var displayName: String
    var email: String
    let role: String // "owner" | "member"
    let createdAt: Int64?

    var isOwner: Bool { role == "owner" }
    var avatarInitial: String {
        let s = displayName.isEmpty ? username : displayName
        return String(s.prefix(1)).uppercased()
    }
}

struct HubDirectReminder: Codable, Equatable, Identifiable {
    let id: String
    let senderId: String
    let recipientId: String
    let senderName: String
    let recipientName: String
    let title: String
    let note: String
    let dueDate: String
    let dueTime: String
    let createdAt: Int64
    let completedAt: Int64?
    let done: Bool
}
enum HubDirectReminderURL {
    static func paged(_ base: URL, offset: Int) -> URL? {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "limit", value: "100"), URLQueryItem(name: "offset", value: String(max(0, offset)))]
        return components?.url
    }
}
struct HubDirectReminderDraft: Identifiable, Equatable {
    let id = UUID()
    var recipient: String = ""
    var title: String = ""
    var note: String = ""
    var dueDate: String = ""
    var dueTime: String = ""
}
private struct HubDirectReminderResponse: Codable {
    let ok: Bool?
    let items: [HubDirectReminder]?
    let hasMore: Bool?
    let reminder: HubDirectReminder?
    let error: String?
}

struct HubFamilyMember: Codable, Equatable, Identifiable {
    var id: String { userId }
    let userId: String
    let username: String
    let displayName: String
    let role: String
    let joinedAt: Int64?
}

struct HubSharedBookSummary: Codable, Equatable, Identifiable {
    let id: String
    let ownerId: String
    let name: String
    let icon: String
    let budgetCents: Int
    let version: Int
    let updatedAt: Int64
}

struct HubFamily: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let ownerId: String
    let myRole: String
    let joinCode: String
    let joinEnabled: Bool
    let members: [HubFamilyMember]
    let sharedBooks: [HubSharedBookSummary]
    let kitchenVersion: Int?
    let kitchenUpdatedAt: Int64?

    var isOwner: Bool { myRole == "owner" }
}

struct HubCapabilities: Codable {
    let ok: Bool?
    let version: String?
    let emailCodeEnabled: Bool?
    let inviteCodeEnabled: Bool?
    let hasAnyUser: Bool?
}

struct HubOwnerInfo: Codable, Equatable {
    let smtpConfigured: Bool
    let activeInviteCount: Int
}

struct HubInviteItem: Codable, Identifiable, Equatable {
    var id: String { code }
    let code: String
    let note: String
    let maxUses: Int
    let uses: Int
    let expiresAt: Int64?
    let active: Bool
}

struct HubSmtpConfigView: Codable, Equatable {
    var configured: Bool = false
    var host: String = ""
    var port: Int = 465
    var secure: Bool = true
    var user: String = ""
    var from: String = ""
}

private struct HubAuthResponse: Codable {
    let ok: Bool?
    let token: String?
    let user: HubUser?
    let error: String?
    let message: String?
}

private struct HubMeResponse: Codable {
    let ok: Bool?
    let version: String?
    let user: HubUser?
    let families: [HubFamily]?
    let ownerInfo: HubOwnerInfo?
    let error: String?
}

private struct HubFamilyActionResponse: Codable {
    let ok: Bool?
    let familyId: String?
    let joinCode: String?
    let families: [HubFamily]?
    let error: String?
}

private struct HubSharedBookFull: Codable {
    let id: String
    let familyId: String?
    let ownerId: String?
    let name: String
    let icon: String
    let budgetCents: Int
    let entries: [PCLedgerEntry]
    let deletedIds: [String]?
    let version: Int
    let updatedAt: Int64
}

private struct HubFamilyBooksListResponse: Codable {
    let ok: Bool?
    let books: [HubSharedBookFull]?
    let error: String?
}

private struct HubFamilyBookSyncResponse: Codable {
    let ok: Bool?
    let book: HubSharedBookFull?
    let error: String?
}

private struct HubFamilyKitchenResponse: Codable {
    let ok: Bool?
    let version: Int?
    let recipeAuthority: String?
    let canWriteRecipes: Bool?
    let dishes: [LocalKitchenDish]?
    let orders: [LocalKitchenOrder]?
    let wishes: [LocalKitchenWish]?
    let deletedDishIds: [String]?
    let deletedOrderIds: [String]?
    let deletedWishIds: [String]?
    let error: String?
}

private struct HubInvitesResponse: Codable {
    let ok: Bool?
    let invites: [HubInviteItem]?
    let code: String?
    let error: String?
}

private struct HubSmtpResponse: Codable {
    let ok: Bool?
    let configured: Bool?
    let host: String?
    let port: Int?
    let secure: Bool?
    let user: String?
    let from: String?
    let error: String?
}

private struct HubPersonalVaultBlob: Codable {
    let snapshot: PCSnapshot
    let plannerDay: [PlannerRow]
    var memories: [AgentMemoryItem]? = nil
}

private struct HubSyncPullResponse: Codable {
    struct BlobWrap<T: Codable>: Codable {
        let version: Int?
        let updatedAt: Int64?
        let payload: T?
    }
    struct Blobs: Codable {
        let vault: BlobWrap<HubPersonalVaultBlob>?
        let kitchen: BlobWrap<LocalKitchenPayload>?
    }
    let ok: Bool?
    let blobs: Blobs?
    let error: String?
}

// MARK: - Inkord Hub v5 Connection & Family Sync Manager

struct HubFamilyAIConfig: Codable, Equatable {
    var enabled: Bool
    var provider: String
    var baseUrl: String
    var apiKey: String
    var model: String
    var maskedKey: String
    var updatedBy: String
    var updatedAt: Int64
}

struct HubFamilyAIConfigResponse: Codable {
    let ok: Bool?
    let familyId: String?
    let config: HubFamilyAIConfig?
    let error: String?
}

struct HubMCPTokenResponse: Codable {
    let ok: Bool?
    let configured: Bool?
    let token: String?
    let prefix: String?
    let createdAt: Int64?
    let endpoint: String?
    let error: String?
}

struct HubAppReleasePlatform: Codable, Equatable {
    let version: String
    let build: Int
    let filename: String
    let size: Int64
    let sha256: String?
    let minOSVersion: String?
    let bundleId: String?
    let notes: String?
    let date: String?
    let downloadUrl: String
    let sourceUrl: String?
    let baristoreIpaUrl: String?
    let baristoreMiniIpaUrl: String?
    let baristoreSourceUrl: String?
    let sidestoreAddUrl: String?

    var formattedSizeMB: String {
        String(format: "%.2f MB", Double(size) / (1024.0 * 1024.0))
    }
}

struct HubReleasesLatestResponse: Codable {
    let ok: Bool?
    let updatedAt: Int64?
    let ios: HubAppReleasePlatform?
    let android: HubAppReleasePlatform?
    let error: String?
}

@MainActor
final class InkordHubManager: ObservableObject {
    @Published var serverURLString: String {
        didSet { UserDefaults.standard.set(serverURLString, forKey: "inkord.v5.hubURL") }
    }
    @Published var currentUser: HubUser? = nil
    @Published var showFamilyReminderCenter = false
    @Published var familyReminderDraft: HubDirectReminderDraft?
    @Published private(set) var directFamilyReminderRows: [HubDirectReminder] = []
    @Published private(set) var directFamilyReminderContext = ""
    @Published private(set) var directFamilyReminderHasMore = false
    @Published private(set) var directFamilyReminderError = ""
    private var directReminderLoadGeneration = 0
    var visibleDirectFamilyReminders: [HubDirectReminder] {
        let key = (currentUser?.id ?? "") + ":" + (activeFamily?.id ?? "")
        return isLoggedIn && activeFamily != nil && directFamilyReminderContext == key ? directFamilyReminderRows : []
    }
    @Published var families: [HubFamily] = []
    @Published var activeFamilyId: String {
        didSet { UserDefaults.standard.set(activeFamilyId, forKey: "inkord.v5.activeFamilyId") }
    }
    @Published var sharedBookIds: Set<String> {
        didSet { UserDefaults.standard.set(Array(sharedBookIds), forKey: "inkord.v5.sharedBookIds") }
    }
    var deletedSharedEntryIds: [String] = []
    @Published var familyKitchenSyncEnabled: Bool {
        didSet { UserDefaults.standard.set(familyKitchenSyncEnabled, forKey: "inkord.v5.familyKitchenSync") }
    }
    @Published var ownerInfo: HubOwnerInfo? = nil
    @Published var capabilities: HubCapabilities? = nil
    @Published var invites: [HubInviteItem] = []
    @Published var smtpConfig: HubSmtpConfigView = HubSmtpConfigView()
    @Published var familyAIConfig: HubFamilyAIConfig? = nil
    @Published var mcpTokenConfigured: Bool = false
    @Published var mcpTokenPrefix: String = ""
    @Published var latestIOSRelease: HubAppReleasePlatform? = nil
    @Published var showUpdatePrompt: Bool = false
    @Published var skippedUpdateBuild: Int {
        didSet { UserDefaults.standard.set(skippedUpdateBuild, forKey: "inkord.v5.skippedUpdateBuild") }
    }
    @Published var isCheckingUpdate: Bool = false
    @Published var updateStatusMessage: String = ""
    private var promptedUpdateBuildInSession: Int = 0

    @Published var isBusy: Bool = false
    @Published var isSyncing: Bool = false
    @Published var isRealtimeConnected: Bool = false
    @Published var lastSyncAt: Date? = nil
    @Published var statusError: String? = nil

    // Scheduled automatic personal cloud backup
    @Published var autoCloudSyncEnabled: Bool {
        didSet { UserDefaults.standard.set(autoCloudSyncEnabled, forKey: "inkord.v5.autoSyncEnabled") }
    }
    /// "daily" = 每天定时 HH:mm | "interval" = 每隔 N 小时
    @Published var autoCloudSyncMode: String {
        didSet { UserDefaults.standard.set(autoCloudSyncMode, forKey: "inkord.v5.autoSyncMode") }
    }
    @Published var autoCloudSyncHour: Int {
        didSet { UserDefaults.standard.set(autoCloudSyncHour, forKey: "inkord.v5.autoSyncHour") }
    }
    @Published var autoCloudSyncMinute: Int {
        didSet { UserDefaults.standard.set(autoCloudSyncMinute, forKey: "inkord.v5.autoSyncMinute") }
    }
    @Published var autoCloudSyncIntervalHours: Int {
        didSet { UserDefaults.standard.set(autoCloudSyncIntervalHours, forKey: "inkord.v5.autoSyncIntervalHours") }
    }
    @Published var lastAutoSyncAt: Date? {
        didSet {
            if let d = lastAutoSyncAt {
                UserDefaults.standard.set(d.timeIntervalSince1970, forKey: "inkord.v5.lastAutoSyncAt")
            } else {
                UserDefaults.standard.removeObject(forKey: "inkord.v5.lastAutoSyncAt")
            }
        }
    }

    private let session: URLSession
    private let sseSession: URLSession
    private var sseTask: Task<Void, Never>? = nil
    private var autoSyncTask: Task<Void, Never>? = nil

    var isLoggedIn: Bool {
        currentUser != nil && KeychainHubTokenStore.load() != nil
    }

    nonisolated static var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "5.7.0"
    }

    nonisolated static var currentBuildNumber: Int {
        Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "570") ?? 570
    }

    var hasAvailableIOSUpdate: Bool {
        (latestIOSRelease?.build ?? 0) > Self.currentBuildNumber
    }

    nonisolated static func shouldAutoPromptUpdate(remoteBuild: Int, currentBuild: Int, skippedBuild: Int, promptedInSession: Int) -> Bool {
        remoteBuild > currentBuild && remoteBuild != skippedBuild && remoteBuild != promptedInSession
    }

    func skipUpdateBuild(_ build: Int) {
        skippedUpdateBuild = build
        showUpdatePrompt = false
    }

    var activeFamily: HubFamily? {
        if let match = families.first(where: { $0.id == activeFamilyId }) {
            return match
        }
        return families.first
    }

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg)

        let sseCfg = URLSessionConfiguration.default
        sseCfg.timeoutIntervalForRequest = 65
        sseCfg.timeoutIntervalForResource = 60 * 60 * 6
        sseCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.sseSession = URLSession(configuration: sseCfg)

        self.serverURLString = UserDefaults.standard.string(forKey: "inkord.v5.hubURL") ?? InkordConfig.baseURL.absoluteString
        self.activeFamilyId = UserDefaults.standard.string(forKey: "inkord.v5.activeFamilyId") ?? ""
        self.sharedBookIds = Set(UserDefaults.standard.stringArray(forKey: "inkord.v5.sharedBookIds") ?? [])
        self.familyKitchenSyncEnabled = UserDefaults.standard.object(forKey: "inkord.v5.familyKitchenSync") as? Bool ?? true
        self.autoCloudSyncEnabled = UserDefaults.standard.object(forKey: "inkord.v5.autoSyncEnabled") as? Bool ?? false
        self.autoCloudSyncMode = UserDefaults.standard.string(forKey: "inkord.v5.autoSyncMode") ?? "daily"
        self.autoCloudSyncHour = UserDefaults.standard.object(forKey: "inkord.v5.autoSyncHour") as? Int ?? 22
        self.autoCloudSyncMinute = UserDefaults.standard.object(forKey: "inkord.v5.autoSyncMinute") as? Int ?? 0
        self.autoCloudSyncIntervalHours = max(1, UserDefaults.standard.object(forKey: "inkord.v5.autoSyncIntervalHours") as? Int ?? 12)
        self.skippedUpdateBuild = UserDefaults.standard.integer(forKey: "inkord.v5.skippedUpdateBuild")
        let lastAutoTs = UserDefaults.standard.double(forKey: "inkord.v5.lastAutoSyncAt")
        self.lastAutoSyncAt = lastAutoTs > 0 ? Date(timeIntervalSince1970: lastAutoTs) : nil

        if let rawUser = UserDefaults.standard.data(forKey: "inkord.v5.cachedUser"),
           let u = try? JSONDecoder().decode(HubUser.self, from: rawUser),
           KeychainHubTokenStore.load() != nil {
            self.currentUser = u
        }
        if let rawFam = UserDefaults.standard.data(forKey: "inkord.v5.cachedFamilies"),
           let f = try? JSONDecoder().decode([HubFamily].self, from: rawFam) {
            self.families = f
        }
    }

    private func persistCache() {
        if let u = currentUser, let d = try? JSONEncoder().encode(u) {
            UserDefaults.standard.set(d, forKey: "inkord.v5.cachedUser")
        } else {
            UserDefaults.standard.removeObject(forKey: "inkord.v5.cachedUser")
        }
        if let d = try? JSONEncoder().encode(families) {
            UserDefaults.standard.set(d, forKey: "inkord.v5.cachedFamilies")
        }
    }

    private func baseURL() -> URL {
        let trimmed = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = URL(string: trimmed), let s = u.scheme?.lowercased(), s == "https" || s == "http" {
            return u
        }
        return InkordConfig.baseURL
    }

    private func makeRequest(path: String, method: String = "GET", body: Data? = nil, requireAuth: Bool = true) throws -> URLRequest {
        let cleanPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let url = baseURL().appendingPathComponent(cleanPath)
        var req = URLRequest(url: url)
        req.httpMethod = method
        if requireAuth {
            guard let tok = KeychainHubTokenStore.load() else {
                throw NSError(domain: "InkordHub", code: 401, userInfo: [NSLocalizedDescriptionKey: "请先登录墨序账号"])
            }
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return req
    }

    // MARK: - Auth Flows

    func fetchCapabilities() async {
        do {
            let req = try makeRequest(path: "/api/v5/auth/capabilities", requireAuth: false)
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let cap = try? JSONDecoder().decode(HubCapabilities.self, from: data) {
                self.capabilities = cap
            }
        } catch {}
    }

    func resetPassword(username: String, email: String, newPassword: String) async -> (ok: Bool, message: String) {
        isBusy = true
        statusError = nil
        defer { isBusy = false }
        do {
            let payload: [String: Any] = [
                "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
                "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                "newPassword": newPassword
            ]
            let body = try JSONSerialization.data(withJSONObject: payload)
            let req = try makeRequest(path: "/api/v5/auth/reset-password", method: "POST", body: body, requireAuth: false)
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubAuthResponse.self, from: data)
            if code == 200 && decoded?.ok == true {
                return (true, decoded?.message ?? "密码已重置，请用新密码登录")
            }
            let msg = decoded?.error ?? "重置失败（HTTP \(code)）"
            statusError = msg
            return (false, msg)
        } catch {
            let msg = "无法连接服务器：\(error.localizedDescription)"
            statusError = msg
            return (false, msg)
        }
    }

    func register(
        username: String,
        password: String,
        displayName: String,
        email: String,
        inviteCode: String
    ) async -> Bool {
        isBusy = true
        statusError = nil
        defer { isBusy = false }
        do {
            let payload: [String: Any] = [
                "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password,
                "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                "inviteCode": inviteCode.trimmingCharacters(in: .whitespacesAndNewlines),
                "deviceName": UIDevice.current.name
            ]
            let body = try JSONSerialization.data(withJSONObject: payload)
            let req = try makeRequest(path: "/api/v5/auth/register", method: "POST", body: body, requireAuth: false)
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubAuthResponse.self, from: data)
            if code == 200, let tok = decoded?.token, let u = decoded?.user {
                KeychainHubTokenStore.save(tok)
                self.currentUser = u
                persistCache()
                await refreshMe()
                return true
            }
            statusError = decoded?.error ?? "注册失败（HTTP \(code)）"
            return false
        } catch {
            statusError = "无法连接服务器：\(error.localizedDescription)"
            return false
        }
    }

    func login(identifier: String, password: String) async -> Bool {
        isBusy = true
        statusError = nil
        defer { isBusy = false }
        do {
            let payload: [String: Any] = [
                "username": identifier.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password,
                "deviceName": UIDevice.current.name
            ]
            let body = try JSONSerialization.data(withJSONObject: payload)
            let req = try makeRequest(path: "/api/v5/auth/login", method: "POST", body: body, requireAuth: false)
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubAuthResponse.self, from: data)
            if code == 200, let tok = decoded?.token, let u = decoded?.user {
                KeychainHubTokenStore.save(tok)
                self.currentUser = u
                persistCache()
                await refreshMe()
                return true
            }
            statusError = decoded?.error ?? "登录失败（HTTP \(code)）"
            return false
        } catch {
            statusError = "无法连接服务器：\(error.localizedDescription)"
            return false
        }
    }

    func logout(allDevices: Bool = false) async {
        stopFamilyRealtime()
        if let body = try? JSONSerialization.data(withJSONObject: ["allDevices": allDevices]),
           let req = try? makeRequest(path: "/api/v5/auth/logout", method: "POST", body: body) {
            _ = try? await session.data(for: req)
        }
        KeychainHubTokenStore.clear()
        currentUser = nil
        families = []
        ownerInfo = nil
        invites = []
        persistCache()
    }

    // MARK: - Real-Time Family SSE Stream (1s Live Sync Across Devices)

    func stopFamilyRealtime() {
        sseTask?.cancel()
        sseTask = nil
        isRealtimeConnected = false
    }

    func startFamilyRealtime(engine: InkordEngine) {
        stopFamilyRealtime()
        guard isLoggedIn else { return }
        let ssePath: String = {
            if let fam = activeFamily { return "/api/v5/family/\(fam.id)/events" }
            return "/api/v5/workbench/events"
        }()
        sseTask = Task { [weak self, weak engine] in
            while !Task.isCancelled {
                guard let self, let engine, self.isLoggedIn else { break }
                do {
                    var req = try self.makeRequest(path: ssePath)
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let (bytes, resp) = try await self.sseSession.bytes(for: req)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                        self.isRealtimeConnected = false
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        continue
                    }
                    self.isRealtimeConnected = true
                    await self.loadDirectFamilyReminders()
                    var curEvent = ""
                    for try await rawLine in bytes.lines {
                        if Task.isCancelled { break }
                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        if line.hasPrefix("event:") {
                            curEvent = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                        } else if line.hasPrefix("data:") && curEvent == "family_update" {
                            let jsonStr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                            if let d = jsonStr.data(using: .utf8),
                               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                                let kind = (obj["type"] as? String) ?? ""
                                let summary = (obj["summary"] as? String) ?? "家庭数据已实时更新"
                                if kind == "kitchen" && self.familyKitchenSyncEnabled {
                                    await self.syncFamilyKitchen(kitchen: engine.kitchenStore, engine: engine, silent: true)
                                } else if kind == "books" {
                                    await self.syncAllSharedBooks(engine: engine, silent: true)
                                } else if kind == "ai_config" {
                                    await self.loadFamilyAIConfig(autoApply: true)
                                } else {
                                    await self.refreshMe()
                                }
                                PixelStudioEventBus.emit([
                                    "type": "family_update",
                                    "kind": kind,
                                    "summary": summary
                                ])
                                engine.showToast(summary)
                            }
                            curEvent = ""
                        } else if line.hasPrefix("data:") && curEvent == "family_reminder" {
                            await self.loadDirectFamilyReminders()
                            PixelStudioEventBus.emit([
                                "type": "family_reminder",
                                "label": "💌 收到新家庭提醒"
                            ])
                            engine.showToast("家庭互发提醒已更新")
                            curEvent = ""
                        } else if line.hasPrefix("data:") && (curEvent == "workbench_presence" || curEvent == "workbench_event" || curEvent == "family_poke") {
                            let jsonStr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                            if let d = jsonStr.data(using: .utf8),
                               var obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                                if curEvent == "workbench_presence" {
                                    let subType = (obj["type"] as? String) ?? ""
                                    obj["mode"] = subType
                                }
                                obj["type"] = curEvent
                                PixelStudioEventBus.emit(obj)
                                if curEvent == "family_poke",
                                   let fromName = obj["fromName"] as? String,
                                   let emoji = obj["emoji"] as? String,
                                   (obj["fromUserId"] as? String) != self.currentUser?.id {
                                    engine.showToast("\(fromName) \(emoji)")
                                }
                            }
                            curEvent = ""
                        } else if line.hasPrefix("data:") && curEvent == "app_update" {
                            await MainActor.run {
                                Task {
                                    self.promptedUpdateBuildInSession = 0
                                    _ = await self.checkAppUpdate(silent: true, autoPrompt: true)
                                }
                            }
                            curEvent = ""
                        }
                    }
                } catch {
                    self.isRealtimeConnected = false
                }
                self.isRealtimeConnected = false
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    func sendWorkbenchActivity(zone: String, detailText: String, coarseText: String, actorKind: String = "me") async {
        guard isLoggedIn else { return }
        let payload: [String: Any] = [
            "zone": zone,
            "actorKind": actorKind,
            "detailText": String(detailText.prefix(80)),
            "coarseText": String(coarseText.prefix(24))
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let req = try? makeRequest(path: "/api/v5/workbench/activity", method: "POST", body: body) else { return }
        _ = try? await session.data(for: req)
    }

    func sendFamilyPoke(targetUserId: String, emoji: String) async {
        guard isLoggedIn, let fam = activeFamily else { return }
        let payload: [String: Any] = [
            "targetUserId": targetUserId,
            "emoji": String(emoji.prefix(24))
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let req = try? makeRequest(path: "/api/v5/family/\(fam.id)/poke", method: "POST", body: body) else { return }
        _ = try? await session.data(for: req)
    }

    func refreshMe() async {
        guard KeychainHubTokenStore.load() != nil else { return }
        do {
            let req = try makeRequest(path: "/api/v5/me")
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 {
                KeychainHubTokenStore.clear()
                currentUser = nil
                families = []
                persistCache()
                return
            }
            if code == 200, let decoded = try? JSONDecoder().decode(HubMeResponse.self, from: data) {
                if let u = decoded.user { self.currentUser = u }
                if let f = decoded.families {
                    self.families = f
                    if activeFamilyId.isEmpty || !f.contains(where: { $0.id == activeFamilyId }) {
                        activeFamilyId = f.first?.id ?? ""
                    }
                    // Register server-known shared book IDs so local switcher reflects them
                    for fam in f {
                        for sb in fam.sharedBooks {
                            sharedBookIds.insert(sb.id)
                        }
                    }
                }
                self.ownerInfo = decoded.ownerInfo
                persistCache()
                _ = await checkAppUpdate(silent: true)
            }
        } catch {}
    }

    // MARK: - Server Direct App Release Check (SideStore Source & Direct IPA)

    func checkAppUpdate(silent: Bool = false, autoPrompt: Bool = true) async -> HubAppReleasePlatform? {
        guard isLoggedIn else {
            if !silent {
                updateStatusMessage = "请先登录墨序账号后再检查服务器更新"
            }
            return nil
        }
        if !silent { isCheckingUpdate = true }
        defer { if !silent { isCheckingUpdate = false } }
        do {
            let req = try makeRequest(path: "/api/v5/releases/latest")
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubReleasesLatestResponse.self, from: data)
            if code == 200, decoded?.ok == true, let iosRel = decoded?.ios {
                self.latestIOSRelease = iosRel
                if iosRel.build > Self.currentBuildNumber {
                    self.updateStatusMessage = "发现新版本 v\(iosRel.version) (Build \(iosRel.build))"
                    let shouldPop = !silent || (autoPrompt && Self.shouldAutoPromptUpdate(
                        remoteBuild: iosRel.build,
                        currentBuild: Self.currentBuildNumber,
                        skippedBuild: skippedUpdateBuild,
                        promptedInSession: promptedUpdateBuildInSession
                    ))
                    if shouldPop {
                        self.promptedUpdateBuildInSession = iosRel.build
                        self.showUpdatePrompt = true
                    }
                } else if !silent {
                    self.updateStatusMessage = "当前已是最新版本 v\(Self.currentVersionString) (Build \(Self.currentBuildNumber))"
                }
                return iosRel
            }
            if !silent {
                self.updateStatusMessage = decoded?.error ?? "服务端暂未托管 iOS 安装包"
            }
            return nil
        } catch {
            if !silent {
                self.updateStatusMessage = "检查更新失败：\(error.localizedDescription)"
            }
            return nil
        }
    }

    func updateProfile(displayName: String?, email: String? = nil, currentPassword: String?, newPassword: String?) async -> (ok: Bool, message: String) {
        isBusy = true
        statusError = nil
        defer { isBusy = false }
        var dict: [String: Any] = [:]
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["displayName"] = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let email {
            let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedEmail.isEmpty {
                dict["email"] = trimmedEmail
            }
        }
        if let newPassword, !newPassword.isEmpty {
            dict["currentPassword"] = currentPassword ?? ""
            dict["newPassword"] = newPassword
        }
        do {
            let body = try JSONSerialization.data(withJSONObject: dict)
            let req = try makeRequest(path: "/api/v5/me/profile", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubAuthResponse.self, from: data)
            if code == 200, let u = decoded?.user {
                self.currentUser = u
                persistCache()
                return (true, "资料已更新")
            }
            let msg = decoded?.error ?? "更新失败（HTTP \(code)）"
            statusError = msg
            return (false, msg)
        } catch {
            let msg = error.localizedDescription
            statusError = msg
            return (false, msg)
        }
    }

    // MARK: - Personal Cloud Backup Sync

    func pushPersonalBackup(engine: InkordEngine, silent: Bool = false) async -> Bool {
        guard isLoggedIn else { return false }
        isSyncing = true
        defer { isSyncing = false }
        do {
            // 1. Push ledger/reminders/planner/AI memories vault
            let vaultWrap: [String: Any] = [
                "namespace": "vault",
                "payload": try JSONSerialization.jsonObject(with: try JSONEncoder().encode(
                    HubPersonalVaultBlob(snapshot: engine.snapshot, plannerDay: engine.plannerDay, memories: AgentMemoryStore.shared.items)
                ))
            ]
            let vaultReq = try makeRequest(path: "/api/v5/sync/push", method: "POST", body: try JSONSerialization.data(withJSONObject: vaultWrap))
            let (_, vResp) = try await session.data(for: vaultReq)
            guard (vResp as? HTTPURLResponse)?.statusCode == 200 else {
                if !silent { engine.showToast("上传账本云备份失败") }
                return false
            }

            // 2. Push local kitchen backup
            let kitchenWrap: [String: Any] = [
                "namespace": "kitchen",
                "payload": try JSONSerialization.jsonObject(with: try JSONEncoder().encode(engine.kitchenStore.currentPayload()))
            ]
            let kReq = try makeRequest(path: "/api/v5/sync/push", method: "POST", body: try JSONSerialization.data(withJSONObject: kitchenWrap))
            _ = try? await session.data(for: kReq)

            let now = Date()
            lastSyncAt = now
            lastAutoSyncAt = now
            if !silent { engine.showToast("已将本机数据备份到个人云端") }
            return true
        } catch {
            if !silent { engine.showToast("云备份失败：\(error.localizedDescription)") }
            return false
        }
    }

    func pullPersonalBackup(engine: InkordEngine) async -> Bool {
        guard isLoggedIn else { return false }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let req = try makeRequest(path: "/api/v5/sync/pull")
            let (data, resp) = try await session.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let decoded = try? JSONDecoder().decode(HubSyncPullResponse.self, from: data) else {
                engine.showToast("拉取云端备份失败")
                return false
            }
            var restoredAny = false
            if let v = decoded.blobs?.vault?.payload {
                engine.snapshot = v.snapshot
                engine.selectedMonth = v.snapshot.month
                engine.plannerDay = v.plannerDay
                if let mems = v.memories, !mems.isEmpty {
                    for m in mems { _ = AgentMemoryStore.shared.upsert(category: m.category, content: m.content) }
                }
                engine.persistLocal()
                restoredAny = true
            }
            if let k = decoded.blobs?.kitchen?.payload {
                engine.kitchenStore.applySyncedPayload(k, preserveLocalRecipes: activeFamily != nil && familyKitchenSyncEnabled && currentUser?.isOwner != true)
                engine.refreshLocalWidgetSummary()
                restoredAny = true
            }
            lastSyncAt = Date()
            engine.showToast(restoredAny ? "已从云端恢复个人数据" : "云端暂无个人备份")
            return restoredAny
        } catch {
            engine.showToast("拉取失败：\(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Scheduled Automatic Cloud Backup

    var autoSyncScheduleSummary: String {
        guard autoCloudSyncEnabled else { return "未开启" }
        if autoCloudSyncMode == "interval" {
            return "每隔 \(autoCloudSyncIntervalHours) 小时"
        }
        return String(format: "每天 %02d:%02d", autoCloudSyncHour, autoCloudSyncMinute)
    }

    static func isScheduledBackupDue(
        enabled: Bool,
        mode: String,
        hour: Int,
        minute: Int,
        intervalHours: Int,
        lastSync: Date?,
        now: Date = Date()
    ) -> Bool {
        guard enabled else { return false }
        if mode == "interval" {
            let secs = TimeInterval(max(1, intervalHours) * 3600)
            guard let last = lastSync else { return true }
            return now.timeIntervalSince(last) >= secs
        } else {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = InkordFmt.shanghaiTZ
            var comps = cal.dateComponents([.year, .month, .day], from: now)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let todayTarget = cal.date(from: comps) else { return false }
            guard now >= todayTarget else { return false }
            guard let last = lastSync else { return true }
            return last < todayTarget
        }
    }

    func checkAndRunScheduledBackup(engine: InkordEngine) async {
        guard isLoggedIn, !isSyncing else { return }
        guard Self.isScheduledBackupDue(
            enabled: autoCloudSyncEnabled,
            mode: autoCloudSyncMode,
            hour: autoCloudSyncHour,
            minute: autoCloudSyncMinute,
            intervalHours: autoCloudSyncIntervalHours,
            lastSync: lastAutoSyncAt
        ) else { return }
        let ok = await pushPersonalBackup(engine: engine, silent: true)
        if ok {
            engine.showToast("已按计划自动备份个人数据到服务器")
        }
    }

    func startAutoSyncScheduler(engine: InkordEngine) {
        autoSyncTask?.cancel()
        autoSyncTask = Task { [weak self, weak engine] in
            while !Task.isCancelled {
                guard let self, let engine else { break }
                await self.checkAndRunScheduledBackup(engine: engine)
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    func stopAutoSyncScheduler() {
        autoSyncTask?.cancel()
        autoSyncTask = nil
    }

    // MARK: - Family Group Management

    func createFamily(name: String) async -> Bool {
        isBusy = true
        statusError = nil
        defer { isBusy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["name": name])
            let req = try makeRequest(path: "/api/v5/family/create", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubFamilyActionResponse.self, from: data)
            if code == 200, let fams = decoded?.families {
                self.families = fams
                if let fid = decoded?.familyId { self.activeFamilyId = fid }
                persistCache()
                await loadFamilyAIConfig(autoApply: true)
                return true
            }
            statusError = decoded?.error ?? "创建家庭失败"
            return false
        } catch {
            statusError = error.localizedDescription
            return false
        }
    }

    func joinFamily(code joinCode: String) async -> Bool {
        isBusy = true
        statusError = nil
        defer { isBusy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["joinCode": joinCode.trimmingCharacters(in: .whitespacesAndNewlines)])
            let req = try makeRequest(path: "/api/v5/family/join", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubFamilyActionResponse.self, from: data)
            if code == 200, let fams = decoded?.families {
                self.families = fams
                if let fid = decoded?.familyId { self.activeFamilyId = fid }
                persistCache()
                await loadFamilyAIConfig(autoApply: true)
                return true
            }
            statusError = decoded?.error ?? "加入家庭失败"
            return false
        } catch {
            statusError = error.localizedDescription
            return false
        }
    }

    func leaveFamily(familyId: String) async {
        isBusy = true
        defer { isBusy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["familyId": familyId])
            let req = try makeRequest(path: "/api/v5/family/leave", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyActionResponse.self, from: data),
               let fams = decoded.families {
                self.families = fams
                if activeFamilyId == familyId { activeFamilyId = fams.first?.id ?? "" }
                self.familyAIConfig = nil
                AgentModelProfileStore.shared.clearFamilySharedProfile(agent: nil)
                NotificationCenter.default.post(name: .inkordAgentConfigDidChange, object: nil)
                persistCache()
            }
        } catch {}
    }

    func rotateFamilyJoinCode(familyId: String) async {
        isBusy = true
        defer { isBusy = false }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["familyId": familyId])
            let req = try makeRequest(path: "/api/v5/family/rotate-code", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyActionResponse.self, from: data),
               let fams = decoded.families {
                self.families = fams
                persistCache()
            }
        } catch {}
    }

    // MARK: - Selective Shared Family Books Sync

    func setBookShared(_ book: PCLedgerBook, shared: Bool, engine: InkordEngine) async {
        guard let fam = activeFamily else {
            engine.showToast("请先创建或加入一个家庭")
            return
        }
        if shared {
            sharedBookIds.insert(book.id)
            await syncSingleSharedBook(book, familyId: fam.id, engine: engine)
            await refreshMe()
            engine.showToast("已将「\(book.name)」设为家庭共享账本")
        } else {
            sharedBookIds.remove(book.id)
            if let body = try? JSONSerialization.data(withJSONObject: ["bookId": book.id]),
               let req = try? makeRequest(path: "/api/v5/family/\(fam.id)/books/unshare", method: "POST", body: body) {
                _ = try? await session.data(for: req)
            }
            await refreshMe()
            engine.showToast("已取消「\(book.name)」共享（本地账单完整保留）")
        }
    }

    func syncAllSharedBooks(engine: InkordEngine, silent: Bool = false) async {
        guard isLoggedIn, let fam = activeFamily else { return }
        isSyncing = true
        defer { isSyncing = false }

        // 1. Push & merge all locally shared books
        for book in engine.snapshot.resolvedBooks where sharedBookIds.contains(book.id) {
            await syncSingleSharedBook(book, familyId: fam.id, engine: engine)
        }

        // 2. Pull any other books shared by family members
        do {
            let req = try makeRequest(path: "/api/v5/family/\(fam.id)/books")
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyBooksListResponse.self, from: data),
               let remoteBooks = decoded.books {
                for rb in remoteBooks {
                    sharedBookIds.insert(rb.id)
                    mergeRemoteSharedBook(rb, into: engine)
                }
                engine.persistLocal()
                lastSyncAt = Date()
                if !silent {
                    engine.showToast("已同步 \(remoteBooks.count) 个家庭共享账本")
                }
            }
        } catch {
            if !silent { engine.showToast("同步共享账本失败") }
        }
    }

    private func syncSingleSharedBook(_ book: PCLedgerBook, familyId: String, engine: InkordEngine) async {
        let localEntries = engine.snapshot.entries.filter { $0.effectiveBookId == book.id }
        do {
            let entriesObj = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(localEntries))
            let payload: [String: Any] = [
                "bookId": book.id,
                "name": book.name,
                "icon": book.icon,
                "budgetCents": book.budget_cents,
                "entries": entriesObj,
                "deletedIds": deletedSharedEntryIds
            ]
            let req = try makeRequest(
                path: "/api/v5/family/\(familyId)/books/sync",
                method: "POST",
                body: try JSONSerialization.data(withJSONObject: payload)
            )
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyBookSyncResponse.self, from: data),
               let mergedBook = decoded.book {
                mergeRemoteSharedBook(mergedBook, into: engine)
                engine.persistLocal()
            }
        } catch {}
    }

    private func mergeRemoteSharedBook(_ remote: HubSharedBookFull, into engine: InkordEngine) {
        var books = engine.snapshot.resolvedBooks
        if let idx = books.firstIndex(where: { $0.id == remote.id }) {
            books[idx].name = remote.name
            books[idx].icon = remote.icon
            books[idx].budget_cents = remote.budgetCents
        } else {
            books.append(PCLedgerBook(id: remote.id, name: remote.name, icon: remote.icon, budget_cents: remote.budgetCents, sort_order: books.count + 1, archived: 0))
        }
        engine.snapshot.books = books

        let deletedSet = Set(remote.deletedIds ?? [])
        var entryMap = Dictionary(uniqueKeysWithValues: engine.snapshot.entries.map { ($0.id, $0) })
        for delId in deletedSet {
            if entryMap[delId]?.effectiveBookId == remote.id {
                entryMap.removeValue(forKey: delId)
            }
        }
        for var e in remote.entries {
            if deletedSet.contains(e.id) { continue }
            e.book_id = remote.id
            if let existing = entryMap[e.id] {
                if (e.updated_at ?? e.created_at ?? 0) >= (existing.updated_at ?? existing.created_at ?? 0) {
                    entryMap[e.id] = e
                }
            } else {
                entryMap[e.id] = e
            }
        }
        engine.snapshot.entries = Array(entryMap.values).sorted {
            if $0.day != $1.day { return $0.day > $1.day }
            if $0.hm != $1.hm { return $0.hm > $1.hm }
            return ($0.created_at ?? 0) > ($1.created_at ?? 0)
        }
    }

    // MARK: - Point-to-point family reminders (separate from the private vault)
    func loadDirectFamilyReminders(more: Bool = false) async {
        guard isLoggedIn, let fam = activeFamily, let uid = currentUser?.id else {
            directFamilyReminderRows = []; directFamilyReminderContext = ""; directFamilyReminderHasMore = false; directFamilyReminderError = ""; return
        }
        let key = uid + ":" + fam.id
        if directFamilyReminderContext != key {
            directFamilyReminderRows = []; directFamilyReminderContext = key; directFamilyReminderHasMore = false
        }
        directReminderLoadGeneration += 1
        let generation = directReminderLoadGeneration
        let offset = more ? directFamilyReminderRows.count : 0
        do {
            var req = try makeRequest(path: "/api/v5/family/\(fam.id)/reminders")
            guard let base = req.url, let url = HubDirectReminderURL.paged(base, offset: offset) else {
                directFamilyReminderError = "提醒分页地址无效"; return
            }
            req.url = url
            let (data, response) = try await session.data(for: req)
            guard currentUser?.id == uid, activeFamily?.id == fam.id, generation == directReminderLoadGeneration else { return }
            let result = try JSONDecoder().decode(HubDirectReminderResponse.self, from: data)
            guard (response as? HTTPURLResponse)?.statusCode == 200, result.ok == true, let rows = result.items else {
                directFamilyReminderError = result.error ?? "家庭提醒暂不可用"; return
            }
            var map = more ? Dictionary(uniqueKeysWithValues: directFamilyReminderRows.map { ($0.id, $0) }) : [:]
            rows.forEach { map[$0.id] = $0 }
            directFamilyReminderRows = map.values.sorted { $0.createdAt == $1.createdAt ? $0.id > $1.id : $0.createdAt > $1.createdAt }
            directFamilyReminderHasMore = result.hasMore == true
            directFamilyReminderError = ""
        } catch {
            if generation == directReminderLoadGeneration { directFamilyReminderError = "网络异常，保留上次提醒记录；请刷新重试" }
        }
    }

    func sendDirectFamilyReminder(recipientId: String, title: String, note: String, dueDate: String, dueTime: String, clientId: String) async -> (Bool, String) {
        guard isLoggedIn, let fam = activeFamily, let uid = currentUser?.id,
              fam.members.contains(where: { $0.userId == recipientId && $0.userId != uid }) else { return (false, "请先选择同一家庭的其他成员") }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["recipientId":recipientId,"title":title,"note":note,"dueDate":dueDate,"dueTime":dueTime,"clientId":clientId])
            let req = try makeRequest(path: "/api/v5/family/\(fam.id)/reminders", method: "POST", body: body)
            let (data, response) = try await session.data(for: req)
            guard currentUser?.id == uid, activeFamily?.id == fam.id else { return (false, "家庭或账号已切换，请核对发送记录") }
            let result = try JSONDecoder().decode(HubDirectReminderResponse.self, from: data)
            guard (response as? HTTPURLResponse)?.statusCode == 200, result.ok == true else { return (false, result.error ?? "发送失败") }
            await loadDirectFamilyReminders()
            return (true, "已发送提醒")
        } catch { await loadDirectFamilyReminders(); return (false, "发送结果未确认，请先核对发送记录；原编号保留，可安全重试") }
    }

    func completeDirectFamilyReminder(_ item: HubDirectReminder) async -> (Bool, String) {
        guard isLoggedIn, let fam = activeFamily, currentUser?.id == item.recipientId else { return (false, "只有接收方可完成") }
        do {
            let req = try makeRequest(path: "/api/v5/family/\(fam.id)/reminders/\(item.id)/complete", method: "POST", body: Data("{}".utf8))
            let (data, response) = try await session.data(for: req)
            let result = try JSONDecoder().decode(HubDirectReminderResponse.self, from: data)
            guard (response as? HTTPURLResponse)?.statusCode == 200, result.ok == true else { return (false, result.error ?? "完成操作失败") }
            await loadDirectFamilyReminders()
            return (true,"已完成")
        } catch { await loadDirectFamilyReminders(); return (false,"结果未确认，请刷新核对") }
    }

    // MARK: - Family Shared Kitchen Sync

    func syncFamilyKitchen(kitchen: LocalKitchenStore, engine: InkordEngine, silent: Bool = false) async {
        guard isLoggedIn, let fam = activeFamily, familyKitchenSyncEnabled else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let local = kitchen.currentPayload()
            var canWrite = currentUser?.isOwner == true
            if !canWrite && fam.isOwner {
                let check = try makeRequest(path: "/api/v5/family/\(fam.id)/kitchen", method: "GET")
                let (checkData, checkResp) = try await session.data(for: check)
                if (checkResp as? HTTPURLResponse)?.statusCode == 200 {
                    canWrite = (try? JSONDecoder().decode(HubFamilyKitchenResponse.self, from: checkData))?.canWriteRecipes == true
                }
            }
            canWrite = canWrite && !kitchen.storageIssue
            var outgoing = local
            if !canWrite { outgoing.dishes = []; outgoing.deletedDishIds = [] }
            let body = try JSONEncoder().encode(outgoing)
            let req = try makeRequest(path: "/api/v5/family/\(fam.id)/kitchen/sync", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyKitchenResponse.self, from: data),
               decoded.ok == true, let dishes = decoded.dishes, activeFamily?.id == fam.id {
                let merged = LocalKitchenPayload(
                    dishes: dishes,
                    orders: decoded.orders ?? [],
                    wishes: decoded.wishes ?? [],
                    deletedDishIds: decoded.deletedDishIds ?? [],
                    deletedOrderIds: decoded.deletedOrderIds ?? [],
                    deletedWishIds: decoded.deletedWishIds ?? []
                )
                let editedDuringRequest = canWrite && (kitchen.dishes != local.dishes || kitchen.deletedDishIds != local.deletedDishIds)
                let authority = decoded.recipeAuthority == "owner"
                // On an old server, never replace a member's recipes from an unverified merged snapshot.
                let keepLocal = editedDuringRequest || (!canWrite && !authority)
                guard kitchen.applySyncedPayload(merged, authoritativeRecipes: authority, preserveLocalRecipes: keepLocal) else {
                    if !silent { engine.showToast("本地食谱无法安全备份，已保留原数据") }
                    return
                }
                engine.refreshLocalWidgetSummary()
                lastSyncAt = Date()
                if !silent { engine.showToast("已同步家庭小厨房") }
            }
        } catch {
            if !silent { engine.showToast("小厨房同步失败") }
        }
    }

    // MARK: - Family Shared AI API Key & Inbound MCP Server Token

    func loadFamilyAIConfig(autoApply: Bool = false) async {
        guard isLoggedIn, let fam = activeFamily else { return }
        do {
            let req = try makeRequest(path: "/api/v5/family/\(fam.id)/ai-config")
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyAIConfigResponse.self, from: data),
               let cfg = decoded.config {
                self.familyAIConfig = cfg
                if cfg.enabled, !cfg.apiKey.isEmpty {
                    AgentModelProfileStore.shared.syncFamilySharedProfile(
                        providerRaw: cfg.provider,
                        baseUrl: cfg.baseUrl,
                        model: cfg.model,
                        apiKey: cfg.apiKey,
                        updatedBy: cfg.updatedBy,
                        autoApplyIfEmpty: autoApply,
                        agent: nil
                    )
                    if autoApply && KeychainAgentKeyStore.load().isEmpty {
                        applyFamilyAIConfigToLocal(cfg)
                    }
                } else {
                    AgentModelProfileStore.shared.clearFamilySharedProfile(agent: nil)
                }
            }
        } catch {}
    }

    func applyFamilyAIConfigToLocal(_ cfg: HubFamilyAIConfig) {
        guard cfg.enabled, !cfg.apiKey.isEmpty else { return }
        KeychainAgentKeyStore.save(cfg.apiKey)
        if let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let settingsURL = appSup.appendingPathComponent("inkord-agent-settings-v1.json")
            var cur = (try? Data(contentsOf: settingsURL)).flatMap { try? JSONDecoder().decode(AgentSettings.self, from: $0) } ?? AgentSettings()
            cur.provider = AgentProviderMode(rawValue: cfg.provider) ?? .deepseekDirect
            if !cfg.model.isEmpty { cur.model = cfg.model }
            if !cfg.baseUrl.isEmpty { cur.customBaseURL = cfg.baseUrl }
            if let d = try? JSONEncoder().encode(cur) {
                try? d.write(to: settingsURL, options: .atomic)
            }
        }
        AgentModelProfileStore.shared.activeProfileId = AgentModelProfileStore.familyProfileId
        AgentModelProfileStore.shared.save()
        NotificationCenter.default.post(name: .inkordAgentConfigDidChange, object: nil)
    }

    func pushFamilyAIConfig(enabled: Bool) async -> (Bool, String) {
        guard isLoggedIn, let fam = activeFamily else { return (false, "请先登录并加入家庭") }
        let localKey = KeychainAgentKeyStore.load()
        if enabled && localKey.isEmpty {
            return (false, "请先在「全局设置 → AI」配置本机 API Key 后再开启家庭共享")
        }
        var cur = AgentSettings()
        if let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let settingsURL = appSup.appendingPathComponent("inkord-agent-settings-v1.json")
            if let d = try? Data(contentsOf: settingsURL), let s = try? JSONDecoder().decode(AgentSettings.self, from: d) {
                cur = s
            }
        }
        let endpoint = cur.provider == .customOpenAI ? cur.customBaseURL : cur.provider.defaultEndpoint
        let payload: [String: Any] = [
            "enabled": enabled,
            "provider": cur.provider.rawValue,
            "baseUrl": endpoint,
            "apiKey": enabled ? localKey : "",
            "model": cur.model.isEmpty ? cur.provider.defaultModel : cur.model
        ]
        do {
            let body = try JSONSerialization.data(withJSONObject: payload)
            let req = try makeRequest(path: "/api/v5/family/\(fam.id)/ai-config", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubFamilyAIConfigResponse.self, from: data),
               let cfg = decoded.config {
                self.familyAIConfig = cfg
                return (true, enabled ? "已将当前 AI Key 与模型共享给「\(fam.name)」成员" : "已停止家庭 AI 共享")
            }
            return (false, "更新家庭共享 AI 配置失败")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func loadInboundMCPTokenStatus() async {
        guard isLoggedIn else { return }
        if let req = try? makeRequest(path: "/api/v5/mcp/token"),
           let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let decoded = try? JSONDecoder().decode(HubMCPTokenResponse.self, from: data) {
            self.mcpTokenConfigured = decoded.configured ?? false
            self.mcpTokenPrefix = decoded.prefix ?? ""
        }
    }

    func issueInboundMCPToken() async -> String? {
        guard isLoggedIn else { return nil }
        do {
            let req = try makeRequest(path: "/api/v5/mcp/token", method: "POST", body: Data("{}".utf8))
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubMCPTokenResponse.self, from: data),
               let tok = decoded.token, !tok.isEmpty {
                self.mcpTokenConfigured = true
                self.mcpTokenPrefix = decoded.prefix ?? ""
                return tok
            }
        } catch {}
        return nil
    }

    func revokeInboundMCPToken() async {
        guard isLoggedIn else { return }
        if let req = try? makeRequest(path: "/api/v5/mcp/token", method: "DELETE") {
            _ = try? await session.data(for: req)
            self.mcpTokenConfigured = false
            self.mcpTokenPrefix = ""
        }
    }

    func pushWikiIndexForMCP(wiki: LocalWikiStore) async -> Bool {
        guard isLoggedIn else { return false }
        let items: [[String: Any]] = wiki.notes.prefix(120).map { n in
            [
                "id": n.id,
                "title": n.title,
                "folder": n.folder,
                "format": n.formatBadge,
                "tags": n.tags,
                "content": String(n.content.prefix(16_000))
            ]
        }
        let payload: [String: Any] = [
            "namespace": "wiki_index",
            "payload": ["notes": items, "updatedAt": Int64(Date().timeIntervalSince1970 * 1000)]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let req = try? makeRequest(path: "/api/v5/sync/push", method: "POST", body: body),
              let (_, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else {
            return false
        }
        return true
    }

    // MARK: - Owner Admin: Invites & Free SMTP Mailer

    func loadAdminPanel() async {
        guard currentUser?.isOwner == true else { return }
        if let req = try? makeRequest(path: "/api/v5/admin/invites"),
           let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let decoded = try? JSONDecoder().decode(HubInvitesResponse.self, from: data),
           let list = decoded.invites {
            self.invites = list
        }
        if let req = try? makeRequest(path: "/api/v5/admin/smtp"),
           let (data, resp) = try? await session.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let decoded = try? JSONDecoder().decode(HubSmtpResponse.self, from: data) {
            self.smtpConfig = HubSmtpConfigView(
                configured: decoded.configured ?? false,
                host: decoded.host ?? "",
                port: decoded.port ?? 465,
                secure: decoded.secure ?? true,
                user: decoded.user ?? "",
                from: decoded.from ?? ""
            )
        }
    }

    func createInviteCode(note: String, maxUses: Int = 5) async -> String? {
        guard currentUser?.isOwner == true else { return nil }
        do {
            let body = try JSONSerialization.data(withJSONObject: ["note": note, "maxUses": maxUses])
            let req = try makeRequest(path: "/api/v5/admin/invites", method: "POST", body: body)
            let (data, resp) = try await session.data(for: req)
            if (resp as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(HubInvitesResponse.self, from: data) {
                await loadAdminPanel()
                return decoded.code
            }
        } catch {}
        return nil
    }

    func revokeInviteCode(_ code: String) async {
        guard currentUser?.isOwner == true else { return }
        if let body = try? JSONSerialization.data(withJSONObject: ["code": code]),
           let req = try? makeRequest(path: "/api/v5/admin/invites/revoke", method: "POST", body: body) {
            _ = try? await session.data(for: req)
            await loadAdminPanel()
        }
    }

    func saveSmtpConfig(host: String, port: Int, secure: Bool, user: String, pass: String, from: String, testEmail: String) async -> (ok: Bool, message: String) {
        isBusy = true
        defer { isBusy = false }
        do {
            var dict: [String: Any] = [
                "host": host, "port": port, "secure": secure, "user": user, "from": from
            ]
            if !pass.isEmpty { dict["pass"] = pass }
            if !testEmail.isEmpty { dict["testEmail"] = testEmail }
            let req = try makeRequest(path: "/api/v5/admin/smtp", method: "POST", body: try JSONSerialization.data(withJSONObject: dict))
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let decoded = try? JSONDecoder().decode(HubSmtpResponse.self, from: data)
            if code == 200 && decoded?.ok == true {
                await loadAdminPanel()
                return (true, testEmail.isEmpty ? "已保存发件邮箱配置" : "测试邮件发送成功并已保存")
            }
            return (false, decoded?.error ?? "保存失败（HTTP \(code)）")
        } catch {
            return (false, error.localizedDescription)
        }
    }
}

// MARK: - Reusable Top-Bar Account Avatar Button

struct AccountToolbarAvatar: View {
    @ObservedObject var hub: InkordHubManager

    var body: some View {
        HStack(spacing: 4) {
            if let user = hub.currentUser, hub.isLoggedIn {
                ZStack(alignment: .bottomTrailing) {
                    Text(user.avatarInitial)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 26, height: 26)
                        .background(Color.primary, in: Circle())
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                }
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.title3)
                    .foregroundStyle(.primary)
            }
        }
    }
}
