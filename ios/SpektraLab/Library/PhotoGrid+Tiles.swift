//  PhotoGrid+Tiles.swift — the wall's tiles: laid out in every frame, dressed, and given their pictures.

import Photos
import SwiftUI
import UIKit

extension PhotoGridController {
    func layout() {
        guard lattice.width > 0 else { return }
        let zoomed = link != nil, y = scroll.contentOffset.y, width = lattice.width
        // The header comes down with the wall's top edge, but no lower than it stands at the page's top.
        let foot = zoomed ? min(max(lattice.edge, floor), max(y + scroll.adjustedContentInset.top, 0) + lattice.top) : lattice.top
        header.view.frame = CGRect(x: 0, y: foot - lattice.top, width: width, height: lattice.top)

        let spare: CGFloat = zoomed ? 0 : max(lattice.pitch, 160)       // rows out of sight, ready to come in
        let from = y - spare, to = y + window + spare
        if !zoomed {
            let seen = lattice.photos(lattice.sheet, from: from, to: to)
            if seen == laid { nameSections(); return }
            // As many again the way the page goes.
            expect(seen.lowerBound < laid.lowerBound ? Array((seen.lowerBound - seen.count..<seen.lowerBound).reversed())
                : Array(seen.upperBound..<seen.upperBound + seen.count))
            laid = seen
            if abs((seen.lowerBound + seen.upperBound) / 2 - stocked) > 200 { stock() }
        }
        ground.frame = CGRect(x: 0, y: foot, width: width, height: max(zoomed ? to - foot : lattice.height, 0))
        ground.bounds.origin.y = foot
        pass += 1
        let solid = { [tiles] (columns: Int, i: WallLattice.Spot) in tiles[PhotoTile.Key(columns: columns, photo: i.photo, turn: i.turn)]?.solid == true }
        var room = 30       // tiles made in one frame, as long as those left out could hardly be seen
        for (k, s) in lattice.sheets.enumerated() {
            let plane = plane(s.columns), (origin, scale) = lattice.place(s), signs = lattice.signs(s)
            plane.transform = CGAffineTransform(scaleX: scale, y: scale)
            plane.center = zoomed ? origin : CGPoint(x: snap(origin.x), y: snap(origin.y))
            for i in lattice.spots(s, from: from, to: to) {
                let a = lattice.sheets.count == 1 ? 1 : lattice.strength(i, k, solid: solid)
                guard a > 0 || s.columns == lattice.columns else { continue }
                let key = PhotoTile.Key(columns: s.columns, photo: i.photo, turn: i.turn), c = lattice.cell(i.photo, s, turn: i.turn)
                let f = CGRect(x: snap(c.minX), y: snap(c.minY), width: snap(c.maxX) - snap(c.minX), height: snap(c.maxY) - snap(c.minY))
                if tiles[key] == nil {
                    if lattice.isFaint(i, k, a) { guard room > 0 else { continue }; room -= 1 }
                    UIView.performWithoutAnimation { make(key, f, animated ? 0 : a) }
                }
                guard let tile = tiles[key] else { continue }
                (tile.place, tile.strength, tile.signs, tile.pass) = (f, a, signs, pass)
            }
        }
        for (key, tile) in tiles where tile.pass != pass { tiles[key] = nil; put(away: tile) }
        nameSections()
        load()
    }

    /// To a whole pixel.
    func snap(_ v: CGFloat) -> CGFloat { let s = traitCollection.displayScale; return (v * s).rounded() / s }

    func plane(_ columns: Int) -> UIView {
        if let made = planes[columns] { return made }
        let plane = UIView()
        plane.layer.anchorPoint = .zero
        plane.layer.zPosition = CGFloat(columns)        // the finer arrangement lies over the coarser
        ground.addSubview(plane)
        planes[columns] = plane
        return plane
    }

    func blank(_ columns: Int) -> PhotoTile {
        let tile = PhotoTile(frame: .zero)
        tile.wall = self
        plane(columns).addSubview(tile)
        return tile
    }

