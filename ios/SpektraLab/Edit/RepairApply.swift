//  RepairApply.swift — 修复 on the app's frames and on the screen: the repairs laid into a decoded frame, where a new one is
//  taken from, and where each lies on the picture shown. The model is `Repair.swift`, the pass `RepairPass.swift`.

import CoreGraphics
import Foundation

extension Repairs {
    /// `spot` with the place it is taken from, looked for on `frame` (a whole-photograph decode, before any repair) clear of
    /// the `others` and of the places it has been (`tried`): the best match within the picture shown (`inside`), for the
    /// finger can move that one. Nothing matches: a heal looks past the crop, then fills from its edge (nil); a clone is
    /// taken from beside itself — nil only where there is no room at all.
    static func sourced(_ spot: RepairSpot, others: [RepairSpot], tried: [RepairShift], on frame: DecodedFrame,
                        source: PixelSize, inside: [MaskPoint]) -> RepairSpot {
        let size = PixelSize(width: frame.width, height: frame.height), clone = spot.clone == true
        let taken = others + [spot] + tried.map { spot.moved(by: $0, size) }
        let whole = RepairPass.Map(frameToSource: .identity, source: size, inside: nil, width: frame.width, height: frame.height)
        let occupied = RepairPass.occupancy(taken.map(RepairPass.Repair.init), map: whole, width: frame.width, height: frame.height)
        func best(_ inside: [MaskPoint]?) -> RepairShift? {
            let map = RepairPass.Map(frameToSource: .identity, source: size, inside: inside, width: frame.width, height: frame.height)
            let found = frame.pixels.withUnsafeBufferPointer { buf in
                buf.baseAddress.flatMap {
                    RepairPass.chooseShift(RepairPass.Repair(spot), map: map, image: $0, width: frame.width, height: frame.height,
                                           channels: 3, occupied: occupied)
                }
            }.map { clone ? RepairPass.snapped($0, source: source) : $0 }
            return found.flatMap { fits(spot, $0, source, inside: inside) ? $0 : nil }
        }
        var out = spot
        out.shift = best(inside) ?? (clone ? beside(spot, source, inside: inside) ?? beside(spot, source) : best(nil))
        return out
    }

