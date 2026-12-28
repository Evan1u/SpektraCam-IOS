//  ViewModel+Zoom.swift — the zoom's detail. The canvas shows the preview's develop; where that is shown larger than its
//  pixels, the part on screen is developed from the full-size photo (`ZoomPlate`) and laid over it: the export's own
//  sharpness and grain. Made once the fingers and the renders rest; any other work of the engine goes first.

import CoreGraphics
import Foundation
import Metal
import QuartzCore

/// The detail made last: a part of one develop of the open photo.
struct ZoomDetail: Sendable {
    let part: ZoomPart
    /// Which develop (`EditorSessionStore.develops`).
    let develop: Int
    /// Before 后期, while that has something to do; the canvas's texture otherwise.
    let picture: EnginePart.Picture

    /// For the canvas. `whole`: the preview's print, where 局部 masks are found.
    func finished(_ look: Adjustments, _ locals: [LocalAdjustment], whole: Layer2Source?) throws -> EnginePart.Picture? {
        guard case .rows(let source) = picture else { return picture }
        guard let layer2 = Layer2Renderer.shared, let whole else { return nil }
        return .texture(try layer2.texture(source, look, locals: locals, part: Layer2Part(rect: part.rect, whole: whole)))
    }
}

/// What a plate was made from, and how.
struct ZoomPlateKey: Equatable {
    let original: String
    let crop: FrameCrop
    var gains: [Double]?
    var repairs: [RepairSpot]?
    var gate: CGFloat?
    var marks: [WatermarkPlacement] = []
    var locals: [LocalAdjustment] = []
    var noFilm = false
}

extension ViewModel {
    // MARK: - the zoom's detail

    /// How far the picture zooms: 4×, or to twice its full size on this screen, 16× at most. `fitted`: the screen's pixels
    /// across the whole picture unzoomed.
    func mostZoom(fitted: CGFloat) -> CGFloat {
        guard let full = exportFullOutputSize, fitted > 0 else { return 4 }
        return min(max(4, 2 * CGFloat(full.width) / fitted), 16)
    }

    /// The canvas shows another part of the picture, or another picture.
    func lookedAt(_ look: CanvasLook) {
        editor.look = look
        wantDetail()
    }

    /// Asks for the detail in a moment: the fingers may still move, and the picture's own work goes first.
    private func wantDetail() {
        editor.detailWait?.cancel()
        guard softLook != nil else { return }
        editor.detailWait = Task { @MainActor [weak self] in
            repeat {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, self?.softLook != nil else { return }
            } while self?.engineWanted == true
            await self?.makeDetail()
        }
    }

    /// What is in view, where the canvas shows the print larger than its pixels.
    private var softLook: (look: CanvasLook, print: MTLTexture)? {
        guard let look = editor.look, let print = printTexture, look.of == ObjectIdentifier(print),
              look.pixels > CGFloat(print.width) * 1.1, editingPhotoID != nil else { return nil }
        return (look, print)
    }

    /// The engine, or the picture itself, has other work.
    private var engineWanted: Bool {
        exporting || batchExporting || engineLent || renderInFlight || needsRender || paramsDirty || layer2Pending || effectReloadRunning
    }

