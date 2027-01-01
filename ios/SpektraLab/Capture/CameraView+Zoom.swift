//  CameraView+Zoom.swift — focal-length stops, pinch zoom and lens changes. Split out of CameraView.swift (2026-12-03).

import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

extension CameraView {
    // MARK: focal length

    /// The stops in the lens row: each lens's own, and twice the main and the telephoto where the sensor crops 2×
    /// natively (Apple's 2× and 8× on a 17 Pro) — on a 12 MP sensor that stop would only be digital zoom.
    var stops: [Int] {
#if DEBUG
        if samplesZoom { return [13, 24, 48, 100, 200] }
#endif
        let own = camera.lenses.map(\.millimetres)
        let doubled = camera.lenses.filter { $0.device.deviceType != .builtInUltraWideCamera && $0.nativeDouble }
        return Array(Set(own + doubled.map { $0.millimetres * 2 })).sorted()
    }

#if DEBUG
    /// No camera, made-up settings (`DebugHooks.sampleCamera`): the focal dial moves `focal` alone.
    private var samplesZoom: Bool { camera.lenses.isEmpty && DebugHooks.sampleCamera != nil }
#endif

    /// The main camera's focal length: 1× (24 mm on a 48 MP main camera, 26 before).
    var mainMM: Double {
        Double(camera.lenses.first { $0.device.deviceType == .builtInWideAngleCamera }?.millimetres ?? 24)
    }

    /// A focal length as the Camera app names its zoom: 0.5, 1, 2, 4, 8; between stops one decimal (1.7).
    func zoomText(_ mm: Double) -> String {
        let f = mm / mainMM
        // Apple's names for its lenses: 100 mm over a 24 mm main is 4.17, called 4; 13 mm is 0.54, called 0.5.
        if let named = [0.5, 1, 2, 3, 4, 5, 8, 10].first(where: { abs(f / $0 - 1) < 0.1 }) {
            return named < 1 ? "0.5" : "\(Int(named))"
        }
        return String(format: "%.1f", f)
    }

    /// A lens row label: the zoom (the chosen one with ×, as the Camera app does) or the focal length.
    func lensText(_ mm: Double, selected: Bool) -> String {
        if lensLabel == "mm" { return "\(Int(mm.rounded()))" }
        // "0.5" in full (the owner prefers it to Camera's ".5"); the label is fixed-size, so it is never cut off.
        return zoomText(mm) + (selected ? "×" : "")
    }

    /// How far a hand zoom crops into the lens in use: five times its own view (the owner, 2026-12-12).
    static let cropReach = 5.0

    /// The lens in use (the page's choice, else the one the focal length falls on).
    var lensInUse: CameraController.Lens? {
        camera.lenses.first { $0.id == lens } ?? camera.lenses.last { Double($0.millimetres) <= focal + 0.01 }
    }

    /// Nothing is set that needs one lens alone: the back lenses may be one camera (`CameraController.setFused`).
    var wantsFused: Bool {
        !videoMode && chosen != .raw && chosenMP == 12 && !status.manual && !status.wbLocked && !settingByHand
    }

    /// The camera dial open at a setting only a single lens takes: that lens goes in as the dial opens, before a finger turns it.
    private var settingByHand: Bool { openDial == .camera && [.white, .iso, .shutter].contains(dialMode) }

    /// Zooming crosses the lenses without a cut.
    var seamless: Bool { wantsFused && !front && camera.fuses(chosen) }

    /// One lens in for the lenses as one, or the other way: the picture held, then dissolved into the new camera's.
    func changeFusing(_ on: Bool) {
        guard ready, !front, camera.fuses(chosen), !reduceMotion, let l = lensInUse else { camera.setFused(on); return }
        // A glide that was waiting to change lenses itself: straight there.
        glideTask?.cancel()
        glideTask = nil
        let zoom = focal / Double(l.millimetres)
        handOver(by: { camera.setFused(on, lens: (l.device, zoom), ready: $0) })
    }

    /// The stop the zoom counts from: the last one tapped, else the lens in use's own length.
    var base: Double? {
        if baseStop > 0, lensOf(baseStop)?.id == lensInUse?.id { return Double(baseStop) }
        return lensInUse.map { Double($0.millimetres) }
    }

