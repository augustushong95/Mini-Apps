import Foundation

/// Everything the app remembers between launches. Versioned so later
/// releases can migrate it. Holds daily totals only: no motion samples.
nonisolated struct SavedState: Codable, Sendable, Equatable {
    static let currentVersion = 1

    var version = SavedState.currentVersion
    var pet = PetProfile()
    var days: [DayRecord] = []
    var scheduler = BreakScheduler()
    var nudges = NudgeHistory()
    var calibration = CalibrationStore()
    var bestScores: [String: Int] = [:]
    var onboarding = OnboardingProgress()
    /// When the state was last written, so a relaunch can tell how long the
    /// app was closed.
    var savedAt: Date?

    /// Keeps a year of history.
    static let maxDays = 400

    func record(for day: PetDay) -> DayRecord? {
        days.last(where: { $0.day == day })
    }

    /// Returns the record for `day`, creating it if needed, and trims old ones.
    mutating func withRecord<T>(for day: PetDay, _ update: (inout DayRecord) -> T) -> T {
        if let index = days.lastIndex(where: { $0.day == day }) {
            return update(&days[index])
        }
        var record = DayRecord(day: day)
        let result = update(&record)
        days.append(record)
        days.sort { $0.day < $1.day }
        if days.count > Self.maxDays {
            days.removeFirst(days.count - Self.maxDays)
        }
        return result
    }
}

nonisolated struct PetProfile: Codable, Sendable, Equatable {
    var name = "Mochi"
    var adoptedOn: PetDay?
    var stage: GrowthStage = .seedling
    var treats = 0
    /// The last whole growth period since adoption that was evaluated.
    var lastEvaluatedPeriod = 0
}

/// One pet day's totals.
nonisolated struct DayRecord: Codable, Sendable, Equatable, Identifiable {
    var day: PetDay
    /// Time at the Mac (input or a headphone wearer at the desk).
    var activeSeconds: Double = 0
    /// Time posture was actually measured.
    var measuredSeconds: Double = 0
    var goodPostureSeconds: Double = 0
    var slouchSeconds: Double = 0
    var breaks = 0
    var gamesPlayed = 0
    var treatsEarned = 0
    var treatsFed = 0
    /// Active time after the wind-down hour.
    var lateSeconds: Double = 0
    /// Happiness when the day was last updated, for history charts.
    var happiness: Int?

    var id: PetDay { day }

    var goodPostureFraction: Double? {
        measuredSeconds >= 60 ? goodPostureSeconds / measuredSeconds : nil
    }
}

nonisolated struct NudgeHistory: Codable, Sendable, Equatable {
    var lastAny: Date?
    var lastPosture: Date?
    var lastBreakInvite: Date?
    var lastWindDown: Date?
    var windDownNight: PetDay?
    var windDownCount = 0
    /// Break invites shown since the last break.
    var invitesThisCycle = 0
}

/// Calibrated "sitting well" head angles, one per display arrangement:
/// people hold their head differently for a laptop screen and a monitor.
nonisolated struct CalibrationStore: Codable, Sendable, Equatable {
    var baselines: [String: PostureBaseline] = [:]
    /// The comfortable range found in the arcade's range check.
    var range: MotionRange?

    func baseline(for arrangement: String) -> PostureBaseline? {
        baselines[arrangement] ?? baselines.values.max(by: { $0.capturedAt < $1.capturedAt })
    }
}

nonisolated struct PostureBaseline: Codable, Sendable, Equatable {
    /// Gravity-derived head pitch and roll, in degrees, when sitting well.
    var pitch: Double
    var roll: Double
    var capturedAt: Date
}

/// How far the user comfortably tilts, in degrees from neutral.
nonisolated struct MotionRange: Codable, Sendable, Equatable {
    var up: Double
    var down: Double
    var left: Double
    var right: Double

    static let `default` = MotionRange(up: 20, down: 22, left: 22, right: 22)
}

nonisolated struct OnboardingProgress: Codable, Sendable, Equatable {
    var completed = false
    var safetyNoteShown = false
    /// Posture nudges stay off until this day, while Mochi learns.
    var nudgesFrom: PetDay?
}

