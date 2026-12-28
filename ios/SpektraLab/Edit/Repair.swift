//  Repair.swift — 修复 (upstream 2.5.0's Repair): a speck, a hair or anything small covered from another place of the same
//  photograph, in the scene-linear frame BEFORE the film (`RepairPass`, copied from upstream), so grain and halation
//  develop over it. 修复 blends that place into the edge of the hole, 仿制 copies it as it is through a soft edge.
//  Kept in the photograph's own normalised coordinates (S: the whole decode, before crop / straighten / turns), sizes in
//  units of its long edge — so a crop changed later keeps them in place, and every decode size repairs the same places.
//  自动查找 is upstream's finder (`RepairDetect`, a copy: do not edit), for dust and for scratches, each asked for by itself.
//  Not ported: repairs on 无胶片 (Apple's decode).
//  The model types below are upstream's (`Model/LocalLayers.swift`, `Model/MaskFrame.swift`), trimmed to what is used.

import CoreGraphics
import Foundation
import simd

/// A point in S, normalised.
struct MaskPoint: Codable, Equatable, Hashable, Sendable {
    enum CodingKeys: String, CodingKey { case x = "x", y = "y" }
    var x: Double
    var y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// A shift in S, metric (units of the long edge): where a repair's patch is taken from, relative to the repair.
struct RepairShift: Codable, Equatable, Hashable, Sendable {
    enum CodingKeys: String, CodingKey { case dx = "dx", dy = "dy" }
    var dx: Double
    var dy: Double
    init(_ dx: Double, _ dy: Double) { self.dx = dx; self.dy = dy }
}

enum RepairMode: Sendable { case heal, clone }

/// A clone's look when nothing says otherwise.
enum RepairDefaults {
    static let feather = 0.5
    static let opacity = 1.0
}

/// What the next repair is made with (UserDefaults). Sizes: the radius, a share of the shown picture's long edge.
enum RepairSettings {
    static let clone = "SpektraLab.repairClone"
    static let line = "SpektraLab.repairLine"               // 笔画 rather than 圆点
    static let size = "SpektraLab.repairSize", lineSize = "SpektraLab.repairLineSize"
    static let feather = "SpektraLab.repairFeather", opacity = "SpektraLab.repairOpacity"
    static let restSize = 0.015, restLineSize = 0.005
}

/// One repair in S: a disc where a finger tapped, or the band it was drawn along.
struct RepairSpot: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id = UUID()
    /// The disc's centre, or where the band begins.
    var centre: MaskPoint
    /// Metric: the disc's radius, or half the band's width.
    var radius: Double
    /// Where its patch comes from; nil: filled from its edge alone (no patch near it matched).
    var shift: RepairShift? = nil
    /// The band's points after `centre`; nil: a disc. (Optional, as all below: photos saved before have none of them.)
    var along: [MaskPoint]? = nil
    /// 仿制 (true) rather than 修复.
    var clone: Bool? = nil
    /// A clone's soft edge, the share of the radius it falls over, and its opacity; nil: `RepairDefaults`.
    var feather: Double? = nil
    var opacity: Double? = nil
    /// Put there by 自动查找 and not touched since: the next search for its kind replaces it.
    var found: Bool? = nil

    var points: [MaskPoint] { [centre] + (along ?? []) }

    /// Moved by a metric offset, its patch with it.
    func moved(by d: RepairShift, _ source: PixelSize) -> RepairSpot {
        var out = self
        out.centre = source.moved(centre, by: d)
        out.along = along?.map { source.moved($0, by: d) }
        return out
    }
}

struct PixelSize: Codable, Equatable, Hashable, Sendable {
    var width: Int
    var height: Int

    /// The two sides in units of the long one.
    var metric: (x: Double, y: Double) {
        let long = Double(max(width, height, 1))
        return (max(Double(width), 1) / long, max(Double(height), 1) / long)
    }

    /// A point of S moved by a metric offset.
    func moved(_ p: MaskPoint, by d: RepairShift) -> MaskPoint { MaskPoint(p.x + d.dx / metric.x, p.y + d.dy / metric.y) }

