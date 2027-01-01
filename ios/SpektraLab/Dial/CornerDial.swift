//  CornerDial.swift — the quarter dials in the corners of the camera and the editor: flat rings round a corner of the
//  page, each turned by a finger of its own. What a ring shows is drawn by the page that owns it (`DialRing.face`).

import SwiftUI
import UIKit

/// Where a dial's centre is.
enum DialCorner {
    case topLeading, topTrailing, bottomTrailing

    /// The middle of the quarter that shows, in degrees clockwise from the right (y runs down).
    var middle: Double {
        switch self {
        case .topLeading: 45
        case .topTrailing: 135
        case .bottomTrailing: 225
        }
    }

    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomTrailing: .bottomTrailing
        }
    }

    /// The corner itself in a square of this side.
    func centre(_ side: CGFloat) -> CGPoint {
        switch self {
        case .topLeading: .zero
        case .topTrailing: CGPoint(x: side, y: 0)
        case .bottomTrailing: CGPoint(x: side, y: side)
        }
    }
}

/// One ring of a dial.
struct DialRing: Identifiable {
    enum Motion {
        /// The marks turn with the finger and the chosen one stands at `rest`.
        case turns
        /// The marks stand still from `rest` on, and the finger goes to the one it wants.
        case stands
    }

    let id: String
    let inner: CGFloat
    let outer: CGFloat
    var motion: Motion = .turns
    let count: Int
    let index: Int
    /// Degrees from one mark to the next; below 0 the next one is counter-clockwise.
    let step: Double
    let rest: Double
    /// Picked at every mark the finger passes, or only where it lets go (a film is not developed for each one passed).
    var live = true
    /// Where the ring stands between its marks, when something else moves it too (the zoom): it goes by this, not by `index`.
    var place: Double?
    /// Every move of the finger, between the marks too.
    var follow: ((Double) -> Void)?
    let name: String
    let value: (Int) -> String
    let pick: (Int) -> Void
    /// A tap on a mark, where it does more than pick it.
    var tap: ((Int) -> Void)?
    /// One mark: its angle, and whether it is the chosen one.
    let face: (inout DialPen, _ mark: Int, _ angle: Double, _ on: Bool) -> Void

    func angle(_ mark: Int, at position: Double) -> Double {
        motion == .stands ? rest + Double(mark) * step : rest + (Double(mark) - position) * step
    }

    func clamped(_ position: Double) -> Double { min(max(position, 0), Double(max(count - 1, 0))) }
}

/// Draws on a dial, in points and degrees about its corner.
struct DialPen {
    var ctx: GraphicsContext
    let centre: CGPoint
    /// The page's scale: 1 on a 440 pt wide phone.
    let scale: CGFloat

    /// The same pen with everything larger, the radii too.
    func grown(_ by: CGFloat) -> DialPen { DialPen(ctx: ctx, centre: centre, scale: scale * by) }

    func point(_ radius: CGFloat, _ angle: Double) -> CGPoint {
        let a = angle * .pi / 180
        return CGPoint(x: centre.x + radius * scale * cos(a), y: centre.y + radius * scale * sin(a))
    }

    func disc(_ radius: CGFloat, _ colour: Color, edge: Bool = false) {
        let r = radius * scale, circle = Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        ctx.fill(circle, with: .color(colour))
        if edge { ctx.stroke(circle, with: .color(.labHairline), lineWidth: 1) }
    }

    func tick(_ outer: CGFloat, _ angle: Double, on: Bool, opacity: Double = 1) {
        var line = Path()
        line.move(to: point(outer - 7, angle))
        line.addLine(to: point(outer - (on ? 19 : 14), angle))
        ctx.stroke(line, with: .color(Color.labCream.opacity((on ? 1 : 0.3) * opacity)), style: StrokeStyle(lineWidth: (on ? 2.5 : 1.5) * scale, lineCap: .round))
    }

