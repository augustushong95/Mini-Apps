import CoreGraphics

/// Everything that decides how Mochi looks at one moment. Renderers turn a
/// pose into shapes; nothing in here knows how it's drawn.
nonisolated struct PetPose: Equatable, Sendable {
    /// 1 is sitting tall, 0 is fully slumped. Mirrors the user's head pitch.
    var uprightness: Double = 1
    /// Sideways lean in degrees; positive leans toward the viewer's right,
    /// like a mirror image of the user tilting toward their right shoulder.
    var tilt: Double = 0
    var eyes: EyeStyle = .open
    /// How open `.open` eyes are, 0…1.
    var eyeOpenness: Double = 1
    /// Where Mochi looks, each axis −1…1 (positive is right / up).
    var gaze: CGVector = .zero
    var mouth: MouthStyle = .smile
    var blush: Double = 0.7
    /// 0 is a perky leaf, 1 is fully wilted.
    var leafDroop: Double = 0
    /// 0 is healthy, 1 is the pale "under the weather" tint.
    var paleness: Double = 0
    /// 0…1: a blue-grey cast for sadness.
    var gloom: Double = 0
    /// 0…1: a warm rosy glow for joy.
    var flush: Double = 0
    var brows: BrowStyle = .none
    /// 0 none; from 0.25 the eyes well up, from 0.55 tears fall, from 0.85
    /// they stream down both cheeks.
    var tears: Double = 0
    /// 0…1: how hard Mochi trembles, in short bursts.
    var tremble: Double = 0
    /// Crying hiccups: little sobbing squashes.
    var sobbing = false
    var accessories: Set<Accessory> = []
    var stage: GrowthStage = .seedling

    /// Tear thresholds, shared by every renderer.
    static let tearsWell = 0.25
    static let tearsFall = 0.55
    static let tearsStream = 0.85

    enum EyeStyle: Sendable, CaseIterable {
        /// Round eyes; `eyeOpenness` controls how open.
        case open
        /// Upturned "^ ^" arcs.
        case happy
        /// Downturned arcs, asleep.
        case closed
        /// One "^" and one round eye.
        case wink
        /// Sparkly star eyes, for big wins.
        case star
        /// Swirls, after spinning around.
        case dizzy
        /// Big round eyes, surprised or attentive.
        case wide
        /// Big glossy eyes brimming with tears.
        case teary
        /// Squeezed shut in pain: "> <".
        case squeeze
        /// Screwed-up crying eyes.
        case crying
        /// Heart eyes, for pure delight.
        case heart
    }

    enum MouthStyle: Sendable, CaseIterable {
        case smile, grin, flat, frown, wobble, oh
        /// A cat-like "ω".
        case cat
        /// A smile with the tongue poking out.
        case tongue
        /// A big tall "O".
        case yawn
        /// A small round kiss-shaped mouth.
        case pout
        /// Wide open, wailing.
        case wail
        /// Clenched teeth, in pain.
        case grit
        /// A wobbly open mouth, sobbing.
        case sob
        /// A huge open smile with the tongue showing.
        case beam
        /// A deep, unhappy frown.
        case bigFrown
    }

    /// Eyebrows. Mochi has none at rest; they appear with strong feelings.
    enum BrowStyle: Sendable, CaseIterable {
        case none
        /// Inner ends lifted a little.
        case worried
        /// Knitted together, inner ends pulled down.
        case pained
        /// Inner ends lifted steeply.
        case sad
        /// High, happy arches.
        case joyful
        /// Slanted in, for effort (holding a stretch).
        case determined
    }

    enum Accessory: Sendable, Hashable, CaseIterable {
        case zzz, sweat, thermometer, crown, sparkles
        /// Red ache lines by the neck.
        case painMarks
        /// A little storm cloud raining on Mochi.
        case rainCloud
        /// A puddle of tears under Mochi.
        case puddle
        /// A warm glow around Mochi.
        case glow
    }
}

nonisolated enum GrowthStage: Int, CaseIterable, Sendable, Comparable {
    /// Every stage changes how the plant on Mochi's head looks, so growth is
    /// visible every few days instead of once a month.
    case seedling, sprout, leafy, budlet, bud, bloom, fullBloom, goldenBloom

    nonisolated static func < (lhs: GrowthStage, rhs: GrowthStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var name: String {
        switch self {
        case .seedling: "Seedling"
        case .sprout: "Sprout"
        case .leafy: "Leafy"
        case .budlet: "Budlet"
        case .bud: "Bud"
        case .bloom: "Bloom"
        case .fullBloom: "Full Bloom"
        case .goldenBloom: "Golden Bloom"
        }
    }

    var next: GrowthStage? {
        GrowthStage(rawValue: rawValue + 1)
    }
}

extension GrowthStage: Codable {
    /// The name written to saved state. Encoding by name keeps the file
    /// format valid even when stages are added between existing ones.
    nonisolated var codeName: String {
        switch self {
        case .seedling: "seedling"
        case .sprout: "sprout"
        case .leafy: "leafy"
        case .budlet: "budlet"
        case .bud: "bud"
        case .bloom: "bloom"
        case .fullBloom: "fullBloom"
        case .goldenBloom: "goldenBloom"
        }
    }

    /// Files written before the eight stages stored a raw index 0–3 for
    /// seedling/sprout/bud/bloom; those map to the same stages today.
    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let name = try? container.decode(String.self) {
            self = Self.allCases.first { $0.codeName == name } ?? .seedling
            return
        }
        let legacy = (try? container.decode(Int.self)) ?? 0
        let mapped: [GrowthStage] = [.seedling, .sprout, .bud, .bloom]
        self = legacy >= 0 && legacy < mapped.count ? mapped[legacy] : .seedling
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(codeName)
    }
}

extension PetPose {
    /// The same pose with values rounded to steps a viewer can't tell apart,
    /// so tiny sensor jitter doesn't trigger redraws.
    nonisolated var quantized: PetPose {
        var pose = self
        pose.uprightness = (uprightness * 50).rounded() / 50
        pose.tilt = tilt.rounded()
        pose.eyeOpenness = (eyeOpenness * 20).rounded() / 20
        pose.gaze = CGVector(dx: (gaze.dx * 10).rounded() / 10, dy: (gaze.dy * 10).rounded() / 10)
        pose.blush = (blush * 10).rounded() / 10
        pose.leafDroop = (leafDroop * 20).rounded() / 20
        pose.paleness = (paleness * 10).rounded() / 10
        pose.gloom = (gloom * 10).rounded() / 10
        pose.flush = (flush * 10).rounded() / 10
        pose.tears = (tears * 20).rounded() / 20
        pose.tremble = (tremble * 10).rounded() / 10
        return pose
    }
}
