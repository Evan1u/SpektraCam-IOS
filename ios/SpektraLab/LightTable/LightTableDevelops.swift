//  LightTableDevelops.swift — how the light table reads the library (`ViewModel` frames, slides, large develops) and
//  `LargeDevelops`, the background queue of 3072 px develops for films on the table. Split out of LightTablePane.swift (2026-12-03).

import SwiftUI
import UniformTypeIdentifiers
import ImageIO

extension ViewModel {
    /// Every photo of the library as the light table reads it.
    var lightTableFrames: [LibraryFrame] {
        let print = UserDefaults.standard.object(forKey: Self.lightTablePrintKey) as? Bool ?? false
        let scales = UserDefaults.standard.dictionary(forKey: Self.lightTableScalesKey) as? [String: Double] ?? [:]
        return library.map { p in
            let url = thumbnailURL(for: p.id)
            let base = LightTableFrames.sizeMM(of: p, print: print)
            let k = scales[p.id.uuidString] ?? 1
            let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return LibraryFrame(id: p.id, sizeMM: CGSize(width: base.width * k, height: base.height * k), thumbnail: url,
                                large: largeDevelopURL(for: p.id), stamp: stamp,
                                caption: filmName(for: p.recipe.filmID))
        }
    }

    var lightTableStoreURL: URL { libraryRootURL.appendingPathComponent(LightTableStore.fileName) }

    /// Films lie at print size (true) or as the negative (false).
    static let lightTablePrintKey = "SpektraLab.lightTablePrint"
    /// Each film's own scale from a pinch, by photo id.
    static let lightTableScalesKey = "SpektraLab.lightTableScales"

    /// A film's pinch scale (1 when it has none).
    func lightTableScale(_ id: UUID) -> Double {
        (UserDefaults.standard.dictionary(forKey: Self.lightTableScalesKey) as? [String: Double])?[id.uuidString] ?? 1
    }

    /// Forget the pinch scales of these films, or of all.
    func resetLightTableScales(_ ids: [UUID]?) {
        NSLog("SpektraLab lighttable: reset scales %@", ids.map { "\($0.count)" } ?? "all")
        guard let ids else { UserDefaults.standard.removeObject(forKey: Self.lightTableScalesKey); return }
        var scales = UserDefaults.standard.dictionary(forKey: Self.lightTableScalesKey) as? [String: Double] ?? [:]
        for id in ids { scales[id.uuidString] = nil }
        UserDefaults.standard.set(scales, forKey: Self.lightTableScalesKey)
    }

    /// A pinch ended: the film's scale against its base size, kept for next time.
    func setLightTableSize(_ id: UUID, _ size: CGSize) {
        guard let p = library.first(where: { $0.id == id }) else { return }
        let print = UserDefaults.standard.object(forKey: Self.lightTablePrintKey) as? Bool ?? false
        let base = LightTableFrames.sizeMM(of: p, print: print)
        var scales = UserDefaults.standard.dictionary(forKey: Self.lightTableScalesKey) as? [String: Double] ?? [:]
        scales[id.uuidString] = Double(size.width / max(base.width, 0.01))
        UserDefaults.standard.set(scales, forKey: Self.lightTableScalesKey)
        NSLog("SpektraLab lighttable: scale %@ = %.3f (size %.1f, base %.1f)", id.uuidString, scales[id.uuidString] ?? 0,
              size.width, base.width)
    }

    /// The large develop kept beside the thumbnail for 查看, the light table and the slide show.
    func largeDevelopURL(for id: UUID) -> URL { libraryRootURL.appendingPathComponent("\(id.uuidString)-large.jpg") }

    /// The large develop's long edge: past the phone screen's own pixels (2868 on a 17 Pro Max), so a full-screen
    /// photo in the viewer is not upscaled. It was 2048, which the owner saw as soft.
    static let largeDevelopEdge = 3072