    /// Drawing at a place on the dial, turned by `turn` degrees.
    func at(_ radius: CGFloat, _ angle: Double, turn: Double = 0, _ draw: (inout GraphicsContext) -> Void) {
        var c = ctx
        let p = point(radius, angle)
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: .degrees(turn))
        c.scaleBy(x: scale, y: scale)
        draw(&c)
    }

    /// A straight word. `turn` 0 is upright. `fit`: the points it may take; a longer one is set smaller.
    func word(_ text: String, _ radius: CGFloat, _ angle: Double, turn: Double = 0, size: CGFloat, medium: Bool = false,
              _ colour: Color = .labCream, anchor: UnitPoint = .center, fit: CGFloat = .infinity) {
        let word = ctx.resolve(Text(text).font(.system(size: size, weight: medium ? .medium : .regular)).foregroundStyle(colour))
        let small = fit == .infinity ? 1 : min(1, fit / max(word.measure(in: CGSize(width: 400, height: 100)).width, 1))
        at(radius, angle, turn: turn) {
            $0.scaleBy(x: small, y: small)
            $0.draw(word, at: .zero, anchor: anchor)
        }
    }

    func symbol(_ name: String, _ radius: CGFloat, _ angle: Double, turn: Double = 0, size: CGFloat, _ colour: Color = .labCream) {
        at(radius, angle, turn: turn) {
            $0.draw(Text(Image(systemName: name)).font(.system(size: size, weight: .regular)).foregroundStyle(colour), at: .zero)
        }
    }

    func spot(_ radius: CGFloat, _ angle: Double, size: CGFloat, _ colour: Color) {
        at(radius, angle) { $0.fill(Path(ellipseIn: CGRect(x: -size, y: -size, width: 2 * size, height: 2 * size)), with: .color(colour)) }
    }

    /// Words along a ring, their feet on `radius` and their heads to the corner: for the two top corners. `fit`: the
    /// degrees they may take; longer ones are set smaller, down to 0.8, then cut short.
    func arc(_ text: String, _ radius: CGFloat, _ angle: Double, font: UIFont, _ colour: Color, fit: Double = .infinity) {
        func set(_ s: String, _ f: UIFont) -> (line: CTLine, width: Double) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f]))
            return (line, CTLineGetTypographicBounds(line, nil, nil, nil))
        }
        var text = text, font = font
        var (line, total) = set(text, font)
        let room = fit * .pi / 180 * radius
        if total > room {
            font = font.withSize(font.pointSize * max(0.8, room / total))
            (line, total) = set(text, font)
            var kept = text
            while total > room + 0.5, kept.count > 1 {
                kept.removeLast()
                text = kept.trimmingCharacters(in: .whitespaces) + "…"
                (line, total) = set(text, font)
            }
        }
        let middle = radius - (font.ascender + font.descender) / 2       // of a letter's box: its feet are on the line
        var at = 0
        for letter in text {
            let next = at + String(letter).utf16.count
            let from = CTLineGetOffsetForStringIndex(line, at, nil), to = CTLineGetOffsetForStringIndex(line, next, nil)
            at = next
            guard letter != " " else { continue }
            let a = angle - Double(((from + to) / 2 - total / 2) / radius) * 180 / .pi
            self.at(middle, a, turn: a - 90) {
                $0.draw(Text(String(letter)).font(Font(font as CTFont)).foregroundStyle(colour), at: .zero)
            }
        }
    }
}

/// A dial: rings from the outermost in, and the disc in the corner. Closed, it shows `shut` at `closedRadius` and a tap
/// opens it; without `isOpen` it is always open.
struct CornerDial: View {
    let corner: DialCorner
    let rings: [DialRing]
    let hub: CGFloat
    var scale: CGFloat = 1
    var closedRadius: CGFloat = 138
    /// Nil: a dial that does not close.
    var isOpen: Bool? = nil
    let name: String
    var open: () -> Void = {}
    /// The closed dial's face, on its two rings.
    var shut: (inout DialPen) -> Void = { _ in }
    @AppStorage("SpektraLab.haptics") private var haptics = true

    /// A ring under a finger, or settling after one.
    private struct Turn { var ring: String; var from: Double; var position: Double; var lastAngle: Double; var moved = false }
    @State private var turn: Turn?
    @State private var held: [String: Double] = [:]
    @State private var ticks = 0
    /// Where the finger came down; nil once it is up.
    @State private var down: CGPoint?

    private var radius: CGFloat { rings.first?.outer ?? closedRadius }
    private var opened: Bool { isOpen ?? true }
    private var side: CGFloat { (opened ? radius : closedRadius) * scale }