    /// 自动查找 on `frame` (a whole-photograph decode, before any repair): the `room` clearest specks — or `scratches` — in the
    /// picture shown (`inside`; nil: the photograph) that no repair in `kept` covers already, each with the place it is taken from (nil: filled from its edge), and whether
    /// there were more.
    static func search(_ frame: DecodedFrame, scratches: Bool, kept: [RepairSpot], room: Int, sensitivity: Double,
                       source: PixelSize, inside: [MaskPoint]? = nil) -> (spots: [RepairSpot], more: Bool) {
        let w = frame.width, h = frame.height, size = PixelSize(width: w, height: h), long = Double(max(w, h, 1))
        // Luminance of linear ProPhoto; the finder takes its ln.
        let light = frame.pixels.withUnsafeBufferPointer { px in
            (0..<w * h).map { max(0.28804 * px[$0 * 3] + 0.71187 * px[$0 * 3 + 1] + 0.00009 * px[$0 * 3 + 2], 0) }
        }
        func find(_ light: [Float], _ w: Int, _ h: Int) -> RepairDetect.Result {
            RepairDetect.find(lum: light.map { log($0 + 1e-4) }, width: w, height: h, sensitivity: sensitivity, dust: !scratches, scratches: scratches)
        }
        let map = RepairPass.Map(frameToSource: .identity, source: size, inside: nil, width: w, height: h)
        var covered = occupied(kept, map)
        let shown = CGMutablePath()
        if let inside { shown.addLines(between: inside.map { CGPoint(x: $0.x * Double(w), y: $0.y * Double(h)) }) }
        func isNew(_ points: [(Double, Double)]) -> Bool {
            guard inside == nil || points.contains(where: { shown.contains(CGPoint(x: $0.0, y: $0.1)) }) else { return false }
            return points.count { covered[min(Int($0.1), h - 1) * w + min(Int($0.0), w - 1)] } * 2 < points.count
        }
        func stroke(_ line: RepairDetect.Line) -> RepairSpot {
            let points = thinned(line.points.map { MaskPoint($0.0 / Double(w), $0.1 / Double(h)) })
            return RepairSpot(centre: points[0], radius: line.radius / long, along: Array(points.dropFirst()), found: true)
        }
        let new: [RepairSpot]
        var capped = 0
        if scratches {
            // The finder sees lines up to about 5 px wide: wider ones at a half and a quarter of the size.
            var lines: [RepairDetect.Line] = [], light = light, lw = w, lh = h
            for scale in [1.0, 2, 4] {
                if scale > 1 {
                    let row = lw
                    lw /= 2; lh /= 2
                    light = (0..<lw * lh).map { i in
                        let at = i / lw * 2 * row + i % lw * 2
                        return (light[at] + light[at + 1] + light[at + row] + light[at + row + 1]) / 4
                    }
                }
                let seen = find(light, lw, lh)
                covered = occupied(kept + lines.map(stroke), map)
                lines += seen.lines.map { line in
                    var line = line
                    line.points = line.points.map { ($0.0 * scale, $0.1 * scale) }
                    line.radius *= scale
                    return line
                }.filter { isNew($0.points) }
                capped += seen.cappedLines
            }
            new = lines.sorted { $0.strength > $1.strength }.map(stroke)
        } else {
            let found = find(light, w, h)
            capped = found.cappedSpots
            new = found.spots.filter { isNew([($0.x, $0.y)]) }.map {
                RepairSpot(centre: MaskPoint($0.x / Double(w), $0.y / Double(h)), radius: $0.radius / long, found: true)
            }
        }
        var spots = Array(new.prefix(max(room, 0)))
        let taken = occupied(kept + spots, map)
        frame.pixels.withUnsafeBufferPointer { px in
            guard let base = px.baseAddress else { return }
            for i in spots.indices {
                spots[i].shift = RepairPass.chooseShift(RepairPass.Repair(spots[i]), map: map, image: base, width: w, height: h, channels: 3, occupied: taken)
                    .flatMap { fits(spots[i], $0, source) ? $0 : nil }
            }
        }
        return (spots, capped > 0 || new.count > spots.count)
    }

    private static func occupied(_ spots: [RepairSpot], _ map: RepairPass.Map) -> [Bool] {
        RepairPass.occupancy(spots.map(RepairPass.Repair.init), map: map, width: Int(map.width), height: Int(map.height))
    }
}

extension DecodedFrame {
    /// The frame with `spots` healed. In place, as `balanced`: every caller owns a frame it has just decoded. The frame
    /// must be the whole photograph (before `applying(crop)`).
    nonisolated func healed(_ spots: [RepairSpot]?) -> DecodedFrame {
        guard let spots, !spots.isEmpty, width > 0, height > 0 else { return self }
        pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            RepairPass.heal(Repairs.ask(spots, width: width, height: height), into: UnsafeMutablePointer(mutating: base),
                            width: width, height: height, channels: 3)
        }
        return self
    }
}

extension FrameCrop {
    /// A point of the picture shown (normalised, after crop, straighten, turns and mirror) on the photograph
    /// (normalised S). The inverse of `DecodedFrame.applying`, point by point.
    func sourcePoint(shown n: CGPoint, source: CGSize) -> CGPoint {
        var (x, y) = (Double(n.x), Double(n.y))
        switch quarterTurns {          // `orient` read backwards
        case 1: (x, y) = (y, 1 - x)
        case 2: (x, y) = (1 - x, 1 - y)
        case 3: (x, y) = (1 - y, x)
        default: break
        }
        if mirrored == true { x = 1 - x }
        let r = rect(in: source)
        let p = sourcePoint(CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height), in: source)
        return CGPoint(x: p.x / max(source.width, 1), y: p.y / max(source.height, 1))
    }

    /// The shown picture's long edge, in the photograph's pixels.
    func shownLongEdge(source: CGSize) -> Double {
        let r = rect(in: source)
        return Double(max(r.width, r.height))
    }
}