    /// The focal lengths a hand zoom covers: each stop its own range, from itself to `cropReach` times it (0.5 → 2.5,
    /// 1 → 5, 2 → 10, 4 → 20, 8 → 40), all on that stop's lens — past the next lens's length too, without changing
    /// lenses (each change stalled the picture). The stops change ranges (the owner, 2026-12-12).
    var lensRange: ClosedRange<Double>? {
        if seamless, let a = camera.lenses.first, let b = camera.lenses.last {
            return Double(a.millimetres)...Double(b.millimetres) * 2 * Self.cropReach
        }
        return base.map { $0...$0 * Self.cropReach }
    }

    /// The lens a stop belongs to: the longest at or under it (2× is the main camera's, 8× the telephoto's).
    func lensOf(_ mm: Int) -> CameraController.Lens? { camera.lenses.last { $0.millimetres <= mm } }

    /// The lit stop: the one whose range the zoom is in.
    var nearestStop: Int? {
        if seamless { return stops.last { Double($0) <= focal + 0.01 } ?? stops.first }
        if let b = base, stops.contains(Int(b)) { return Int(b) }
        return stops.min { abs(log(Double($0) / focal)) < abs(log(Double($1) / focal)) }
    }

    /// A lens change with the picture held still while the session swaps cameras: the swap stalls the frames for a
    /// moment and the live preview cut to the new lens with a jump (the owner: "not smooth"). `then` runs once the new
    /// lens's frames are showing.
    func handOver(_ device: AVCaptureDevice, zoom: Double, then: (@MainActor @Sendable () -> Void)? = nil) {
        handOver(by: { camera.use(device, zoom: zoom, ready: $0) }, then: then)
    }

    private func handOver(by change: (@escaping @MainActor @Sendable () -> Void) -> Void, then: (@MainActor @Sendable () -> Void)? = nil) {
        let token = UUID()
        handToken = token
        handingOver = true
        finder.hold()
        change {
            Task { @MainActor in
                guard handToken == token else { return }
                finder.release()          // dissolves into the new lens's picture
                then?()
                try? await Task.sleep(for: .seconds(FilmViewfinderRenderer.dissolving + 0.1))
                if handToken == token { handingOver = false }
            }
        }
    }

    /// Go to a focal length: the longest lens at or under it, zoomed the rest of the way. `hold` false: the caller
    /// holds the picture itself (the front / back flip).
    func aim(_ mm: Double, hold: Bool = true) {
        let midGlide = glideTask != nil          // the camera may still be on the old lens: `lens` already says the new
        glideTask?.cancel()
        glideTask = nil
        let lenses = camera.lenses
        guard let widest = lenses.first else { return }
        let longest = lenses.last!
        let target = min(max(mm, Double(widest.millimetres)), Double(longest.millimetres) * 4)
        let pick = lenses.last { Double($0.millimetres) <= target + 0.01 } ?? widest
        focal = target
        let changed = lens != pick.id || midGlide
        lens = pick.id
        if seamless { camera.use(pick.device, zoom: target / Double(pick.millimetres)); return }
        if changed {
            if hold && ready && !reduceMotion { handOver(pick.device, zoom: target / Double(pick.millimetres)) }
            else { camera.use(pick.device, zoom: target / Double(pick.millimetres)) }
        }
        else { camera.setZoom(target / Double(pick.millimetres)) }
    }

