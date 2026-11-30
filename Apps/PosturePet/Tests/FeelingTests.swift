import Foundation
import Testing
@testable import PosturePet

/// The steps of feeling (`PetBrain.rung`), and the engine end to end:
/// a slump that lasts aches, then cries once it's been pointed out, and the
/// relief when it's fixed matches how bad it got.
@Suite(.serialized)
struct FeelingTests {
    private func inputs(_ mood: PetMood, _ build: (inout PetBrain.FeelingInputs) -> Void = { _ in }) -> PetBrain.FeelingInputs {
        var inputs = PetBrain.FeelingInputs(mood: mood)
        build(&inputs)
        return inputs
    }

    // MARK: Slumping

    @Test func aSlumpAchesThenCriesOnceNoticed() {
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 60 }) == .mild)
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 5 * 60 }) == .strong)
        // Crying only once the user has been told and stayed down anyway.
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 11 * 60 }) == .strong)
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 11 * 60; $0.slumpNoticed = true }) == .intense)
        // The head is already coming back up: the worst is over.
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 11 * 60; $0.slumpNoticed = true; $0.recovering = true }) == .mild)
    }

    @Test func quietAndGentleKeepDistressToThemselves() {
        let crying = inputs(.slumped) { $0.slouchDuration = 11 * 60; $0.slumpNoticed = true }
        #expect(PetBrain.rung(crying) == .intense)
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 11 * 60; $0.slumpNoticed = true; $0.isQuiet = true }) == .mild)
        #expect(PetBrain.rung(inputs(.slumped) { $0.slouchDuration = 11 * 60; $0.slumpNoticed = true; $0.gentle = true }) == .strong)
        // Gentle only caps distress; joy still goes all the way.
        let radiant = inputs(.happy) { $0.happiness = 95; $0.streak = 4; $0.gentle = true }
        #expect(PetBrain.rung(radiant) == .intense)
    }

    // MARK: Breaks and sleep

    @Test func anOverdueBreakGetsCreakyThenExhausted() {
        #expect(PetBrain.rung(inputs(.tired) { $0.overdueSeconds = 5 * 60 }) == .mild)
        #expect(PetBrain.rung(inputs(.tired) { $0.overdueSeconds = 16 * 60 }) == .strong)
        #expect(PetBrain.rung(inputs(.tired) { $0.overdueSeconds = 31 * 60 }) == .intense)
    }

    @Test func feelingPoorlyWorsensTheLongerItLasts() {
        let interval: TimeInterval = 50 * 60
        #expect(PetBrain.rung(inputs(.sick) { $0.interval = interval; $0.sittingSeconds = interval * 2 + 60 }) == .mild)
        #expect(PetBrain.rung(inputs(.sick) { $0.interval = interval; $0.sittingSeconds = interval * 2 + 16 * 60 }) == .strong)
        #expect(PetBrain.rung(inputs(.sick) { $0.interval = interval; $0.sittingSeconds = interval * 2 + 31 * 60 }) == .intense)
    }

    @Test func sleepinessDeepensTheLaterItGets() {
        #expect(PetBrain.rung(inputs(.sleepy) { $0.minutesLate = 30 }) == .mild)
        #expect(PetBrain.rung(inputs(.sleepy) { $0.minutesLate = 50 }) == .strong)
        #expect(PetBrain.rung(inputs(.sleepy) { $0.minutesLate = 95 }) == .intense)
    }

    // MARK: Happy

    @Test func happinessStepsUpWithStreaksAndGoals() {
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 60 }) == .mild)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 75 }) == .strong)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 90 }) == .strong, "No streak or goal yet")
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 90; $0.streak = 3 }) == .intense)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 90; $0.metBreakGoal = true }) == .intense)
    }

    @Test func happinessStepsHaveALittleSlack() {
        // Once a step is reached it holds 5 points of slack, so Mochi
        // doesn't flicker between steps with every posture reading.
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 66 }, previous: .strong) == .strong)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 64 }, previous: .strong) == .mild)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 66 }, previous: nil) == .mild)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 81; $0.streak = 3 }, previous: .intense) == .intense)
        #expect(PetBrain.rung(inputs(.happy) { $0.happiness = 81; $0.streak = 3 }, previous: nil) == .strong)
    }

    // MARK: Lateness

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_700_000_000))!
    }

    @Test func latenessCountsMinutesPastWindDown() {
        let tenPM = 22 * 60
        #expect(PetBrain.isLate(at(23, 30), windDownMinutes: tenPM))
        #expect(PetBrain.minutesLate(at(23, 30), windDownMinutes: tenPM) == 90)
        #expect(!PetBrain.isLate(at(21, 0), windDownMinutes: tenPM))
        // After midnight the count continues from the evening before.
        #expect(PetBrain.isLate(at(1, 0), windDownMinutes: tenPM))
        #expect(PetBrain.minutesLate(at(1, 0), windDownMinutes: tenPM) == 180)
        // A wind-down set after midnight only counts once reached.
        #expect(!PetBrain.isLate(at(0, 30), windDownMinutes: 60))
        #expect(PetBrain.isLate(at(2, 0), windDownMinutes: 60))
        #expect(PetBrain.minutesLate(at(2, 0), windDownMinutes: 60) == 60)
    }

    // MARK: Engine

    private func acts(for situation: PetSituation) -> Set<PetAct> {
        Set(BehaviorDirector.pool(for: situation).map(\.act))
    }

    @Test func aLongSlumpAchesAndSittingUpBringsMatchingRelief() {
        let rig = TestRig()
        defer { rig.cleanUp() }
        rig.calibrate()
        rig.hold(pitch: -26, seconds: 260)
        rig.engine.tick()
        #expect(rig.engine.mood == .slumped)
        #expect(rig.engine.feeling == .strong)
        #expect(rig.engine.pose.mouth == .grit)
        rig.hold(pitch: 0, seconds: 8)
        #expect(acts(for: .relieved(.strong)).contains(rig.engine.reaction?.act ?? .roll))
    }

    @Test func anIgnoredSlumpEndsInTears() {
        let rig = TestRig()
        defer { rig.cleanUp() }
        rig.calibrate()
        // The posture bubble goes out early in the slump…
        rig.hold(pitch: -26, seconds: 130)
        rig.engine.tick()
        #expect(rig.nudges == [.posture])
        // …and the user stays down anyway.
        rig.hold(pitch: -26, seconds: 640)
        rig.engine.tick()
        #expect(rig.engine.feeling == .intense)
        #expect(rig.engine.pose.sobbing)
        rig.hold(pitch: 0, seconds: 8)
        #expect(acts(for: .relieved(.intense)).contains(rig.engine.reaction?.act ?? .roll))
        rig.engine.tick()
        #expect(rig.engine.mood == .happy)
    }

    @Test func gentleExpressionsStopShortOfTears() {
        let rig = TestRig()
        defer { rig.cleanUp() }
        rig.preferences.gentleExpressions = true
        rig.calibrate()
        rig.hold(pitch: -26, seconds: 130)
        rig.engine.tick()
        rig.hold(pitch: -26, seconds: 640)
        rig.engine.tick()
        #expect(rig.engine.feeling == .strong)
        #expect(!rig.engine.pose.sobbing)
    }

    @Test func takingAnOverdueBreakRelievesHowMuchItHurt() {
        let rig = TestRig()
        defer { rig.cleanUp() }
        rig.engine.debugAddSitting(minutes: 50 + 16)
        #expect(rig.engine.mood == .tired)
        #expect(rig.engine.feeling == .strong)
        rig.engine.recordBreak(.manual)
        #expect(acts(for: .relieved(.strong)).contains(rig.engine.reaction?.act ?? .roll))
        rig.engine.tick()
        #expect(rig.engine.mood == .happy)
    }
}
