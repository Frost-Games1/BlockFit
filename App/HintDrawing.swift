import CoreGraphics
import CoreText
import Foundation

/// What the floating window shows. Copied out of the C tracker so it can be drawn on any thread.
struct Hint: Equatable {
    enum Kind: Equatable { case waiting, noBoard, covered, stuck, move }
    struct Piece: Equatable { var w = 0, h = 0, slot = 0; var cells: [[CGFloat]?] = [] }   // h rows of w cells
    /// One move of the plan, on the board as it will look by then.
    struct Step: Equatable {
        var board: [[CGFloat]?] = Array(repeating: nil, count: 64)
        var piece = Piece()
        var x = 0, y = 0, lines = 0
    }

    var kind: Kind = .waiting
    var walls = [Bool](repeating: false, count: 64)      // squares behind a curtain
    var steps = [Step()]                                 // the first one is the move to make now
    var seen: [Piece] = []                               // the pieces it can see, shown when none fits

    init() {}
    init(kind: Kind) { self.kind = kind }

    init(tracker t: BFTracker) {
        switch Int(t.shown) {
        case BF_OK: kind = t.hasMove != 0 ? .move : .stuck
        case BF_COVERED: kind = .covered
        case BF_STOPPED: kind = .waiting
        default: kind = .noBoard
        }
        guard kind == .move || kind == .stuck else { return }
        let rows = bytes(t.cur.rows), rgb = bytes(t.cur.rgb), wall = bytes(t.cur.walls)
        var board = steps[0].board
        for k in 0..<64 {
            walls[k] = wall[k >> 3] >> UInt8(k & 7) & 1 == 1
            if rows[k >> 3] >> UInt8(k & 7) & 1 == 1 { board[k] = color(rgb, k * 3) }
        }
        steps[0].board = board
        let pieces = [t.cur.pieces.0, t.cur.pieces.1, t.cur.pieces.2], plan = [t.plan.0, t.plan.1, t.plan.2]
        seen = pieces.prefix(Int(t.cur.n)).map(Self.copy)
        guard kind == .move else { return }
        steps = plan.prefix(Int(t.planned)).map { m in
            var s = Step()
            s.board = board
            s.piece = Self.copy(pieces[min(2, Int(m.piece))])
            s.x = Int(m.x); s.y = Int(m.y); s.lines = Int(m.lines)
            for r in 0..<s.piece.h { for c in 0..<s.piece.w {
                let k = (s.y + r) * 8 + s.x + c
                if let cell = s.piece.cells[r * s.piece.w + c], k < 64 { board[k] = cell }
            } }
            for k in 0..<64 where !walls[k] && (m.rowsCleared >> UInt8(k >> 3) & 1 == 1 || m.colsCleared >> UInt8(k & 7) & 1 == 1) { board[k] = nil }
            return s
        }
    }

    private static func copy(_ p: BFPiece) -> Piece {
        let bits = bytes(p.m), rgb = bytes(p.rgb)
        var out = Piece(w: Int(p.w), h: Int(p.h), slot: Int(p.slot))
        for r in 0..<out.h { for c in 0..<out.w {
            out.cells.append(bits[r] >> UInt8(c) & 1 == 1 ? color(rgb, (r * 5 + c) * 3) : nil)
        } }
        return out
    }
}

private func bytes<T>(_ v: T) -> [UInt8] { withUnsafeBytes(of: v) { Array($0) } }
private func color(_ b: [UInt8], _ i: Int) -> [CGFloat] { (0..<3).map { CGFloat(b[i + $0]) / 255 } }

