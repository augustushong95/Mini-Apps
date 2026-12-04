import Foundation

/// What Mochi says, in its own voice. Several lines per situation so it
/// doesn't repeat itself.
nonisolated enum PetLines {
    static func pool(for mood: PetMood, hour: Int) -> [String] {
        switch mood {
        case .happy:
            var lines = [
                "Feeling bouncy!", "This is nice.", "You're sitting so well!", "La la la…",
                "Got any dewdrops?", "My leaf feels perky!", "Hi there!", "Good posture club!",
            ]
            switch hour {
            case 4..<12: lines += ["Good morning!", "Fresh start today!"]
            case 12..<18: lines += ["Afternoon already?", "Keep it up!"]
            default: lines += ["Cozy evening.", "Almost done?"]
            }
            return lines
        case .tired:
            return ["I'm stiff… play with me?", "Break time?", "My back is creaky.", "Can we move a little?",
                    "Ooh, so stiff.", "A quick game?", "Stretchy time!", "Let's wiggle!"]
        case .slumped:
            return ["My leaf is drooping.", "Sit tall with me?", "Chin up, friend!", "I'm getting squished.",
                    "Shoulders back?", "Heads up!", "Let's sit tall.", "Ooh, low leaf."]
        case .sleepy:
            return ["It's late. Rest soon?", "Yawn… bedtime?", "Zzz…", "Let's call it a day.",
                    "So sleepy…", "Five more minutes?", "Night night soon.", "Cozy dreams…"]
        case .sick:
            return ["I don't feel so good.", "A break would help.", "Achoo!", "Feeling wobbly…",
                    "Need a stretch…", "Bit under the weather.", "Some fresh air?", "Help me feel better?"]
        }
    }

    /// Lines for a mood at a step of feeling. The mild step is the mood's
    /// everyday voice; stronger steps say how it really feels.
    static func pool(for mood: PetMood, rung: Rung, hour: Int) -> [String] {
        switch (mood, rung) {
        case (_, .mild):
            return pool(for: mood, hour: hour)
        case (.happy, .strong):
            return ["What a good day!", "I feel great!", "Bouncy bouncy!", "You're doing great!", "La la la!", "So comfy!"]
        case (.happy, .intense):
            return ["I feel amazing!", "Best day ever!", "YAAAY!!", "I'm glowing!", "So proud of us!", "Happy happy happy!"]
        case (.tired, .strong):
            return ["So creaky… break?", "My back aches…", "Ow, stiff all over.", "I need to move…", "Creak, creak…"]
        case (.tired, .intense):
            return ["I'm so worn out…", "Please, a break…", "*sniff* so tired…", "Everything hurts…", "Can we rest? Please?"]
        case (.slumped, .strong):
            return ["Ow… my neck…", "It's starting to ache.", "Ugh, so heavy…", "My neck hurts…", "Sit up? Please?", "Ouch, ouch…"]
        case (.slumped, .intense):
            return ["It really hurts…", "*sniff*… help me up?", "Waaah… my neck!", "Please sit tall…", "Everything aches…", "*sob*…"]
        case (.sick, .strong):
            return ["I feel awful…", "Brr… so shivery.", "A break, please…", "Not feeling great…", "Achoo… ugh."]
        case (.sick, .intense):
            return ["I feel terrible…", "*sniff*… help…", "Please, rest with me.", "So achy and cold…", "I need a break…"]
        case (.sleepy, .strong):
            return ["So… sleepy…", "Eyes… closing…", "Bed? Please?", "Yaaawn…", "Can't stay awake…"]
        case (.sleepy, .intense):
            return ["Zzz… zzz…", "*snore*", "Mmm… pillow…", "Just… resting eyes…", "Sleepy… so sleepy…"]
        }
    }

    /// A line for a moment, shown briefly after the event.
    static func pool(for situation: PetSituation) -> [String] {
        switch situation {
        case .idle(let mood, let rung): pool(for: mood, rung: rung, hour: 12)
        case .tapped: ["Hehe!", "That tickles!", "Boop!", "Hi!", "Hello you!"]
        case .tappedALot: ["Whoa, dizzy!", "The room is spinning!"]
        case .fed: ["Yum!", "Delicious!", "Thank you!", "Mmm, dewdrop!"]
        case .breakTaken: ["Welcome back!", "Ahh, much better.", "Refreshed!"]
        case .celebrate: ["That was fun!", "We did it!", "Again?", "Yay!"]
        case .breakDue: ["Break time?", "Play with me?", "Stretch with me?"]
        case .relieved(.mild): ["Phew! Better.", "Ahh, that's nice.", "Much better!", "Tall and proud!"]
        case .relieved(.strong): ["Oh, thank you!", "The ache is gone!", "Phew… so much better!"]
        case .relieved(.intense): ["Thank you!! ♥", "I feel brand new!", "You saved me!"]
        case .ecstatic: ["YAAAY!!", "Woohoo!", "We did it!!", "Best. Day. Ever!", "I'm so happy!"]
        case .slumpStarted: ["Oof…", "Sinking…", "Uh-oh, slumping."]
        case .feltSick: ["Achoo!", "Feeling wobbly…"]
        case .dropped: ["Wheee!", "Nice spot!", "Landed!"]
        case .wandering: ["Off I go…", "Roaming…", "This way!"]
        case .airPodsConnected: ["I can feel you!", "Hello, AirPods!"]
        case .airPodsDisconnected: ["Where'd you go?", "Hmm, no AirPods."]
        case .goodMorning: ["Good morning!", "Rise and shine!"]
        case .grew: ["I grew!", "Look at my leaves!"]
        }
    }

    /// A speech bubble's title for a nudge.
    static func bubbleTitles(for kind: NudgeKind) -> [String] {
        switch kind {
        case .breakInvite: ["I'm stiff… play with me?", "Break time!", "A quick game?", "Let's stretch!"]
        case .posture: ["Sit tall with me?", "Chin up!", "My leaf is drooping.", "Shoulders back?"]
        case .windDown: ["Call it a day?", "Bedtime soon?", "It's getting late."]
        // Mood bubbles use the engine's current line instead; these are the
        // fallback if one is built without a title.
        case .mood: ["Hi there!", "How's it going?", "Just saying hi!"]
        }
    }

    /// Picks lines without repeating the previous one.
    struct Rotator: Sendable {
        private(set) var last: String?
        private var rng: SeededRandom

        init(seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
            rng = SeededRandom(seed: seed)
        }

        mutating func next(from pool: [String]) -> String {
            let choices = pool.count > 1 ? pool.filter { $0 != last } : pool
            let line = choices.randomElement(using: &rng) ?? ""
            last = line
            return line
        }
    }
}
