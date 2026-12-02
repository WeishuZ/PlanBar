import AppKit
import AVFoundation
import SwiftUI

/// Real cinema nature scenes (seamless 1080p Pexels loops stored locally in Application Support/PlanBar/scenes/)
/// plus user drag-and-drop custom video and pure minimal mode.
enum AmbientScene: String, CaseIterable, Identifiable {
    case autumn = "autumn"
    case forest = "forest"
    case rain = "rain"
    case ocean = "ocean"
    case video = "video"
    case minimal = "minimal"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .autumn: return "秋枫"
        case .forest: return "林光"
        case .rain: return "静雨"
        case .ocean: return "海澜"
        case .video: return "视频"
        case .minimal: return "纯静"
        }
    }

    var icon: String {
        switch self {
        case .autumn: return "sun.max"
        case .forest: return "leaf"
        case .rain: return "cloud.rain"
        case .ocean: return "water.waves"
        case .video: return "film"
        case .minimal: return "circle"
        }
    }

    var soundLabel: String {
        switch self {
        case .autumn: return "秋林微风"
        case .forest: return "林间微风"
        case .rain: return "林中细雨"
        case .ocean: return "海浪潮汐"
        case .video: return "柔润白噪"
        case .minimal: return "柔润白噪"
        }
    }

    var isImmersiveDark: Bool {
        self != .minimal
    }

    /// Calm, unhurried meditative slow-motion playback rate for each scene.
    var playbackRate: Float {
        switch self {
        case .autumn: return 0.65
        case .forest: return 0.65
        case .rain: return 0.65
        case .ocean: return 0.55
        case .video: return 0.72
        case .minimal: return 1.0
        }
    }

    /// Subtle, understated ring accent harmonious with real nature photography (never neon!).
    var ringAccent: Color {
        switch self {
        case .autumn: return Color(red: 0.98, green: 0.85, blue: 0.62)
        case .forest: return Color(red: 0.82, green: 0.95, blue: 0.78)
        case .rain: return Color(red: 0.82, green: 0.92, blue: 0.96)
        case .ocean: return Color(red: 0.80, green: 0.90, blue: 0.96)
        case .video: return Color.white.opacity(0.92)
        case .minimal: return .accentColor
        }
    }

    /// Resolves the local MP4 file URL for built-in curated scenes.
    func builtInVideoURL() -> URL? {
        guard self == .autumn || self == .forest || self == .rain || self == .ocean else {
            return nil
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let localFile = appSupport
            .appendingPathComponent("PlanBar/scenes", isDirectory: true)
            .appendingPathComponent("\(rawValue).mp4")
        if FileManager.default.fileExists(atPath: localFile.path) {
            return localFile
        }
        if let bundled = Bundle.main.url(forResource: rawValue, withExtension: "mp4") {
            return bundled
        }
        return nil
    }
}

// MARK: - Async Pre-Warmed Video Pool + Instant First-Frame Poster Cache (Zero Lag, Zero Black Flash)

@MainActor
final class ScenePlayerPool {
    static let shared = ScenePlayerPool()

    private final class Entry {
        let player: AVQueuePlayer
        let looper: AVPlayerLooper
        var refCount: Int = 0
        var rate: Float

        init(asset: AVURLAsset, rate: Float) {
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 1.0

            let q = AVQueuePlayer(playerItem: item)
            q.isMuted = true
            q.actionAtItemEnd = .none
            q.automaticallyWaitsToMinimizeStalling = false
            q.preventsDisplaySleepDuringVideoPlayback = false
            q.defaultRate = rate

            let l = AVPlayerLooper(player: q, templateItem: item)
            self.player = q
            self.looper = l
            self.rate = rate
        }
    }

    private var entries: [URL: Entry] = [:]
    private var posters: [URL: CGImage] = [:]
    private var didPrewarm = false

    private init() {}