    func make(_ key: PhotoTile.Key, _ f: CGRect, _ strength: CGFloat) {
        let tile = spare[key.columns]?.popLast() ?? blank(key.columns)
        tile.isHidden = false
        (tile.key, tile.place, tile.strength) = (key, f, strength)
        tiles[key] = tile
        dress(tile)
        // Until its own picture comes, the sharpest another tile has: a softer one would be a blur between two sharp pictures.
        for s in lattice.sheets {
            for turn in -1...1 where tile.wanted != nil {
                if let other = tiles[PhotoTile.Key(columns: s.columns, photo: key.photo, turn: turn)]?.image,
                   other.size.width * other.scale > (tile.image.map { $0.size.width * $0.scale } ?? 0) { tile.borrow(other) }
            }
        }
    }

    func put(away tile: PhotoTile) {
        tile.clear()
        spare[tile.key.columns, default: []].append(tile)
    }

    func dress(_ tile: PhotoTile) {
        guard tile.key.photo < grid.photos.count else { return }
        let at = lattice.stops.firstIndex(of: tile.key.columns) ?? 0
        let face = grid.face(tile.key.photo, PhotoGrid.levels[at]), side = side(tile.key.columns)
        guard face != tile.face else { return }
        tile.show(face, side: side)
        if case .kept(let picture)? = tile.wanted {
            if let ready = WallCopies.ready(picture, long: long(picture, side)) { tile.borrow(ready); tile.wanted = nil }
            else if tile.image == nil, let smaller = WallCopies.latest(picture) { tile.borrow(smaller) }
        }
    }

    func side(_ columns: Int) -> CGFloat { lattice.pitch(columns) - lattice.gap(columns) }

    /// The long side, in pixels, of a picture whose short side fills a tile.
    func long(_ picture: UIImage, _ side: CGFloat) -> CGFloat {
        let s = picture.size
        return side * traitCollection.displayScale * max(s.width, s.height) / max(min(s.width, s.height), 1)
    }

    /// Gets the pictures the tiles still wait for, those nearest to the fingers or the middle of the window first, and then those
    /// soon to be seen. Photos sees to its own.
    func load() {
        for tile in tiles.values {
            let side = side(tile.key.columns)
            if case .album(_, let images) = grid.photos, case .asset(let asset)? = tile.wanted {
                let pixels = side * traitCollection.displayScale
                tile.wanted = nil
                if let small = WallCopies.quick(asset) {
                    let enough = min(small.size.width, small.size.height) > pixels * 0.95
                    if enough || tile.image == nil { tile.borrow(small) }
                    if enough { continue }
                }
                let request = PhotoAssets.thumbnails(asset, side: pixels, manager: images) { [weak tile] picture, last in
                    guard let tile, let picture, last || tile.image == nil, case .asset(let now)? = tile.face?.picture, now === asset else { return }
                    tile.take(picture)
                }
                tile.loading = { images.cancelImageRequest(request) }
            } else if tile.key.columns == lattice.columns, tile.loading == nil, let large = grid.large, case .kept(let own)? = tile.face?.picture,
                      case let long = long(own, side), long > max(own.size.width, own.size.height) * 1.2 {
                let photo = tile.key.photo
                let job = Task { [weak tile] in
                    guard let picture = await large(photo), !Task.isCancelled else { return }
                    let k = long / max(picture.size.width, picture.size.height, 1)
                    let size = CGSize(width: picture.size.width * k, height: picture.size.height * k)
                    guard let copy = await picture.byPreparingThumbnail(ofSize: size), !Task.isCancelled, let tile else { return }
                    tile.wanted = nil
                    tile.take(copy)
                }
                tile.loading = { job.cancel() }
            }
        }
        guard jobs < 6 else { return }
        let y = fingers?.y ?? scroll.bounds.midY
        var waiting: [(wanted: WallCopies.Wanted, away: CGFloat)] = []
        for tile in tiles.values {
            guard case .kept(let picture)? = tile.wanted, !making.contains(ObjectIdentifier(picture)) else { continue }
            waiting.append(((picture, long(picture, side(tile.key.columns))), abs(tile.center.y - y) + (tile.key.columns == lattice.columns ? 0 : 10_000)))
        }
        var next = waiting.sorted { $0.away < $1.away }.map(\.wanted)[...]
        while jobs < 6 {
            // As many as make a few milliseconds' work: small ones handed over one by one would wait for the main thread, busy
            // with the wall's frames, more than for anything else.
            var batch: [WallCopies.Wanted] = [], pixels: CGFloat = 0
            while pixels < 400_000, let one = next.popFirst() ?? ahead.popFirst() {
                guard making.insert(ObjectIdentifier(one.picture)).inserted else { continue }
                batch.append(one)
                pixels += one.long * one.long
            }
            guard !batch.isEmpty else { return }
            jobs += 1
            Task { [batch] in
                let copies = await WallCopies.make(batch)
                jobs -= 1
                var made: [ObjectIdentifier: WallCopies.Wanted] = [:]
                for (one, copy) in zip(batch, copies) {
                    making.remove(ObjectIdentifier(one.picture))
                    made[ObjectIdentifier(one.picture)] = (copy, one.long)
                }
                for tile in tiles.values {
                    guard case .kept(let picture)? = tile.wanted, let copy = made[ObjectIdentifier(picture)] else { continue }
                    let enough = copy.long > long(picture, side(tile.key.columns)) * 0.99
                    if enough { tile.wanted = nil }
                    if enough || tile.image == nil { tile.take(copy.picture) }
                }
                load()
            }
        }
    }