    private func position(_ ring: DialRing) -> Double { held[ring.id] ?? ring.place ?? Double(ring.index) }
    /// Under a finger, here or on the scene, the dial is where the finger has it: nothing to animate.
    private var moving: Bool { turn != nil || rings.contains { held[$0.id] == nil && ($0.place.map { abs($0 - $0.rounded()) > 0.001 } ?? false) } }
    /// The camera's zoom goes at one speed all the way, and a ring that shows it goes with it; the others ease.
    private var turning: Animation { rings.contains { $0.place != nil } ? .linear(duration: CameraView.glideTime) : .snappy(duration: 0.28) }

    var body: some View {
        DialFace(corner: corner, rings: rings, hub: hub, scale: scale, closed: closedRadius, shut: shut,
                 open: opened ? 1 : 0, first: rings.first.map(position) ?? 0, second: rings.dropFirst().first.map(position) ?? 0,
                 size: max(radius, closedRadius) * scale)
            .frame(width: side, height: side, alignment: corner.alignment)
            .contentShape(DialQuarter(corner: corner))
            .gesture(finger)
            .animation(.smooth(duration: 0.3), value: opened)
            .animation(moving ? nil : turning, value: rings.map(position))
            .sensoryFeedback(.selection, trigger: ticks) { _, _ in haptics }
            // A mark picked elsewhere (the list of all films, the meter), or the pick taken up: the dial goes by it again.
            .onChange(of: rings.map { "\($0.id)\($0.index)" }) { _, _ in if turn == nil { held = [:] } }
            // The inner ring swaps the outer one while the finger is still on it: only what has gone is let go.
            .onChange(of: rings.map(\.id)) { _, now in
                if let t = turn, !now.contains(t.ring) { turn = nil }
                held = held.filter { now.contains($0.key) }
            }
            .task(id: held.isEmpty || turn != nil) {
                // A pick that was refused: back to what is so.
                guard turn == nil, !held.isEmpty, (try? await Task.sleep(for: .seconds(0.9))) != nil else { return }
                held = [:]
            }
            .accessibilityElement(children: .ignore)
            .accessibilityRepresentation { spoken }
    }

    /// What VoiceOver finds: a button while closed, an adjustable line for each ring while open.
    @ViewBuilder private var spoken: some View {
        if opened {
            VStack {
                ForEach(rings) { ring in
                    Text(ring.name)
                        .accessibilityValue(ring.count > 0 ? ring.value(min(max(ring.index, 0), ring.count - 1)) : "")
                        .accessibilityAdjustableAction { way in
                            let next = ring.index + (way == .increment ? 1 : -1)
                            if (0..<ring.count).contains(next) { ring.pick(next) }
                        }
                        .accessibilityAction {
                            if let tap = ring.tap, (0..<ring.count).contains(ring.index) { tap(ring.index) }
                        }
                }
            }
        } else {
            Button(name, action: open)
                .accessibilityValue(rings.filter { (0..<$0.count).contains($0.index) }.map { $0.value($0.index) }.joined(separator: ", "))
        }
    }

    // MARK: the finger

    private func polar(_ p: CGPoint) -> (radius: CGFloat, angle: Double) {
        let c = corner.centre(side), x = p.x - c.x, y = p.y - c.y
        var a = atan2(y, x) * 180 / .pi
        if a < -45 { a += 360 }
        return (hypot(x, y) / scale, a)
    }

