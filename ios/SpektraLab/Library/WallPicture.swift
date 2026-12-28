//  WallPicture.swift — the library's pictures as the pages draw them.
//
//  `LibraryPhoto.thumbnail` is read from its file and never drawn itself. Core Animation keeps the pixels of a picture it
//  has drawn for as long as the picture lives, and the library's live as long as the app: 600 photos scrolled past held
//  1.3 GB, and a memory warning freed none of it. The pages draw copies, the latest kept within a budget.

import Photos
import SwiftUI

@MainActor
enum WallCopies {
    /// A picture to have a copy of, and how many pixels that has on its long side.
    typealias Wanted = (picture: UIImage, long: CGFloat)

    /// Each picture's latest large copy. A screen at three a row is 45 MB; the next one is made ready, and the one before should
    /// still be there. As much again goes for what is drawn of them, so no more than the phone has room for.
    private static let large: NSCache<UIImage, UIImage> = shelf(min(ProcessInfo.processInfo.physicalMemory / 64, 160 << 20))
    /// And a small one, made ahead for as many as there is room for: a tile the pinch brings up has a picture at once. 48 MB: a
    /// thousand photos.
    private static let small: NSCache<UIImage, UIImage> = shelf(min(ProcessInfo.processInfo.physicalMemory / 200, 48 << 20))

    /// The same of the system's photos: Photos never has one ready in the frame that asks for it.
    private static let album: NSCache<NSString, UIImage> = shelf(min(ProcessInfo.processInfo.physicalMemory / 200, 48 << 20))

    private static func shelf<Key: AnyObject>(_ bytes: UInt64) -> NSCache<Key, UIImage> {
        let cache = NSCache<Key, UIImage>()
        cache.totalCostLimit = Int(bytes)
        return cache
    }

    static func latest(_ picture: UIImage) -> UIImage? { large.object(forKey: picture) ?? small.object(forKey: picture) }

    /// A copy as large as `make` would make it, and not so much larger that its details shimmer.
    static func ready(_ picture: UIImage, long: CGFloat) -> UIImage? {
        let width = size(picture, long).width
        for shelf in [large, small] {
            if let copy = shelf.object(forKey: picture), copy.size.width > width * 0.99, copy.size.width < width * 2.5 { return copy }
        }
        return nil
    }

    private static func size(_ picture: UIImage, _ long: CGFloat) -> CGSize {
        let size = picture.size, k = min(1, long / max(size.width, size.height, 1))
        return CGSize(width: size.width * k, height: size.height * k)
    }

    /// A copy at least `long` pixels on its long side, or as large as the picture is. Made off the main thread.
    static func make(_ picture: UIImage, long: CGFloat) async -> UIImage {
        if let copy = ready(picture, long: long) { return copy }
        return await make([(picture, long)])[0]
    }

    /// Several in one go.
    static func make(_ wanted: [Wanted], priority: TaskPriority = .userInitiated) async -> [UIImage] {
        let jobs = wanted.map { picture, long in
            let size = size(picture, long)
            // From a larger copy, where there is one: that is decoded.
            return (latest(picture).flatMap { $0.size.width >= size.width ? $0 : nil } ?? picture, size)
        }
        let copies = await Task.detached(priority: priority) { jobs.map { $0.0.preparingThumbnail(of: $0.1) } }.value
        return zip(copies, wanted).map { keep($0, of: $1.picture) }
    }

    /// Small ones ahead, the first ones first, while there is room.
    static func stock(_ wanted: some Sequence<Wanted>) async {
        var room = CGFloat(small.totalCostLimit) * 0.9, batch: [Wanted] = []
        for one in wanted {
            let size = size(one.picture, one.long)
            room -= size.width * size.height * 4
            guard room > 0, !Task.isCancelled else { break }
            if small.object(forKey: one.picture) == nil { batch.append(one) }
            if batch.count == 24 {
                _ = await make(batch, priority: .utility)
                batch = []
            }
        }
        if !batch.isEmpty, !Task.isCancelled { _ = await make(batch, priority: .utility) }
    }

    private static func key(_ asset: PHAsset) -> NSString { "\(asset.localIdentifier) \(asset.modificationDate?.timeIntervalSince1970 ?? 0)" as NSString }

    static func quick(_ asset: PHAsset) -> UIImage? { album.object(forKey: key(asset)) }

    /// Those of the system's photos ahead, `side` pixels on their short side.
    static func stock(_ assets: [PHAsset], side: CGFloat) async {
        let most = min(assets.count, Int(CGFloat(album.totalCostLimit) * 0.6 / (side * side * 4)))
        for start in stride(from: 0, to: most, by: 24) {
            let batch = assets[start..<min(start + 24, most)].filter { quick($0) == nil }
            let made = await Task.detached(priority: .utility) { batch.map { PhotoAssets.small($0, side: side) } }.value
            for case let (asset, picture?) in zip(batch, made) {
                album.setObject(picture, forKey: key(asset), cost: picture.cgImage.map { $0.bytesPerRow * $0.height } ?? 0)
            }
            guard !Task.isCancelled else { return }
        }
    }

    /// The whole picture at once, for a page that shows it large.
    static func whole(_ picture: UIImage) -> UIImage {
        if let copy = latest(picture), copy.size.width >= picture.size.width * 0.99 { return copy }
        return keep(picture.preparingForDisplay(), of: picture)
    }

    private static func keep(_ copy: UIImage?, of picture: UIImage) -> UIImage {
        guard let copy, let bits = copy.cgImage else { return picture }
        (min(bits.width, bits.height) > 100 ? large : small).setObject(copy, forKey: picture, cost: bits.bytesPerRow * bits.height)
        return copy
    }
}

extension LibraryPhoto {
    /// The wall's picture to draw large.
    @MainActor var picture: UIImage { WallCopies.whole(thumbnail) }
}

extension UIImageView {
    /// A sharper picture of what it shows comes out of the one before: at once it would be a flash. `wait`: a large one's way to
    /// the screen takes most of the change's own time.
    func sharpen(_ picture: UIImage, wait: CFTimeInterval = 0) {
        // As they are stored: one turned would show sideways on the way.
        if let was = layer.contents, let now = picture.cgImage, image?.imageOrientation == .up, picture.imageOrientation == .up {
            let change = CABasicAnimation(keyPath: "contents")
            (change.fromValue, change.toValue, change.duration) = (was, now, 0.25)
            (change.beginTime, change.fillMode) = (CACurrentMediaTime() + wait, .backwards)
            layer.add(change, forKey: "picture")
        }
        image = picture
    }
}

/// A library picture filling a tile `side` points wide.
struct WallPicture: View {
    let picture: UIImage
    let side: CGFloat
    @Environment(\.displayScale) private var scale
    @State private var copy: UIImage?

    private struct Wanted: Equatable {
        let picture: UIImage, long: CGFloat
        static func == (a: Wanted, b: Wanted) -> Bool { a.picture === b.picture && a.long == b.long }
    }

    var body: some View {
        let size = picture.size
        // The short side fills the tile.
        let wanted = Wanted(picture: picture, long: side * scale * max(size.width, size.height) / max(min(size.width, size.height), 1))
        Color.clear
            .overlay {
                if let image = copy ?? WallCopies.latest(picture) { Image(uiImage: image).resizable().scaledToFill() }
            }
            .task(id: wanted) {
                let made = await WallCopies.make(wanted.picture, long: wanted.long)
                if !Task.isCancelled { copy = made }
            }
            .onDisappear { copy = nil }
    }
}
