//  ExportMemory.swift — how large a full-size render this phone can make now.
//
//  A full-size render works on float planes of the whole picture, five or six at once. Kept in memory they are charged
//  to the app, and jetsam kills it at the limit; kept in files (`SpektraEngine.planesInFiles`) they are not charged,
//  but the phone still has to hold them, or write them out. Pure figures: `ios/Tests/CoreLogic` checks them.

import Foundation

struct ExportMemory: Equatable, Sendable {
    /// The part of the original's pixels that fits (1 = full size).
    let share: Double
    /// The render's big planes go in files.
    let files: Bool

    /// - Parameters:
    ///   - original: the original's pixels (what is decoded).
    ///   - print: the finished print's pixels, the film edge's rebate included.
    ///   - filmEdge: the film edge is on (more planes at once).
    ///   - available: bytes the app may still use before jetsam (`os_proc_available_memory`).
    ///   - physical: the phone's memory. `disk`: free bytes where the plane files go.
    ///   - keepInMemory: files only where memory does not do (the zoom's parts: faster, and nothing written for a pan).
    ///   - noFilm: Core Image makes the picture, a tile at a time: its decode and the print's copies, no engine.
    init(original: Double, print: Double, filmEdge: Bool, available: Double, physical: Double, disk: Double,
         keepInMemory: Bool = false, noFilm: Bool = false) {
        guard original > 0, print > 0 else { share = 1; files = false; return }
        let own = max(available - 400 * 1_048_576, 0)
        guard !noFilm else { files = false; share = min(1, own / max(original * 12, print * 40)); return }
        // In memory: bytes per pixel of the original, measured on the 17 Pro Max (engine 2.4.0; the newer one needs less).
        let inMemory = own / (original * (filmEdge ? 165 : 110))
        // In files: the decode (28 a pixel) and the finished print's copies (后期, locals, LUT, watermark) are the app's.
        let charged = own / max(original * 34, print * 40)
        // The planes of the heaviest step, the kept source and negative, the 16-bit rows; some of the phone is others'.
        let held = physical * 0.55 / (print * (filmEdge ? 98 : 74))
        // Every plane file at its full size, should the system write them all out.
        let written = max(disk - 1_073_741_824, 0) / (print * (filmEdge ? 108 : 75))
        let inFiles = min(charged, held, written)
        files = keepInMemory ? inMemory < 1 && inFiles > inMemory : inFiles >= min(inMemory, 1)
        share = min(1, max(inFiles, inMemory))
    }

    /// The long edge to decode at, nil at full size.
    func longEdge(of long: Int) -> Int? {
        share >= 1 ? nil : max(1024, Int(Double(long) * share.squareRoot()))
    }
}
