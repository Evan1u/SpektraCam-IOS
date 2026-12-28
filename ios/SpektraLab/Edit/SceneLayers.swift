//  SceneLayers.swift — 局部 › 在底片上: a layer's exposure given to the scene BEFORE the film, as dodging and burning in
//  the camera would (upstream 2.5.0's scene layers, RFC-052). The film then develops it: a sky held back a stop keeps its
//  grain and the film's own roll-off instead of a print darkened afterwards.
//
//  Upstream hands the engine mask planes (`spk_set_scene_layers`, a gain on the cone responses); with exposure only that
//  gain is a scalar 2^(k·e), so here it is multiplied straight into the decoded scene-linear frame — the same light, no
//  engine change — and a change re-decodes the frame (`respond`).
//  The mask is evaluated on the CPU with the GPU blend's formulas (`LocalAdjust.swift`'s `maskAt`), in fractions of the
//  frame handed to the engine.
//  shortcut: subject / person parts count as empty here (Vision runs on the finished picture), luminance reads the
//  scene (Rec. 709 luma of the linear frame, gamma 2.2) not the print, and with the film edge on the mask is laid on
//  the picture inside the rebate (the canvas shows the rebate too, so handles sit a little off). Upgrade: hand the
//  engine real planes once the iOS session takes them.

import CoreGraphics
import Foundation

extension DecodedFrame {
    /// The frame with each layer's exposure (stops × its mask) multiplied in. In place, as `balanced`.
    nonisolated func exposedLocally(_ layers: [LocalAdjustment]) -> DecodedFrame {
        guard !layers.isEmpty, width > 0, height > 0 else { return self }
        let (w, h) = (width, height)
        // Textured parts at a small size, read between their pixels (nearest was steps of 8 px in a 48 MP export).
        let long = max(w, h), small = min(1, 1024 / Double(long))
        let tw = max(1, Int(Double(w) * small)), th = max(1, Int(Double(h) * small))
        // Everything the pixels ask for, once: `mask` builds an array each time it is read.
        let masks = layers.map(\.mask)
        var sky: [Float]?
        let textures = masks.map { parts in
            parts.map { q -> [Float] in
                switch q.kind {
                case .brush: return BrushMasks.raster(q.strokes, width: tw, height: th).map { Float($0) / 255 }
                case .sky:
                    let found = sky ?? SkyMask.find(rgba: encodedRGBA(width: tw, height: th), width: tw, height: th)
                    sky = found
                    return found
                default: return []
                }
            }
        }
        pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            nonisolated(unsafe) let p = UnsafeMutablePointer(mutating: base)
            DispatchQueue.concurrentPerform(iterations: h) { y in
                let fy = (Double(y) + 0.5) / Double(h)
                let ty = min(max(fy * Double(th) - 0.5, 0), Double(th - 1)), top = Int(ty), vy = Float(ty - Double(top))
                let below = min(top + 1, th - 1) * tw, row = top * tw
                var gains = [Double](repeating: 0, count: w)        // this row's stops
                for (l, parts) in masks.enumerated() {
                    var m = [Double](repeating: 0, count: w)
                    for (i, part) in parts.enumerated() {
                        let texture = textures[l][i]
                        for x in 0..<w {
                            let fx = (Double(x) + 0.5) / Double(w)
                            var c: Double
                            switch part.kind {
                            case .linear:
                                let dx = part.x1 - part.x0, dy = part.y1 - part.y0
                                let t = ((fx - part.x0) * dx + (fy - part.y0) * dy) / max(dx * dx + dy * dy, 1e-6)
                                c = 1 - SceneMask.smoothstep(0, 1, t)
                            case .radial:
                                let rx = (fx - part.cx) / max(part.rx, 1e-4), ry = (fy - part.cy) / max(part.ry, 1e-4)
                                let f = min(max(part.feather, 0.01), 1)
                                c = 1 - SceneMask.smoothstep(1 - f, 1, (rx * rx + ry * ry).squareRoot())
                            case .luminance:
                                let q = p + (y * w + x) * 3
                                let luma = pow(max(0, 0.2126 * Double(q[0]) + 0.7152 * Double(q[1]) + 0.0722 * Double(q[2])), 1 / 2.2)
                                let soft = max(part.lumSoft, 0.001)
                                let low = part.lumLow <= 0 ? 1 : SceneMask.smoothstep(part.lumLow - soft, part.lumLow, luma)
                                let high = part.lumHigh >= 1 ? 1 : 1 - SceneMask.smoothstep(part.lumHigh, part.lumHigh + soft, luma)
                                c = low * high
                            case .brush, .sky:
                                let tx = min(max(fx * Double(tw) - 0.5, 0), Double(tw - 1)), a = Int(tx), b = min(a + 1, tw - 1)
                                let vx = Float(tx - Double(a))
                                let up = texture[row + a] + (texture[row + b] - texture[row + a]) * vx
                                let down = texture[below + a] + (texture[below + b] - texture[below + a]) * vx
                                c = Double(up + (down - up) * vy)
                            case .subject, .person:
                                c = 0
                            }
                            if part.inverted { c = 1 - c }
                            m[x] = i == 0 ? c : MaskPart.join(m[x], c, part.combine)
                        }
                    }
                    for x in 0..<w { gains[x] += m[x] * layers[l].exposure }
                }
                var q = p + y * w * 3
                for x in 0..<w {
                    if gains[x] != 0 {
                        let g = Float(pow(2, gains[x]))
                        q[0] *= g; q[1] *= g; q[2] *= g
                    }
                    q += 3
                }
            }
        }
        return self
    }

    /// A small 8-bit gamma-encoded RGBA copy (nearest pixel), for the sky finder.
    nonisolated private func encodedRGBA(width tw: Int, height th: Int) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: tw * th * 4)
        pixels.withUnsafeBufferPointer { p in
            for y in 0..<th {
                let sy = min(height - 1, Int((Double(y) + 0.5) / Double(th) * Double(height)))
                for x in 0..<tw {
                    let sx = min(width - 1, Int((Double(x) + 0.5) / Double(tw) * Double(width)))
                    for c in 0..<3 {
                        let v = pow(Double(min(max(p[(sy * width + sx) * 3 + c], 0), 1)), 1 / 2.2)
                        out[(y * tw + x) * 4 + c] = UInt8(v * 255)
                    }
                }
            }
        }
        return out
    }
}

enum SceneMask {
    @inline(__always) static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