// MARK: - Lenient decoding
//
// `StateStore` gives up on the whole file if any part fails to decode, which
// would cost the user all their history. So every saved type decodes field
// by field: a missing or unreadable field takes its default, and a damaged
// day record is skipped rather than failing the rest. New fields added in
// later versions therefore never break older files, and vice versa.
// Encoding stays synthesized.

extension KeyedDecodingContainer {
    /// The value for `key`, or `fallback` when it's missing or unreadable.
    nonisolated func value<T: Decodable>(_ key: Key, or fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }

    /// An optional value for `key`; nil when it's missing or unreadable.
    nonisolated func optional<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    /// The readable elements of the array at `key`, skipping damaged ones.
    nonisolated func lossyArray<T: Decodable>(_ key: Key) -> [T] {
        guard var items = try? nestedUnkeyedContainer(forKey: key) else { return [] }
        var result: [T] = []
        while !items.isAtEnd {
            if let item = try? items.decode(T.self) {
                result.append(item)
            } else if (try? items.decode(SkippedValue.self)) == nil {
                break
            }
        }
        return result
    }
}

/// Decodes anything, to step over an unreadable array element.
private nonisolated struct SkippedValue: Decodable {
    init(from decoder: Decoder) {}
}

extension SavedState {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = SavedState()
        version = c.value(.version, or: defaults.version)
        pet = c.value(.pet, or: defaults.pet)
        days = c.lossyArray(.days)
        scheduler = c.value(.scheduler, or: defaults.scheduler)
        nudges = c.value(.nudges, or: defaults.nudges)
        calibration = c.value(.calibration, or: defaults.calibration)
        bestScores = c.value(.bestScores, or: defaults.bestScores)
        onboarding = c.value(.onboarding, or: defaults.onboarding)
        savedAt = c.optional(.savedAt)
    }
}

extension PetProfile {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = PetProfile()
        name = c.value(.name, or: defaults.name)
        adoptedOn = c.optional(.adoptedOn)
        stage = c.value(.stage, or: defaults.stage)
        treats = c.value(.treats, or: defaults.treats)
        // Files before the growth periods stored the counter in weeks; start
        // fresh and let the evaluation re-derive progress from the history.
        lastEvaluatedPeriod = c.value(.lastEvaluatedPeriod, or: defaults.lastEvaluatedPeriod)
    }
}

extension DayRecord {
    /// The day itself is required: a record without one is skipped.
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let day = try c.decode(PetDay.self, forKey: .day)
        let defaults = DayRecord(day: day)
        self.day = day
        activeSeconds = c.value(.activeSeconds, or: defaults.activeSeconds)
        measuredSeconds = c.value(.measuredSeconds, or: defaults.measuredSeconds)
        goodPostureSeconds = c.value(.goodPostureSeconds, or: defaults.goodPostureSeconds)
        slouchSeconds = c.value(.slouchSeconds, or: defaults.slouchSeconds)
        breaks = c.value(.breaks, or: defaults.breaks)
        gamesPlayed = c.value(.gamesPlayed, or: defaults.gamesPlayed)
        treatsEarned = c.value(.treatsEarned, or: defaults.treatsEarned)
        treatsFed = c.value(.treatsFed, or: defaults.treatsFed)
        lateSeconds = c.value(.lateSeconds, or: defaults.lateSeconds)
        happiness = c.optional(.happiness)
    }
}

extension NudgeHistory {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = NudgeHistory()
        lastAny = c.optional(.lastAny)
        lastPosture = c.optional(.lastPosture)
        lastBreakInvite = c.optional(.lastBreakInvite)
        lastWindDown = c.optional(.lastWindDown)
        windDownNight = c.optional(.windDownNight)
        windDownCount = c.value(.windDownCount, or: defaults.windDownCount)
        invitesThisCycle = c.value(.invitesThisCycle, or: defaults.invitesThisCycle)
    }
}

extension CalibrationStore {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baselines = c.value(.baselines, or: [:])
        range = c.optional(.range)
    }
}

extension OnboardingProgress {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = OnboardingProgress()
        completed = c.value(.completed, or: defaults.completed)
        safetyNoteShown = c.value(.safetyNoteShown, or: defaults.safetyNoteShown)
        nudgesFrom = c.optional(.nudgesFrom)
    }
}
