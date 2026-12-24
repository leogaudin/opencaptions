import AVFoundation
import CoreImage
import OpenCaptionsKit
import QuartzCore

/// The preview's drawing and its caption state, shared by the iPhone's UIKit host and the Mac's AppKit one:
/// the player's layer with the caption engine's picture over it, the live drag and pinch, the centre guides.
/// A host owns a view, hands this its layer, tells it the size, and turns its own gestures into the intents
/// below (`tap`, `doubleTap`, the drag's and the pinch's). CALayer, AVPlayerLayer and CoreImage are the same on
/// both platforms, so nothing here knows which one it is on, and every calculation is `CaptionGestures`'s.
@MainActor
final class PreviewCore {
    private let playerLayer: AVPlayerLayer
    /// The caption's picture, which moves and scales with the fingers. The watermark's place is cut out of it
    /// by a mask that moves with it, so the picture carries no mark and the one on `markLayer`, still, is
    /// the only one: moving or scaling the caption leaves the watermark where it is.
    private let overlay = CALayer()
    private let markLayer = CALayer()
    private let hole = CAShapeLayer()
    /// The turned-over layer all the others are in, for a host that is flipped.
    private var container: CALayer?
    private var markRect: FrameRect?
    private let player: AVPlayer
    private let engine = CaptionEngine.shared
    private let ciContext = CIContext()
    nonisolated(unsafe) private var timeObserver: Any?

    var onTogglePlay: () -> Void = {}
    var onMark: () -> Void = {}
    var onAdjust: ((x: Double, y: Double)?, Int?) -> Void = { _, _ in }
    var onEditWord: (Int) -> Void = { _ in }
    /// Told when the engine's picture has been put on screen (the UI tests wait for it).
    var onDrawn: () -> Void = {}
    /// How many fingers the host's pinch has down, for the moment when a drag hands over to a pinch.
    var pinchTouches: () -> Int = { 0 }
    /// How far above SDR white the screen the preview is on can show, which the host reads when asked: an HDR
    /// caption is drawn no brighter than this, or its colours clip and look saturated. A phone's is far
    /// enough that the caption's own white level is the limit.
    var hdrHeadroom: () -> Double = { CaptionFrame.hdrWhiteScale }
    /// Device pixels per point of the screen the preview is on: set by the host.
    var screenScale: CGFloat = 2

    /// The view's size, as the host laid it out.
    private(set) var bounds = CGRect.zero

    // The scene the engine holds is rebuilt when any of this changes. Cheap to compare, because this
    // is asked on every update of the view: the project's own stamp stands for its words, and what is
    // compared is never the transcript itself.
    private struct SceneKey: Equatable {
        var project: UUID
        var stamp: Date
        var style: StyleConfig
        var offsetMs: Int
        var watermark: String?
        var segments: Int
        var width: Int
        var height: Int
    }
    private var sceneKey: SceneKey?
    private var generation = 0
    private var ready = false
    private var suspended = false
    private var isPlaying = false
    /// An HDR video's captions are drawn brighter than SDR white (see `CaptionFrame.hdrWhiteScale`).
    private var hdr = false
    private var style: StyleConfig?
    private var frameSize = CGSize.zero
    private var caption: ActiveCaption?
    private var drawing = false
    private var pendingTime: Double?
    private var dragStart: (x: Double, y: Double)?
    /// Where the dragging finger went down, and the caption it went down on. A pan's translation is
    /// reported from where it was recognised, which can be well after the finger landed (right after a
    /// tap, while the double tap is still possible), so a drag is measured from here.
    private var touchDown: (point: CGPoint, caption: FrameRect?)?

