//  WallLattice.swift — where the wall's photos lie, at rest and while it is zoomed, as Photos zooms a page that starts at its
//  top. No views here: `ios/Tests/CoreLogic` checks it on the Mac.
//
//  The photos fill square cells, so many a row, the first photo always in the first cell. A pinch scales the whole lattice
//  under the fingers. Another count a row is another arrangement of the photos on the same cells (`Sheet`): the photo the
//  pinch began on keeps its cell, and so do those beside it, which only grow or shrink and are drawn once; in the other rows,
//  cell by cell, the one arrangement turns into the other where it lies, as far as the fingers have gone. Let go, and the lattice comes to rest
//  where the next one that way fills the width: sideways too, until the first photo is in the first cell again. A row goes on
//  where the one above it ends, so there is a photo in every cell that comes in at a side.
//  The numbers were measured on Photos' own frames (iOS 27).

import CoreGraphics
import Foundation

struct WallLattice {
    /// One arrangement: `columns` a row, the first photo in the lattice's cell (`row`, `col`).
    struct Sheet: Equatable {
        let columns: Int
        var row = 0, col = 0
        /// The columns it fills, counted from the first photo's: `columns` of them at rest, a few more while it still has to move
        /// sideways. Those at a side show the photos of the row above or below, from its other end.
        var span: Range<Int>
        /// How strongly it shows over the sheets of fewer columns beneath it, 0…1.
        var shown: CGFloat = 1

        init(columns: Int, row: Int = 0, col: Int = 0, span: Range<Int>? = nil, shown: CGFloat = 1) {
            (self.columns, self.row, self.col, self.span, self.shown) = (columns, row, col, span ?? 0..<columns, shown)
        }

        func covers(_ c: Int) -> Bool { span.contains(c - col) }

        func spot(_ r: Int, _ c: Int, of count: Int) -> Spot? {
            let i = (r - row) * columns + c - col
            guard covers(c), i >= 0, i < count else { return nil }
            return Spot(photo: i, turn: c < col ? -1 : (c - col) / columns, row: r, col: c)
        }

        /// A photo in the cell it is in at rest.
        func spot(_ i: Int) -> Spot { Spot(photo: i, turn: 0, row: row + i / columns, col: col + i % columns) }
    }

    /// A photo in one of the lattice's cells. `turn`: 0 where it is at rest, −1 to the left of the sheet's first column, 1 to the
    /// right of its last.
    struct Spot: Equatable {
        let photo, turn, row, col: Int
    }

    /// Tiles a row at each stop, fewest first.
    var stops = [3]
    var width: CGFloat = 0
    /// Where on the page the wall begins, under the page's header.
    var top: CGFloat = 0
    var count = 0
    /// One a row, photos show whole: how far down each one begins, in widths, and where the last ends. Nil: squares there too.
    var whole: [CGFloat]?

    /// From one tile to the next.
    private(set) var pitch: CGFloat = 1
    /// Where on the page the lattice's cell (0, 0) lies.
    private(set) var origin = CGPoint.zero
    /// By columns, fewest first; each is drawn over those before it.
    private(set) var sheets = [Sheet(columns: 3)]
    /// Tiles a row of the sheet the others give way to.
    private(set) var columns = 3

    /// The photo the pinch began on, and the cell of the lattice it is in, in every arrangement.
    private var held = Spot(photo: 0, turn: 0, row: 0, col: 0)
    /// The photo one a row that stays in the middle of its cell while all of them grow from the square to their own shape.
    private var pivot = 0
    /// The pinch in logarithms of `pitch`: where the fingers are, past the last stop too; which way they go (−1 out, 1 in);
    /// and how far they have gone that way.
    private var reach: CGFloat = 0, way = 0, turn: CGFloat = 0
    /// Speeds as the wall comes to rest: of `pitch`, in logarithms, and of the held photo's middle.
    private var speed: (size: CGFloat, x: CGFloat, y: CGFloat) = (0, 0, 0)

    // MARK: - at rest

