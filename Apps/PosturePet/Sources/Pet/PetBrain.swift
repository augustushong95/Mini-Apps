import Foundation

/// Mochi's rules: mood, happiness, growth and streaks. Pure functions of the
/// app's state, so every rule is unit-tested.
nonisolated enum PetBrain {
    // MARK: Mood

    struct MoodInputs: Sendable {
        var isLate: Bool
        var posture: PostureState
        var breakPhase: BreakScheduler.Phase
        var sittingSeconds: TimeInterval
        var interval: TimeInterval
    }

    /// Most urgent first: sleepy, sick, slumped, tired, happy.
    static func mood(_ inputs: MoodInputs) -> PetMood {
        if inputs.isLate {
            return .sleepy
        }
        // Sitting through a whole extra interval makes Mochi feel poorly;
        // one break fixes it.
        if inputs.interval > 0, inputs.sittingSeconds >= inputs.interval * 2 {
            return .sick
        }
        if inputs.posture == .slouching {
            return .slumped
        }
        if inputs.breakPhase != .sitting {
            return .tired
        }
        return .happy
    }

    /// Whether `date` falls after the wind-down time and before the pet day
    /// rolls over at 04:00.
    static func isLate(_ date: Date, windDownMinutes: Int, calendar: Calendar = .current) -> Bool {
        minutesLate(date, windDownMinutes: windDownMinutes, calendar: calendar) >= 0
    }

    /// Minutes past the wind-down time, or negative when it hasn't arrived.
    /// After midnight the count continues from the evening before.
    static func minutesLate(_ date: Date, windDownMinutes: Int, calendar: Calendar = .current) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let dayStart = PetDay.startHour * 60
        if minutes < dayStart {
            let eveningStart = windDownMinutes - 24 * 60
            let start = windDownMinutes < dayStart ? windDownMinutes : eveningStart
            return Double(minutes - start)
        }
        return windDownMinutes >= dayStart ? Double(minutes - windDownMinutes) : -1
    }

    // MARK: Happiness

    /// 0–100 for a day: good posture 50%, breaks 40%, stopping on time 10%.
    /// Without enough posture data the other two share the weight.
    /// Mochi starts the day content, not ecstatic. Good habits raise its
    /// happiness slowly; bad habits bite hard, so Mochi flinches before it
    /// smiles and looking after it actually matters.
    static let startingHappiness = 70

    static func happiness(for record: DayRecord, interval: TimeInterval) -> Int {
        var score = Double(startingHappiness)
        // Breaks: taking one is a small delight; missing an owed one stings.
        if interval > 0 {
            let owed = floor(record.activeSeconds / interval)
            score += min(Double(record.breaks), owed) * 4
            score -= max(0, owed - Double(record.breaks)) * 9
        }
        // Posture: 75% good is neutral; worse hurts twice as much as better helps.
        if record.measuredSeconds >= 10 * 60, let posture = record.goodPostureFraction {
            score += posture >= 0.75 ? (posture - 0.75) * 56 : (posture - 0.75) * 112
        }
        // Late hours are heavy; treats are a small cheer.
        score -= record.lateSeconds / 3600 * 18
        score += Double(min(record.treatsFed, 3)) * 1.5
        return Int(max(0, min(100, score)).rounded())
    }

    // MARK: Growth

    /// A day Mochi felt looked after: two breaks, or half the measured time
    /// (at least 30 minutes of it) sitting well.
    static func isCaredDay(_ record: DayRecord) -> Bool {
        if record.breaks >= 2 {
            return true
        }
        return record.measuredSeconds >= 30 * 60 && (record.goodPostureFraction ?? 0) >= 0.5
    }

    /// Growth is checked in short periods so the next stage is never far
    /// away: enough cared days in a period moves Mochi one of eight stages.
    static let growthPeriodDays = 3
    static let caredDaysToGrow = 2

    /// Evaluates every whole growth period since adoption that hasn't been
    /// evaluated, growing one stage for each period with enough cared days.
    /// Never shrinks.
    static func evaluateGrowth(pet: inout PetProfile, days: [DayRecord], today: PetDay) -> Bool {
        guard let adopted = pet.adoptedOn else { return false }
        let completedPeriods = max(0, adopted.days(until: today)) / growthPeriodDays
        var grew = false
        while pet.lastEvaluatedPeriod < completedPeriods {
            let period = pet.lastEvaluatedPeriod
            let start = adopted.adding(days: period * growthPeriodDays)
            let end = adopted.adding(days: (period + 1) * growthPeriodDays)
            let cared = days.filter { $0.day >= start && $0.day < end && isCaredDay($0) }.count
            if cared >= caredDaysToGrow, let next = pet.stage.next {
                pet.stage = next
                grew = true
            }
            pet.lastEvaluatedPeriod += 1
        }
        return grew
    }

    // MARK: Streaks

    static let breakGoal = 3
    /// Less use than this and a day doesn't count either way.
    static let activeDayThreshold: TimeInterval = 30 * 60

    /// Consecutive days meeting the break goal, counting back from today.
    /// Days the Mac was barely used are skipped, not counted as misses.
    /// Today only adds once it's met; it can't break the streak while it's
    /// still in progress.
    static func streak(days: [DayRecord], today: PetDay) -> Int {
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        var count = 0
        if let record = byDay[today], record.breaks >= breakGoal {
            count += 1
        }
        guard let earliest = days.map(\.day).min() else { return count }
        var day = today.adding(days: -1)
        while day >= earliest {
            if let record = byDay[day], record.activeSeconds >= activeDayThreshold {
                if record.breaks >= breakGoal {
                    count += 1
                } else {
                    break
                }
            }
            day = day.adding(days: -1)
        }
        return count
    }
}
