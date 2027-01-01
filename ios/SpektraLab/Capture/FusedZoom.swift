//  FusedZoom.swift — focal lengths on the zoom of a virtual camera (several lenses as one).

import Foundation

enum FusedZoom {
    /// The zoom factor for a focal length. `steps`: each lens's focal length and the factor at which it takes over, widest
    /// first. Exact at each lens; between two, a lens crops in proportion (so 2× the main camera stays its sensor's own 2×)
    /// and never reaches the next one early, or is eased where the next takes over sooner than that.
    static func factor(_ mm: Double, steps: [(mm: Double, factor: Double)]) -> Double {
        guard let first = steps.first, mm > first.mm else { return steps.first?.factor ?? 1 }
        let i = steps.lastIndex { $0.mm <= mm + 1e-6 } ?? 0
        let here = steps[i], own = here.factor * mm / here.mm
        guard i + 1 < steps.count, mm > here.mm else { return max(own, here.factor) }
        let next = steps[i + 1]
        if next.factor / here.factor >= next.mm / here.mm {
            return here.factor * pow(next.factor / here.factor, log(mm / here.mm) / log(next.mm / here.mm))
        }
        return min(own, next.factor * 0.999)
    }
}
