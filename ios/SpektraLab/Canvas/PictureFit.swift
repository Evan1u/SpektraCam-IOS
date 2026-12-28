//  PictureFit.swift — where the editor's picture lies in its view (fitted, zoomed, panned), the fingers that move it, and
//  the part of the full-size photo a zoomed view needs. CoreGraphics only, so `ios/Tests/CoreLogic` compiles it on the Mac.

import CoreGraphics

/// The picture in its view: fitted inside, `zoom` times that, and moved by `pan` (points).
struct PictureFit: Equatable, Sendable {
    var picture: CGSize         // only its shape matters
    var view: CGSize
    var zoom: CGFloat = 1
    var pan = CGSize.zero

    private var size: CGSize {
        guard picture.width > 0, picture.height > 0 else { return .zero }
        let k = min(view.width / picture.width, view.height / picture.height) * zoom
        return CGSize(width: picture.width * k, height: picture.height * k)
    }

    /// The pan as far as it counts: only as far as the picture is larger than the view, so it covers every edge.
    var held: CGSize {
        let x = max(0, (size.width - view.width) / 2), y = max(0, (size.height - view.height) / 2)
        return CGSize(width: min(max(pan.width, -x), x), height: min(max(pan.height, -y), y))
    }

    /// The whole picture's rectangle in the view.
    var rect: CGRect {
        let size = size, held = held
        return CGRect(x: (view.width - size.width) / 2 + held.width, y: (view.height - size.height) / 2 + held.height,
                      width: size.width, height: size.height)
    }

    /// A point of the view on the picture, 0…1 each way from its top left; outside that, off the picture.
    func point(_ p: CGPoint) -> CGPoint {
        let r = rect
        return CGPoint(x: (p.x - r.minX) / max(r.width, 1e-6), y: (p.y - r.minY) / max(r.height, 1e-6))
    }

    /// The part of the picture in view, 0…1.
    var visible: CGRect {
        let a = point(.zero), b = point(CGPoint(x: view.width, y: view.height))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}

/// The fingers on the picture: a pinch about the place between them and a drag, each begun and ended on its own.
struct PictureFingers: Equatable, Sendable {
    /// The zoom and the pan the fingers began from.
    private var zoom: CGFloat
    private var pan: CGSize
    /// The pinch's place from the view's centre, before the drag, and how far it is.
    private var at = CGSize.zero
    private var by: CGFloat = 1
    private var drag = CGSize.zero

    init(zoom: CGFloat = 1, pan: CGSize = .zero) {
        self.zoom = zoom
        self.pan = pan
    }

    /// Where they have taken the picture: what lay under the pinch stays under it.
    func moved(most: CGFloat) -> (zoom: CGFloat, pan: CGSize) {
        let z = min(max(zoom * by, 1), most), k = z / max(zoom, 1e-6)
        return (z, CGSize(width: at.width + drag.width - (at.width - pan.width) * k,
                          height: at.height + drag.height - (at.height - pan.height) * k))
    }

    /// A pinch begins at `place` (from the view's centre), a drag perhaps already on its way.
    mutating func beginPinch(at place: CGSize) {
        by = 1
        at = CGSize(width: place.width - drag.width, height: place.height - drag.height)
    }
    mutating func pinch(_ by: CGFloat) { self.by = by }
    mutating func drag(_ by: CGSize) { drag = by }

    /// A finger's part is over: what they reached (`pan` as the view held it) is where the other goes on from.
    mutating func end(pinch: Bool, zoom z: CGFloat, pan p: CGSize) {
        if pinch {
            (zoom, by, at) = (z, 1, .zero)
            pan = CGSize(width: p.width - drag.width, height: p.height - drag.height)
        } else {
            drag = .zero
            let k = z / max(zoom, 1e-6)
            pan = CGSize(width: at.width - (at.width - p.width) / k, height: at.height - (at.height - p.height) / k)
        }
    }
}

/// A rectangle of pixels, from the top left.
struct PixelBox: Equatable, Sendable {
    var x: Int, y: Int, width: Int, height: Int
}

/// What the canvas shows of the picture.
struct CanvasLook: Equatable, Sendable {
    /// The part in view, 0…1.
    var part: CGRect
    /// The screen's pixels across the whole picture.
    var pixels: CGFloat
    /// The picture (its texture).
    var of: ObjectIdentifier
}

/// The part of the full-size picture a zoomed canvas needs, at a whole fraction of its size.
struct ZoomPart: Equatable, Sendable {
    /// 1 = the full size, 2 = half …
    let step: Int
    /// The whole picture at that size.
    let width: Int
    let height: Int
    /// The part, in those pixels.
    let keep: PixelBox
    /// The same on the picture, 0…1.
    let rect: CGRect

    /// `part` of a picture `full` pixels large, shown `pixels` wide in all: between 0.75 and 1.5 pixels for each of the
    /// screen's, and a tenth more round it for a small pan. `least`: the largest size allowed. `whole`: all of it.
    init(_ part: CGRect, pixels: CGFloat, full: (width: Int, height: Int), least: Int = 1, whole: Bool = false) {
        step = max(least, 1, Int((CGFloat(full.width) / max(pixels, 1)).rounded()))
        width = max(1, full.width / step)
        height = max(1, full.height / step)
        let sx = CGFloat(full.width) / CGFloat(step), sy = CGFloat(full.height) / CGFloat(step)
        let mx = part.width * sx * 0.1, my = part.height * sy * 0.1
        let x0 = whole ? 0 : min(max(Int((part.minX * sx - mx).rounded(.down)), 0), width - 1)
        let y0 = whole ? 0 : min(max(Int((part.minY * sy - my).rounded(.down)), 0), height - 1)
        let x1 = whole ? width : min(max(Int((part.maxX * sx + mx).rounded(.up)), x0 + 1), width)
        let y1 = whole ? height : min(max(Int((part.maxY * sy + my).rounded(.up)), y0 + 1), height)
        keep = PixelBox(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        rect = CGRect(x: CGFloat(x0) / sx, y: CGFloat(y0) / sy, width: CGFloat(x1 - x0) / sx, height: CGFloat(y1 - y0) / sy)
    }

    /// Whether this part does for another asked now: it holds what is in view, no coarser.
    func serves(_ part: CGRect, step other: Int) -> Bool {
        step <= other && rect.insetBy(dx: -1e-3, dy: -1e-3).contains(part)
    }
}