    /// Between the tiles, so many a row; none between the smallest.
    func gap(_ columns: Int) -> CGFloat { width > 40 * CGFloat(columns) ? 2 : 0 }

    func pitch(_ columns: Int) -> CGFloat { (width + gap(columns)) / CGFloat(columns) }

    var sheet: Sheet { sheets.first { $0.columns == columns } ?? sheets[0] }

    private var showsWhole: Bool { columns == 1 && whole?.count == count + 1 && count > 0 }

    private var restOrigin: CGPoint {
        guard showsWhole, let whole else { return CGPoint(x: 0, y: top) }
        return CGPoint(x: 0, y: top + pitch(1) * ((whole[pivot] + whole[pivot + 1]) / 2 - CGFloat(pivot) - 0.5))
    }

    /// The wall's height with `columns` a row, at rest.
    var height: CGFloat {
        guard count > 0 else { return 0 }
        return (showsWhole ? whole![count] : CGFloat((count + columns - 1) / columns)) * pitch(columns) - gap(columns)
    }

    /// At rest with so many a row; as many as now without.
    mutating func rest(_ n: Int? = nil) {
        if let n { columns = n }
        sheets = [Sheet(columns: columns)]
        pivot = min(pivot, max(count - 1, 0))
        pitch = pitch(columns)
        origin = restOrigin
        speed = (0, 0, 0)
    }

    // MARK: - photos

    /// How far the photos one a row have opened from squares to their own shapes: not at all where that sheet comes up, fully at rest.
    private var open: CGFloat {
        guard stops.count > 1 else { return 1 }
        let from = log(opens(1))
        return min(max((log(pitch) - from) / max(log(pitch(1)) - from, 0.01), 0), 1)
    }

    /// From the pivot's top down to photo `i`'s, in pitches.
    private func down(_ i: Int, _ whole: [CGFloat], _ t: CGFloat) -> CGFloat {
        (1 - t) * CGFloat(i - pivot) + t * (whole[i] - whole[pivot])
    }

    /// Photo `i` on its sheet, drawn as large as at rest and counted from the sheet's first cell. While the wall is zoomed only
    /// the photos one a row change here.
    func cell(_ i: Int, _ s: Sheet, turn: Int = 0) -> CGRect {
        let p = pitch(s.columns), gap = gap(s.columns), q = i / s.columns
        guard s.columns == 1, let whole, whole.count == count + 1 else {
            return CGRect(x: CGFloat(i - (q - turn) * s.columns) * p, y: CGFloat(q - turn) * p, width: p - gap, height: p - gap)
        }
        let t = open, first = CGFloat(pivot) + 0.5 - down(pivot + 1, whole, t) / 2
        return CGRect(x: 0, y: (first + down(i, whole, t)) * p, width: p - gap, height: (down(i + 1, whole, t) - down(i, whole, t)) * p - gap)
    }

    /// Where on the page a sheet's first cell lies, and how large the sheet is shown.
    func place(_ s: Sheet) -> (origin: CGPoint, scale: CGFloat) {
        (CGPoint(x: origin.x + CGFloat(s.col) * pitch, y: origin.y + CGFloat(s.row) * pitch), pitch / pitch(s.columns))
    }

    /// Photo `i` on the page.
    func frame(_ i: Int, _ s: Sheet, turn: Int = 0) -> CGRect {
        let c = cell(i, s, turn: turn), at = place(s)
        return CGRect(x: at.origin.x + c.minX * at.scale, y: at.origin.y + c.minY * at.scale, width: c.width * at.scale, height: c.height * at.scale)
    }

    /// The photos of a sheet to be seen in this part of the page, each where it lies.
    func spots(_ s: Sheet, from y0: CGFloat, to y1: CGFloat) -> [Spot] {
        guard count > 0, pitch > 0, y1 > y0 else { return [] }
        func at(_ v: CGFloat) -> Int { Int((v / pitch).rounded(.down)) }
        let left = max(at(-origin.x), s.col + s.span.lowerBound), right = min(at(width - origin.x - 0.01), s.col + s.span.upperBound - 1)
        guard left <= right else { return [] }
        if s.columns == 1, whole?.count == count + 1 { return photos(s, from: y0, to: y1).map(s.spot) }
        // Beyond the first and the last row there may be one more, at a side.
        let rows = s.row + (count + s.columns - 1) / s.columns, a = max(at(y0 - origin.y), s.row - 1), b = min(at(y1 - origin.y), rows)
        guard a <= b else { return [] }
        return (a...b).flatMap { r in (left...right).compactMap { s.spot(r, $0, of: count) } }
    }

