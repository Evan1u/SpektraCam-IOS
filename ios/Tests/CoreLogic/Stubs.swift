//  Stubs.swift — what the pure model files reach outside themselves, standing in for the app on the Mac.
//  `SpektraEngine.defaultResources()` (StockCatalog's resource folder; point SPEKTRAFILM_ENGINE_RESOURCES at the engine's
//  resources to load the real catalogue) and the decoders behind `DecodedFrame`.

import CoreGraphics
import Foundation

typealias SPKLibRawFrameRef = OpaquePointer
func SPKLibRawFramePixels(_ frame: SPKLibRawFrameRef) -> UnsafePointer<Float>? { nil }
func SPKLibRawFrameFree(_ frame: SPKLibRawFrameRef) {}
enum ImageDecoder {
    static func centerCrop(width: Int, height: Int, targetAspect: CGFloat) -> (x: Int, y: Int, width: Int, height: Int) { (0, 0, width, height) }
}

enum SpektraEngine {
    static func defaultResources() -> URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["SPEKTRAFILM_ENGINE_RESOURCES"] ?? "/nonexistent")
    }
}