    private func makeDetail() async {
        guard !editor.detailRunning else { editor.detailAgain = true; return }
        guard let asked = softLook else { return }
        // A crop hardly larger than its preview has nothing finer to show: no full-size decode for it.
        if let full = exportFullOutputSize,
           CGFloat(ZoomPart(asked.look.part, pixels: asked.look.pixels, full: full).width) <= CGFloat(asked.print.width) * 1.1 { return }
        editor.detailRunning = true
        let slow = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { self?.editor.detailing = true }
        }
        defer {
            slow.cancel()
            if editor.detailing { editor.detailing = false }
            editor.detailRunning = false
            if editor.detailAgain { editor.detailAgain = false; wantDetail() }
        }
        do {
            let plate = try await zoomPlate()
            // Where the fingers are by now.
            guard let (look, print) = softLook, let of = editor.plate?.key else { return }      // let go meanwhile: memory
            // The photo set up otherwise meanwhile (a repair, a white balance): this plate is not of the print shown.
            guard !engineWanted, of == plateKey else { editor.detailAgain = true; return }
            let develop = editor.develops, scale = recipe.noFilm == true ? 1 : editor.printScale?.width ?? 1
            let pixels = look.pixels / scale                                        // of the screen's, across the frame
            if let made = editor.detail, made.develop == develop,
               made.part.serves(look.part, step: ZoomPart(look.part, pixels: pixels, full: (plate.width, plate.height)).step) {
                if renderer?.detail?.of != ObjectIdentifier(print) { try await layDetail() }
                return
            }
            guard let made = try await developDetail(plate, look.part, pixels: pixels, over: CGFloat(print.width) / scale) else { return }
            guard develop == editor.develops else { return }
            editor.detail = ZoomDetail(part: made.part, develop: develop, picture: made.picture)
            try await layDetail()
        } catch is CancellationError {
            editor.detailAgain = true
        } catch {
            NSLog("SpektraLab detail: FAILED %@", error.localizedDescription)
        }
    }

    /// The part of the frame in view developed, or the whole frame where the look needs it whole. Nil: the photo has no
    /// more to show than the `over` pixels the preview has across it.
    private func developDetail(_ plate: ZoomPlate, _ view: CGRect, pixels: CGFloat, over: CGFloat) async throws -> (part: ZoomPart, picture: EnginePart.Picture)? {
        let full = (width: plate.width, height: plate.height), noFilm = recipe.noFilm == true, rows = recipe.finishActive
        guard noFilm || engine != nil else { return nil }
        // These are laid out on the whole frame; the engine names the rest itself (diffusion, a lens, CineStill's halation).
        var whole = filmBorderEnabled || dateBackEnabled || recipe.leakKind != nil || (recipe.leakEdge ?? 0) > 0
        let delta = currentOpenDelta()
        var least = 1
        while true {
            // A whole frame of 25 MP at most: an instant to develop, and kept until the next edit.
            while whole, !noFilm, full.width / least * (full.height / least) > 25_000_000 { least += 1 }
            let part = ZoomPart(view, pixels: pixels, full: full, least: least, whole: whole && !noFilm)
            guard CGFloat(part.width) > over * 1.1 else { return nil }
            let started = CACurrentMediaTime()
            do {
                let made: EnginePart?
                if noFilm {
                    made = try await Task.detached(priority: .userInitiated) {
                        EnginePart(picture: .rows(Layer2Source(buffer: try GPUWork.run { try plate.read(part.keep, step: part.step) },
                                                               width: part.keep.width, height: part.keep.height)), developed: 0, elapsedMs: 0)
                    }.value
                } else {
                    made = try await engine?.developPart(of: (part.width, part.height), keep: whole ? nil : part.keep, params: delta,
                                                         rows: rows, pixels: { try plate.read($0, step: part.step) })
                }
                guard let made else { whole = true; continue }
                NSLog("SpektraLab detail: %@ %dx%d at %d,%d of %dx%d (1/%d), developed %.1f MP in %.0f ms, %.0f ms in all, %@ free",
                      whole ? "whole" : "part", part.keep.width, part.keep.height, part.keep.x, part.keep.y, part.width, part.height, part.step,
                      Double(made.developed) / 1e6, made.elapsedMs,
                      (CACurrentMediaTime() - started) * 1000, "\(os_proc_available_memory() >> 20) MB")
                return (part, made.picture)
            } catch where part.step < 8 && error.localizedDescription.localizedCaseInsensitiveContains("memory") {
                least = part.step + 1                   // half the size, rather than none
            }
        }
    }

    /// The detail on the canvas, through 后期 as it is now.
    private func layDetail() async throws {
        guard let made = editor.detail, let print = printTexture else { return }
        let look = previewAdjustments, locals = recipe.finishLocals, whole = layer2Source
        let picture = try await Task.detached(priority: .userInitiated) { try made.finished(look, locals, whole: whole) }.value
        // A newer print meanwhile: the canvas asks again for that one.
        guard print === printTexture, made.develop == editor.develops, case .texture(let texture)? = picture else { return }
        renderer?.setDetail(.init(texture: texture, rect: made.part.rect, of: ObjectIdentifier(print)))
    }

    /// What the plate has to be of now.
    private var plateKey: ZoomPlateKey {
        var key = ZoomPlateKey(original: identityOfOriginal, crop: crop, noFilm: recipe.noFilm == true)
        if !key.noFilm {
            (key.gains, key.repairs, key.gate) = (recipe.sceneBalance, recipe.repairs, filmBorderEnabled ? filmCropAspect : nil)
            (key.marks, key.locals) = ((recipe.watermarks ?? []).filter(\.onFilm), recipe.filmLocals)
        }
        return key
    }

    /// The open photo at full size, as large as memory and disk allow; made once.
    private func zoomPlate() async throws -> ZoomPlate {
        guard let scene = filmScene() else { throw DecodeError.unreadable("no original") }
        let key = plateKey, noFilm = key.noFilm
        if let plate = editor.plate, plate.key == key { return try await plate.made.value }
        let before = editor.plate?.made
        let made = Task.detached(priority: .userInitiated) {
            _ = await before?.result                    // one full-size decode at a time
            let started = CACurrentMediaTime()
            let edge = ExportWriter.pixelSize(of: scene.data).flatMap { Self.plateEdge(width: $0.width, height: $0.height) }
            let plate = noFilm
                ? try ZoomPlate(Self.plainPicture(scene.data, maxLongEdge: edge ?? .max, crop: scene.crop, space: Layer2Renderer.previewSpace, typeHint: scene.hint),
                                space: Layer2Renderer.previewSpace)
                : try ZoomPlate(scene.frame(edge))
            NSLog("SpektraLab detail: plate %dx%d in %.0f ms", plate.width, plate.height, (CACurrentMediaTime() - started) * 1000)
            return plate
        }
        editor.plate = (key, made)
        do { return try await made.value } catch {
            if editor.plate?.key == key { editor.plate = nil }
            throw error
        }
    }

    /// The long edge a full-size decode fits in: 34 bytes a pixel of this app's memory, 8 of the disk's; nil: all of it.
    nonisolated static func plateEdge(width: Int, height: Int) -> Int? {
        let free = os_proc_available_memory(), pixels = Double(width * height)
        let own = Double(free > 0 ? free : Int(clamping: ProcessInfo.processInfo.physicalMemory)) - 400 * 1_048_576
        let disk = (try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? 0
        let share = min(max(own, 0) / (pixels * 34), Double(max(disk - 1 << 30, 0)) / (pixels * 8))
        return share >= 1 ? nil : max(1024, Int(Double(max(width, height)) * share.squareRoot()))
    }

    /// The full-size photo and the detail let go: another photo, an export that needs the room, a memory warning.
    func dropDetail() {
        editor.detailWait?.cancel()
        engine?.stopParts()
        editor.detail = nil
        editor.plate = nil
        renderer?.setDetail(nil)
    }
}