    /// A zoom by hand (a drag along the stops, a pinch): it catches on a stop it comes near, with a tick, as Camera's dial.
    func handZoom(_ mm: Double) {
        guard glideTask == nil else { return }   // a tapped stop is still on its way: the camera is mid-change
        let catchAt = 0.035      // doublings either side of a stop
        let range = lensRange
        var target = mm
        // A hand zoom stays within the lens in use, as other camera apps do: crossing into the next lens swaps cameras,
        // and every crossing stalled the picture under the finger. The lens stops change lenses (the owner, 2026-12-12;
        // Apple's virtual triple camera crossed smoothly but takes no manual shutter, ISO or white balance).
        if let range {
            let held = min(max(target, range.lowerBound), range.upperBound)
            if held != target && abs(focal - held) > 0.01 { stopTick += 1 }      // a tick at the lens's end
            target = held
        }
        let own = seamless ? stops.map(Double.init) : base.map { [$0] } ?? []
        if let stop = own.first(where: { abs(log2(mm / $0)) < catchAt }) { target = stop }
        // A tick on arriving at a stop, or on passing one strictly between the last zoom and this one (a fast hand).
        let lo: Double = min(focal, target), hi: Double = max(focal, target)
        let marks: [Double] = own
        let arrived = marks.contains(target) && abs(focal - target) > 0.01
        let passed = marks.contains { (s: Double) -> Bool in s > lo + 0.01 && s < hi - 0.01 }
        let crossed = arrived || passed
        if crossed { stopTick += 1 }
        // On the lens in use, cropping: `aim` would pick the longest lens under the focal length and change cameras.
        if seamless { baseStop = 0; zoomAcross(to: target); return }
        guard let l = lensInUse else { aim(target); return }
        focal = target
        lens = l.id
        camera.setZoom(target / Double(l.millimetres))
    }

    /// Straight to a focal length, whichever lens it is on: the virtual camera crosses between them by itself.
    private func zoomAcross(to mm: Double, rate: Float? = nil) {
        guard let pick = camera.lenses.last(where: { Double($0.millimetres) <= mm + 0.01 }) ?? camera.lenses.first else { return }
        focal = mm
        if lens != pick.id { lens = pick.id }
        let zoom = mm / Double(pick.millimetres)
        if let rate { camera.rampZoom(zoom, on: pick.device, rate: rate) } else { camera.setZoom(zoom, on: pick.device) }
    }

    /// The focal dial under a finger: the scene zooms with it. Longer, the lens in use crops until the finger is up (then
    /// `glide` puts the longer lens in at the same view); wider than that lens sees, the wider one has to come in at once.
    func dialZoom(_ mm: Double) {
#if DEBUG
        if samplesZoom { focal = mm; return }
#endif
        if glideTask != nil {        // caught on the way to a longer lens: the camera is still on the old one
            glideTask?.cancel()
            glideTask = nil
            if let old = glidingFrom { lens = old }
        }
        baseStop = 0                 // also tells a glide that waits for its lens that the finger has taken over
        guard let widest = camera.lenses.first, let current = lensInUse else { return }
        let target = max(mm, Double(widest.millimetres))
        if seamless { zoomAcross(to: target); return }
        focal = target
        if target < Double(current.millimetres) - 0.01 {
            let pick = camera.lenses.last { Double($0.millimetres) <= target + 0.01 } ?? widest
            lens = pick.id
            let zoom = target / Double(pick.millimetres)
            if ready && !reduceMotion { handOver(pick.device, zoom: zoom) } else { camera.use(pick.device, zoom: zoom) }
        } else {
            camera.setZoom(target / Double(current.millimetres))
        }
    }

    /// How long a glide to a stop takes, as long as the dial's own turn to it: the two arrive together.
    static let glideTime = 0.28

