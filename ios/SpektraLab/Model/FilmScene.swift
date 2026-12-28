//  FilmScene.swift — what the film is exposed to: the original decoded, then set up as the look says. One way for the
//  export and for the zoom's plate, so what is looked at is what is exported.

import CoreGraphics
import CoreImage.CIFilterBuiltins
import Foundation
import UniformTypeIdentifiers

struct FilmScene: @unchecked Sendable {
    let data: Data
    let hint: UTType?
    let crop: FrameCrop
    let gains: [Double]?
    let repairs: [RepairSpot]?
    /// The film gate's shape, with the film edge on.
    let gate: CGFloat?
    let marks: [(WatermarkPlacement, CGImage)]
    let locals: [LocalAdjustment]

    /// Decoded at `edge` pixels on the original's long side; nil: all of it.
    func frame(_ edge: Int?) throws -> DecodedFrame {
        let cut: DecodedFrame
        if crop.isIdentity && repairs == nil {
            cut = try ImageDecoder.decode(data: data, maxLongEdge: edge.map(gated), typeHint: hint, targetAspect: gate).balanced(gains)
        } else {
            // The user's crop first, then the gate's: two full-size frames live for a moment.
            let whole = try ImageDecoder.decode(data: data, maxLongEdge: edge, typeHint: hint).healed(repairs).applying(crop).balanced(gains)
            cut = gate.map { whole.centerCropped(toTargetAspect: $0) } ?? whole
        }
        return cut.burned(marks).exposedLocally(locals)
    }

    /// The decoder holds what the gate leaves to its `maxLongEdge`: where the gate cuts the long side, less than the original's.
    private func gated(_ edge: Int) -> Int {
        guard let gate, let whole = ExportWriter.pixelSize(of: data) else { return edge }
        let cut = ImageDecoder.centerCrop(width: whole.width, height: whole.height, targetAspect: gate)
        return Int((Double(edge) * Double(max(cut.width, cut.height)) / Double(max(whole.width, whole.height))).rounded())
    }

    /// Tiles of `frame(edge)` alone (`ExportWriter.mosaic`), without what is laid on one place of it.
    func tiles(_ edge: Int) throws -> DecodedFrame {
        try ImageDecoder.decode(data: data, maxLongEdge: crop.isIdentity ? gated(edge) : edge, typeHint: hint,
                                targetAspect: crop.isIdentity ? gate : nil, part: {
            var picture = crop.isIdentity ? $0 : crop.applied(to: $0)
            guard let gate else { return ExportWriter.mosaic(picture) }
            let e = picture.extent, cut = ImageDecoder.centerCrop(width: Int(e.width), height: Int(e.height), targetAspect: gate)
            picture = picture.cropped(to: CGRect(x: e.minX + CGFloat(cut.x), y: e.minY + CGFloat(cut.y),
                                                 width: CGFloat(cut.width), height: CGFloat(cut.height)))
            // The engine lays a frame into the film edge a hair off square (bilinear), which softens it as 0.21 of a pixel off
            // does on average: a tenth of a file of flowers. A filter, not a move, which would be made one with the crop's.
            let soft = CIFilter.convolution3X3()
            soft.inputImage = picture.clampedToExtent()
            soft.weights = CIVector(values: [0, 0, 0, 0.79 * 0.21, 0.79 * 0.79, 0, 0.21 * 0.21, 0.21 * 0.79, 0], count: 9)
            return ExportWriter.mosaic((soft.outputImage ?? picture).cropped(to: picture.extent))
        }).balanced(gains)
    }
}

extension ViewModel {
    /// The open photo's, as the look is now; nil before its original is there.
    func filmScene() -> FilmScene? {
        originalData.map {
            FilmScene(data: $0, hint: originalTypeHint, crop: crop, gains: recipe.sceneBalance, repairs: recipe.repairs,
                      gate: filmBorderEnabled ? filmCropAspect : nil,
                      marks: Watermark.film(watermarkShelf.resolved(recipe.watermarks)), locals: recipe.filmLocals)
        }
    }
}
