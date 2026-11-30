import CoreGraphics

/// Mochi's mood, from most to least urgent. `PetBrain` decides which applies.
nonisolated enum PetMood: String, Codable, CaseIterable, Sendable {
    case sleepy, sick, slumped, tired, happy

    var title: String {
        switch self {
        case .happy: "Happy"
        case .tired: "Stiff"
        case .slumped: "Slumping"
        case .sleepy: "Sleepy"
        case .sick: "Under the weather"
        }
    }

    /// A short status line in Mochi's voice.
    var line: String {
        switch self {
        case .happy: "Feeling bouncy!"
        case .tired: "I'm stiff… play with me?"
        case .slumped: "My leaf is drooping."
        case .sleepy: "It's late. Time to rest?"
        case .sick: "I don't feel so good. A break would help."
        }
    }

    var symbol: String {
        switch self {
        case .happy: "sun.max.fill"
        case .tired: "figure.cooldown"
        case .slumped: "arrow.down.forward"
        case .sleepy: "moon.zzz.fill"
        case .sick: "thermometer.medium"
        }
    }
}

/// The user's current posture as Mochi should mirror it.
nonisolated struct PostureMirror: Equatable, Sendable {
    /// 1 tall, 0 slumped.
    var uprightness: Double
    /// Degrees; positive is toward the user's right shoulder.
    var tilt: Double

    static let neutral = PostureMirror(uprightness: 1, tilt: 0)
}

extension PetMood {
    /// Mochi's pose for this mood at a step of feeling. A live posture
    /// reading, when there is one, drives how tall Mochi sits, its lean and
    /// its leaf, except while asleep.
    nonisolated func pose(stage: GrowthStage, posture: PostureMirror?, rung: Rung = .mild) -> PetPose {
        var pose = PetPose()
        pose.stage = stage
        switch (self, rung) {
        // Happy: content, cheerful, radiant.
        case (.happy, .mild):
            pose.eyes = .open
            pose.mouth = .smile
            pose.blush = 0.8
        case (.happy, .strong):
            pose.mouth = .smile
            pose.blush = 1
            pose.flush = 0.25
        case (.happy, .intense):
            pose.mouth = .grin
            pose.blush = 1
            pose.flush = 0.45
            pose.accessories = [.sparkles, .glow]

        // Tired (a break is due): stiff, creaky, exhausted.
        case (.tired, .mild):
            pose.eyeOpenness = 0.62
            pose.mouth = .wobble
            pose.blush = 0.45
            pose.uprightness = 0.82
            pose.brows = .worried
            pose.accessories = [.sweat]
        case (.tired, .strong):
            pose.eyeOpenness = 0.5
            pose.mouth = .grit
            pose.blush = 0.35
            pose.uprightness = 0.78
            pose.brows = .pained
            pose.paleness = 0.15
            pose.tremble = 0.3
            pose.accessories = [.sweat, .painMarks]
        case (.tired, .intense):
            pose.eyes = .teary
            pose.tears = 0.4
            pose.mouth = .wobble
            pose.blush = 0.3
            pose.uprightness = 0.7
            pose.leafDroop = 0.5
            pose.brows = .sad
            pose.gloom = 0.3
            pose.tremble = 0.45
            pose.accessories = [.sweat]

        // Slumping: uneasy, aching, crying.
        case (.slumped, .mild):
            pose.eyeOpenness = 0.8
            pose.gaze = CGVector(dx: 0, dy: -0.8)
            pose.mouth = .frown
            pose.blush = 0.4
            pose.uprightness = 0.2
            pose.brows = .worried
        case (.slumped, .strong):
            pose.eyeOpenness = 0.55
            pose.gaze = CGVector(dx: 0, dy: -0.5)
            pose.mouth = .grit
            pose.blush = 0.35
            pose.uprightness = 0.2
            pose.brows = .pained
            pose.paleness = 0.15
            pose.gloom = 0.1
            pose.tremble = 0.35
            pose.accessories = [.sweat, .painMarks]
        case (.slumped, .intense):
            pose.eyes = .teary
            pose.gaze = CGVector(dx: 0, dy: -0.3)
            pose.tears = 1
            pose.mouth = .sob
            pose.blush = 0.9
            pose.uprightness = 0.2
            pose.brows = .sad
            pose.gloom = 0.45
            pose.tremble = 0.2
            pose.sobbing = true
            pose.accessories = [.rainCloud, .puddle]

        // Sleepy: gentle all the way down.
        case (.sleepy, _):
            pose.eyes = .closed
            pose.mouth = .oh
            pose.blush = 0.55
            pose.uprightness = [0.9, 0.86, 0.8][rung.rawValue - 1]
            pose.leafDroop = [0.45, 0.6, 0.75][rung.rawValue - 1]
            pose.accessories = [.zzz]

        // Under the weather: poorly, shivery, miserable.
        case (.sick, _):
            pose.eyeOpenness = 0.55
            pose.mouth = .wobble
            pose.blush = 0.25
            pose.paleness = 1
            pose.uprightness = 0.7
            pose.leafDroop = 0.6
            pose.brows = .worried
            pose.accessories = [.thermometer]
            if rung >= .strong {
                pose.brows = .pained
                pose.eyeOpenness = 0.5
                pose.tremble = 0.35
                pose.tears = 0.3
            }
            if rung == .intense {
                pose.eyes = .teary
                pose.brows = .sad
                pose.tears = 0.6
                pose.gloom = 0.2
                pose.tremble = 0.45
            }
        }

        if let posture, self != .sleepy {
            pose.uprightness = min(pose.uprightness, posture.uprightness)
            pose.tilt = posture.tilt
            pose.leafDroop = max(pose.leafDroop, 1 - posture.uprightness)
            if posture.uprightness < 0.5 {
                pose.gaze.dy = min(pose.gaze.dy, -0.6)
            }
        } else if self != .sleepy {
            pose.leafDroop = max(pose.leafDroop, 1 - pose.uprightness)
        }
        return pose
    }
}
