import Foundation
import Testing
@testable import PosturePet

struct PetVoiceTests {
    /// The synthesized chirp is a well-formed 16-bit mono WAV with one
    /// sample per note-duration of audio.
    @Test func waveDataIsAValidMonoWav() {
        let data = PetVoice.waveData([
            PetVoice.Note(from: 700, to: 1050, duration: 0.08),
            PetVoice.Note(from: 1050, to: 1400, duration: 0.10),
        ], volume: 0.25)

        let samples = Int(0.08 * 22_050) + Int(0.025 * 22_050) + Int(0.10 * 22_050)
        #expect(data.count == 44 + samples * 2)

        #expect(String(decoding: data[0..<4], as: UTF8.self) == "RIFF")
        #expect(String(decoding: data[8..<12], as: UTF8.self) == "WAVE")
        #expect(data.le(22, as: UInt16.self) == 1) // mono
        #expect(data.le(24, as: UInt32.self) == 22_050)
        #expect(String(decoding: data[36..<40], as: UTF8.self) == "data")
    }

    /// At normal loudness the chirp peaks at the cue's volume and nowhere
    /// near clipping.
    @Test func normalVolumeStaysWellBelowClipping() {
        let data = PetVoice.waveData([PetVoice.Note(from: 880, to: 1560, duration: 0.2)], volume: 0.3)
        #expect(data.count > 46)
        var peak: Int16 = 0
        for index in stride(from: 44, to: data.count - 1, by: 2) {
            let sample = Int16(bitPattern: UInt16(data.le(index, as: UInt16.self)))
            peak = max(peak, abs(sample))
        }
        #expect(Int32(peak) <= Int32(Int16.max) * 31 / 100)
    }
}

private extension Data {
    /// Little-endian integer at a byte offset (the WAV header's fields).
    func le<T: FixedWidthInteger>(_ offset: Int, as type: T.Type) -> T {
        withUnsafeBytes { $0.load(fromByteOffset: offset, as: T.self) }.littleEndian
    }
}
