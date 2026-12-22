import AVFoundation
import AVKit
import UIKit

/// The floating window. iPhone only lets video float over other apps, so the hint is sent as a video of one picture.
final class HintWindow: NSObject, ObservableObject {
    final class Screen: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var video: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }

    let screen = Screen()
    @Published private(set) var isOpen = false
    @Published private(set) var problem: String?
    private var pip: AVPictureInPictureController?
    private var quiet: AVAudioPlayer?
    private var last: CVPixelBuffer?
    private var timer: Timer?

    override init() {
        super.init()
        screen.video.videoGravity = .resizeAspect          // always the whole picture, at any window size
        screen.backgroundColor = .black
        NotificationCenter.default.addObserver(self, selector: #selector(audioChanged), name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(audioChanged), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    func prepare() {
        guard pip == nil else { return }
        startQuietAudio()
        show(Hint())
        // the picture has to be sent again now and then, or iPhone may drop it
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.resend() }
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            problem = "This iPhone doesn't support floating windows."
            return
        }
        let c = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: screen.video, playbackDelegate: self))
        c.delegate = self
        c.requiresLinearPlayback = true                    // no skip buttons
        c.canStartPictureInPictureAutomaticallyFromInline = true
        pip = c
    }

    func toggle() {
        prepare()
        guard let pip else { return }
        if pip.isPictureInPictureActive { pip.stopPictureInPicture(); return }
        problem = nil
        startQuietAudio()
        open(pip, tries: 10)
    }

    // it can take a moment after launch before iPhone allows the window
    private func open(_ pip: AVPictureInPictureController, tries: Int) {
        if pip.isPictureInPicturePossible { pip.startPictureInPicture(); return }
        guard tries > 0 else { problem = "iPhone wouldn't open the window. Close the app, open it and try again."; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.open(pip, tries: tries - 1) }
    }

    func show(_ hint: Hint) {
        guard let picture = Self.picture(of: hint) else { return }
        last = picture
        resend()
    }

    private func resend() {
        guard let last, let sample = Self.sample(of: last) else { return }
        let v = screen.video
        if v.status == .failed || v.requiresFlushToResumeDecoding { v.flush() }
        v.enqueue(sample)
    }

    private static func picture(of hint: Hint) -> CVPixelBuffer? {
        let w = HintDrawing.width, h = HintDrawing.height
        let opts = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        var made: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, opts, &made) == kCVReturnSuccess, let pb = made else { return nil }
        CVPixelBufferLockBaseAddress(pb, []); defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let g = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: HintDrawing.space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        HintDrawing.draw(hint, in: g)
        return pb
    }

    private static func sample(of pb: CVPixelBuffer) -> CMSampleBuffer? {
        var madeFormat: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &madeFormat)
        guard let format = madeFormat else { return nil }
        var time = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pb, formatDescription: format, sampleTiming: &time, sampleBufferOut: &made)
        guard let s = made else { return nil }
        if let list = CMSampleBufferGetSampleAttachmentsArray(s, createIfNecessary: true), CFArrayGetCount(list) > 0 {
            let d = unsafeBitCast(CFArrayGetValueAtIndex(list, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(d, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue!).toOpaque())
        }
        return s
    }

    // silence, mixed with the game's own sound: it keeps this app awake while the game is on screen
    private func startQuietAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        if quiet == nil {
            quiet = try? AVAudioPlayer(data: Self.silence)
            quiet?.numberOfLoops = -1
        }
        quiet?.play()
    }
    @objc private func audioChanged() {
        DispatchQueue.main.async { [weak self] in if self?.pip != nil { self?.startQuietAudio() } }
    }
    private static let silence: Data = {
        let count = 8000 * 2
        var d = Data("RIFF".utf8)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        u32(36 + count); d.append(Data("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
        d.append(Data("data".utf8)); u32(count); d.append(Data(count: count))
        return d
    }()
}

extension HintWindow: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { isOpen = true }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { isOpen = false }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        problem = "The window didn't open: \(error.localizedDescription)"
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) { done(true) }
}

extension HintWindow: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)       // "live": no progress bar
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        resend()                                            // window resized: the same full picture, scaled to fit
    }
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) { completionHandler() }
}