/// Where the photograph lies on the screen: through the crop, then the picture's place in its view. Made anew at every draw
/// and touch, and what a finger holds is kept on the photograph, so it stays under the finger whatever the picture does.
struct RepairPlace {
    let source: PixelSize
    let fit: PictureFit
    /// The shown picture's corners on the photograph.
    let inside: [MaskPoint]
    /// The shown picture's long edge, metric: what a repair's size is a share of.
    let long: Double
    private let toSource: MaskMatrix
    private let toShown: MaskMatrix

    init(source: PixelSize, crop: FrameCrop, fit: PictureFit) {
        let size = CGSize(width: source.width, height: source.height)
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
            .map { crop.sourcePoint(shown: $0, source: size) }
        self.source = source
        self.fit = fit
        inside = corners.map { MaskPoint($0.x, $0.y) }
        long = crop.shownLongEdge(source: size) / Double(max(source.width, source.height, 1))
        toSource = MaskMatrix(corners: corners)
        toShown = toSource.inverted
    }

    func photo(_ p: CGPoint) -> MaskPoint {
        let s = toSource.apply(fit.point(p))
        return MaskPoint(s.x, s.y)
    }

    func view(_ p: MaskPoint) -> CGPoint {
        let n = toShown.apply(CGPoint(x: p.x, y: p.y)), r = fit.rect
        return CGPoint(x: r.minX + n.x * r.width, y: r.minY + n.y * r.height)
    }

    /// A repair on the screen, or (`by` its shift) what it is taken from. The radius as `RepairPass.Map.radius` takes it.
    func shape(_ spot: RepairSpot, by shift: RepairShift = RepairShift(0, 0)) -> RepairShape {
        let points = spot.points.map { source.moved($0, by: shift) }, o = view(points[0]), step = 0.01
        let x = view(source.moved(points[0], by: RepairShift(step, 0))), y = view(source.moved(points[0], by: RepairShift(0, step)))
        let scale = (hypot(x.x - o.x, x.y - o.y) + hypot(y.x - o.x, y.y - o.y)) / 2 / step
        return RepairShape(points: points.map(view), radius: scale * spot.radius)
    }

    enum Grip { case repair, origin }

    /// Which half of `spot` a finger at `p` has hold of, the nearer where both: on it or within `reach` of its edge, or —
    /// not `body` — of its handle alone.
    func grip(_ p: CGPoint, of spot: RepairSpot, reach: CGFloat, body: Bool = true) -> Grip? {
        func far(_ s: RepairShape) -> CGFloat? {
            let handle = hypot(p.x - s.anchor.x, p.y - s.anchor.y)
            return handle <= reach || body && s.distance(p) <= s.radius + reach ? handle : nil
        }
        let here = far(shape(spot)), there = spot.shift.flatMap { far(shape(spot, by: $0)) }
        guard let here else { return there == nil ? nil : .origin }
        return there.map { $0 < here } == true ? .origin : .repair
    }
}

/// A repair's line on the screen (one point: a disc) and its radius.
struct RepairShape {
    var points: [CGPoint]
    var radius: CGFloat

    /// Its handle: a disc's centre, the middle of a band's length.
    var anchor: CGPoint {
        var left = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } / 2
        for (a, b) in zip(points, points.dropFirst()) {
            let l = hypot(b.x - a.x, b.y - a.y)
            if l >= left, l > 0 { return CGPoint(x: a.x + (b.x - a.x) * left / l, y: a.y + (b.y - a.y) * left / l) }
            left -= l
        }
        return points[points.count - 1]
    }

    /// From `p` to its line.
    func distance(_ p: CGPoint) -> CGFloat {
        var best = hypot(p.x - points[0].x, p.y - points[0].y)
        for (a, b) in zip(points, points.dropFirst()) {
            let x = b.x - a.x, y = b.y - a.y, l2 = x * x + y * y
            let t = l2 > 0 ? min(max(((p.x - a.x) * x + (p.y - a.y) * y) / l2, 0), 1) : 0
            best = min(best, hypot(p.x - (a.x + t * x), p.y - (a.y + t * y)))
        }
        return best
    }
}