/// Draws the whole window as one picture. iPhone scales that picture when the window is resized,
/// so everything grows and shrinks together and nothing is ever cut off.
/// Greys here are neutral on purpose: the screen reader looks for dark blue, so it ignores this window.
enum HintDrawing {
    static let width = 1200, height = 580
    static let lime: [CGFloat] = [190 / 255, 1, 0]          // the reader knows this edge colour (see isMarker)
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    static func cg(_ c: [CGFloat], _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: c + [a])! }
    static func grey(_ v: CGFloat) -> CGColor { cg([v, v, v]) }

    static func draw(_ hint: Hint, in g: CGContext) {
        let W = CGFloat(width), H = CGFloat(height)
        g.saveGState(); defer { g.restoreGState() }
        g.translateBy(x: 0, y: H); g.scaleBy(x: 1, y: -1)     // top left is 0,0
        g.setFillColor(grey(0.09)); g.fill(CGRect(x: 0, y: 0, width: W, height: H))
        g.setStrokeColor(cg(lime)); g.setLineWidth(16); g.stroke(CGRect(x: 8, y: 8, width: W - 16, height: H - 16))

        switch hint.kind {
        case .waiting: message("Screen reading is off", "Start it in the Block Fit app", g)
        case .noBoard: message("Looking for your board", "Open your block game", g)
        case .covered: message("Move me up", "I'm covering the board or pieces", g)
        case .stuck, .move: game(hint, g)
        }
    }

    private static let slots = ["Left", "Middle", "Right"]

    private static func game(_ hint: Hint, _ g: CGContext) {
        guard let now = hint.steps.first else { return }
        let moving = hint.kind == .move
        // kept well inside the edges, because iPhone rounds the corners of the window
        board(hint, now, CGRect(x: 52, y: 50, width: 480, height: 480), g, moving: moving)
        guard moving else {
            text("No piece fits", 64, CGRect(x: 565, y: 120, width: 585, height: 80), g)
            text("Pieces I can see:", 38, CGRect(x: 565, y: 230, width: 585, height: 50), g, color: grey(0.65))
            for p in hint.seen { piece(p, CGRect(x: 575 + CGFloat(min(2, p.slot)) * 190, y: 310, width: 170, height: 170), 34, g) }
            return
        }
        let note = now.lines == 0 ? "No clear yet" : "Clears \(now.lines) line" + (now.lines == 1 ? "" : "s")
        let shade = now.lines == 0 ? grey(0.65) : grey(1), later = Array(hint.steps.dropFirst().prefix(2))
        let title = slots[min(2, now.piece.slot)] + " piece"
        guard !later.isEmpty else {                          // last piece: more room for it
            text(title, 76, CGRect(x: 565, y: 54, width: 585, height: 90), g)
            piece(now.piece, CGRect(x: 722, y: 155, width: 270, height: 270), 64, g)
            text(note, 52, CGRect(x: 565, y: 450, width: 585, height: 70), g, color: shade)
            return
        }
        text(title, 66, CGRect(x: 565, y: 42, width: 560, height: 76), g)
        piece(now.piece, CGRect(x: 580, y: 122, width: 220, height: 140), 44, g)
        text(note, 42, CGRect(x: 810, y: 162, width: 310, height: 60), g, color: shade)
        g.setFillColor(grey(0.3)); g.fill(CGRect(x: 580, y: 276, width: 550, height: 3))
        // what comes after, small
        let side: CGFloat = 200, gap: CGFloat = 60, total = side * CGFloat(later.count) + gap * CGFloat(later.count - 1)
        for (i, step) in later.enumerated() {
            let x = 855 - total / 2 + CGFloat(i) * (side + gap)
            text("\(i + 2). " + slots[min(2, step.piece.slot)], 38, CGRect(x: x - 25, y: 284, width: side + 50, height: 48), g, color: grey(0.85))
            board(hint, step, CGRect(x: x, y: 334, width: side, height: side), g, moving: true)
        }
    }

    private static func board(_ hint: Hint, _ step: Hint.Step, _ area: CGRect, _ g: CGContext, moving: Bool) {
        let s = area.width / 8, line = max(1, s / 30)
        g.setFillColor(grey(0.04)); g.fill(area.insetBy(dx: -4, dy: -4))
        for k in 0..<64 {
            let r = CGRect(x: area.minX + CGFloat(k & 7) * s, y: area.minY + CGFloat(k >> 3) * s, width: s, height: s)
            if hint.walls[k] {
                g.setFillColor(cg([0.29, 0.17, 0.5])); g.fill(r)
                g.setFillColor(cg([0.22, 0.12, 0.4]))
                for f in 0..<3 { g.fill(CGRect(x: r.minX + CGFloat(f) * s / 3, y: r.minY, width: s / 9, height: s)) }
            } else if let c = step.board[k] { block(r, c, g, dim: moving) }
            else { g.setFillColor(grey(0.17)); g.fill(r.insetBy(dx: line, dy: line)) }
        }
        guard moving else { return }
        let p = step.piece
        for r in 0..<p.h { for c in 0..<p.w {
            guard let col = p.cells[r * p.w + c] else { continue }
            let box = CGRect(x: area.minX + CGFloat(step.x + c) * s, y: area.minY + CGFloat(step.y + r) * s, width: s, height: s)
            block(box, col, g, dim: false)
            g.setStrokeColor(grey(1)); g.setLineWidth(s / 8); g.stroke(box.insetBy(dx: s / 11, dy: s / 11))
        } }
    }

    private static func piece(_ p: Hint.Piece, _ area: CGRect, _ biggest: CGFloat, _ g: CGContext) {
        guard p.w > 0, p.h > 0 else { return }
        let size = min(biggest, area.width / CGFloat(p.w), area.height / CGFloat(p.h))
        let x0 = area.midX - CGFloat(p.w) * size / 2, y0 = area.midY - CGFloat(p.h) * size / 2
        for r in 0..<p.h { for c in 0..<p.w {
            if let col = p.cells[r * p.w + c] {
                block(CGRect(x: x0 + CGFloat(c) * size, y: y0 + CGFloat(r) * size, width: size, height: size), col, g, dim: false)
            }
        } }
    }

    private static func block(_ r: CGRect, _ c: [CGFloat], _ g: CGContext, dim: Bool) {
        func mix(_ to: CGFloat, _ k: CGFloat) -> [CGFloat] {
            c.map { let v = $0 + (to - $0) * k; return dim ? v * 0.62 + 0.03 : v }
        }
        let b = r.insetBy(dx: 1.5, dy: 1.5), e = r.width * 0.12
        g.setFillColor(cg(mix(0, 0.3))); g.fill(b)
        g.setFillColor(cg(mix(1, 0.45))); g.fill(CGRect(x: b.minX, y: b.minY, width: b.width, height: e))
        g.setFillColor(cg(mix(0, 0))); g.fill(b.insetBy(dx: e, dy: e))
    }

    private static func message(_ title: String, _ sub: String, _ g: CGContext) {
        text(title, 92, CGRect(x: 40, y: 170, width: 1120, height: 120), g)
        text(sub, 56, CGRect(x: 40, y: 310, width: 1120, height: 80), g, color: grey(0.75))
    }

    /// Centred on one line, made smaller if it would not fit.
    private static func text(_ s: String, _ size: CGFloat, _ box: CGRect, _ g: CGContext, color: CGColor? = nil) {
        func line(_ pt: CGFloat) -> CTLine {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, pt, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, pt, nil)
            let at: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color ?? grey(1)]
            return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: at))
        }
        var l = line(size), up: CGFloat = 0, down: CGFloat = 0
        var w = CGFloat(CTLineGetTypographicBounds(l, &up, &down, nil))
        if w > box.width { l = line(size * box.width / w); w = CGFloat(CTLineGetTypographicBounds(l, &up, &down, nil)) }
        g.saveGState()
        g.textMatrix = .identity
        g.translateBy(x: box.midX - w / 2, y: box.midY + (up - down) / 2)
        g.scaleBy(x: 1, y: -1)
        g.textPosition = .zero
        CTLineDraw(l, g)
        g.restoreGState()
    }
}
