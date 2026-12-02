import AVFoundation
import Foundation

/// Optional Tide-style real-time procedural ambient soundscape (ocean surf, night rain, forest wind, soft pink breath).
/// Zero external audio files; velvety low-pass filtered pink noise with smooth fade-in / fade-out.
@MainActor
final class AmbientSoundEngine {
    static let shared = AmbientSoundEngine()

    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private let state = RenderState()

    private(set) var isPlaying = false

    private init() {}

    func setScene(_ scene: AmbientScene) {
        state.setScene(scene)
    }

    func setEnabled(_ enabled: Bool, scene: AmbientScene) {
        state.setScene(scene)
        if enabled {
            start()
        } else {
            stop()
        }
    }

    private func start() {
        if isPlaying {
            state.setTargetGain(0.24)
            return
        }

        let engine = AVAudioEngine()
        let mainMixer = engine.mainMixerNode
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let renderState = self.state
        renderState.setTargetGain(0.24)

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            renderState.render(frames: frames, buffers: abl)
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: mainMixer, format: format)
        mainMixer.outputVolume = 0.85

        do {
            try engine.start()
            self.audioEngine = engine
            self.sourceNode = node
            self.isPlaying = true
        } catch {
            self.isPlaying = false
        }
    }

    private func stop() {
        guard isPlaying else { return }
        state.setTargetGain(0.0)
        isPlaying = false
        let engineToStop = self.audioEngine
        self.audioEngine = nil
        self.sourceNode = nil
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            engineToStop?.stop()
        }
    }
}

/// Thread-safe DSP state accessed from the real-time audio render callback.
private final class RenderState: @unchecked Sendable {
    private let lock = NSLock()
    private var sceneKind: Int = 0 // 0=aurora/soft, 1=ocean, 2=rain, 3=forest
    private var targetGain: Float = 0.0
    private var currentGain: Float = 0.0

    // Paul Kellet pink-noise filter state (L/R slightly decorrelated for spacious stereo feel)
    private var b0L: Float = 0, b1L: Float = 0, b2L: Float = 0, b3L: Float = 0, b4L: Float = 0, b5L: Float = 0, b6L: Float = 0
    private var b0R: Float = 0, b1R: Float = 0, b2R: Float = 0, b3R: Float = 0, b4R: Float = 0, b5R: Float = 0, b6R: Float = 0

    // Warm 1-pole cascaded low-pass states
    private var lp1L: Float = 0, lp2L: Float = 0
    private var lp1R: Float = 0, lp2R: Float = 0

    // Fast xorshift PRNG (allocation-free & realtime-safe)
    private var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var sampleCounter: Double = 0

    func setScene(_ scene: AmbientScene) {
        lock.lock()
        switch scene {
        case .ocean: sceneKind = 1
        case .rain: sceneKind = 2
        case .forest, .autumn: sceneKind = 3
        default: sceneKind = 0
        }
        lock.unlock()
    }

    func setTargetGain(_ gain: Float) {
        lock.lock()
        targetGain = gain
        lock.unlock()
    }

    @inline(__always)
    private func nextWhite() -> Float {
        rng ^= rng << 13
        rng ^= rng >> 7
        rng ^= rng << 17
        let normalized = Float(rng & 0x00FF_FFFF) / Float(0x00FF_FFFF)
        return normalized * 2.0 - 1.0
    }

    @inline(__always)
    private func nextPinkL() -> Float {
        let w = nextWhite()
        b0L = 0.99886 * b0L + w * 0.0555179
        b1L = 0.99332 * b1L + w * 0.0750759
        b2L = 0.96900 * b2L + w * 0.1538520
        b3L = 0.86650 * b3L + w * 0.3104856
        b4L = 0.55000 * b4L + w * 0.5329522
        b5L = -0.7616 * b5L - w * 0.0168980
        let out = (b0L + b1L + b2L + b3L + b4L + b5L + b6L + w * 0.5362) * 0.11
        b6L = w * 0.115926
        return out
    }

    @inline(__always)
    private func nextPinkR() -> Float {
        let w = nextWhite()
        b0R = 0.99886 * b0R + w * 0.0555179
        b1R = 0.99332 * b1R + w * 0.0750759
        b2R = 0.96900 * b2R + w * 0.1538520
        b3R = 0.86650 * b3R + w * 0.3104856
        b4R = 0.55000 * b4R + w * 0.5329522
        b5R = -0.7616 * b5R - w * 0.0168980
        let out = (b0R + b1R + b2R + b3R + b4R + b5R + b6R + w * 0.5362) * 0.11
        b6R = w * 0.115926
        return out
    }

    func render(frames: Int, buffers: UnsafeMutableAudioBufferListPointer) {
        lock.lock()
        let kind = sceneKind
        let goal = targetGain
        lock.unlock()

        guard buffers.count >= 2,
              let ptrL = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let ptrR = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
            return
        }

        let gainStep: Float = 1.0 / (44_100.0 * 0.45)

        for i in 0..<frames {
            if currentGain < goal {
                currentGain = min(goal, currentGain + gainStep)
            } else if currentGain > goal {
                currentGain = max(goal, currentGain - gainStep)
            }

            let t = sampleCounter / 44_100.0
            sampleCounter += 1.0

            let rawL = nextPinkL()
            let rawR = nextPinkR()

            // Shape filter cutoff & gentle natural modulation per scene
            let alpha: Float
            let envMod: Float
            switch kind {
            case 1: // Ocean Tide: slow 8.5s wave swell
                let wave = Float(0.5 + 0.5 * sin(2.0 * .pi * t / 8.5))
                alpha = 0.025 + wave * 0.075
                envMod = 0.55 + wave * 0.65
            case 2: // Night Rain: warm cozy steady patter
                let shimmer = Float(0.5 + 0.5 * sin(2.0 * .pi * t / 5.2))
                alpha = 0.12 + shimmer * 0.04
                envMod = 0.78
            case 3: // Forest Mist: slow swaying evening breeze
                let wind = Float(0.5 + 0.5 * sin(2.0 * .pi * t / 11.0)) * Float(0.7 + 0.3 * sin(2.0 * .pi * t / 4.3))
                alpha = 0.032 + wind * 0.055
                envMod = 0.50 + wind * 0.62
            default: // Aurora / Soft bed: ultra-warm calm air
                let breath = Float(0.5 + 0.5 * sin(2.0 * .pi * t / 9.5))
                alpha = 0.030 + breath * 0.022
                envMod = 0.65 + breath * 0.25
            }

            // Cascaded 2-pole smooth low-pass filter (eliminates harsh hiss completely)
            lp1L += alpha * (rawL - lp1L)
            lp2L += alpha * (lp1L - lp2L)

            lp1R += alpha * (rawR - lp1R)
            lp2R += alpha * (lp1R - lp2R)

            let outGain = currentGain * envMod
            ptrL[i] = max(-0.85, min(0.85, lp2L * outGain))
            ptrR[i] = max(-0.85, min(0.85, lp2R * outGain))
        }
    }
}
