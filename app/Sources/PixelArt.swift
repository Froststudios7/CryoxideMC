// CryoxideMC's pixel art for the touch controls: bevelled stone-grey tiles and small icons,
// drawn pixel by pixel here (our own, not the game's textures) and shown with nearest-neighbour
// scaling so every pixel stays crisp.
import UIKit

enum PixelArt {
    /// One pixel's colour, as 0xRRGGBB and an alpha.
    struct Ink {
        let rgb: UInt32
        let alpha: CGFloat
        var color: UIColor {
            UIColor(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                    blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
        }
    }

    static let outline = Ink(rgb: 0x111111, alpha: 0.9)
    static let light = Ink(rgb: 0xC9C9C9, alpha: 0.8)
    static let dark = Ink(rgb: 0x2E2E2E, alpha: 0.85)
    static let fill = Ink(rgb: 0x6E6E6E, alpha: 0.62)
    static let fillSpeck = Ink(rgb: 0x7C7C7C, alpha: 0.62)
    static let fillShade = Ink(rgb: 0x5F5F5F, alpha: 0.62)
    static let pressedFill = Ink(rgb: 0x4A4A4A, alpha: 0.75)
    static let accent = Ink(rgb: 0xE08A2E, alpha: 0.85)
    static let accentSpeck = Ink(rgb: 0xF0A04A, alpha: 0.85)
    static let icon = Ink(rgb: 0xF4F4F4, alpha: 1)
    static let iconShadow = Ink(rgb: 0x1E1E1E, alpha: 0.9)