    /// Off-main-thread prewarming of assets + instant poster CGImages so switching scenes responds in <1ms!
    func prewarmBuiltInScenesIfNeeded() {
        guard !didPrewarm else { return }
        didPrewarm = true
        let urls: [(URL, Float)] = [AmbientScene.autumn, .forest, .rain, .ocean].compactMap { scene in
            guard let url = scene.builtInVideoURL() else { return nil }
            return (url, scene.playbackRate)
        }
        for (url, rate) in urls {
            Task.detached(priority: .utility) {
                let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
                _ = try? await asset.load(.tracks, .duration)

                // Extract crisp first frame poster for 0ms instant visual crossfade
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 1280, height: 720)
                let cg = try? await gen.image(at: .zero).image

                await MainActor.run {
                    if let cg {
                        ScenePlayerPool.shared.posters[url] = cg
                    }
                    if ScenePlayerPool.shared.entries[url] == nil {
                        ScenePlayerPool.shared.entries[url] = Entry(asset: asset, rate: rate)
                    }
                }
            }
        }
    }

    func poster(for url: URL) -> CGImage? {
        posters[url]
    }

    func attach(url: URL, rate: Float) -> AVQueuePlayer {
        let entry: Entry
        if let existing = entries[url] {
            entry = existing
        } else {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
            let created = Entry(asset: asset, rate: rate)
            entries[url] = created
            entry = created
        }
        entry.rate = rate
        entry.player.defaultRate = rate
        entry.refCount += 1
        entry.player.playImmediately(atRate: rate)
        return entry.player
    }

    func detach(url: URL) {
        guard let entry = entries[url] else { return }
        entry.refCount = max(0, entry.refCount - 1)
        if entry.refCount == 0 {
            entry.player.pause()
        }
    }
}

// MARK: - Full-Bleed Real-Video Cinema Backdrop (Shared Across All 3 Tabs!)

struct AmbientBackdropView: View {
    let scene: AmbientScene
    let customVideoURL: URL?
    let isFocusing: Bool
    let isBreaking: Bool
    var compactScrim: Bool = false
    var frostedVeil: Bool = false

    private var activeVideoURL: URL? {
        switch scene {
        case .minimal:
            return nil
        case .video:
            if let url = customVideoURL, FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            return AmbientScene.autumn.builtInVideoURL()
        default:
            return scene.builtInVideoURL()
        }
    }

