import Contacts
import Foundation
import Security
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 4. Built-in Headless JS-Rendered Web Browser Tool (WKWebView)

@MainActor
final class HeadlessWebBrowserRunner: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?

    func visitAndExtract(urlString: String, waitSeconds: Double = 1.5, evalJS: String? = nil) async -> (Bool, [String: Any]) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return (false, ["error": "仅支持 http/https 网址"])
        }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
        wv.navigationDelegate = self
        self.webView = wv
        defer {
            wv.stopLoading()
            wv.navigationDelegate = nil
            self.webView = nil
        }

        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                self.loadContinuation = cont
                var req = URLRequest(url: url)
                req.timeoutInterval = 18
                wv.load(req)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 16_000_000_000)
                    if let c = self?.loadContinuation {
                        self?.loadContinuation = nil
                        c.resume()
                    }
                }
            }
            let waitNs = UInt64(min(5.0, max(0.3, waitSeconds)) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waitNs)

            let title = (try? await wv.evaluateJavaScript("document.title") as? String) ?? ""
            let finalURL = wv.url?.absoluteString ?? urlString
            let textScript = """
            (function(){
              var t = document.body ? (document.body.innerText || '') : '';
              return t.replace(/\\n{3,}/g, '\\n\\n').trim().slice(0, 7500);
            })();
            """
            let bodyText = (try? await wv.evaluateJavaScript(textScript) as? String) ?? ""
            let linksScript = """
            (function(){
              var out = [];
              var as = document.querySelectorAll('a[href]');
              for (var i = 0; i < as.length && out.length < 15; i++) {
                var txt = (as[i].innerText || '').trim().replace(/\\s+/g, ' ');
                var href = as[i].href || '';
                if (txt.length >= 2 && href.startsWith('http')) out.push(txt.slice(0,40) + ' -> ' + href);
              }
              return out;
            })();
            """
            let links = (try? await wv.evaluateJavaScript(linksScript) as? [String]) ?? []

            var result: [String: Any] = [
                "ok": true,
                "url": finalURL,
                "title": title,
                "text": bodyText,
                "links": links
            ]
            if let js = evalJS?.trimmingCharacters(in: .whitespacesAndNewlines), !js.isEmpty {
                if let custom = try? await wv.evaluateJavaScript(js) {
                    result["jsResult"] = String(String(describing: custom).prefix(3000))
                }
            }
            return (true, result)
        } catch {
            return (false, ["error": "浏览器加载失败：\(error.localizedDescription)"])
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let c = loadContinuation {
            loadContinuation = nil
            c.resume()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let c = loadContinuation {
            loadContinuation = nil
            c.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let c = loadContinuation {
            loadContinuation = nil
            c.resume(throwing: error)
        }
    }
}

// MARK: - 5. Native OS Device Bridges (Clipboard, Contacts, Shortcuts, Device Status)

@MainActor
enum NativeDeviceBridge {
    static func readClipboard() -> [String: Any] {
        let txt = UIPasteboard.general.string ?? ""
        return ["ok": true, "hasText": !txt.isEmpty, "text": String(txt.prefix(6000))]
    }

    static func writeClipboard(_ text: String) -> [String: Any] {
        UIPasteboard.general.string = text
        return ["ok": true, "length": text.count]
    }

    static func deviceStatus() -> [String: Any] {
        let dev = UIDevice.current
        dev.isBatteryMonitoringEnabled = true
        let level = dev.batteryLevel >= 0 ? Int(round(dev.batteryLevel * 100)) : -1
        let state: String = {
            switch dev.batteryState {
            case .charging: return "充电中"
            case .full: return "已充满"
            case .unplugged: return "使用电池"
            default: return "未知"
            }
        }()
        return [
            "ok": true,
            "model": dev.model,
            "system": "\(dev.systemName) \(dev.systemVersion)",
            "batteryPercent": level,
            "batteryState": state,
            "localDate": InkordFmt.todayString(),
            "localTime": InkordFmt.hmString(),
            "timeZone": TimeZone.current.identifier
        ]
    }

    static func searchContacts(query: String) async -> (Bool, [String: Any]) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return (false, ["error": "请提供联系人姓名关键词"]) }
        let store = CNContactStore()
        do {
            let granted = try await store.requestAccess(for: .contacts)
            guard granted else {
                return (false, ["error": "未授予 iPhone 通讯录权限，请在 设置 → 墨序 开启通讯录访问"])
            }
            let keys: [CNKeyDescriptor] = [
                CNContactGivenNameKey as CNKeyDescriptor,
                CNContactFamilyNameKey as CNKeyDescriptor,
                CNContactOrganizationNameKey as CNKeyDescriptor,
                CNContactPhoneNumbersKey as CNKeyDescriptor,
                CNContactEmailAddressesKey as CNKeyDescriptor
            ]
            let pred = CNContact.predicateForContacts(matchingName: q)
            let matches = try store.unifiedContacts(matching: pred, keysToFetch: keys)
            let rows: [[String: Any]] = matches.prefix(12).map { c in
                [
                    "name": "\(c.familyName)\(c.givenName)".trimmingCharacters(in: .whitespaces),
                    "org": c.organizationName,
                    "phones": c.phoneNumbers.map { $0.value.stringValue },
                    "emails": c.emailAddresses.map { String($0.value) }
                ]
            }
            return (true, ["query": q, "count": rows.count, "contacts": rows])
        } catch {
            return (false, ["error": error.localizedDescription])
        }
    }

    static func runShortcut(name: String, inputText: String) -> (Bool, [String: Any]) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return (false, ["error": "请提供快捷指令名称"]) }
        var comps = URLComponents()
        comps.scheme = "shortcuts"
        comps.host = "run-shortcut"
        var items = [URLQueryItem(name: "name", value: clean)]
        if !inputText.isEmpty {
            items.append(URLQueryItem(name: "input", value: "text"))
            items.append(URLQueryItem(name: "text", value: inputText))
        }
        comps.queryItems = items
        guard let url = comps.url else { return (false, ["error": "无法构造快捷指令链接"]) }
        UIApplication.shared.open(url)
        return (true, ["ok": true, "shortcut": clean, "launched": true])
    }
}
