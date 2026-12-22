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
var h = Hint(kind: .move)
let yellow: [CGFloat] = [0.84, 0.69, 0.31], purple: [CGFloat] = [0.58, 0.44, 0.82], green: [CGFloat] = [0.47, 0.75, 0.38]
for (y, row) in [78, 94, 210, 222, 78, 142, 142, 12].enumerated() { for x in 0..<8 where row >> x & 1 == 1 { h.board[y * 8 + x] = (x + y) % 3 == 0 ? purple : yellow } }
h.piece = .init(w: 3, h: 3, slot: 2, cells: [green, nil, nil, green, nil, nil, green, green, green]); h.x = 5; h.y = 5
save(h, "window-move")
h.lines = 2; h.piece = .init(w: 2, h: 1, slot: 1, cells: [green, green]); h.x = 2; h.y = 2
save(h, "window-clear")
for y in 0..<4 { for x in [0, 1, 6, 7] { h.walls[y * 8 + x] = true } }
h.board[18] = nil; h.board[19] = nil
save(h, "window-curtain")
save(Hint(kind: .covered), "window-covered"); save(Hint(), "window-waiting"); save(Hint(kind: .noBoard), "window-looking")