    /// Draws a `size` x `size` pixel image.
    static func image(_ size: Int, draw: (_ put: (Int, Int, Ink) -> Void) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            draw { x, y, ink in
                guard x >= 0, y >= 0, x < size, y < size else { return }
                context.cgContext.setFillColor(ink.color.cgColor)
                context.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }

    /// A bevelled tile: outlined, lit along the top and left, shaded along the bottom and right
    /// (the other way round while pressed), its face speckled like stone. `lit` for a toggle
    /// that's on.
    static func tile(_ size: Int, pressed: Bool, lit: Bool, icon: [String]) -> UIImage {
        image(size) { put in
            let last = size - 1
            for y in 0..<size {
                for x in 0..<size {
                    let corner = (x == 0 || x == last) && (y == 0 || y == last)
                    if corner { continue }
                    if x == 0 || y == 0 || x == last || y == last {
                        put(x, y, outline)
                    } else if x == 1 || y == 1 {
                        put(x, y, pressed ? dark : light)
                    } else if x == last - 1 || y == last - 1 {
                        put(x, y, pressed ? light : dark)
                    } else {
                        put(x, y, face(x, y, pressed: pressed, lit: lit))
                    }
                }
            }
            stamp(icon, in: size, offset: pressed ? 1 : 0, put: put)
        }
    }

    /// A wide bevelled tile, `width` x `height` pixels, with no icon (a label goes over it).
    static func wideTile(_ width: Int, _ height: Int, pressed: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            let lastX = width - 1, lastY = height - 1
            for y in 0..<height {
                for x in 0..<width {
                    if (x == 0 || x == lastX) && (y == 0 || y == lastY) { continue }
                    let ink: Ink
                    if x == 0 || y == 0 || x == lastX || y == lastY { ink = outline }
                    else if x == 1 || y == 1 { ink = pressed ? dark : light }
                    else if x == lastX - 1 || y == lastY - 1 { ink = pressed ? light : dark }
                    else { ink = face(x, y, pressed: pressed, lit: false) }
                    context.cgContext.setFillColor(ink.color.cgColor)
                    context.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    /// The tile's face: a fixed scatter of lighter and darker pixels.
    private static func face(_ x: Int, _ y: Int, pressed: Bool, lit: Bool) -> Ink {
        let noise = (x &* 7 &+ y &* 13 &+ (x &* y) % 5) % 9
        if lit { return noise == 0 || noise == 4 ? accentSpeck : accent }
        if pressed { return pressedFill }
        switch noise {
        case 0, 5: return fillSpeck
        case 3: return fillShade
        default: return fill
        }
    }

    /// An icon from rows of text ("#" a pixel), centred, with a one-pixel shadow down-right.
    static func stamp(_ rows: [String], in size: Int, offset: Int = 0, put: (Int, Int, Ink) -> Void) {
        let height = rows.count, width = rows.map(\.count).max() ?? 0
        let ox = (size - width) / 2 + offset, oy = (size - height) / 2 + offset
        let pixels = rows.enumerated().flatMap { y, row in
            row.enumerated().compactMap { x, c in c == "#" ? (x, y) : nil }
        }
        for (x, y) in pixels { put(ox + x + 1, oy + y + 1, iconShadow) }
        for (x, y) in pixels { put(ox + x, oy + y, icon) }
    }

    /// The stick's base: a pixel ring with a darker inside and four direction notches.
    static func stickBase(_ size: Int) -> UIImage {
        image(size) { put in
            let c = Double(size - 1) / 2, outer = Double(size) / 2 - 0.5
            for y in 0..<size {
                for x in 0..<size {
                    let d = ((Double(x) - c) * (Double(x) - c) + (Double(y) - c) * (Double(y) - c)).squareRoot()
                    if d > outer { continue }
                    if d > outer - 1.2 { put(x, y, outline) }
                    else if d > outer - 2.4 { put(x, y, y < Int(c) ? light : dark) }
                    else if d > outer - 4.6 { put(x, y, Ink(rgb: 0x5A5A5A, alpha: 0.55)) }
                    else { put(x, y, Ink(rgb: 0x2A2A2A, alpha: 0.35)) }
                }
            }
            // Notches pointing out: up, down, left, right.
            let m = size / 2, e = 4
            for i in 0..<3 {
                for j in -i...i {
                    put(m + j, e + 2 - i, icon)
                    put(m + j, size - 1 - e - 2 + i, icon)
                    put(e + 2 - i, m + j, icon)
                    put(size - 1 - e - 2 + i, m + j, icon)
                }
            }
        }
    }

    /// The stick's knob: a small bevelled tile, orange while sprinting.
    static func knob(_ size: Int, sprinting: Bool) -> UIImage {
        tile(size, pressed: false, lit: sprinting, icon: [])
    }

    // Icons, original pixel drawings.
    static let jump = [
        "....#....",
        "...###...",
        "..#####..",
        ".#######.",
        "#########",
        "...###...",
        "...###...",
        "...###...",
    ]
    static let sneak = [
        "...###...",
        "...###...",
        "...###...",
        "#########",
        ".#######.",
        "..#####..",
        "...###...",
        "....#....",
        ".........",
        "#########",
    ]
    static let pause = [
        "##...##",
        "##...##",
        "##...##",
        "##...##",
        "##...##",
        "##...##",
        "##...##",
    ]
    static let chat = [
        "#########",
        "#.......#",
        "#.##.##.#",
        "#.......#",
        "#########",
        "..##.....",
        "..#......",
    ]
    static let camera = [
        "..#####..",
        ".#.....#.",
        "#..###..#",
        "#..#.#..#",
        "#..###..#",
        ".#.....#.",
        "..#####..",
    ]
    static let inventory = [
        "###.###.###",
        "###.###.###",
        "...........",
        "###.###.###",
        "###.###.###",
    ]
    static let back = [
        "....#......",
        "...##......",
        "..#########",
        ".##########",
        "..#########",
        "...##......",
        "....#......",
    ]

    /// The pointer drawn in menus (iPhone shows none): white with a dark outline, its tip at
    /// the top left (the spot the game uses).
    static func pointer() -> UIImage {
        let rows = [
            "X...........",
            "XX..........",
            "XWX.........",
            "XWWX........",
            "XWWWX.......",
            "XWWWWX......",
            "XWWWWWX.....",
            "XWWWWWWX....",
            "XWWWWWWWX...",
            "XWWWWWXXXX..",
            "XWWXWWX.....",
            "XWX.XWWX....",
            "XX..XWWX....",
            "X....XWWX...",
            ".....XWWX...",
            "......XX....",
        ]
        return image(16) { put in
            for (y, row) in rows.enumerated() {
                for (x, c) in row.enumerated() {
                    if c == "X" { put(x, y, Ink(rgb: 0x111111, alpha: 1)) }
                    if c == "W" { put(x, y, Ink(rgb: 0xFFFFFF, alpha: 1)) }
                }
            }
        }
    }

    static let send = [
        "#..........",
        "####.......",
        "#######....",
        "##########.",
        "#######....",
        "####.......",
        "#..........",
    ]

    static let chest = [
        "###########",
        "#.........#",
        "#.........#",
        "###########",
        "#....#....#",
        "#...###...#",
        "#....#....#",
        "#.........#",
        "###########",
    ]
    /// Right-click / Use button icon: a crisp mouse with its right button highlighted.
    static let use = [
        "..#######..",
        ".#...#...#.",
        "#....#####.",
        "#....#####.",
        "#....#####.",
        "###########",
        "#.........#",
        "#.........#",
        ".#.......#.",
        "..#######..",
    ]
    static let mods = [
        "...#...#...",
        "..###.###..",
        ".##..#..##.",
        "##.......##",
        "##..###..##",
        "##.......##",
        ".##..#..##.",
        "..###.###..",
        "...#...#...",
    ]
    static let hideKeyboard = [
        "###########",
        "#.#.#.#.#.#",
        "###########",
        "#..#####..#",
        "###########",
        "...........",
        "...#####...",
        "....###....",
        ".....#.....",
    ]
    static let keyboard = [
        "###########",
        "#.#.#.#.#.#",
        "###########",
        "#.#.#.#.#.#",
        "###########",
        "#..#####..#",
        "###########",
    ]
}

/// A crisp pixel image view: nearest-neighbour scaling.
class PixelImageView: UIImageView {
    override init(image: UIImage?) {
        super.init(image: image)
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        contentMode = .scaleToFill
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.magnificationFilter = .nearest
        contentMode = .scaleToFill
    }

    required init?(coder: NSCoder) { fatalError() }
}
