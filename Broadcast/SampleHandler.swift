import CoreMedia
import CoreVideo
import ReplayKit

/// iPhone hands this part the screen while a broadcast is on. It reads the board, passes on only
/// the board and pieces, and throws the picture away.
final class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "blockfit.send")
    private var socket: Int32 = -1
    private var timer: DispatchSourceTimer?
    private var latest: BFReading?                          // only touched on `queue`
    private var lastRead = 0.0
    private var small: [UInt8] = []

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        queue.async { [self] in
            socket = bf_link_open()
            // steady beat, even when the screen isn't changing and no new pictures come
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 0.2)
            t.setEventHandler { [weak self] in
                guard let self, var r = self.latest else { return }
                bf_link_send(self.socket, &r)
            }
            t.resume()
            timer = t
        }
    }

    override func broadcastFinished() {
        queue.sync {
            timer?.cancel(); timer = nil
            var r = BFReading(); r.magic = 0x42464C32; r.status = UInt8(BF_STOPPED)
            bf_link_send(socket, &r)
            if socket >= 0 { close(socket); socket = -1 }
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRead >= 0.18, let picture = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastRead = now
        let r = read(picture)
        queue.async { [weak self] in self?.latest = r }
    }

    private func read(_ pb: CVPixelBuffer) -> BFReading {
        var r = BFReading(); r.magic = 0x42464C32; r.status = UInt8(BF_NO_BOARD)
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        guard h > w else { return r }                       // sideways: not this game
        let W = Int(BF_WIDTH), H = h * W / w
        if small.count != W * H * 4 { small = [UInt8](repeating: 0, count: W * H * 4) }
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let format = CVPixelBufferGetPixelFormatType(pb)
        let ok: Bool = small.withUnsafeMutableBufferPointer { out in
            if format == kCVPixelFormatType_32BGRA, let p = CVPixelBufferGetBaseAddress(pb) {
                bf_from_bgra(p.assumingMemoryBound(to: UInt8.self), Int32(CVPixelBufferGetBytesPerRow(pb)), Int32(w), Int32(h), out.baseAddress, Int32(W), Int32(H))
                return true
            }
            let full = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            guard full || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                  let y = CVPixelBufferGetBaseAddressOfPlane(pb, 0), let c = CVPixelBufferGetBaseAddressOfPlane(pb, 1) else { return false }
            let matrix = CVBufferCopyAttachment(pb, kCVImageBufferYCbCrMatrixKey, nil) as? String
            let old = matrix == (kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String)
            bf_from_yuv(y.assumingMemoryBound(to: UInt8.self), Int32(CVPixelBufferGetBytesPerRowOfPlane(pb, 0)),
                        c.assumingMemoryBound(to: UInt8.self), Int32(CVPixelBufferGetBytesPerRowOfPlane(pb, 1)),
                        Int32(w), Int32(h), full ? 1 : 0, old ? 0 : 1, out.baseAddress, Int32(W), Int32(H))
            return true
        }
        if ok { small.withUnsafeBufferPointer { bf_read($0.baseAddress, Int32(W), Int32(H), &r) } }
        return r
    }
}