    /// The photos of a sheet whose rows reach into this part of the page.
    func photos(_ s: Sheet, from y0: CGFloat, to y1: CGFloat) -> Range<Int> {
        guard count > 0, pitch > 0, y1 > y0 else { return 0..<0 }
        guard s.columns == 1, whole?.count == count + 1 else {
            let rows = (count + s.columns - 1) / s.columns
            func row(_ y: CGFloat) -> Int { min(max(Int(((y - origin.y) / pitch).rounded(.down)) - s.row, -1), rows) }
            let a = max(row(y0), 0), b = min(row(y1), rows - 1)
            return a <= b ? a * s.columns..<min((b + 1) * s.columns, count) : 0..<0
        }
        // The first photo that ends below y0, and the first that begins at or below y1.
        func first(_ past: (CGRect) -> Bool) -> Int {
            var lo = 0, hi = count
            while lo < hi { let mid = (lo + hi) / 2; if past(frame(mid, s)) { hi = mid } else { lo = mid + 1 } }
            return lo
        }
        let a = first { $0.maxY > y0 }, b = first { $0.minY >= y1 }
        return a < b ? a..<b : 0..<0
    }

    /// The photo at a point of the page, in the sheet that is coming up; `nearest`, the closest one where there is none.
    func photo(at p: CGPoint, nearest: Bool = false) -> Int? { spot(at: p, nearest: nearest)?.photo }

    func spot(at p: CGPoint, nearest: Bool = false) -> Spot? {
        guard count > 0, pitch > 0 else { return nil }
        let s = sheet, c = Int(((p.x - origin.x) / pitch).rounded(.down)), near = min(max(c, s.col + s.span.lowerBound), s.col + s.span.upperBound - 1)
        guard nearest || near == c else { return nil }
        if s.columns == 1, whole?.count == count + 1 {
            if let i = photos(s, from: p.y, to: p.y + 0.01).first { return s.spot(i) }
        } else if let there = s.spot(Int(((p.y - origin.y) / pitch).rounded(.down)), near, of: count) {
            return there
        }
        guard nearest else { return nil }
        return s.spot(p.y < frame(0, s).minY ? min(max(c - s.col, 0), s.columns - 1, count - 1) : count - 1)
    }

    // MARK: - the pinch

    /// How far the fingers go before that is their way, and how far back from the furthest they went before they have turned: less
    /// is a finger that trembles. In logarithms. Nearer than the first to a stop, they are at it.
    private static let near: CGFloat = 0.04, turned: CGFloat = 0.08

    /// The pitch from which a sheet comes up on the way in: about a fifth of the way from the next finer one's to its own, as in
    /// Photos. The finest: from the start.
    private func opens(_ n: Int) -> CGFloat {
        guard let i = stops.firstIndex(of: n), i + 1 < stops.count else { return 0 }
        let finer = pitch(stops[i + 1])
        return finer + (pitch(n) - finer) * 0.22
    }

    private var ends: (least: CGFloat, most: CGFloat) { (log(pitch(stops.last ?? 1)), log(pitch(stops.first ?? 1))) }

    mutating func begin(at p: CGPoint) {
        let s = sheet
        held = spot(at: p, nearest: true) ?? s.spot(0)
        if sheets.count == 1, s.columns == 1, let whole, whole.count == count + 1, count > 0 {
            // The photos close to squares about the middle of the one held.
            let y = frame(held.photo, s).minY
            pivot = held.photo
            origin.y = y - (CGFloat(s.row + pivot) + 0.5 - down(pivot + 1, whole, open) / 2) * pitch
        }
        speed = (0, 0, 0)
        way = 0
        turn = log(pitch)
        // Back from the resisted place past an end (`pull`) to where the fingers would be.
        let past = turn - min(max(turn, ends.least), ends.most)
        reach = turn - past + past / max(1 - abs(past) * 5, 0.05)
    }

