import Foundation
import MenuBarKit
import Testing

/// `AppStoreUpdates` against a stubbed iTunes lookup: noticing a newer
/// version, skipping it, the check cooldown, and the quiet no-op paths. No
/// test here touches the network.
@Suite(.serialized) // one shared URLProtocol stub behind every check
@MainActor
struct UpdateCheckTests {
    private static let suiteName = "PosturePetUpdateCheckTests"
    private static let defaults = UserDefaults(suiteName: suiteName)!

    init() {
        UserDefaults().removePersistentDomain(forName: Self.suiteName)
        Stub.payload = (200, Data())
        Stub.requestCount = 0
    }

    /// Answers every request from a canned payload, counting what was asked.
    private nonisolated final class Stub: URLProtocol {
        nonisolated(unsafe) static var payload: (status: Int, body: Data) = (200, Data())
        nonisolated(unsafe) static var requestCount = 0

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            Self.requestCount += 1
            guard let url = request.url else { return }
            let response = HTTPURLResponse(url: url, statusCode: Self.payload.status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.payload.body)
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private func makeChecker(id: String = "123456", version: String = "1.0",
                             now: @escaping () -> Date = { Date(timeIntervalSinceReferenceDate: 0) }) -> AppStoreUpdates {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        return AppStoreUpdates(
            appStoreID: id,
            currentVersion: version,
            defaults: Self.defaults,
            session: URLSession(configuration: configuration),
            now: now
        )
    }

    private static func lookup(_ version: String, notes: String? = nil) -> Data {
        let notesJSON = notes.map { #""releaseNotes": "\#($0)","# } ?? ""
        return Data(#"{"resultCount": 1, "results": [{\#(notesJSON) "version": "\#(version)"}]}"#.utf8)
    }

    @Test func versionOrdering() {
        #expect(AppStoreUpdates.isVersion("1.1", newerThan: "1.0.9"))
        #expect(AppStoreUpdates.isVersion("1.10", newerThan: "1.9"))
        #expect(AppStoreUpdates.isVersion("2.0", newerThan: "1.99"))
        #expect(AppStoreUpdates.isVersion("1.0.1", newerThan: "1.0"))
        #expect(!AppStoreUpdates.isVersion("1.0", newerThan: "1.0"))
        #expect(!AppStoreUpdates.isVersion("1.0", newerThan: "1.0.0"))
        #expect(!AppStoreUpdates.isVersion("1.0", newerThan: "1.0.1"))
        #expect(!AppStoreUpdates.isVersion("1.0b", newerThan: "1.0"))
        #expect(!AppStoreUpdates.isVersion("", newerThan: "1.0"))
    }

    @Test func aNewerVersionIsNoticedWithPlainNotes() async {
        Stub.payload = (200, Self.lookup("1.1", notes: "<p>Wandering &amp; a voice</p>"))
        let checker = makeChecker()
        await checker.checkNow()
        #expect(checker.available == AppStoreUpdates.Info(version: "1.1", notes: "Wandering & a voice"))
    }

    @Test func upToDateUnlistedAndOlderVersionsStayQuiet() async {
        for payload in [
            Self.lookup("1.0"),  // the running version
            Self.lookup("0.9"),  // the store is behind (CDN cache, say)
            Data(#"{"resultCount": 0, "results": []}"#.utf8),  // not on the store
        ] {
            Stub.payload = (200, payload)
            let checker = makeChecker()
            await checker.checkNow()
            #expect(checker.available == nil)
        }
    }

    @Test func skippingHidesUntilANewerVersionShowsUp() async {
        Stub.payload = (200, Self.lookup("1.1"))
        let checker = makeChecker()
        await checker.checkNow()
        checker.skipCurrentVersion()
        #expect(checker.available == nil)
        await checker.checkNow()
        #expect(checker.available == nil)
        Stub.payload = (200, Self.lookup("1.2"))
        await checker.checkNow()
        #expect(checker.available?.version == "1.2")
    }

    @Test func theFindSurvivesRelaunchesAndDiesWhenCaughtUp() async {
        Stub.payload = (200, Self.lookup("1.1", notes: "Hello"))
        await makeChecker().checkNow()

        // A relaunch (same defaults) remembers without asking again.
        #expect(Stub.requestCount == 1)
        let relaunch = makeChecker()
        #expect(relaunch.available == AppStoreUpdates.Info(version: "1.1", notes: "Hello"))
        #expect(Stub.requestCount == 1)

        // The app itself updated to 1.1: the remembered find isn't ahead
        // anymore, so it's gone.
        let caughtUp = makeChecker(version: "1.1")
        #expect(caughtUp.available == nil)
    }

    @Test func aFailedCheckStaysQuietAndDoesNotCountAsOne() async {
        Stub.payload = (500, Data())
        var clock = Date(timeIntervalSinceReferenceDate: 0)
        let checker = makeChecker(now: { clock })
        await checker.checkNow()
        #expect(checker.available == nil)
        clock += 60
        // The failure recorded no check, so the next automatic trigger
        // tries again instead of waiting out the cooldown.
        await checker.checkIfDue()
        #expect(Stub.requestCount == 2)
    }

    @Test func automaticChecksHonorTheCooldown() async {
        Stub.payload = (200, Self.lookup("1.0"))
        var clock = Date(timeIntervalSinceReferenceDate: 0)
        let checker = makeChecker(now: { clock })
        await checker.checkIfDue()
        #expect(Stub.requestCount == 1)
        clock += 60 * 60 // an hour on: still inside the six-hour cooldown
        await checker.checkIfDue()
        #expect(Stub.requestCount == 1)
        clock += 6 * 60 * 60
        await checker.checkIfDue()
        #expect(Stub.requestCount == 2)
    }

    @Test func withoutAnAppStoreIDNothingIsEverAsked() async {
        Stub.payload = (200, Self.lookup("1.1"))
        let checker = makeChecker(id: "")
        await checker.checkNow()
        await checker.checkIfDue()
        #expect(Stub.requestCount == 0)
        #expect(checker.available == nil)
    }
}
