import AVFoundation
import Foundation

/// Mochi's little voice: short chirps synthesized on the fly, so the app
/// ships no audio assets. A cue is one to three notes, each a pitch glide
/// with a quick attack and a soft decay — cute, not beepy.
enum PetVoice {
    /// One sung note: the pitch glides from `from` to `to` over `duration`.
    struct Note: Sendable {
        let from: Double
        let to: Double
        let duration: Double

        init(from: Double, to: Double, duration: Double) {
            self.from = from
            self.to = to
            self.duration = duration
        }

        /// Compact form for the cue tables: `Note(700, 1050, 0.08)`.
        init(_ from: Double, _ to: Double, _ duration: Double) {
            self.init(from: from, to: to, duration: duration)
        }
    }

    /// What the sound goes with, and so how it should feel.
    enum Cue: Sendable {
        /// A nudge bubble (break, posture, wind-down).
        case nudge(NudgeKind)
        /// Mochi speaking its mood: happy chirps rise, distress sinks.
        case mood(PetMood, Rung)
    }

    /// Low sample rate keeps the WAV tiny and the edges soft.
    private static let sampleRate = 22_050

    @MainActor private static var active: [AVAudioPlayer] = []

    /// Sings a cue and returns how long it plays, so the app can show a
    /// "Mochi is talking" indicator for exactly that long. 0 when muted.
    @MainActor @discardableResult
    static func play(_ cue: Cue, enabled: Bool) -> TimeInterval {
        guard enabled else { return 0 }
        let (notes, volume) = sequence(for: cue)
        guard let player = try? AVAudioPlayer(data: waveData(notes, volume: volume)) else { return 0 }
        active = active.filter(\.isPlaying)
        active.append(player)
        player.play()
        #if DEBUG
        DebugLog.log("[PetVoice] playing \(cue), playing=\(player.isPlaying)")
        #endif
        return notes.reduce(0) { $0 + $1.duration } + Double(notes.count - 1) * 0.025
    }

    /// The notes and loudness of each cue. Happy rises and hurries with the
    /// rung; distress sinks and gets longer and softer.
    private static func sequence(for cue: Cue) -> ([Note], Float) {
        switch cue {
        case .nudge(.breakInvite):
            ([Note(880, 1170, 0.09), Note(1170, 1560, 0.11)], 0.30)
        case .nudge(.posture):
            ([Note(660, 880, 0.10)], 0.22)
        case .nudge(.windDown):
            ([Note(520, 390, 0.24)], 0.18)
        case .nudge(.mood):
            ([Note(700, 1000, 0.10)], 0.22)
        case .mood(.happy, .mild):
            ([Note(700, 1050, 0.08), Note(1050, 1400, 0.10)], 0.26)
        case .mood(.happy, .strong):
            ([Note(800, 1200, 0.07), Note(1200, 1600, 0.08), Note(1600, 2000, 0.09)], 0.28)
        case .mood(.happy, .intense):
            ([Note(900, 1350, 0.06), Note(1350, 1800, 0.06), Note(1800, 2400, 0.09)], 0.28)
        case .mood(.tired, .mild):
            ([Note(520, 430, 0.13)], 0.18)
        case .mood(.tired, .strong):
            ([Note(520, 380, 0.17)], 0.20)
        case .mood(.tired, .intense):
            ([Note(500, 320, 0.22)], 0.22)
        case .mood(.slumped, .mild):
            ([Note(560, 450, 0.12)], 0.19)
        case .mood(.slumped, .strong):
            ([Note(560, 400, 0.16)], 0.21)
        case .mood(.slumped, .intense):
            ([Note(540, 340, 0.20)], 0.22)
        case .mood(.sick, .mild):
            ([Note(600, 470, 0.10), Note(470, 420, 0.13)], 0.19)
        case .mood(.sick, .strong):
            ([Note(600, 460, 0.11), Note(460, 380, 0.16)], 0.21)
        case .mood(.sick, .intense):
            ([Note(580, 440, 0.12), Note(440, 340, 0.20)], 0.22)
        case .mood(.sleepy, .mild):
            ([Note(440, 330, 0.26)], 0.15)
        case .mood(.sleepy, .strong):
            ([Note(420, 310, 0.32)], 0.15)
        case .mood(.sleepy, .intense):
            ([Note(400, 290, 0.38)], 0.15)
        }
    }

    /// Renders notes to a 16-bit mono WAV. The pitch glides exponentially
    /// (a sung slide, not a stepped beep), with a second harmonic at 35% for
    /// a rounder tone and a fast attack with a long soft decay.
    static func waveData(_ notes: [Note], volume: Float) -> Data {
        var pcm = [Int16]()
        for (index, note) in notes.enumerated() {
            let count = max(1, Int(note.duration * Double(sampleRate)))
            var phase = 0.0
            for s in 0..<count {
                let t = Double(s) / Double(count)
                let frequency = note.from * pow(note.to / note.from, t)
                phase += 2 * .pi * frequency / Double(sampleRate)
                let envelope = min(t / 0.08, 1) * min((1 - t) / 0.35, 1)
                let wave = (sin(phase) + 0.35 * sin(2 * phase)) / 1.35
                let sample = max(-1, min(1, wave * envelope * Double(volume)))
                pcm.append(Int16((sample * Double(Int16.max)).rounded()))
            }
            if index < notes.count - 1 {
                pcm += [Int16](repeating: 0, count: Int(0.025 * Double(sampleRate)))
            }
        }
        return wav(pcm)
    }

    private static func wav(_ pcm: [Int16]) -> Data {
        let byteCount = pcm.count * 2
        var data = Data(capacity: 44 + byteCount)
        func string(_ value: String) { data.append(contentsOf: value.utf8) }
        func le<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        string("RIFF"); le(UInt32(36 + byteCount)); string("WAVE")
        string("fmt "); le(UInt32(16)); le(UInt16(1)); le(UInt16(1))
        le(UInt32(sampleRate)); le(UInt32(sampleRate * 2))
        le(UInt16(2)); le(UInt16(16))
        string("data"); le(UInt32(byteCount))
        pcm.forEach { le($0) }
        return data
    }
}