    /// Past the last stop at either end the lattice follows less and less, by a fifth at most.
    private func pull(_ z: CGFloat) -> CGFloat {
        let near = min(max(z, ends.least), ends.most), past = z - near
        return near + past / (1 + abs(past) * 5)
    }

    /// What was between the fingers at `a` is between them at `b`, `k` times the size.
    mutating func pinch(by k: CGFloat, from a: CGPoint, to b: CGPoint) {
        guard k > 0, k.isFinite, count > 0 else { return }
        reach += log(k)
        let z = pull(reach), f = exp(z) / pitch
        pitch = exp(z)
        origin = CGPoint(x: b.x + (origin.x - a.x) * f, y: b.y + (origin.y - a.y) * f)
        follow(z, at: b)
    }

    /// Which sheet comes up, by the way the fingers go: the next finer one out, the next coarser one in.
    private mutating func follow(_ z: CGFloat, at p: CGPoint) {
        switch way {
        case 1: turn = max(turn, z)
        case -1: turn = min(turn, z)
        default: break
        }
        let least = way == 0 ? Self.near : Self.turned
        if way >= 0, z < turn - least { way = -1; turn = z } else if way <= 0, z > turn + least { way = 1; turn = z }
        // By the furthest they have been: a finger that trembles brings nothing back.
        let next: Int? = way < 0 ? stops.first { log(pitch($0)) <= turn + Self.near } ?? stops.last
            : way > 0 ? stops.first { opens($0) <= exp(turn) }.map { min($0, columns) } : nil
        if let next, next != columns { lay(next, at: p); columns = next }
        // Narrower than the screen, or off to a side: the finer sheet shows there at once.
        let s = sheet, left = origin.x + CGFloat(s.col + s.span.lowerBound) * pitch
        if left > 0.5 || left + CGFloat(s.span.count) * pitch < width - 0.5, sheets.last == s, let finer = stops.first(where: { $0 > s.columns }) {
            lay(finer, at: p)
        }
    }

    /// Puts another arrangement on the lattice: the held photo in the cell it is in, and the columns so that those under the
    /// fingers will be there when it is at rest. That the first photo is in the first cell then, it has at most half its columns
    /// to move sideways: it fills those too.
    private mutating func lay(_ n: Int, at p: CGPoint) {
        let s = sheet
        if let k = sheets.firstIndex(where: { $0.columns == n }) {
            // One left of the pinch before, about another photo, and no longer to be seen, is laid anew.
            guard (held.row - sheets[k].row) * n + held.col - sheets[k].col != held.photo || (n == 1 && pivot != held.photo),
                  n < s.columns ? s.shown > 0.85 : sheets[k].shown < 0.15 else { return }
            sheets.remove(at: k)
        }
        let under = Int(((p.x - origin.x) / pitch).rounded(.down)), then = min(max(Int(p.x / pitch(n)), 0), n - 1)
        let ends = [s.col + s.span.lowerBound, s.col + s.span.upperBound - n].sorted()
        let left = n == 1 ? held.col : min(max(under - then, ends[0]), ends[1])
        var row = held.row - held.photo / n, col = held.col - held.photo % n
        while left - col > n / 2 { (row, col) = (row - 1, col + n) }        // the same cells, counted from a row above
        while col - left > n / 2 { (row, col) = (row + 1, col - n) }
        let place = sheets.firstIndex { $0.columns > n } ?? sheets.count
        let more = n > s.columns ? 1 : 0        // a finer one's edge can come into sight while the wall shrinks
        sheets.insert(Sheet(columns: n, row: row, col: col, span: min(left - col, 0) - more..<max(left - col, 0) + n + more, shown: place == 0 ? 1 : 0), at: place)
        if n == 1 { pivot = held.photo }
    }

