//  LiveFilmEdge.swift — the film's edge round the live picture: the strip the engine lays the shot into, in its own
//  measures (135: 35 mm wide, holes of 2.8 × 1.98 mm every 4.75 mm; 120 has none), so a shot is framed as it will be cut.

import SwiftUI

struct LiveFilmEdge: View {
    let gate: FilmGate
    /// What the film prints on its edge; nil: nothing.
    let words: String?
    let number: Int
    let ink: Color
    /// The room on the page.
    let box: CGSize

    /// Nil for a strip that is not drawn here: one that runs the other way, or a cine gauge.
    init?(look: PhotoRecipe, film: String, monochrome: Bool, box: CGSize) {
        let gate = FilmGateCatalog.resolve(selection: look.overscanFormat, imageAspect: 3.0 / 4.0)
        guard ["135", "135_xpan"].contains(gate.id) || gate.on120 && gate.id != "120_645",
              look.stripOrientation != FilmStripOrientation.horizontal.rawValue else { return nil }
        self.gate = gate
        self.box = box
        let own = EdgeWords.of(look.filmStock, name: film, on120: gate.on120)
        words = own.map { own in look.edgeText.flatMap { $0.isEmpty ? nil : $0.uppercased() } ?? own }
        number = CameraBody.nextFrame
        ink = monochrome ? Color(white: 0.85) : Color(red: 1, green: 0.66, blue: 0.4)
    }

    /// Points a millimetre: the whole strip across the room, and the frame with its gaps down it.
    private var mm: CGFloat { min(box.width / gate.filmWidthMM, box.height / (gate.longEdgeMM + 2)) }
    /// The frame, what a shot keeps.
    var frame: CGSize { CGSize(width: gate.shortEdgeMM * mm, height: gate.longEdgeMM * mm) }
    /// The 3:4 live picture that fills the frame; the rest of it is under the strip, as it is cut from the shot.
    var finder: CGSize {
        let height = max(frame.height, frame.width * 4 / 3)
        return CGSize(width: height * 3 / 4, height: height)
    }
    var corner: CGFloat { 0.4 * mm }

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.03)))
            let left = (size.width - gate.filmWidthMM * mm) / 2, right = size.width - left
            if !gate.on120 {
                let wide = 2.8 * mm, high = 1.98 * mm, pitch = 4.75 * mm, inset = 2.01 * mm
                // Eight holes a frame, as many above its middle as below.
                var y = size.height / 2 - pitch / 2
                while y > -high { y -= pitch }
                while y < size.height + high {
                    for x in [left + inset, right - inset - wide] {
                        ctx.fill(Path(roundedRect: CGRect(x: x, y: y - high / 2, width: wide, height: high), cornerRadius: 0.5 * mm), with: .color(.white))
                    }
                    y += pitch
                }
            }
            let band = (gate.on120 ? (gate.filmWidthMM - gate.shortEdgeMM) / 2 : 2.01) * mm
            func write(_ text: String, x: CGFloat, y: CGFloat) {
                var c = ctx
                c.translateBy(x: x, y: y)
                c.rotate(by: .degrees(90))
                c.draw(Text(text).font(.system(size: min(band, 2 * mm) * 0.72, weight: .bold)).foregroundStyle(ink), at: .zero)
            }
            if let words { write(words, x: right - band / 2, y: size.height / 2 - frame.height * 0.2) }
            for x in [left + band / 2, right - band / 2] { write("\(number)", x: x, y: size.height / 2 + frame.height * 0.38) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
