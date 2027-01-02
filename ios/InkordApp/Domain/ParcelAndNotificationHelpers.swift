import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - 1. Parcel SMS Smart Extractor (For iPhone Shortcuts Automation -> Reminders)

struct ParcelParseResult: Equatable {
    let title: String
    let note: String
    let matched: Bool
}

enum ParcelSMSParser {
    /// Extracts Chinese delivery station name + pickup code from raw SMS text.
    /// Example: "【菜鸟驿站】凭3-2-1048到阳光小区南门菜鸟驿站取件..." -> title: "阳光小区南门菜鸟驿站 · 取件码 3-2-1048"
    static func parse(_ rawText: String) -> ParcelParseResult {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ParcelParseResult(title: "", note: "", matched: false) }

        // 1. Extract pickup code
        let codePatterns: [String] = [
            #"(?:取件码|取货码|提货码|提取码|凭码|凭|验证码)[：:\s为是]*([A-Za-z0-9]{1,3}(?:-[A-Za-z0-9]{1,5}){1,3})"#,
            #"(?:取件码|取货码|提货码|提取码|凭码|凭)[：:\s为是]*([A-Za-z]?\d{4,8})"#,
            #"\b(\d{1,2}-\d{1,2}-\d{3,5})\b"#,
            #"\b([A-Za-z]\d{3,6})\b"#
        ]
        var code: String = ""
        for pat in codePatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: []),
               let m = rx.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               m.numberOfRanges > 1,
               let r = Range(m.range(at: 1), in: trimmed) {
                code = String(trimmed[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !code.isEmpty { break }
            }
        }

        // 2. Extract station / location
        var station: String = ""
        let locPatterns: [String] = [
            #"(?:到|至|在|已到达|已放入)([^\s，。,；;！!？?【】\[\]()（）]{2,20}(?:驿站|菜鸟|丰巢|快递柜|速递易|妈妈驿站|兔喜|代收点|快递点|物业|门卫|北门|南门|东门|西门|店))"#,
            #"【([^】]{2,16})】"#
        ]
        for pat in locPatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: []),
               let m = rx.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               m.numberOfRanges > 1,
               let r = Range(m.range(at: 1), in: trimmed) {
                let candidate = String(trimmed[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    station = candidate
                    break
                }
            }
        }

        if !code.isEmpty {
            let prefix = station.isEmpty ? "快递取件" : station
            return ParcelParseResult(
                title: "\(prefix) · 取件码 \(code)",
                note: trimmed,
                matched: true
            )
        }
        return ParcelParseResult(title: String(trimmed.prefix(80)), note: trimmed.count > 80 ? trimmed : "", matched: false)
    }
}

// MARK: - 2. Local Push Notification Scheduler (Replaces Apple Reminders Alarm)

enum LocalNotificationScheduler {
    static func scheduleReminder(id: String, title: String, listName: String, fireDate: Date) {
        guard fireDate.timeIntervalSinceNow > 5 else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = listName.isEmpty ? "墨序提醒" : "墨序 · \(listName)"
            content.body = title
            content.sound = .default

            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "inkord.rem.\(id)", content: content, trigger: trigger)
            center.add(req, withCompletionHandler: nil)
        }
    }

    static func cancelReminder(id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["inkord.rem.\(id)"])
    }
}