    /// The fingers let go at `p`, going `v` (in logarithms a second). However little they went, the wall goes on to the next stop
    /// that way: a quick pinch is one stop, and a pinch that has turned back goes back. Counts cells from the sheet that comes to
    /// rest, and returns where on the page what is now at `p` will lie then.
    mutating func letGo(at p: CGPoint, speed v: CGFloat) -> CGFloat {
        let z = log(pitch)
        let next = way < 0 ? stops.first { log(pitch($0)) <= z + Self.near } ?? stops.last
            : way > 0 ? stops.last { log(pitch($0)) >= z - Self.near } ?? stops.first : nil
        if let next, next != columns { lay(next, at: p); columns = next }
        let s = sheet
        for i in sheets.indices { sheets[i].row -= s.row; sheets[i].col -= s.col }
        held = Spot(photo: held.photo, turn: Int((CGFloat(held.col - s.col) / CGFloat(s.columns)).rounded(.down)), row: held.row - s.row, col: held.col - s.col)
        origin.x += CGFloat(s.col) * pitch
        origin.y += CGFloat(s.row) * pitch
        let v = (log(pitch(columns)) - z) * v > 0 ? v : 0, at = middle(pitch, origin)
        speed = (v, (at.x - p.x) * v, (at.y - p.y) * v)
        guard count > 0 else { return p.y }
        var still = self
        still.rest()
        let now = frame(held.photo, sheet, turn: held.turn), then = still.frame(held.photo, still.sheet, turn: held.turn)
        return then.midY + (p.y - now.midY) * then.height / max(now.height, 1)
    }

    /// The page has moved under the lattice.
    mutating func move(by dy: CGFloat) { origin.y += dy }