    /// A stop tapped or a dial let go: the zoom glides there as Camera's does, instead of cutting. Lenses are separate
    /// cameras here, so across a lens change the WIDER lens does the gliding (digitally): going longer, the current lens
    /// zooms all the way and the new one takes over at the same view; going shorter, the new lens comes in at the old
    /// view and zooms out, and `focal` (the dial) waits for it. Bayer RAW cannot zoom at all, so there (and under Reduce
    /// Motion) it cuts.
    func glide(to mm: Double) {
#if DEBUG
        if samplesZoom { focal = mm; return }
#endif
        let lenses = camera.lenses
        // Single-frame RAW cuts: the sensor cannot zoom, and the enlarged picture (`finderZoom`) would show the new
        // stop's crop of the old lens while it glided.
        guard !reduceMotion, chosen != .raw, let widest = lenses.first, let current = lenses.first(where: { $0.id == lens }) else {
            baseStop = Int(mm); aim(mm); return
        }
        let target = min(max(mm, Double(widest.millimetres)), Double(lenses.last!.millimetres) * 4)
        let pick = lenses.last { Double($0.millimetres) <= target + 0.01 } ?? widest
        // A tap while a glide is still zooming in on the old lens: `lens` already names the new one, so the glide's
        // plan (and `aim`'s "same lens") would ramp the wrong camera and the tap seemed to do nothing. Go straight
        // there instead; `use` swaps only if the camera really is another one. The same stop again: nothing to do.
        if glideTask != nil {
            if baseStop == Int(mm) { return }
            glideTask?.cancel()
            glideTask = nil
            baseStop = Int(mm)
            focal = target
            lens = pick.id
            handOver(pick.device, zoom: target / Double(pick.millimetres))
            return
        }
        baseStop = Int(mm)
        let from = focal
        if seamless {
            zoomAcross(to: target, rate: Float(max(abs(log2(target / from)) / Self.glideTime, 1)))
            return
        }
        // Doublings a second. A dial let go right on a stop has next to nothing left to go.
        let rate = Float(max(abs(log2(target / from)) / Self.glideTime, 1))
        lens = pick.id
        if pick.id == current.id {
            focal = target
            camera.rampZoom(target / Double(current.millimetres), rate: rate)
        } else if target > from || pick.millimetres > current.millimetres {
            focal = target
            glidingFrom = current.id
            camera.rampZoom(target / Double(current.millimetres), rate: rate)
            glideTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(abs(log2(target / from)) / Double(rate)))
                guard !Task.isCancelled else { return }
                glideTask = nil          // queued on the camera now: later taps go after it
                self.handOver(pick.device, zoom: target / Double(pick.millimetres))
            }
        } else {
            handOver(pick.device, zoom: from / Double(pick.millimetres)) {
                guard baseStop == Int(mm) else { return }      // another stop, or a finger, since
                focal = target
                camera.rampZoom(target / Double(pick.millimetres), rate: rate)
            }
        }
    }

    func shoot() {
        pending += 1
        withAnimation(.easeOut(duration: 0.06)) { blink = true }
        withAnimation(.easeIn(duration: 0.2).delay(0.06)) { blink = false }
        var shotLook = model.shotRecipe(roll, paper: rollPaper)
        // The exposure dragged in the viewfinder (the sun) is the photographer's: kept in the photo as its exposure
        // compensation, on top of the develop's own meter — which otherwise re-metered it away. Not in manual mode.
        // A recipe's own compensation stays under it: the viewfinder shows the two together.
        if !status.manual, abs(status.bias) >= 0.05 {
            let key = FilmParam.exposureCompensation.key
            let ev = (shotLook?.params[key] ?? 0) + Double(status.bias)
            shotLook?.params[key] = (min(max(ev, -3), 3) * 10).rounded() / 10
        }
#if DEBUG
        let meterFrame = finder.debugFrame, meterMethod = shotLook?.exposureMethod ?? "balanced"
#endif
        let format = chosen, film = roll, look = shotLook, develop = true, flashMode = CameraController.Flash(rawValue: flash) ?? .off, save = toPhotos
        Task {
            defer { pending -= 1 }
            do {
                let result = try await camera.capture(format, flash: flashMode)
#if DEBUG
                // The viewfinder's meter against the engine's on this shot (the film view's brightness check).
                if let meterFrame, result.isRAW {
                    let data = result.data
                    Task.detached { NSLog("SpektraLab shot meter: %@", ImageDecoder.debugMeterCompare(frame: meterFrame, data: data, method: meterMethod)) }
                }
#endif
                let thumb = film.isEmpty
                    ? await model.addShotToPhotos(result.data, isRAW: result.isRAW)
                    : await model.addCapturedShot(result.data, isRAW: result.isRAW, look: look ?? .standard, toPhotos: save,
                                                  develop: develop, zoom: result.zoom, askedLongEdge: result.askedLongEdge)
                if let thumb {
                    last = thumb
                    lastPlain = film.isEmpty
                    shot += 1
                }
            } catch {
                NSLog("SpektraLab capture failed: %@", String(describing: error))
                // A note that goes again: over the viewfinder it stayed through every good shot after it.
                model.libraryMessage = String(localized: "拍摄失败：\(error.localizedDescription)")
            }
        }
    }
}
