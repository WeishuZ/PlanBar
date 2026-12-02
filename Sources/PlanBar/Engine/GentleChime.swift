import AppKit
import Foundation

/// Synthesizes a calm, warm singing-bowl / soft chime purely in memory (zero external audio assets).
@MainActor
final class GentleChime {
    static let shared = GentleChime()

    private var focusCompleteData: Data?
    private var breakCompleteData: Data?
    private var activeSound: NSSound?

    private init() {}

    func playFocusComplete() {
        let data = focusCompleteData ?? Self.makeSingingBowlWAV(
            baseFreq: 396.0,
            beatDelta: 1.4,
            duration: 3.0,
            gain: 0.24
        )
        focusCompleteData = data
        play(data: data)
    }

    func playBreakComplete() {
        let data = breakCompleteData ?? Self.makeTwoNoteChimeWAV(
            firstFreq: 440.0,
            secondFreq: 528.0,
            duration: 2.4,
            gain: 0.18
        )
        breakCompleteData = data
        play(data: data)
    }

    private func play(data: Data) {
        activeSound?.stop()
        if let sound = NSSound(data: data) {
            sound.volume = 0.85
            activeSound = sound
            sound.play()
        } else {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
    }

    // MARK: - Warm Singing Bowl Synthesis (44.1kHz 16-bit Mono PCM WAV)

    private static func makeSingingBowlWAV(
        baseFreq: Double,
        beatDelta: Double,
        duration: Double,
        gain: Double
    ) -> Data {
        let sampleRate = 44_100
        let count = Int(Double(sampleRate) * duration)
        var samples = [Int16](repeating: 0, count: count)

        let attackSec = 0.030
        let twoPi = 2.0 * Double.pi

        for i in 0..<count {
            let t = Double(i) / Double(sampleRate)

            // Smooth cosine attack to prevent any click
            let attackEnv: Double = t < attackSec
                ? 0.5 * (1.0 - cos(Double.pi * t / attackSec))
                : 1.0

            // Warm singing bowl: fundamental + slight detuned shimmer + gentle overtones
            let env1 = exp(-t * 1.15)
            let env2 = exp(-t * 2.20)
            let env3 = exp(-t * 3.60)

            let f1 = sin(twoPi * baseFreq * t) * 0.55
            let f1Beat = sin(twoPi * (baseFreq + beatDelta) * t) * 0.35
            let f2 = sin(twoPi * (baseFreq * 2.003) * t) * 0.22 * env2
            let f3 = sin(twoPi * (baseFreq * 2.997) * t) * 0.08 * env3

            // Gentle fade-out on final 120ms
            let tailStart = duration - 0.12
            let tailEnv: Double = t > tailStart ? max(0.0, (duration - t) / 0.12) : 1.0

            let raw = ((f1 + f1Beat) * env1 + f2 + f3) * attackEnv * tailEnv * gain
            let clamped = max(-1.0, min(1.0, raw))
            samples[i] = Int16(clamped * 32767.0)
        }

        return encodeMonoWAV(samples: samples, sampleRate: sampleRate)
    }

    private static func makeTwoNoteChimeWAV(
        firstFreq: Double,
        secondFreq: Double,
        duration: Double,
        gain: Double
    ) -> Data {
        let sampleRate = 44_100
        let count = Int(Double(sampleRate) * duration)
        var samples = [Int16](repeating: 0, count: count)

        let twoPi = 2.0 * Double.pi
        let secondOffset = 0.28

        for i in 0..<count {
            let t = Double(i) / Double(sampleRate)
            var val = 0.0

            // First gentle harmonic note
            let a1 = t < 0.025 ? 0.5 * (1.0 - cos(Double.pi * t / 0.025)) : 1.0
            val += (sin(twoPi * firstFreq * t) * 0.7 + sin(twoPi * firstFreq * 2.0 * t) * 0.15)
                * exp(-t * 2.1) * a1

            // Second soft ascending chime
            if t >= secondOffset {
                let dt = t - secondOffset
                let a2 = dt < 0.025 ? 0.5 * (1.0 - cos(Double.pi * dt / 0.025)) : 1.0
                val += (sin(twoPi * secondFreq * dt) * 0.75 + sin(twoPi * (secondFreq + 1.1) * dt) * 0.25)
                    * exp(-dt * 1.55) * a2
            }

            let tailStart = duration - 0.12
            let tailEnv: Double = t > tailStart ? max(0.0, (duration - t) / 0.12) : 1.0

            let clamped = max(-1.0, min(1.0, val * tailEnv * gain))
            samples[i] = Int16(clamped * 32767.0)
        }

        return encodeMonoWAV(samples: samples, sampleRate: sampleRate)
    }

    private static func encodeMonoWAV(samples: [Int16], sampleRate: Int) -> Data {
        let byteRate = UInt32(sampleRate * 2)
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = UInt32(36) + dataSize

        var data = Data()
        data.reserveCapacity(44 + Int(dataSize))

        func appendASCII(_ s: String) {
            data.append(contentsOf: s.utf8)
        }
        func appendLE(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        func appendLE16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendLE(chunkSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendLE(16) // PCM subchunk size
        appendLE16(1) // PCM format
        appendLE16(1) // Mono
        appendLE(UInt32(sampleRate))
        appendLE(byteRate)
        appendLE16(2) // Block align
        appendLE16(16) // Bits per sample
        appendASCII("data")
        appendLE(dataSize)

        samples.withUnsafeBytes { rawBuf in
            data.append(contentsOf: rawBuf)
        }
        return data
    }
}