    /// What a drag or a pinch has settled on so far (nil: not touched). The caption layer follows the
    /// fingers by being moved and scaled (the picture the engine already drew, so nothing for the
    /// engine to do), and this is committed once, when they lift. Changing the style on every touch
    /// event made the engine lay the whole transcript out again each time, while it was drawing the
    /// playing video.
    private struct Live {
        var position: (x: Double, y: Double)?
        var fontSize: Int?
    }
    private var live = Live()
    private var panning = false
    private var pinching = false
    private var waitingForFingers = false
    /// Where the dragging finger last was, relative to where it went down, while it was alone.
    private var lastTravel = CGPoint.zero
    private var pinchStartSize = 0
    /// Where the caption and how big it was in the scene that drew the picture on screen, by the
    /// scene's generation. The layer is moved and scaled by the difference between this and where
    /// the caption now should be (the fingers', or the committed style's), so it is right whatever
    /// order the engine's pictures arrive in: there is no state to reset when a new one does.
    private struct Placement { var x: Double; var y: Double; var fontSize: Int }
    private var placements: [Int: Placement] = [:]
    private var drawnGeneration = 0
    private let verticalGuide = CALayer()
    private let horizontalGuide = CALayer()
    /// The lines the caption is on while it is dragged (across, down), to tick when it comes to a new one.
    private var snappedLine: (across: Double?, down: Double?) = (nil, nil)
    /// How close the caption's centre comes to a centre line of the video before it snaps, in points.
    private static let snapPull = 8.0