    /// The metric offset from one point of S to another.
    func offset(from a: MaskPoint, to b: MaskPoint) -> RepairShift { RepairShift((b.x - a.x) * metric.x, (b.y - a.y) * metric.y) }
}

/// A 3 × 3, row-major, on the column (x, y, 1).
struct MaskMatrix: Equatable, Sendable {
    var m: [Double]
    init(_ m: [Double]) { precondition(m.count == 9); self.m = m }
    static let identity = MaskMatrix([1, 0, 0, 0, 1, 0, 0, 0, 1])

    /// The perspective that takes the unit square's corners — (0, 0), (1, 0), (1, 1), (0, 1) — to these four.
    init(corners q: [CGPoint]) {
        let (x0, y0, x1, y1) = (Double(q[0].x), Double(q[0].y), Double(q[1].x), Double(q[1].y))
        let (x2, y2, x3, y3) = (Double(q[2].x), Double(q[2].y), Double(q[3].x), Double(q[3].y))
        let sx = x0 - x1 + x2 - x3, sy = y0 - y1 + y2 - y3
        let det = (x1 - x2) * (y3 - y2) - (x3 - x2) * (y1 - y2)
        let g = (sx * (y3 - y2) - (x3 - x2) * sy) / det, h = ((x1 - x2) * sy - sx * (y1 - y2)) / det
        self.init([x1 - x0 + g * x1, x3 - x0 + h * x3, x0, y1 - y0 + g * y1, y3 - y0 + h * y3, y0, g, h, 1])
    }

    func apply(_ p: CGPoint) -> CGPoint {
        let x = Double(p.x), y = Double(p.y)
        var s = m[0] * x + m[1] * y + m[2], t = m[3] * x + m[4] * y + m[5]
        let w = m[6] * x + m[7] * y + m[8]
        if w != 1 { s /= w; t /= w }
        return CGPoint(x: s, y: t)
    }

    var inverted: MaskMatrix {
        let s = simd_double3x3(rows: [SIMD3(m[0], m[1], m[2]), SIMD3(m[3], m[4], m[5]), SIMD3(m[6], m[7], m[8])]).inverse
        return MaskMatrix([s[0][0], s[1][0], s[2][0], s[0][1], s[1][1], s[2][1], s[0][2], s[1][2], s[2][2]])
    }

    var key: String { m.map { String(format: "%.9g", $0) }.joined(separator: ",") }
}

enum Repairs {
    static let maxSpots = 200
    /// Points a band keeps at most.
    static let maxPoints = 64

    /// The repairs on a whole-photograph frame (S itself at this size).
    static func ask(_ spots: [RepairSpot], width: Int, height: Int) -> RepairPass.Ask {
        RepairPass.Ask(repairs: spots.map(RepairPass.Repair.init), key: "\(spots.hashValue)",
                       source: PixelSize(width: width, height: height), frameToSource: .identity, inside: nil)
    }

    /// Whether `spot`'s patch may be read `shift` away: within `inside` (the picture shown; nil: the photograph) with a
    /// little to spare, for a decode of another size has another shape by a pixel and must use what is accepted here.
    static func fits(_ spot: RepairSpot, _ shift: RepairShift, _ source: PixelSize, inside: [MaskPoint]? = nil) -> Bool {
        RepairPass.donorFits(spared(spot), shift: shift, source: source, inside: inside)
    }

    /// A patch beside `spot`, for a finger to take from there; nil where there is no room for one.
    static func beside(_ spot: RepairSpot, _ source: PixelSize, inside: [MaskPoint]? = nil) -> RepairShift? {
        RepairPass.besideShift(spared(spot), source: source, inside: inside)
    }

    private static func spared(_ spot: RepairSpot) -> RepairPass.Repair {
        var r = RepairPass.Repair(spot)
        r.radius += 0.0015
        return r
    }

    /// The points of a drawn band thinned to `maxPoints`, evenly picked.
    static func thinned(_ points: [MaskPoint]) -> [MaskPoint] {
        guard points.count > maxPoints else { return points }
        let k = Double(points.count - 1) / Double(maxPoints - 1)
        return (0..<maxPoints).map { points[Int((Double($0) * k).rounded())] }
    }
}