    /// These photos will soon be seen, the first ones first; so many a row, or as many as now.
    func expect(_ photos: some Sequence<Int>, _ columns: Int? = nil) {
        let side = side(columns ?? lattice.columns)
        switch grid.photos {
        case .kept(let all):
            ahead = photos.lazy.filter(all.indices.contains).map { [self] in (all[$0].thumbnail, long(all[$0].thumbnail, side)) }
                .filter { WallCopies.ready($0.picture, long: $0.long) == nil }[...]
        case .album(let all, let images):
            guard columns != nil else { return }
            PhotoAssets.expect(photos.filter { $0 >= 0 && $0 < all.count }.map(all.object(at:)), side: side * traitCollection.displayScale, manager: images)
        }
    }

    /// The fingers are down at `p`: should they go in, the photos round there are wanted larger, and at once.
    func expectLarger(at p: CGPoint) {
        guard let k = lattice.stops.firstIndex(of: lattice.columns), k > 0, let held = lattice.photo(at: p, nearest: true) else { return }
        let n = lattice.stops[k - 1], some = n * (Int(window / lattice.pitch(n)) + 2)
        expect((held - some...held + some).sorted { abs($0 - held) < abs($1 - held) }.prefix(some + n), n)
        load()
    }

    /// Those that will be seen with the page at `y` and the wall at rest.
    func expect(at y: CGFloat) {
        var still = lattice
        still.rest()
        let seen = still.photos(still.sheet, from: y, to: y + window), middle = still.photo(at: CGPoint(x: 0, y: y + window / 2), nearest: true) ?? 0
        expect(seen.sorted { abs($0 - middle) < abs($1 - middle) })
    }

    /// In spare time, for the pinch that will want them all at once: the smallest tiles, and small copies of the photos near by,
    /// the nearest first, so that no tile it brings up stands empty.
    @objc func stock() {
        stocking?.cancel()
        guard let last = lattice.stops.last else { return }
        let side = side(last), middle = (laid.lowerBound + laid.upperBound) / 2, rows = Int((window + 320) / lattice.pitch(last)) + 2
        let near = (max(middle - 1200, 0)..<min(middle + 1200, lattice.count)).sorted { abs($0 - middle) < abs($1 - middle) }
        stocked = middle
        stocking = Task {
            try? await Task.sleep(for: .seconds(0.4))       // what is seen comes first
            while !Task.isCancelled, (planes[last]?.subviews.count ?? 0) < min(rows * last, lattice.count) {
                for _ in 0..<30 { let tile = blank(last); tile.key = PhotoTile.Key(columns: last, photo: 0); put(away: tile) }
                try? await Task.sleep(for: .milliseconds(10))
            }
            if sparePlates.count < 5 { for plate in (0..<5).map({ _ in plate(WallName(title: " ", count: nil)) }) { put(away: plate) } }
            switch grid.photos {
            case .kept(let photos): await WallCopies.stock(near.lazy.filter(photos.indices.contains).map { [self] in (photos[$0].thumbnail, long(photos[$0].thumbnail, side)) })
            case .album(let assets, _): await WallCopies.stock(near.filter { $0 < assets.count }.map(assets.object(at:)), side: side * traitCollection.displayScale)
            }
        }
    }
}
