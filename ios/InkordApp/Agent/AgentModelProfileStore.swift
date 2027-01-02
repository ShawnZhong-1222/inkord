import Contacts
import Foundation
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 2. Multi-Model BYOM Profiles (Open Minis Style + Family Shared Profile)

struct AgentModelProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var provider: AgentProviderMode
    var model: String
    var customBaseURL: String
    var isFamilyShared: Bool = false

    var effectiveEndpoint: String {
        provider == .customOpenAI ? customBaseURL : provider.defaultEndpoint
    }
}

enum KeychainProfileKeyStore {
    private static let service = "com.zhshly01.inkord.agent.profile.keys.v1"

    static func save(_ key: String, profileId: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId
        ]
        SecItemDelete(query as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var attrs = query
        attrs[kSecValueData as String] = Data(trimmed.utf8)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load(profileId: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }
}

@MainActor
final class AgentModelProfileStore: ObservableObject {
    static let shared = AgentModelProfileStore()
    static let familyProfileId = "__family_shared__"

    @Published private(set) var profiles: [AgentModelProfile] = []
    @Published var activeProfileId: String = ""

    private var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("inkord-agent-profiles-v1.json")
    }

    init() {
        load()
    }

    func load() {
        activeProfileId = UserDefaults.standard.string(forKey: "inkord.v5.activeProfileId") ?? ""
        if let u = fileURL, let d = try? Data(contentsOf: u),
           let decoded = try? JSONDecoder().decode([AgentModelProfile].self, from: d) {
            profiles = decoded
        }
    }

    func save() {
        UserDefaults.standard.set(activeProfileId, forKey: "inkord.v5.activeProfileId")
        guard let u = fileURL else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(profiles) {
            try? d.write(to: u, options: .atomic)
        }
    }

    @discardableResult
    func upsert(id: String? = nil, name: String, provider: AgentProviderMode, model: String, customBaseURL: String, apiKey: String?, isFamilyShared: Bool = false) -> AgentModelProfile {
        let pid = id ?? "prof_\(UUID().uuidString.prefix(8))"
        let profile = AgentModelProfile(
            id: pid,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? model : name.trimmingCharacters(in: .whitespacesAndNewlines),
            provider: provider,
            model: model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? provider.defaultModel : model.trimmingCharacters(in: .whitespacesAndNewlines),
            customBaseURL: customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            isFamilyShared: isFamilyShared
        )
        if let idx = profiles.firstIndex(where: { $0.id == pid }) {
            profiles[idx] = profile
        } else {
            profiles.append(profile)
        }
        if let apiKey, !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            KeychainProfileKeyStore.save(apiKey, profileId: pid)
        }
        save()
        return profile
    }

    func remove(id: String) {
        profiles.removeAll { $0.id == id }
        KeychainProfileKeyStore.save("", profileId: id)
        if activeProfileId == id { activeProfileId = "" }
        save()
    }

    func applyProfile(_ profile: AgentModelProfile, to agent: InkordAgentController) {
        agent.settings.provider = profile.provider
        agent.settings.model = profile.model
        if !profile.customBaseURL.isEmpty {
            agent.settings.customBaseURL = profile.customBaseURL
        }
        let k = KeychainProfileKeyStore.load(profileId: profile.id)
        if !k.isEmpty {
            KeychainAgentKeyStore.save(k)
        }
        activeProfileId = profile.id
        save()
        agent.saveSettings()
    }

    func syncFamilySharedProfile(providerRaw: String, baseUrl: String, model: String, apiKey: String, updatedBy: String, autoApplyIfEmpty: Bool, agent: InkordAgentController?) {
        let mode = AgentProviderMode(rawValue: providerRaw) ?? .deepseekDirect
        let label = updatedBy.isEmpty ? "家庭共享模型" : "家庭共享 · \(updatedBy)"
        let prof = upsert(
            id: Self.familyProfileId,
            name: label,
            provider: mode,
            model: model.isEmpty ? mode.defaultModel : model,
            customBaseURL: baseUrl.isEmpty ? mode.defaultEndpoint : baseUrl,
            apiKey: apiKey,
            isFamilyShared: true
        )
        if let agent {
            let localKey = KeychainAgentKeyStore.load()
            if (autoApplyIfEmpty && localKey.isEmpty) || activeProfileId == Self.familyProfileId {
                applyProfile(prof, to: agent)
            }
        }
    }

    func clearFamilySharedProfile(agent: InkordAgentController?) {
        let wasUsingFamily = activeProfileId == Self.familyProfileId
        remove(id: Self.familyProfileId)
        if wasUsingFamily {
            KeychainAgentKeyStore.save("")
            agent?.refreshKeyStatus()
        }
    }
}
