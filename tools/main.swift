// Saves pictures of the floating window, so it can be looked at without a phone.
import CoreGraphics
import Foundation
import ImageIO

func save(_ hint: Hint, _ name: String) {
    let g = CGContext(data: nil, width: HintDrawing.width, height: HintDrawing.height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: HintDrawing.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    HintDrawing.draw(hint, in: g)
    let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png")
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(d))
}
// reads a made-up screen the same way the app does, so the whole path from reading to picture is used
func reading(_ rows: [UInt8], walls: [UInt8], _ pieces: [([UInt8], [UInt8])]) -> BFReading {
    var r = BFReading(); r.magic = 0x42464C33; r.status = UInt8(BF_OK); r.n = UInt8(pieces.count)
    withUnsafeMutableBytes(of: &r.rows) { for i in 0..<8 { $0[i] = rows[i] | walls[i] } }
    withUnsafeMutableBytes(of: &r.walls) { for i in 0..<8 { $0[i] = walls[i] } }
    let colors: [[UInt8]] = [[214, 176, 79], [147, 113, 208], [216, 126, 56]]
    withUnsafeMutableBytes(of: &r.rgb) { for k in 0..<64 { for c in 0..<3 { $0[k * 3 + c] = colors[(k + k / 8) % 3][c] } } }
    withUnsafeMutableBytes(of: &r.pieces) { raw in
        let all = raw.bindMemory(to: BFPiece.self)
        for (i, p) in pieces.enumerated() {
            all[i].h = UInt8(p.0.count); all[i].w = UInt8(8 - p.0.reduce(0, |).leadingZeroBitCount); all[i].slot = UInt8(i)
            withUnsafeMutableBytes(of: &all[i].m) { for j in 0..<p.0.count { $0[j] = p.0[j] } }
            withUnsafeMutableBytes(of: &all[i].rgb) { for j in 0..<75 { $0[j] = p.1[j % 3] } }
        }
    }
    return r
}
func hint(_ r: BFReading) -> Hint {
    var t = BFTracker(), r = r
    bf_tracker_init(&t)
    for _ in 0..<6 { bf_track(&t, &r) }
    return Hint(tracker: t)
}
let none = [UInt8](repeating: 0, count: 8), blue: [UInt8] = [80, 100, 220], orange: [UInt8] = [216, 126, 56], green: [UInt8] = [120, 191, 97]
let butterfly: [UInt8] = [102, 36, 36, 60, 129, 129, 129, 231]
save(hint(reading(butterfly, walls: none, [([6, 3], blue), ([7, 2], orange), ([7], blue)])), "window-three")
save(hint(reading([0, 24, 24, 0, 47, 36, 191, 102], walls: [195, 195, 195, 195, 0, 0, 0, 0], [([7, 1], green), ([1, 1, 7], orange)])), "window-two")
save(hint(reading(butterfly, walls: none, [([7], blue)])), "window-one")
save(hint(reading([105, 240, 123, 230, 45, 32, 175, 6], walls: none, [([7, 1, 1], orange), ([15], [177, 64, 76]), ([31], green)])), "window-bars")
save(hint(reading([255, 127, 255, 127, 255, 254, 255, 254], walls: none, [([7, 7, 7], blue), ([15], orange), ([1, 1, 7], green)])), "window-stuck")
save(Hint(kind: .covered), "window-covered"); save(Hint(), "window-waiting"); save(Hint(kind: .noBoard), "window-looking")
