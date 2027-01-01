//  DialLook.swift — what the dial pages are drawn with: the serif face for film and paper names, the two pictures
//  (a film roll, a printed photo), the round buttons and the coral button.

import SwiftUI
import UIKit

enum DialType {
    /// EB Garamond (SIL Open Font License, `Fonts/EBGaramond-OFL.txt`) for the names of things; its letters are small
    /// for their size, so it is set 1.14 times as large as the sans beside it. Chinese falls back to the system's face.
    static func serif(_ size: CGFloat, medium: Bool = false) -> UIFont {
        UIFont(name: medium ? "EBGaramond-Medium" : "EBGaramond-Regular", size: size * 1.14)
            ?? UIFont.systemFont(ofSize: size, weight: medium ? .medium : .regular)
    }

    static func title(_ size: CGFloat) -> Font { .custom("EBGaramond-Regular", size: size, relativeTo: .largeTitle) }
}

extension Color {
    // The pictures' one tint each, the same on both themes.
    static let dialAmber = lab(0xe8a55a, 0xe8a55a), dialPeach = lab(0xebc9b7, 0xebc9b7), dialMint = lab(0xbcd1ca, 0xbcd1ca),
               dialLilac = lab(0xcbcadb, 0xcbcadb), dialGrey = lab(0x9c9a92, 0x87867f)
}

extension DialPen {
    private func line(_ c: GraphicsContext, _ path: Path, _ width: CGFloat) {
        c.stroke(path, with: .color(.labCream), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    /// A roll of 35 mm film, `size` times 30 points, turned by `turn`.
    func filmRoll(_ radius: CGFloat, _ angle: Double, turn: Double, size: CGFloat, tint: Color, opacity: Double = 1) {
        at(radius, angle, turn: turn) { c in
            c.opacity *= opacity
            c.scaleBy(x: size, y: size)
            let w = 1.5 / size
            var tongue = Path()
            tongue.addLines([CGPoint(x: 4, y: -7), CGPoint(x: 15, y: -7), CGPoint(x: 15, y: 8), CGPoint(x: 4, y: 8)])
            c.fill(tongue, with: .color(.labInk))
            line(c, tongue, w)
            for x in [8.0, 12] { for y in [-4.2, 5.2] {
                c.fill(Path(ellipseIn: CGRect(x: x - 1.1 / size, y: y - 1.1 / size, width: 2.2 / size, height: 2.2 / size)), with: .color(.labCream))
            } }
            let knob = Path(CGRect(x: -7, y: -14.5, width: 6, height: 3.5))
            c.fill(knob, with: .color(.labCream))
            let can = Path(roundedRect: CGRect(x: -12, y: -11, width: 16, height: 23), cornerRadius: 2)
            c.fill(can, with: .color(tint))
            line(c, can, w)
            var bands = Path()
            bands.move(to: CGPoint(x: -12, y: -5.5)); bands.addLine(to: CGPoint(x: 4, y: -5.5))
            bands.move(to: CGPoint(x: -12, y: 6.5)); bands.addLine(to: CGPoint(x: 4, y: 6.5))
            line(c, bands, w)
        }
    }

    /// A printed photo with its white edge.
    func print(_ radius: CGFloat, _ angle: Double, turn: Double, size: CGFloat, tint: Color, opacity: Double = 1) {
        at(radius, angle, turn: turn) { c in
            c.opacity *= opacity
            c.scaleBy(x: size, y: size)
            let w = 1.5 / size
            let sheet = Path(roundedRect: CGRect(x: -10, y: -12.5, width: 20, height: 25), cornerRadius: 1.5)
            c.fill(sheet, with: .color(.labInk))
            line(c, sheet, w)
            let picture = Path(CGRect(x: -6.5, y: -9, width: 13, height: 14))
            c.fill(picture, with: .color(tint))
            line(c, picture, w)
            var hills = Path()
            hills.addLines([CGPoint(x: -6.5, y: 3), CGPoint(x: -2, y: -2.5), CGPoint(x: 1.5, y: 1.5), CGPoint(x: 3.5, y: -0.5), CGPoint(x: 6.5, y: 3)])
            line(c, hills, w)
        }
    }
}

/// A round 50 pt button of the corner blocks.
struct DialButtonFace: View {
    let symbol: String
    var scale: CGFloat = 1
    var turn: Double = 0
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18 * scale, weight: .regular))
            .foregroundStyle(Color.labCream)
            .rotationEffect(.degrees(turn))
            .frame(width: 50 * scale, height: 50 * scale)
            .background(Color.labPanel, in: Circle())
            .contentShape(Circle())
    }
}

/// Back to the page before: the one dark button, so that it is not taken for a tool.
struct DialBackFace: View {
    var scale: CGFloat = 1
    var body: some View {
        Image(systemName: "chevron.left")
            .font(.system(size: 21 * scale, weight: .semibold))
            .foregroundStyle(Color.labOnCream)
            .frame(width: 54 * scale, height: 54 * scale)
            .background(Color.labCream, in: Circle())
            .contentShape(Circle())
    }
}

/// The page's one coral button: the shutter, save, back to the camera.
struct CoralFace: View {
    var symbol: String?
    var scale: CGFloat = 1
    var body: some View {
        ZStack {
            Circle().fill(Color.labInk).frame(width: 86 * scale, height: 86 * scale)
            Circle().stroke(Color.labCream, lineWidth: 2).frame(width: 75 * scale, height: 75 * scale)
            Circle().fill(Color.labRed).frame(width: 63 * scale, height: 63 * scale)
            if let symbol {
                Image(systemName: symbol).font(.system(size: 22 * scale, weight: .regular)).foregroundStyle(.white)
            }
        }
        .contentShape(Circle())
    }
}

extension View {
    /// Its middle at a place of the dial pages' drawing: 440 wide, `y` down from the top, or up from the foot where below 0.
    func dialSpot(_ x: CGFloat, _ y: CGFloat, in size: CGSize) -> some View {
        let s = size.width / 440
        return position(x: x * s, y: y < 0 ? size.height + y * s : y * s)
    }
}
