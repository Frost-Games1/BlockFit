import CoreGraphics
import CoreText
import Foundation

/// What the floating window shows. Copied out of the C tracker so it can be drawn on any thread.
struct Hint: Equatable {
    enum Kind: Equatable { case waiting, noBoard, covered, stuck, move }
    struct Piece: Equatable { var w = 0, h = 0, slot = 0; var cells: [[CGFloat]?] = [] }   // h rows of w cells

    var kind: Kind = .waiting
    var board: [[CGFloat]?] = Array(repeating: nil, count: 64)
    var walls = [Bool](repeating: false, count: 64)      // squares behind a curtain
    var piece = Piece()
    var x = 0, y = 0, lines = 0, rowsCleared = 0, colsCleared = 0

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
        for k in 0..<64 { walls[k] = wall[k >> 3] >> UInt8(k & 7) & 1 == 1 }
        for k in 0..<64 where rows[k >> 3] >> UInt8(k & 7) & 1 == 1 { board[k] = color(rgb, k * 3) }
        guard kind == .move else { return }
        let all = [t.cur.pieces.0, t.cur.pieces.1, t.cur.pieces.2], p = all[min(2, Int(t.move.piece))]
        piece.w = Int(p.w); piece.h = Int(p.h); piece.slot = Int(p.slot)
        let m = bytes(p.m), prgb = bytes(p.rgb)
        for r in 0..<piece.h { for c in 0..<piece.w {
            piece.cells.append(m[r] >> UInt8(c) & 1 == 1 ? color(prgb, (r * 5 + c) * 3) : nil)
        } }
        x = Int(t.move.x); y = Int(t.move.y); lines = Int(t.move.lines)
        rowsCleared = Int(t.move.rowsCleared); colsCleared = Int(t.move.colsCleared)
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

    private static func game(_ hint: Hint, _ g: CGContext) {
        // kept well inside the edges, because iPhone rounds the corners of the window
        let left: CGFloat = 52, top: CGFloat = 50, side: CGFloat = 480, s = side / 8
        g.setFillColor(grey(0.04)); g.fill(CGRect(x: left - 4, y: top - 4, width: side + 8, height: side + 8))
        let moving = hint.kind == .move
        for k in 0..<64 {
            let r = CGRect(x: left + CGFloat(k & 7) * s, y: top + CGFloat(k >> 3) * s, width: s, height: s)
            if hint.walls[k] {
                g.setFillColor(cg([0.29, 0.17, 0.5])); g.fill(r)
                g.setFillColor(cg([0.22, 0.12, 0.4]))
                for f in 0..<3 { g.fill(CGRect(x: r.minX + CGFloat(f) * s / 3, y: r.minY, width: s / 9, height: s)) }
            } else if let c = hint.board[k] { block(r, c, g, dim: moving) }
            else { g.setFillColor(grey(0.17)); g.fill(r.insetBy(dx: 2, dy: 2)) }
        }
        guard moving else {
            text("No piece fits", 64, CGRect(x: 565, y: 250, width: 585, height: 80), g)
            return
        }
        let p = hint.piece
        for r in 0..<p.h { for c in 0..<p.w {
            guard let col = p.cells[r * p.w + c] else { continue }
            let box = CGRect(x: left + CGFloat(hint.x + c) * s, y: top + CGFloat(hint.y + r) * s, width: s, height: s)
            block(box, col, g, dim: false)
            g.setStrokeColor(grey(1)); g.setLineWidth(8); g.stroke(box.insetBy(dx: 6, dy: 6))
        } }
        let mid = CGFloat(565 + 1150) / 2
        text(["Left", "Middle", "Right"][min(2, p.slot)] + " piece", 76, CGRect(x: 565, y: 54, width: 585, height: 90), g)
        let room: CGFloat = 270, size = min(64, room / CGFloat(max(p.w, p.h)))
        let x0 = mid - CGFloat(p.w) * size / 2, y0 = 290 - CGFloat(p.h) * size / 2
        for r in 0..<p.h { for c in 0..<p.w {
            if let col = p.cells[r * p.w + c] {
                block(CGRect(x: x0 + CGFloat(c) * size, y: y0 + CGFloat(r) * size, width: size, height: size), col, g, dim: false)
            }
        } }
        let note = hint.lines == 0 ? "No clear yet" : "Clears \(hint.lines) line" + (hint.lines == 1 ? "" : "s")
        text(note, 52, CGRect(x: 565, y: 450, width: 585, height: 70), g, color: hint.lines == 0 ? grey(0.65) : grey(1))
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