    /// Where the middle of the held photo's cell lies, with the lattice so large and there.
    private func middle(_ pitch: CGFloat, _ origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + (CGFloat(held.col) + 0.5) * pitch, y: origin.y + (CGFloat(held.row) + 0.5) * pitch)
    }

    // MARK: - in time

    /// On by `dt` seconds: one sheet gives way to another, and with the fingers off (`free`) the lattice goes to its rest. False
    /// once it is there. `keep`: the others stay, for pictures the new sheet still waits for.
    mutating func step(_ dt: CGFloat, free: Bool, keep: Bool) -> Bool {
        var going = keep || !free
        if free {
            let goal = pitch(columns), rest = middle(goal, restOrigin)
            var z = log(pitch), at = middle(pitch, origin)
            Self.spring(&z, &speed.size, to: log(goal), dt)
            Self.spring(&at.x, &speed.x, to: rest.x, dt)
            Self.spring(&at.y, &speed.y, to: rest.y, dt)
            pitch = exp(z)
            let from = middle(pitch, .zero)
            origin = CGPoint(x: at.x - from.x, y: at.y - from.y)
            if abs(pitch - goal) * CGFloat(columns) > 0.3 || abs(at.x - rest.x) > 0.3 || abs(at.y - rest.y) > 0.3 { going = true }
        }
        for k in sheets.indices.dropFirst() {
            // As the fingers go from its own size to that of the coarser sheet beneath; held still, in time, though slowly.
            let fine = pitch(sheets[k].columns), x = min(max((pitch - fine) / max(pitch(sheets[k - 1].columns) - fine, 1), 0), 1)
            let was = sheets[k].shown, least = dt * 1.2, most = dt * 10
            if sheets[k].columns <= columns {
                sheets[k].shown = min(was + min(max(1 - x * x - was, least), most), 1)
                if sheets[k].shown < 1 { going = true }
            } else {
                let to = free ? 1 - x * x : 1 - (x - 0.35) / 0.3
                sheets[k].shown = max(was - min(max(was - to, least), most), 0)
                if sheets[k].shown > 0 { going = true }
            }
        }
        if !going { rest() }
        return going
    }

    /// Critically damped, half a second long, and never past where it goes.
    static func spring(_ x: inout CGFloat, _ v: inout CGFloat, to rest: CGFloat, _ dt: CGFloat) {
        let w = 2 * CGFloat.pi / 0.5, off = x - rest
        if v * off < 0, abs(v) > w * abs(off) { v = -w * off }
        let a = v + w * off, e = exp(-w * dt)
        x = rest + (off + a * dt) * e
        v = (v - a * w * dt) * e
    }

    // MARK: - what shows

    /// How strongly a photo of sheet `k` is drawn. `solid`: whether one of another sheet (its columns, the photo) has its
    /// picture, and hides what is under it.
    func strength(_ i: Spot, _ k: Int, solid: (Int, Spot) -> Bool) -> CGFloat {
        // The same photo in the same cell of several sheets, one right over the other, is drawn once, by the coarsest that has
        // come up. Were it to dissolve into itself, two sizes of it and, one a row, two shapes would show through each other.
        func same(_ j: Int) -> Bool { sheets[j].spot(i.row, i.col, of: count)?.photo == i.photo }
        var first = k, last = k
        for j in (0..<k).reversed() { if same(j) { first = j } else if sheets[j].covers(i.col) { break } }
        for j in k + 1..<max(sheets.count, k + 1) { if same(j) { last = j } else if sheets[j].covers(i.col) { break } }
        if first < last {
            let by = (first...last).first { same($0) && pitch >= opens(sheets[$0].columns) } ?? last
            if by != k, let j = sheets[by].spot(i.row, i.col, of: count), solid(sheets[by].columns, j) { return 0 }
        }
        var a = sheets[..<first].contains { $0.covers(i.col) } ? sheets[first].shown : 1        // at the sides there is nothing under it
        for over in sheets[(last + 1)...] where over.covers(i.col) {
            if let j = over.spot(i.row, i.col, of: count) {
                if over.shown == 1, solid(over.columns, j) { return 0 }
            } else {
                a *= 1 - over.shown         // the other arrangement has no photo there
            }
        }
        return a
    }

    /// Whether a photo of sheet `k`, drawn so strongly, would hardly be missed yet: its sheet has only begun to come up, or the
    /// one over it to go.
    func isFaint(_ i: Spot, _ k: Int, _ strength: CGFloat) -> Bool {
        strength < 0.15 || sheets[(k + 1)...].contains { s in s.shown > 0.85 && s.spot(i.row, i.col, of: count).map { $0.photo != i.photo } == true }
    }

    /// How strongly the words and signs on a sheet's photos show: only near its own size, gone before another sheet shows the
    /// same photos (`opens`). They would grow and shrink with it, and two sizes of them lie over each other.
    func signs(_ s: Sheet) -> CGFloat { max(1 - abs(log(pitch / pitch(s.columns))) / 0.13, 0) }

    /// Where the wall's top edge is on the page: from one sheet's to the next one's as that comes up.
    var edge: CGFloat {
        var y = CGFloat.zero
        for (k, s) in sheets.enumerated() {
            let own = count > 0 ? frame(0, s).minY : top
            y = k == 0 ? own : y + (own - y) * s.shown
        }
        return y
    }

    // MARK: - of the photos themselves

    /// `whole` for so many photos of these heights, in widths. A strip is kept high enough to hit.
    static func whole(_ count: Int, _ shape: (Int) -> CGFloat) -> [CGFloat] {
        var ends = [CGFloat.zero]
        ends.reserveCapacity(count + 1)
        for i in 0..<count { ends.append(ends[i] + min(max(shape(i), 0.2), 4)) }
        return ends
    }

    /// The photos side by side that are like photo `i`. By halves: an album of fifty thousand is slow to ask one by one.
    static func run(around i: Int, of count: Int, like: (Int) -> Bool) -> Range<Int> {
        func last(_ from: Int, _ to: Int) -> Int {      // the furthest that is, on the way to `to`, which is not
            var on = from, off = to
            while abs(off - on) > 1 { let mid = (on + off) / 2; if like(mid) { on = mid } else { off = mid } }
            return on
        }
        return last(i, -1)..<last(i, count) + 1
    }
}
