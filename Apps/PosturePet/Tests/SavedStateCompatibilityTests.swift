import Foundation
import Testing
@testable import PosturePet

/// Saved data must survive every app update: a user's history is the one
/// thing they can't get back. These pin the version-1 file format and the
/// lenient decoding that keeps a partly damaged or newer file readable.
struct SavedStateCompatibilityTests {
    /// `PosturePet.json` as version 1 of the app writes it.
    static let version1 = """
    {
      "version": 1,
      "pet": { "name": "Pebble", "adoptedOn": { "year": 2026, "month": 11, "day": 20 },
               "stage": 1, "treats": 7, "lastEvaluatedWeek": 0 },
      "days": [
        { "day": { "year": 2026, "month": 11, "day": 25 }, "activeSeconds": 21600, "measuredSeconds": 14400,
          "goodPostureSeconds": 11000, "slouchSeconds": 3400, "breaks": 4, "gamesPlayed": 2,
          "treatsEarned": 30, "treatsFed": 3, "lateSeconds": 0, "happiness": 88 },
        { "day": { "year": 2026, "month": 11, "day": 26 }, "activeSeconds": 3600, "measuredSeconds": 0,
          "goodPostureSeconds": 0, "slouchSeconds": 0, "breaks": 1, "gamesPlayed": 0,
          "treatsEarned": 0, "treatsFed": 0, "lateSeconds": 120 }
      ],
      "scheduler": { "interval": 3000, "sittingSeconds": 1234, "awaySeconds": 0,
                     "lastTick": "2026-11-26T09:00:00Z", "lastBreakAt": "2026-11-26T08:10:00Z", "phase": "sitting" },
      "nudges": { "lastAny": "2026-11-26T08:00:00Z", "lastPosture": "2026-11-26T07:30:00Z",
                  "windDownCount": 0, "invitesThisCycle": 1 },
      "calibration": { "baselines": { "1512x982": { "pitch": -4.5, "roll": 1.2, "capturedAt": "2026-11-20T10:00:00Z" } },
                       "range": { "up": 20, "down": 24, "left": 21, "right": 23 } },
      "bestScores": { "leafGlide": 34, "puddleHop": 12 },
      "onboarding": { "completed": true, "safetyNoteShown": true, "nudgesFrom": { "year": 2026, "month": 11, "day": 21 } },
      "savedAt": "2026-11-26T09:00:05Z"
    }
    """

    private func decode(_ json: String) throws -> SavedState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SavedState.self, from: Data(json.utf8))
    }

    private func encode(_ state: SavedState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(state)
    }

    @Test func version1FilesKeepEverything() throws {
        let state = try decode(Self.version1)
        #expect(state.pet.name == "Pebble")
        #expect(state.pet.stage == .sprout)
        #expect(state.pet.treats == 7)
        #expect(state.days.count == 2)
        #expect(state.days[0].breaks == 4)
        #expect(state.days[0].happiness == 88)
        #expect(state.days[1].happiness == nil)
        #expect(state.days[1].lateSeconds == 120)
        #expect(state.scheduler.interval == 3000)
        #expect(state.scheduler.sittingSeconds == 1234)
        #expect(state.nudges.invitesThisCycle == 1)
        #expect(state.calibration.baselines["1512x982"]?.pitch == -4.5)
        #expect(state.calibration.range?.down == 24)
        #expect(state.bestScores["leafGlide"] == 34)
        #expect(state.onboarding.completed)
        #expect(state.onboarding.nudgesFrom == PetDay(year: 2026, month: 11, day: 21))
    }

    @Test func savingAndLoadingLosesNothing() throws {
        let state = try decode(Self.version1)
        let again = try JSONDecoder.withISODates.decode(SavedState.self, from: try encode(state))
        #expect(again == state)
    }

    @Test func anEmptyFileIsAFreshStart() throws {
        let state = try decode("{}")
        #expect(state == SavedState())
    }

    @Test func missingSectionsTakeDefaults() throws {
        // An older or hand-trimmed file: only the pet and its days.
        let state = try decode("""
        { "pet": { "name": "Bean" }, "days": [ { "day": { "year": 2026, "month": 1, "day": 2 }, "breaks": 2 } ] }
        """)
        #expect(state.pet.name == "Bean")
        #expect(state.pet.stage == .seedling)
        #expect(state.days.first?.breaks == 2)
        #expect(state.days.first?.activeSeconds == 0)
        #expect(state.scheduler == BreakScheduler())
        #expect(!state.onboarding.completed)
    }

    @Test func aDamagedDayIsSkippedNotEverything() throws {
        let state = try decode("""
        { "pet": { "name": "Bean", "treats": 3 },
          "days": [ { "day": { "year": 2026, "month": 1, "day": 1 }, "breaks": 1 },
                    { "breaks": "lots" },
                    { "day": { "year": 2026, "month": 1, "day": 3 }, "breaks": 5 } ] }
        """)
        #expect(state.pet.treats == 3)
        #expect(state.days.map(\.breaks) == [1, 5])
    }

    @Test func unreadableFieldsFallBackOneByOne() throws {
        let state = try decode("""
        { "pet": { "name": "Bean", "stage": 99, "treats": "many" },
          "scheduler": { "interval": 2700, "phase": "hibernating" },
          "bestScores": "none" }
        """)
        #expect(state.pet.name == "Bean")
        #expect(state.pet.stage == .seedling)
        #expect(state.pet.treats == 0)
        #expect(state.scheduler.interval == 2700)
        #expect(state.scheduler.phase == .sitting)
        #expect(state.bestScores.isEmpty)
    }

    @Test func newerFilesWithUnknownFieldsStillLoad() throws {
        let state = try decode("""
        { "version": 7, "pet": { "name": "Bean", "favouriteColour": "teal" },
          "days": [ { "day": { "year": 2026, "month": 2, "day": 2 }, "breaks": 2, "somethingNew": [1, 2, 3] } ],
          "futureFeature": { "on": true } }
        """)
        #expect(state.pet.name == "Bean")
        #expect(state.days.first?.breaks == 2)
    }

    @Test func theStoreKeepsAPartlyDamagedFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PosturePetCompat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let damaged = Self.version1.replacingOccurrences(of: "\"phase\": \"sitting\"", with: "\"phase\": 42")
        try Data(damaged.utf8).write(to: folder.appending(path: "PosturePet.json"))

        let store = StateStore(folder: folder)
        #expect(store.state.pet.name == "Pebble", "History survives a bad field")
        #expect(store.state.days.count == 2)
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.contains("corrupt") }
        #expect(backups.isEmpty, "Nothing was set aside")
    }
}

private extension JSONDecoder {
    static var withISODates: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
