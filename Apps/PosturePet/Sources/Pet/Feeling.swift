import Foundation

/// How strongly Mochi feels its mood. Feelings build in steps the longer a
/// habit lasts (a slump: uneasy → aching → crying) and drop straight back the
/// moment it's fixed. Steps, not a slider, so the pose only changes at a
/// handful of moments rather than with every posture reading.
nonisolated enum Rung: Int, CaseIterable, Comparable, Sendable {
    case mild = 1, strong, intense

    static func < (lhs: Rung, rhs: Rung) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    func capped(at limit: Rung) -> Rung {
        min(self, limit)
    }
}

extension PetMood {
    /// Moods that hurt: their strong and intense steps show real distress.
    nonisolated var isDistress: Bool {
        switch self {
        case .slumped, .tired, .sick: true
        case .happy, .sleepy: false
        }
    }
}

extension PetBrain {
    struct FeelingInputs: Sendable {
        var mood: PetMood
        /// How long the current slump has lasted.
        var slouchDuration: TimeInterval = 0
        /// The head is back up and the slump is about to end.
        var recovering = false
        /// This slump's posture bubble has been shown. Head pitch alone
        /// can't tell a slump from reading a phone or paper, so Mochi only
        /// cries once the user has been told and stayed down anyway.
        var slumpNoticed = false
        var overdueSeconds: TimeInterval = 0
        var sittingSeconds: TimeInterval = 0
        var interval: TimeInterval = 50 * 60
        var minutesLate: Double = 0
        var happiness = 100
        var streak = 0
        var metBreakGoal = false
        var isQuiet = false
        /// The user chose gentle expressions: no streaming tears or wailing.
        var gentle = false
    }

    /// Slumping: aching from 4 minutes, crying from 10.
    static let achingAfter: TimeInterval = 4 * 60
    static let cryingAfter: TimeInterval = 10 * 60
    /// An overdue break: creaky from 15 minutes over, exhausted from 30.
    static let creakyAfter: TimeInterval = 15 * 60
    static let exhaustedAfter: TimeInterval = 30 * 60

    /// The step of the current mood. `previous` adds hysteresis to happiness,
    /// so Mochi doesn't flicker between cheerful and radiant.
    static func rung(_ inputs: FeelingInputs, previous: Rung? = nil) -> Rung {
        var rung: Rung
        switch inputs.mood {
        case .slumped:
            if inputs.recovering {
                rung = .mild
            } else if inputs.slouchDuration >= cryingAfter {
                rung = inputs.slumpNoticed ? .intense : .strong
            } else if inputs.slouchDuration >= achingAfter {
                rung = .strong
            } else {
                rung = .mild
            }
        case .tired:
            rung = steps(inputs.overdueSeconds, creakyAfter, exhaustedAfter)
        case .sick:
            let past = inputs.sittingSeconds - inputs.interval * 2
            rung = steps(past, creakyAfter, exhaustedAfter)
        case .sleepy:
            rung = steps(inputs.minutesLate * 60, 45 * 60, 90 * 60)
        case .happy:
            // A little slack once a step is reached, so it holds steady.
            let slack = previous.map { $0 > .mild ? 5 : 0 } ?? 0
            if inputs.happiness >= 85 - slack, inputs.streak >= 3 || inputs.metBreakGoal {
                rung = .intense
            } else if inputs.happiness >= 70 - slack {
                rung = .strong
            } else {
                rung = .mild
            }
        }
        if inputs.mood.isDistress {
            if inputs.isQuiet {
                // In a call or presenting: Mochi keeps it to itself.
                rung = .mild
            } else if inputs.gentle {
                rung = rung.capped(at: .strong)
            }
        }
        return rung
    }

    private static func steps(_ value: Double, _ strong: Double, _ intense: Double) -> Rung {
        value >= intense ? .intense : (value >= strong ? .strong : .mild)
    }
}