    /// Puts the preview's layers on `host`, the layer of the view that shows them. `flipped` is for a host
    /// whose layer has its origin at the bottom (a Mac view): the layers are then laid out from the top, as the
    /// engine and the gestures measure, inside a container that is turned over, and each is turned back so that
    /// its picture is the right way up.
    init(player: AVPlayer, host: CALayer, flipped: Bool = false) {
        self.player = player
        playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspect
        let parent: CALayer
        if flipped {
            let container = CALayer()
            container.isGeometryFlipped = true
            host.addSublayer(container)
            self.container = container
            parent = container
        } else {
            parent = host
        }
        parent.addSublayer(playerLayer)
        overlay.contentsGravity = .resize
        overlay.magnificationFilter = .trilinear
        overlay.mask = hole
        hole.fillRule = .evenOdd
        hole.fillColor = CGColor(gray: 0, alpha: 1)
        markLayer.contentsGravity = .resize
        markLayer.magnificationFilter = .trilinear
        parent.addSublayer(overlay)
        parent.addSublayer(markLayer)
        for guide in [verticalGuide, horizontalGuide] {
            guide.backgroundColor = CGColor(gray: 1, alpha: 0.9)
            guide.shadowColor = CGColor(gray: 0, alpha: 1)
            guide.shadowOpacity = 0.35
            guide.shadowRadius = 0.5
            guide.shadowOffset = .zero
            guide.isHidden = true
            parent.addSublayer(guide)
        }
        if flipped {
            for layer in [playerLayer, overlay, markLayer, hole, verticalGuide, horizontalGuide] {
                layer.isGeometryFlipped = true
            }
        }

        // The player's own clock: every frame while playing, and on a seek.
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 60), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.requestDraw(at: time.seconds) }
        }
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
    }

    /// The host's size changed: the layers follow it.
    func layOut(in size: CGSize) {
        bounds = CGRect(origin: .zero, size: size)
        container?.frame = bounds
        playerLayer.frame = bounds
        // Not `frame`, which means nothing while the layer is being transformed.
        hole.frame = CGRect(origin: .zero, size: bounds.size)
        overlay.bounds = CGRect(origin: .zero, size: bounds.size)
        overlay.position = CGPoint(x: bounds.midX, y: bounds.midY)
        placeMark()
        // The scene is sized to the view, so a new size lays it out again.
        if let lastProject, let lastFonts {
            configure(project: lastProject, fonts: lastFonts, suspended: suspended, isPlaying: isPlaying, watermark: lastWatermark)
        }
    }

    private var lastProject: Project?
    private var lastFonts: FontCache?
    private var lastWatermark: String?
    private var lastFallbacks: [String] = []
    private var rescening = false
    private var wantedSize: Int?

    func configure(project: Project, fonts: FontCache, suspended: Bool, isPlaying: Bool, watermark: String?) {
        lastProject = project
        lastWatermark = watermark
        lastFonts = fonts
        // An export replaced the engine's scene; ours must be laid out again.
        if self.suspended, !suspended { sceneKey = nil }
        self.suspended = suspended
        self.isPlaying = isPlaying
        let isHDR = project.hdrTransfer != nil
        if isHDR != hdr {
            hdr = isHDR
            overlay.wantsExtendedDynamicRangeContent = isHDR
            markLayer.wantsExtendedDynamicRangeContent = isHDR
            sceneKey = nil  // draw it again in the new format
        }
        style = project.styleConfig
        // Laid over the video with the look's blend, as the export lays it; the mark is drawn over it. A free
        // tier can only try a blend: its marked video is never saved with one (`Entitlements.locks(styleOf:)`).
        let blend = project.styleConfig.blend.compositingFilter
        if (overlay.compositingFilter as? String) != blend { overlay.compositingFilter = blend }
        applyLive()
        guard let transcript = project.transcript, bounds.width > 0, bounds.height > 0 else { return }

        // Drawn at the size it is shown at, whatever the video's own: the captions are vector, so a
        // low-resolution video still gets sharp ones, and layout is proportional to frame height, so
        // this is the export's picture at screen size.
        let ratio = Double(project.videoWidth ?? 1080) / Double(project.videoHeight ?? 1920)
        let scale = min(screenScale, 2)
        let height = max(2, Int(min(2160, bounds.height * scale).rounded()))
        let width = max(2, Int((Double(height) * ratio).rounded()))
        frameSize = CGSize(width: width, height: height)

        let key = SceneKey(
            project: project.id, stamp: project.updatedAt, style: project.styleConfig,
            offsetMs: project.captionOffsetMs, watermark: watermark, segments: transcript.segments.count, width: width, height: height)
        guard key != sceneKey else { return }
        sceneKey = key
        ready = false
        generation += 1
        let mine = generation
        let style = project.styleConfig
        placements[mine] = Placement(x: style.positionX, y: style.positionY, fontSize: style.fontSize)
        placements = placements.filter { $0.key > mine - 6 }
        let offsetMs = project.captionOffsetMs
        Task { [engine] in
            let fallbacks = await engine.ensureFonts(for: transcript, style: style, cache: fonts)
            guard mine == generation else { return }
            lastFallbacks = fallbacks
            try? await engine.setScene(
                transcript: transcript, style: style, width: width, height: height, captionOffsetMs: offsetMs,
                watermark: watermark, fallbackFonts: fallbacks)
            guard mine == generation else { return }
            ready = true
            requestDraw(at: player.currentTime().seconds)
        }
    }

    /// While a pinch is going on, lays the caption out again at the size it asks for, so that what is on
    /// screen is the engine's own picture of that size (where it wraps, how it is kept inside the frame),
    /// not only the old picture scaled, which is what the caption would jump away from when released.
    /// The scaled picture still bridges the moments the engine takes. The newest size wins.
    private func layOutAgain(fontSize: Int) {
        wantedSize = fontSize
        guard !rescening, let project = lastProject else { return }
        rescening = true
        Task { [engine] in
            defer { rescening = false }
            while let size = wantedSize, pinching, let transcript = project.transcript {
                wantedSize = nil
                var style = project.styleConfig
                style.fontSize = size
                if let position = live.position { (style.positionX, style.positionY) = position }
                generation += 1
                let mine = generation
                placements[mine] = Placement(x: style.positionX, y: style.positionY, fontSize: size)
                placements = placements.filter { $0.key > mine - 6 }
                try? await engine.setScene(
                    transcript: transcript, style: style, width: Int(frameSize.width), height: Int(frameSize.height),
                    captionOffsetMs: project.captionOffsetMs, watermark: lastWatermark, fallbackFonts: lastFallbacks)
                guard mine == generation else { continue }
                ready = true
                requestDraw(at: player.currentTime().seconds)
            }
        }
    }

    /// Draws the frame for `time`, one at a time; a newer request replaces one waiting.
    private func requestDraw(at time: Double) {
        guard ready, !suspended, time.isFinite else { return }
        if drawing {
            pendingTime = time
            return
        }
        drawing = true
        Task { [engine] in
            var next: Double? = time
            while let t = next {
                pendingTime = nil
                // The scene that draws this frame, even if a newer one is set while it is drawn.
                let sceneOfFrame = generation
                let frame = await engine.render(at: t)
                let active = await engine.activeCaption()
                let mark = await engine.watermarkRect()
                if !suspended {
                    caption = active
                    drawnGeneration = sceneOfFrame
                    if let frame {
                        let image = hdr ? frame.hdrCGImage(using: ciContext, whiteScale: min(CaptionFrame.hdrWhiteScale, max(1, hdrHeadroom()))) : frame.cgImage(using: ciContext)
                        // At once: a layer fades to a new picture by itself, which laid each frame's caption
                        // over the ones before it.
                        CATransaction.begin()
                        CATransaction.setDisableActions(true)
                        overlay.contents = image
                        markLayer.contents = image
                        CATransaction.commit()
                    }
                    markRect = mark
                    placeMark()
                    if frame != nil { onDrawn() }
                    applyLive()
                }
                next = pendingTime
            }
            drawing = false
        }
    }

    // MARK: Intents

    /// A point in the view as frame pixels, the engine's coordinates.
    private func framePoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * frameSize.width / bounds.width, y: p.y * frameSize.height / bounds.height)
    }

    /// A press or touch has landed on the picture, before it is known to be a drag: where it landed, and the
    /// caption it landed on.
    func touchLanded(at point: CGPoint) {
        touchDown = (point, caption?.bounds)
    }

    /// A tap on the mark asks about it (it is a free tier's); anywhere else it plays or pauses.
    func tap(at point: CGPoint) {
        if !markLayer.isHidden, markLayer.frame.insetBy(dx: -12, dy: -12).contains(point) { onMark() } else { onTogglePlay() }
    }

    func doubleTap(at point: CGPoint) {
        guard !isPlaying, let caption,
            let index = CaptionGestures.wordIndex(at: framePoint(point), in: caption)
        else { return }
        onEditWord(index)
    }

    // MARK: Live drag and pinch

    /// Moves and scales the caption layer from where the picture on screen has the caption to where it
    /// should be: where the fingers have taken it, or else where the style puts it. Settled, the two
    /// are the same and the layer is not transformed.
    private func applyLive() {
        var transform = CGAffineTransform.identity
        if let style, let drawn = placements[drawnGeneration], drawn.fontSize > 0, bounds.width > 0 {
            let target = live.position ?? (style.positionX, style.positionY)
            let size = live.fontSize ?? style.fontSize
            let scale = CGFloat(size) / CGFloat(drawn.fontSize)
            let centre = drawnCentre(drawn)
            var offset = CGSize(width: (target.0 - drawn.x) * bounds.width, height: (target.1 - drawn.y) * bounds.height)
            // Where the engine will put the block, which at a big size is held inside the frame, not under the finger.
            if let box = caption?.bounds, frameSize.width > 0, frameSize.height > 0 {
                let k = CGSize(width: bounds.width / frameSize.width, height: bounds.height / frameSize.height)
                // Both ends by the same rule, so that a caption at rest has no offset at all.
                func moved(_ to: Double, _ from: Double, _ extent: Double, _ limit: Double, anchor: BlockAnchor) -> CGFloat {
                    CGFloat(
                        CaptionGestures.blockCentre(position: to, extent: extent * Double(scale), limit: limit, anchor: anchor)
                            - CaptionGestures.blockCentre(position: from, extent: extent, limit: limit, anchor: anchor))
                }
                // Across, a block aligned left or right is held by that edge; down it is always by its middle.
                offset = CGSize(
                    width: moved(target.0, drawn.x, box.width * k.width, bounds.width, anchor: style.align.anchor),
                    height: moved(target.1, drawn.y, box.height * k.height, bounds.height, anchor: .middle))
            }
            transform = CaptionGestures.liveTransform(offset: offset, scale: scale, pivot: centre, in: overlay.bounds.size)
        }
        guard !CATransform3DEqualToTransform(overlay.transform, CATransform3DMakeAffineTransform(transform)) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlay.setAffineTransform(transform)
        CATransaction.commit()
    }

    /// The watermark on its own layer, showing its part of the picture, and the hole for it in the caption's.
    private func placeMark() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let r = markRect, frameSize.width > 0, frameSize.height > 0, bounds.width > 0 else {
            markLayer.isHidden = true
            hole.path = nil
            overlay.mask = nil
            return
        }
        let k = CGSize(width: bounds.width / frameSize.width, height: bounds.height / frameSize.height)
        let rect = CGRect(x: r.x * k.width, y: r.y * k.height, width: r.width * k.width, height: r.height * k.height)
        markLayer.frame = rect
        markLayer.contentsRect = CGRect(
            x: r.x / frameSize.width, y: r.y / frameSize.height,
            width: r.width / frameSize.width, height: r.height / frameSize.height)
        markLayer.isHidden = false
        let path = CGMutablePath()
        path.addRect(bounds)
        path.addRect(rect)
        hole.path = path
        overlay.mask = hole
    }

    /// The middle of the caption as drawn, in points: where a pinch scales from.
    private func drawnCentre(_ drawn: Placement) -> CGPoint {
        if let box = caption?.bounds, frameSize.width > 0, frameSize.height > 0 {
            return CGPoint(
                x: (box.x + box.width / 2) * bounds.width / frameSize.width,
                y: (box.y + box.height / 2) * bounds.height / frameSize.height)
        }
        return CGPoint(x: drawn.x * bounds.width, y: drawn.y * bounds.height)
    }

    /// When the last finger is up, commit what they settled on, once.
    private func settleIfIdle() {
        guard !panning, !pinching else { return }
        // The drag ends the moment a second finger lands, a little before the pinch is recognised.
        // Committing then would redraw the caption where the drag left it while the pinch scales it
        // about the old place: it would jump and come back. The pinch commits both when it ends.
        if pinchTouches() >= 2 {
            guard !waitingForFingers else { return }
            waitingForFingers = true
            Task { @MainActor in
                while pinchTouches() >= 2, !pinching {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                waitingForFingers = false
                settleIfIdle()
            }
            return
        }
        verticalGuide.isHidden = true
        horizontalGuide.isHidden = true
        snappedLine = (nil, nil)
        let (position, size) = (live.position, live.fontSize)
        live = Live()
        guard position != nil || size != nil else {
            applyLive()
            return
        }
        // The style is what the layer is placed by from here, until the engine's picture of it arrives.
        if let position { style?.positionX = position.x; style?.positionY = position.y }
        if let size { style?.fontSize = size }
        applyLive()
        onAdjust(position, size)
    }

    func pinchBegan() {
        guard let style else { return }
        pinching = true
        pinchStartSize = style.fontSize
    }

    /// `scale` is how far the fingers have spread since the pinch began, 1 for where they started.
    func pinchChanged(scale: CGFloat) {
        guard pinching, pinchStartSize > 0 else { return }
        live.fontSize = CaptionGestures.pinchedFontSize(from: pinchStartSize, scale: scale)
        applyLive()
        if let size = live.fontSize { layOutAgain(fontSize: size) }
    }

    /// The pinch ended or was cancelled.
    func pinchEnded() {
        guard pinching else { return }
        pinching = false
        wantedSize = nil
        // The engine holds the pinch's last size; whatever the project now says is laid out again,
        // and if nothing changed, a moment from now, as it was.
        sceneKey = nil
        settleIfIdle()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if sceneKey == nil, let project = lastProject, let fonts = lastFonts {
                configure(
                    project: project, fonts: fonts, suspended: suspended, isPlaying: isPlaying,
                    watermark: lastWatermark)
            }
        }
    }

    /// A drag is recognised. `location` is where the pointer is now and `translation` how far it has gone since
    /// it was recognised. False if it did not land on the caption: the host drops the gesture.
    func dragBegan(location: CGPoint, translation: CGPoint) -> Bool {
        guard let style else { return false }
        // What the finger went down on, not what is showing now: a playing video may have moved
        // on to the next caption by the time the pan is recognised.
        let down = touchDown ?? (location - translation, caption?.bounds)
        let landed = framePoint(down.point)
        let region = CaptionGestures.dragRegion(
            caption: down.caption, position: (style.positionX, style.positionY), frame: frameSize,
            pixelsPerPoint: frameSize.width / max(1, bounds.width))
        guard region.contains(x: landed.x, y: landed.y) else { return false }
        panning = true
        lastTravel = .zero
        dragStart = (style.positionX, style.positionY)
        return true
    }

    /// `secondFingerDown`: a second finger has joined, so this is a pinch's, not the drag's.
    func dragChanged(location: CGPoint, translation: CGPoint, secondFingerDown: Bool) {
        // With a second finger down the pan's location is between the two, which is where the
        // pinch is, not where the caption was taken: the caption would jump there.
        guard panning, let start = dragStart, !secondFingerDown else { return }
        lastTravel = travelled(location: location, translation: translation)
        follow(translation: lastTravel, from: start, final: false)
    }

    func dragEnded(location: CGPoint, translation: CGPoint, secondFingerDown: Bool) {
        guard panning, let start = dragStart else { return }
        // A drag that ends because a second finger landed ends where the first finger was.
        let travel = secondFingerDown ? lastTravel : travelled(location: location, translation: translation)
        follow(translation: travel, from: start, final: true)
    }

    /// Cancelled (a second finger joined, which pinches) or failed: what was reached stands.
    func dragCancelled() {
        guard panning else { return }
        panning = false
        dragStart = nil
        settleIfIdle()
    }

    /// How far the pointer has gone since it went down.
    private func travelled(location: CGPoint, translation: CGPoint) -> CGPoint {
        guard let down = touchDown?.point else { return translation }
        return location - down
    }

    private static func snapped(
        _ position: Double, extent: Double, anchor: BlockAnchor, size: Double, margin: Double
    ) -> SnappedAxis {
        CaptionEngine.snappedAxis(
            position: position, extent: extent, anchor: anchor, size: size, threshold: snapPull, margin: margin)
    }

    /// Shows a guide line at `at` points along its axis, or hides it.
    private func show(guide: CALayer, at: Double?, vertical: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let at else {
            guide.isHidden = true
            return
        }
        guide.frame = vertical
            ? CGRect(x: at - 0.5, y: 0, width: 1, height: bounds.height)
            : CGRect(x: 0, y: at - 0.5, width: bounds.width, height: 1)
        guide.isHidden = false
    }

    /// Puts the caption where a drag has taken it, through the engine's pull to the centre lines. The
    /// answer comes back asynchronously and only the newest is used; the last one is what is committed.
    private func follow(translation: CGPoint, from start: (x: Double, y: Double), final: Bool) {
        let raw = CaptionGestures.draggedPosition(from: start, translation: translation.asSize, size: bounds.size)
        // At once, on this touch: asked of the engine's actor, the answer waited behind the frames it
        // was drawing, and the caption trailed the finger or stayed behind until it was lifted.
        // The block's start, middle and end are pulled to the frame's margins and centre, by the engine's rule.
        let box = caption?.bounds
        let across = Self.snapped(
            raw.x, extent: (box?.width ?? 0) / max(1, frameSize.width), anchor: style?.align.anchor ?? .middle,
            size: bounds.width, margin: CaptionAlign.edgeMargin)
        let down = Self.snapped(
            raw.y, extent: (box?.height ?? 0) / max(1, frameSize.height), anchor: .middle, size: bounds.height,
            margin: CaptionAlign.edgeMargin * bounds.width / max(1, bounds.height))
        if final {
            panning = false
            dragStart = nil
        } else {
            guard panning else { return }
            if across.line != snappedLine.across || down.line != snappedLine.down,
                across.line != nil || down.line != nil
            {
                Haptics.tick()
            }
            snappedLine = (across.line, down.line)
            show(guide: verticalGuide, at: across.line.map { $0 * bounds.width }, vertical: true)
            show(guide: horizontalGuide, at: down.line.map { $0 * bounds.height }, vertical: false)
        }
        live.position = (across.position, down.position)
        applyLive()
        if final { settleIfIdle() }
    }
}

private extension CGPoint {
    var asSize: CGSize { CGSize(width: x, height: y) }

    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
}
