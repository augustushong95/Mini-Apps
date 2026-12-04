import AppKit
import Foundation
import Observation
import OSLog

/// Notices when a newer version of the app is on the App Store, through the
/// public iTunes lookup service (`itunes.apple.com/lookup?id=…`). Installing
/// stays with the App Store: the app detects, mentions and links — nothing
/// more.
///
/// Every part of checking is best-effort. Being offline, an unreachable
/// store or an unreadable answer leaves the app looking up to date: a broken
/// check must never nag with a phantom update. While the app isn't on the
/// store yet (an empty `appStoreID`, or a lookup with no results), checks
/// are silent no-ops.
@MainActor
@Observable
public final class AppStoreUpdates {
    public struct Info: Equatable {
        /// The store's version string, e.g. "1.0.1".
        public let version: String
        /// The "What's New" text, HTML stripped. Release notes are optional.
        public let notes: String?

        public init(version: String, notes: String?) {
            self.version = version
            self.notes = notes
        }
    }

    /// The newer version found on the store, unless the user skipped it.
    /// Survives relaunches, and clears itself once the running app catches
    /// up to it.
    public private(set) var available: Info?
    public private(set) var isChecking = false

    /// The app's numeric Apple ID, as in `macappstore://…/id<appStoreID>`.
    public let appStoreID: String

    /// Automatic checks (launch, wake) run at most this often. A manual
    /// `checkNow` always goes through.
    private static let automaticCooldown: TimeInterval = 6 * 60 * 60

    private let currentVersion: String
    private let session: URLSession
    private let defaults: UserDefaults
    private let now: () -> Date

    /// - Parameters:
    ///   - appStoreID: the numeric Apple ID from App Store Connect. Empty
    ///     until the app is registered; checking is off until then.
    ///   - currentVersion: defaults to the running app's
    ///     `CFBundleShortVersionString`.
    ///   - defaults: where the remembered update, the skip and the last
    ///     check live; tests pass their own suite.
    ///   - session: tests stub this; production gets a bare ephemeral one.
    ///   - now: injectable clock for cooldown tests.
    public init(appStoreID: String,
                currentVersion: String? = nil,
                defaults: UserDefaults = .standard,
                session: URLSession? = nil,
                now: @escaping () -> Date = Date.init) {
        self.appStoreID = appStoreID
        self.currentVersion = currentVersion
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? ""
        self.defaults = defaults
        self.session = session ?? Self.makeSession()
        self.now = now
        restore()
    }

    // MARK: Checking

    /// Checks unless an automatic check succeeded recently.
    public func checkIfDue() async {
        if let last = defaults.object(forKey: Key.lastCheck) as? Date,
           now().timeIntervalSince(last) < Self.automaticCooldown { return }
        await checkNow()
    }

    /// Checks now, whatever the cooldown. For the menu's
    /// "Check for Updates…".
    public func checkNow() async {
        guard !appStoreID.isEmpty, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            var request = URLRequest(url: URL(string: "https://itunes.apple.com/lookup?id=\(appStoreID)")!)
            request.timeoutInterval = 10
            let (data, _) = try await session.data(for: request)
            let lookup = try JSONDecoder().decode(Lookup.self, from: data)
            // Any answer that parses counts as a check, whatever it said.
            defaults.set(now(), forKey: Key.lastCheck)
            guard let entry = lookup.results.first,
                  Self.isVersion(entry.version, newerThan: currentVersion) else {
                // Up to date, or not on the store: forget anything older we
                // remembered from a previous run.
                defaults.removeObject(forKey: Key.availableVersion)
                defaults.removeObject(forKey: Key.availableNotes)
                available = nil
                return
            }
            guard entry.version != defaults.string(forKey: Key.skippedVersion) else {
                available = nil
                return
            }
            let notes = Self.plainText(entry.releaseNotes)
            available = Info(version: entry.version, notes: notes)
            defaults.set(entry.version, forKey: Key.availableVersion)
            if let notes {
                defaults.set(notes, forKey: Key.availableNotes)
            } else {
                defaults.removeObject(forKey: Key.availableNotes)
            }
        } catch {
            // Offline, or the store shrugged. Stay quiet and say nothing:
            // the next launch or wake tries again.
            Logger.menuBarKit.debug("Update check failed: \(error)")
        }
    }

    /// Hides `available` until a newer version than it shows up.
    public func skipCurrentVersion() {
        guard let version = available?.version else { return }
        defaults.set(version, forKey: Key.skippedVersion)
        available = nil
    }

    /// Opens the app's App Store page — the place an update is actually
    /// installed from.
    public func openAppStorePage() {
        guard let url = URL(string: "macappstore://apps.apple.com/app/id\(appStoreID)") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Numeric segment comparison: 1.9 < 1.10, 1.0 = 1.0.0. Anything that
    /// doesn't parse never counts as newer — nagging on garbage must be
    /// impossible.
    public static func isVersion(_ candidate: String, newerThan baseline: String) -> Bool {
        func segments(_ version: String) -> [Int] {
            version.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        }
        let candidateSegments = segments(candidate)
        let baselineSegments = segments(baseline)
        for (candidate, baseline) in zip(candidateSegments, baselineSegments) where candidate != baseline {
            return candidate > baseline
        }
        // Equal so far: only trailing non-zero segments ("1.0.1" vs "1.0")
        // can still make the candidate newer.
        return candidateSegments.dropFirst(baselineSegments.count).contains(where: { $0 > 0 })
    }

    // MARK: Private

    private enum Key {
        static let lastCheck = "AppStoreUpdates.LastCheck"
        static let availableVersion = "AppStoreUpdates.AvailableVersion"
        static let availableNotes = "AppStoreUpdates.AvailableNotes"
        static let skippedVersion = "AppStoreUpdates.SkippedVersion"
    }

    /// Brings back what a previous run found, if it's still ahead of this
    /// version and not skipped. The stored version can't outlive the app
    /// catching up to it.
    private func restore() {
        guard let stored = defaults.string(forKey: Key.availableVersion),
              Self.isVersion(stored, newerThan: currentVersion),
              stored != defaults.string(forKey: Key.skippedVersion) else {
            defaults.removeObject(forKey: Key.availableVersion)
            defaults.removeObject(forKey: Key.availableNotes)
            return
        }
        available = Info(version: stored, notes: defaults.string(forKey: Key.availableNotes))
    }

    /// The lookup's release notes are HTML; keep just the words.
    private static func plainText(_ html: String?) -> String? {
        guard let html, !html.isEmpty else { return nil }
        var text = html.replacingOccurrences(of: #"<[^>]*>"#, with: " ", options: .regularExpression)
        for (entity, plain) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                                ("&#39;", "'"), ("&#x27;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: plain)
        }
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        return URLSession(configuration: configuration)
    }

    private struct Lookup: Decodable {
        var results: [Entry] = []
        struct Entry: Decodable {
            var version: String = ""
            var releaseNotes: String?
        }
    }
}