    var body: some View {
        ZStack {
            if scene == .minimal {
                Color(nsColor: .windowBackgroundColor)
            } else if let url = activeVideoURL {
                // Single persistent NSView with instant poster + dual AVPlayerLayer GPU crossfade
                LoopingVideoBackdropView(url: url, playbackRate: scene.playbackRate)

                // Balanced cinema scrim
                let boost = compactScrim ? 0.14 : 0.0
                LinearGradient(
                    colors: [
                        Color.black.opacity((isFocusing ? 0.34 : 0.25) + boost),
                        Color.black.opacity((isFocusing ? 0.42 : 0.28) + boost),
                        Color.black.opacity((isFocusing ? 0.56 : 0.46) + boost)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                RadialGradient(
                    colors: [
                        Color.black.opacity(compactScrim ? 0.12 : 0.06),
                        Color.black.opacity((isFocusing ? 0.38 : 0.24) + (compactScrim ? 0.10 : 0.0))
                    ],
                    center: .center,
                    startRadius: compactScrim ? 70 : 160,
                    endRadius: compactScrim ? 260 : 660
                )

                // Gentle optical frosted blur veil for Roadmap & Overview:
                // Keeps the warm living nature glow softly visible underneath (never oppressive!) while making text razor-sharp
                if frostedVeil {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .opacity(0.76)
                        .transition(.opacity)
                    Color.black.opacity(0.24)
                        .transition(.opacity)
                }

                if isBreaking && !frostedVeil {
                    Color(red: 0.08, green: 0.22, blue: 0.16)
                        .opacity(0.24)
                        .transition(.opacity)
                }
            } else {
                Color(red: 0.08, green: 0.09, blue: 0.10)
            }
        }
        .ignoresSafeArea(edges: compactScrim ? [] : .all)
        .animation(.easeInOut(duration: 0.32), value: frostedVeil)
        .animation(.easeInOut(duration: 0.50), value: isFocusing)
        .animation(.easeInOut(duration: 0.50), value: isBreaking)
    }
}

// MARK: - Instant Zero-Flash Dual-Layer GPU Crossfade Video View

struct LoopingVideoBackdropView: NSViewRepresentable {
    let url: URL
    let playbackRate: Float

    func makeNSView(context: Context) -> CrossfadeVideoNSView {
        let view = CrossfadeVideoNSView()
        view.setVideo(url: url, rate: playbackRate, animated: false)
        return view
    }

    func updateNSView(_ nsView: CrossfadeVideoNSView, context: Context) {
        nsView.setVideo(url: url, rate: playbackRate, animated: true)
    }

    static func dismantleNSView(_ nsView: CrossfadeVideoNSView, coordinator: ()) {
        nsView.detachAll()
    }
}

final class CrossfadeVideoNSView: NSView {
    private let posterA = CALayer()
    private let posterB = CALayer()
    private let videoA = AVPlayerLayer()
    private let videoB = AVPlayerLayer()
    private let slotA = CALayer()
    private let slotB = CALayer()
    private var showingA = true

    private var activeURL: URL?
    private var activeRate: Float = 0.65
    private var attachedURLs: Set<URL> = []
    private var cleanupTask: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let root = CALayer()
        root.backgroundColor = NSColor.black.cgColor
        layer = root

        for (slot, poster, video) in [(slotA, posterA, videoA), (slotB, posterB, videoB)] {
            poster.contentsGravity = .resizeAspectFill
            poster.masksToBounds = true
            video.videoGravity = .resizeAspectFill
            slot.masksToBounds = true
            slot.addSublayer(poster)
            slot.addSublayer(video)
            root.addSublayer(slot)
        }
        slotA.opacity = 1
        slotB.opacity = 0
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        slotA.frame = bounds
        slotB.frame = bounds
        posterA.frame = bounds
        posterB.frame = bounds
        videoA.frame = bounds
        videoB.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let url = activeURL else { return }
        if window == nil {
            detachAllKeepingURL()
        } else if !attachedURLs.contains(url) {
            let player = ScenePlayerPool.shared.attach(url: url, rate: activeRate)
            attachedURLs.insert(url)
            frontPoster.contents = ScenePlayerPool.shared.poster(for: url)
            frontVideo.player = player
        }
    }

    private var frontSlot: CALayer { showingA ? slotA : slotB }
    private var backSlot: CALayer { showingA ? slotB : slotA }
    private var frontPoster: CALayer { showingA ? posterA : posterB }
    private var backPoster: CALayer { showingA ? posterB : posterA }
    private var frontVideo: AVPlayerLayer { showingA ? videoA : videoB }
    private var backVideo: AVPlayerLayer { showingA ? videoB : videoA }

    func setVideo(url: URL, rate: Float, animated: Bool) {
        if activeURL == url && abs(activeRate - rate) < 0.01 {
            return
        }

        let previousURL = activeURL
        activeURL = url
        activeRate = rate

        guard window != nil else {
            detachAllKeepingURL()
            return
        }

        // Cancel pending cleanup and immediately release any stale non-current URLs cleanly
        cleanupTask?.cancel()
        cleanupTask = nil
        for stale in attachedURLs where stale != url && stale != previousURL {
            ScenePlayerPool.shared.detach(url: stale)
            attachedURLs.remove(stale)
        }

        let nextPlayer: AVQueuePlayer
        if attachedURLs.contains(url) {
            nextPlayer = ScenePlayerPool.shared.attach(url: url, rate: rate)
            // Balance refCount since already attached
            ScenePlayerPool.shared.detach(url: url)
        } else {
            nextPlayer = ScenePlayerPool.shared.attach(url: url, rate: rate)
            attachedURLs.insert(url)
        }

        if !animated || previousURL == nil {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            frontPoster.contents = ScenePlayerPool.shared.poster(for: url)
            frontVideo.player = nextPlayer
            frontSlot.opacity = 1
            backSlot.opacity = 0
            backVideo.player = nil
            CATransaction.commit()
            if let previousURL, previousURL != url, attachedURLs.contains(previousURL) {
                ScenePlayerPool.shared.detach(url: previousURL)
                attachedURLs.remove(previousURL)
            }
            return
        }

        // 0ms instant poster + live video GPU crossfade (never shows black, handles rapid clicks cleanly!)
        let incomingSlot = backSlot
        let incomingPoster = backPoster
        let incomingVideo = backVideo
        let outgoingSlot = frontSlot
        let outgoingVideo = frontVideo
        showingA.toggle()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        incomingPoster.contents = ScenePlayerPool.shared.poster(for: url)
        incomingVideo.player = nextPlayer
        incomingSlot.zPosition = 2
        outgoingSlot.zPosition = 1
        incomingSlot.opacity = 0
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.32)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        incomingSlot.opacity = 1
        outgoingSlot.opacity = 0
        CATransaction.commit()

        if let previousURL, previousURL != url {
            cleanupTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self else { return }
                outgoingVideo.player = nil
                if self.activeURL != previousURL, self.attachedURLs.contains(previousURL) {
                    ScenePlayerPool.shared.detach(url: previousURL)
                    self.attachedURLs.remove(previousURL)
                }
            }
        }
    }

    private func detachAllKeepingURL() {
        cleanupTask?.cancel()
        cleanupTask = nil
        for u in attachedURLs {
            ScenePlayerPool.shared.detach(url: u)
        }
        attachedURLs.removeAll()
        videoA.player = nil
        videoB.player = nil
    }

    func detachAll() {
        detachAllKeepingURL()
        activeURL = nil
    }
}