    /// The kept large develop, if it is current (no newer thumbnail, i.e. the look has not changed since) — never made.
    /// It may be shorter than asked: a small photo, or a small part of one (it was made anew at every look then).
    func keptLargeDevelop(for id: UUID) -> UIImage? {
        guard let url = keptLargeDevelopURL(for: id), let image = UIImage(contentsOfFile: url.path) else { return nil }
        DevelopCache.touch(url)
        return image
    }

    /// The kept large develop's file if it is current (not older than the thumbnail), without reading it.
    func keptLargeDevelopURL(for id: UUID) -> URL? {
        let url = largeDevelopURL(for: id)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let thumb = (try? thumbnailURL(for: id).resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast
        guard let made = (try? url.resourceValues(forKeys: keys))?.contentModificationDate, made >= thumb else { return nil }
        return url
    }

    /// That develop, made now if missing or older than the thumbnail. Nil while the engine is busy elsewhere.
    func largeDevelop(for id: UUID) async -> UIImage? {
        // One under way for it (a swipe onto the next page) is waited for; nil when the look changed meanwhile.
        while let making = editor.largeDevelops[id] { if let image = await making.value { return image } }
        if let kept = keptLargeDevelop(for: id) { return kept }
        let making = Task { () -> UIImage? in
            defer { editor.largeDevelops[id] = nil }
            guard let photo = library.first(where: { $0.id == id }),
                  let image = await slideImage(for: id, longEdge: Self.largeDevelopEdge), unchanged(photo) else { return nil }
            return await keepLarge(image, for: id)
        }
        editor.largeDevelops[id] = making
        return await making.value
    }

    /// Whether the photo still has the look and crop it was read with: a develop that took a while may be of the one before,
    /// and its file would be the newer one.
    func unchanged(_ photo: LibraryPhoto) -> Bool {
        library.first { $0.id == photo.id }.map { $0.recipe == photo.recipe && $0.crop == photo.crop } ?? false
    }

    /// Writes a large develop's file, off the main thread, and gives back the file's picture: the one just developed may
    /// have 16 bits a channel, 72 MB for as long as a page shows it.
    func keepLarge(_ image: UIImage, for id: UUID) async -> UIImage {
        let url = largeDevelopURL(for: id)
        return await Task.detached(priority: .userInitiated) {
            guard let data = image.jpegData(compressionQuality: 0.9), (try? data.write(to: url, options: .atomic)) != nil else { return image }
            return UIImage(contentsOfFile: url.path) ?? image
        }.value
    }
}

/// Makes the films' large develops one at a time, as the table asks for them, and tells it when one lands.
@MainActor
final class LargeDevelops {
    private var queue: [UUID] = []
    /// Those that could not be made this visit (the original gone or out of reach): not tried over and over.
    private var failed: Set<UUID> = []
    private var running = false
    weak var table: LightTableController?
    let model: ViewModel
    init(model: ViewModel) { self.model = model }

    /// Films in view shown larger than anything kept of them: before the rest of the library.
    func want(_ ids: Set<UUID>) {
        queue.removeAll { ids.contains($0) }
        queue.insert(contentsOf: ids.subtracting(failed).sorted { $0.uuidString < $1.uuidString }, at: 0)
        pump()
    }

    /// In this order (the table's films first, then the tray's), each once.
    func want(ordered ids: [UUID]) {
        let waiting = Set(queue).union(failed)
        queue += ids.filter { !waiting.contains($0) }
        pump()
    }

    /// Leaving the light table: nothing more is made in the background.
    func stop() { queue.removeAll(); failed.removeAll() }

    private func pump() {
        guard !running, !queue.isEmpty else { return }
        // The engine is the editor's, an export's or a shot's: the page asks again once it is free.
        guard model.engineIdle else { queue.removeAll(); return }
        running = true
        let id = queue.removeFirst()
        if isOnTable(id) { table?.setMaking([id: -1]) }
        Task { @MainActor in
            let made = await model.largeDevelop(for: id) != nil
            running = false
            table?.setMaking([:])
            if made { if isOnTable(id) { table?.rendersChanged() } } else if model.engineIdle { failed.insert(id) }
            pump()
        }
    }

    private func isOnTable(_ id: UUID) -> Bool { table?.model.order.contains(id) ?? false }
}
