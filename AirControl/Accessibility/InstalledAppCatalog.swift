import Foundation
import AppKit

struct InstalledAppInfo: Equatable, Sendable {
    let displayName: String
    let normalizedName: String
    let url: URL
}

struct WebAppEntry: Equatable, Sendable {
    let displayName: String
    let url: URL
}

/// Discovers installed .app bundles across standard macOS directories
/// and provides safe allow-listed web app fallbacks (e.g. YouTube) and running app matching.
final class InstalledAppCatalog: @unchecked Sendable {
    static let shared = InstalledAppCatalog()

    private let lock = NSLock()
    private var cachedApps: [InstalledAppInfo] = []
    private var lastScanDate: Date = .distantPast

    private static let friendlyAliases: [String: String] = [
        "chrome": "google chrome",
        "vs code": "visual studio code",
        "vscode": "visual studio code",
        "code": "visual studio code",
        "system preferences": "system settings",
        "mac settings": "system settings",
        "whatsapp": "whatsapp",
        "whats app": "whatsapp",
        "x code": "xcode",
        "you tube": "youtube"
    ]

    static let webApps: [String: WebAppEntry] = [
        "youtube": WebAppEntry(displayName: "YouTube", url: URL(string: "https://www.youtube.com")!),
        "gmail": WebAppEntry(displayName: "Gmail", url: URL(string: "https://mail.google.com")!),
        "google": WebAppEntry(displayName: "Google", url: URL(string: "https://www.google.com")!),
        "chatgpt": WebAppEntry(displayName: "ChatGPT", url: URL(string: "https://chatgpt.com")!),
        "github": WebAppEntry(displayName: "GitHub", url: URL(string: "https://github.com")!),
        "whatsapp web": WebAppEntry(displayName: "WhatsApp Web", url: URL(string: "https://web.whatsapp.com")!)
    ]

    init() {
        refreshIfNeeded(force: true)
    }

    func refreshIfNeeded(force: Bool = false) {
        lock.lock()
        let shouldScan = force || Date().timeIntervalSince(lastScanDate) > 60
        lock.unlock()
        guard shouldScan else { return }

        let home = FileManager.default.homeDirectoryForCurrentUser
        let searchDirs: [URL] = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Library/CoreServices"),
            home.appendingPathComponent("Applications"),
            home.appendingPathComponent("Applications/Chrome Apps.localized")
        ]

        var foundByKey: [String: InstalledAppInfo] = [:]
        let fm = FileManager.default

        for dir in searchDirs {
            guard let contents = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for item in contents where item.pathExtension.lowercased() == "app" {
                let displayName = item.deletingPathExtension().lastPathComponent
                let normalized = Self.normalize(displayName)
                if foundByKey[normalized] == nil {
                    foundByKey[normalized] = InstalledAppInfo(
                        displayName: displayName,
                        normalizedName: normalized,
                        url: item
                    )
                }
            }
        }

        let sorted = foundByKey.values.sorted { $0.normalizedName.count > $1.normalizedName.count }
        lock.lock()
        cachedApps = sorted
        lastScanDate = Date()
        lock.unlock()
    }

    func resolve(spokenName: String) -> InstalledAppInfo? {
        refreshIfNeeded()
        let raw = Self.normalize(spokenName)
        guard !raw.isEmpty else { return nil }
        let target = Self.friendlyAliases[raw] ?? raw

        lock.lock()
        let apps = cachedApps
        lock.unlock()

        if let exact = apps.first(where: { $0.normalizedName == target }) {
            return exact
        }
        if target.count >= 3, let prefix = apps.first(where: { $0.normalizedName.hasPrefix(target) }) {
            return prefix
        }
        if target.count >= 4, let contains = apps.first(where: { $0.normalizedName.contains(target) }) {
            return contains
        }
        return nil
    }

    func resolveWebApp(spokenName: String) -> WebAppEntry? {
        let raw = Self.normalize(spokenName)
        guard !raw.isEmpty else { return nil }
        let target = Self.friendlyAliases[raw] ?? raw
        return Self.webApps[target]
    }

    /// Resolves either an installed Mac .app OR a known web app (like YouTube).
    func resolveOpenableName(spokenName: String) -> String? {
        if let app = resolve(spokenName: spokenName) {
            return app.displayName
        }
        if let web = resolveWebApp(spokenName: spokenName) {
            return web.displayName
        }
        return nil
    }

    /// Finds a currently running regular macOS application matching the spoken name.
    @MainActor
    func resolveRunningApp(spokenName: String) -> NSRunningApplication? {
        let raw = Self.normalize(spokenName)
        guard !raw.isEmpty else { return nil }
        let target = Self.friendlyAliases[raw] ?? raw

        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }

        // 1. Match by resolved installed bundle URL
        if let installed = resolve(spokenName: target),
           let byURL = running.first(where: { $0.bundleURL?.standardizedFileURL == installed.url.standardizedFileURL }) {
            return byURL
        }

        // 2. Match by localizedName
        if let exact = running.first(where: { Self.normalize($0.localizedName ?? "") == target }) {
            return exact
        }
        if target.count >= 3,
           let prefix = running.first(where: { Self.normalize($0.localizedName ?? "").hasPrefix(target) }) {
            return prefix
        }
        if target.count >= 4,
           let contains = running.first(where: { Self.normalize($0.localizedName ?? "").contains(target) }) {
            return contains
        }
        return nil
    }

    static func normalize(_ text: String) -> String {
        let lower = text.lowercased()
        let cleaned = lower.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == " ") ? ch : " "
        }
        return String(cleaned)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