    private var finger: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { g in
                guard opened else { return }
                let at = polar(g.location)
                if down != g.startLocation {
                    // The ring that is touched first is the one that turns, wherever the finger goes from there.
                    down = g.startLocation
                    let start = polar(g.startLocation)
                    turn = rings.first { start.radius >= $0.inner && start.radius < $0.outer + 12 && $0.count > 0 }
                        .map { Turn(ring: $0.id, from: position($0), position: position($0), lastAngle: start.angle) }
                }
                guard var t = turn, let ring = rings.first(where: { $0.id == t.ring }) else { return }
                if !t.moved {
                    guard hypot(g.translation.width, g.translation.height) > 7 else { return }
                    t.moved = true
                }
                let before = Int(t.position.rounded())
                switch ring.motion {
                case .turns: t.position = ring.clamped(t.position - (at.angle - t.lastAngle) / ring.step)
                case .stands: t.position = ring.clamped(((at.angle - ring.rest) / ring.step).rounded())
                }
                t.lastAngle = at.angle
                turn = t
                held[ring.id] = t.position
                let now = Int(t.position.rounded())
                if now != before {
                    ticks += 1
                    if ring.live { ring.pick(now) }
                }
                ring.follow?(t.position)          // after the mark: between two, the finger has the last word
            }
            .onEnded { g in
                down = nil
                let t = turn
                turn = nil
                guard opened else {
                    if hypot(g.translation.width, g.translation.height) < 30 { open() }
                    return
                }
                guard let t, let ring = rings.first(where: { $0.id == t.ring }) else { return }
                if t.moved {
                    var end = t.position
                    if ring.motion == .turns {
                        // A flick carries on a little.
                        let on = (polar(g.predictedEndLocation).angle - polar(g.location).angle) / ring.step
                        end = ring.clamped(end - min(max(on * 0.6, -6), 6))
                    }
                    settle(ring, at: Int(end.rounded()), tapped: false)
                } else {
                    let a = polar(g.location).angle
                    let mark = ring.motion == .stands ? ((a - ring.rest) / ring.step).rounded()
                        : (position(ring) + (a - ring.rest) / ring.step).rounded()
                    guard mark >= 0, mark < Double(ring.count) else { return }
                    settle(ring, at: Int(mark), tapped: true)
                }
            }
    }

    private func settle(_ ring: DialRing, at mark: Int, tapped: Bool) {
        // A ring that goes by its `place` waits for it: the scene and the dial move together.
        held[ring.id] = ring.place == nil ? Double(mark) : nil
        if tapped { ticks += 1 }
        if tapped, let tap = ring.tap { tap(mark) } else if mark != ring.index || !ring.live { ring.pick(mark) }
        if ring.live { ring.follow?(Double(mark)) }      // let go between two marks: on the one it settles at
    }
}

/// The touchable quarter.
private struct DialQuarter: Shape {
    let corner: DialCorner
    func path(in rect: CGRect) -> Path {
        let c = corner.centre(rect.width), r = rect.width
        return Path(ellipseIn: CGRect(x: rect.minX + c.x - r, y: rect.minY + c.y - r, width: 2 * r, height: 2 * r))
            .intersection(Path(rect))
    }
}

/// The drawing, with everything that moves as its animatable data.
private struct DialFace: View, Animatable {
    let corner: DialCorner
    let rings: [DialRing]
    let hub: CGFloat
    let scale: CGFloat
    let closed: CGFloat
    let shut: (inout DialPen) -> Void
    var open: CGFloat
    var first: Double
    var second: Double
    let size: CGFloat

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<Double, Double>> {
        get { AnimatablePair(open, AnimatablePair(first, second)) }
        set { open = newValue.first; first = newValue.second.first; second = newValue.second.second }
    }

    var body: some View {
        Canvas { ctx, size in
            let pen = DialPen(ctx: ctx, centre: corner.centre(size.width), scale: scale)
            let full = rings.first?.outer ?? closed
            let outer = closed + (full - closed) * open
            pen.disc(outer, .labPanel, edge: open > 0.01)
            // The second ring's edge moves from the closed dial's to its own.
            let edge = rings.count > 1 ? rings[1].outer : hub
            pen.disc(closed * 2 / 3 + (edge - closed * 2 / 3) * open, .labPanelStrong)
            if open < 0.5 {
                var c = ctx
                c.opacity = 1 - open * 2
                var face = DialPen(ctx: c, centre: pen.centre, scale: scale)
                shut(&face)
            } else {
                var c = ctx
                c.opacity = open * 2 - 1
                if rings.count > 1 {
                    DialPen(ctx: c, centre: pen.centre, scale: scale).disc(hub, .labInk)
                }
                for (i, ring) in rings.enumerated() where ring.count > 0 {
                    let at = i == 0 ? first : second
                    let chosen = ring.motion == .stands ? Int(at.rounded()) : Int(ring.clamped(at).rounded())
                    let reach = Int((62 / abs(ring.step)).rounded(.up))
                    let marks = ring.motion == .stands ? 0...(ring.count - 1)
                        : max(0, chosen - reach)...min(ring.count - 1, chosen + reach)
                    for mark in marks {
                        var face = DialPen(ctx: c, centre: pen.centre, scale: scale)
                        ring.face(&face, mark, ring.angle(mark, at: at), mark == chosen)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(closed == size / scale ? 0 : 0.16 * open), radius: 12, y: 4)
        .allowsHitTesting(false)
    }
}
