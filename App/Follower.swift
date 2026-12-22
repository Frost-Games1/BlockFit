import Foundation

/// Listens for screen readings, follows the game, and says what to show.
final class Follower: ObservableObject {
    @Published private(set) var isReading = false
    var onHint: ((Hint) -> Void)?

    private let queue = DispatchQueue(label: "blockfit.follow", qos: .userInitiated)
    private var tracker = BFTracker()
    private var source: DispatchSourceRead?
    private var timer: DispatchSourceTimer?
    private var lastHeard = Date.distantPast
    private var reading = false

    init() { bf_tracker_init(&tracker) }

    func start() {
        queue.async { [self] in
            listen()
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 1, repeating: 1)
            t.setEventHandler { [weak self] in self?.check() }
            t.resume()
            timer = t
        }
    }

    // iPhone can close the connection while the app sleeps, so it is opened again each time the app comes back
    private func listen() {
        source?.cancel(); source = nil
        // the old one closes a moment later, on this same queue
        queue.asyncAfter(deadline: .now() + 0.05) { [self] in
            guard source == nil else { return }
            let fd = bf_link_listen()
            guard fd >= 0 else { return }                   // check() tries again
            let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            s.setEventHandler { [weak self] in self?.receive(fd) }
            s.setCancelHandler { close(fd) }
            s.resume()
            source = s
        }
    }

    private func receive(_ fd: Int32) {
        var r = BFReading()
        while bf_link_receive(fd, &r) == 1 {
            lastHeard = Date()
            setReading(Int(r.status) != BF_STOPPED)
            follow(&r)
        }
    }

    private func check() {
        if source == nil { listen() }
        guard reading, Date().timeIntervalSince(lastHeard) > 3 else { return }
        setReading(false)
        var r = BFReading(); r.magic = 0x42464C32; r.status = UInt8(BF_STOPPED)
        follow(&r)
    }

    private func follow(_ r: inout BFReading) {
        guard bf_track(&tracker, &r) == 1 else { return }
        let hint = Hint(tracker: tracker)
        DispatchQueue.main.async { [weak self] in self?.onHint?(hint) }
    }

    private func setReading(_ on: Bool) {
        guard on != reading else { return }
        reading = on
        DispatchQueue.main.async { [weak self] in self?.isReading = on }
    }
}
