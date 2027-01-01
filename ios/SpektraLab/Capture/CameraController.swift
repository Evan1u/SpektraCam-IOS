//  CameraController.swift — the cameras, shooting Apple ProRAW or HEIF, with manual exposure,
//  white balance, focus, a live histogram and readouts.
//
//  AVFoundation is touched on one serial queue (`queue`); what the page shows is published on
//  the main actor by `CameraModel`.

import AVFoundation
import CoreMotion
import UIKit

final class CameraController: NSObject, @unchecked Sendable {
    enum Format: String, CaseIterable, Identifiable {
        /// Apple ProRAW: multi-frame, denoised, partly sharpened, linear DNG.
        /// RAW: one frame of the sensor (Bayer DNG) — no fusion, denoise or sharpening.
        case proRAW, raw, heif
        var id: String { rawValue }
        var title: String {
            switch self {
            case .proRAW: "ProRAW"
            case .raw: "RAW"
            case .heif: "HEIF"
            }
        }
    }

    enum Flash: String, CaseIterable { case off, auto, on }

    struct Shot: @unchecked Sendable {
        let data: Data
        let isRAW: Bool
        /// The lens's digital zoom when shot, and the long edge asked for: a RAW the zoom did not
        /// crop comes back at that size, and the library crops it instead (`addCapturedShot`).
        var zoom: Double = 1
        var askedLongEdge = 0
    }

    /// A camera module, named by its 35 mm-equivalent focal length.
    struct Lens: Identifiable, Hashable, @unchecked Sendable {
        let device: AVCaptureDevice
        let millimetres: Int
        var id: String { device.uniqueID }
        /// Its sensor reads out a true 2× crop (a 48 MP sensor's centre at 12 MP), so twice its length is a lens of its
        /// own, not digital zoom: the 17 Pro's telephoto, every 48 MP main camera; not a 12 MP telephoto (15 Pro Max …).
        var nativeDouble: Bool { device.formats.contains { $0.secondaryNativeResolutionZoomFactors.contains(2) } }
    }

    /// What the page shows, read on the queue and handed to the main actor.
    struct Status: Sendable, Equatable {
        var shutter: Double = 0          // seconds
        var iso: Float = 0
        var bias: Float = 0
        var manual = false
        var temperature: Float = 5500
        var wbLocked = false
        var minISO: Float = 50, maxISO: Float = 3200
        var minShutter: Double = 1.0 / 8000, maxShutter: Double = 1.0 / 3
        var minBias: Float = -4, maxBias: Float = 4
        var proRAW = false               // the lens offers Apple ProRAW
        var bayer = false                // the lens offers single-frame Bayer RAW
        var flash = false
        var megapixels = 0
        /// The sizes this lens can shoot, in MP as Apple names them (12, 24, 48).
        var sizes: [Int] = []
        /// The front camera can frame portrait or landscape without turning the phone (iPhone 17's square sensor).
        var turnsFraming = false
        /// The front camera's framings' zoom factors (narrowest last); empty = no choice.
        var frontZooms: [Double] = []
        /// The preview's frames come landscape (the rotation coordinator's angle 0° / 180°): an iPad on its side, an
        /// iPhone Duo open and held upright. Portrait on a phone, the folded Duo and the open Duo held sideways — the
        /// camera sits on one half, held upright then (Camera shows a 3:4 box there).
        var framesLandscape = false
        /// 视频: the frame rates this lens records at 4K and at 1080p.
        var rates4K: [Int] = []
        var rates1080: [Int] = []
    }

    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let video = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "SpektraLab.camera")
    private let videoQueue = DispatchQueue(label: "SpektraLab.camera.video")
    private var input: AVCaptureDeviceInput?
    private var inFlight: [Int64: PhotoDelegate] = [:]
    private var frameCount = 0
    /// Called (on the video queue) with 64 luminance bins, about five times a second.
    var onHistogram: (([Float]) -> Void)?
    /// Every video frame, upright (on the video queue): the film viewfinder draws from it.
    var onFrame: ((CVPixelBuffer) -> Void)?
    /// The same samples as `onHistogram`, as 256 luma counts (on the video queue): the film viewfinder meters them.
    var onLevels: (([Int]) -> Void)?
    /// Every video sample (on the video queue) and, while the microphone is on, every audio one: the film video
    /// recorder takes them (视频模式, an experimental feature).
    var onVideoSample: ((CMSampleBuffer) -> Void)?
    var onAudioSample: ((CMSampleBuffer) -> Void)?
    private let audio = AVCaptureAudioDataOutput()
    private var micInput: AVCaptureDeviceInput?
    /// The size to shoot, in MP as named (12, 24, 48); 0 or a size the lens lacks takes its largest.
    var preferredMP = 0

    private(set) var lenses: [Lens] = []
    private(set) var frontLens: Lens?

    // MARK: the back cameras as one

    /// Apple's virtual camera over the back lenses, and the zoom factor at which each lens takes over. Zooming it crosses
    /// from lens to lens with no stall, where separate lenses rebuild the session. It takes no shutter, ISO or white balance by
    /// hand, no Bayer RAW and nothing above 12 MP: for those the single lens goes in (`setFused`).
    private struct Fused {
        let device: AVCaptureDevice
        let steps: [(lens: Lens, factor: Double)]

        init?(lenses: [Lens]) {
            guard lenses.count > 1 else { return nil }
            let types: [AVCaptureDevice.DeviceType] = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera]
            let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .back).devices
            guard let d = found.first(where: { Set($0.constituentDevices.map(\.uniqueID)) == Set(lenses.map(\.device.uniqueID)) }) else { return nil }
            let factors = [1] + d.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue)
            guard factors.count == lenses.count else { return nil }
            device = d
            steps = zip(lenses, factors).map { ($0, $1) }
        }

        func factor(of device: AVCaptureDevice) -> Double? { steps.first { $0.lens.device == device }?.factor }

        /// The zoom factor for a focal length, exact at each lens's own.
        func zoom(_ mm: Double) -> Double {
            FusedZoom.factor(mm, steps: steps.map { (Double($0.lens.millimetres), $0.factor) })
        }
    }

    private var fused: Fused?
    /// The page's choice: nothing set that needs a single lens.
    private var fusedWanted = false
    /// Formats the virtual camera turned out not to shoot on this phone. Read by the page too.
    private let flags = NSLock()
    private var fusedFails: Set<Format> = [], hasFused = false

    /// Whether zooming crosses the lenses without a cut in this format.
    func fuses(_ f: Format) -> Bool { f != .raw && flags.withLock { hasFused && !fusedFails.contains(f) } }

    /// The lens asked for and its digital zoom; the camera that is in may be the virtual one standing for it.
    private var asked: (device: AVCaptureDevice, zoom: Double)?
    /// Another camera has to go in, and waits for a shot to land.
    private var waiting = false

    /// What a single lens offers, kept from when it was last in: the virtual camera lists less.
    private struct LensFacts { var bayer: Bool; var sizes: [Int] }
    private var facts: [String: LensFacts] = [:]
    private var videoRates: [String: (uhd: [Int], hd: [Int])] = [:]

    private func findLenses() -> Lens? {
        lenses = Self.lenses(position: .back)
        frontLens = Self.lenses(position: .front).first
        fused = Fused(lenses: lenses)
        flags.withLock { hasFused = fused != nil }
        if let fused {
            NSLog("SpektraLab capture: %@ over %@", fused.device.localizedName,
                  fused.steps.map { "\($0.lens.millimetres) mm at \($0.factor)x" }.joined(separator: ", "))
        }
        return lenses.first { $0.device.deviceType == .builtInWideAngleCamera } ?? lenses.first
    }

    /// All back lenses as one camera, or the lens in use alone. `ready` as in `use`.
    /// `lens`: the one that goes in, or that the virtual camera stands for.
    func setFused(_ on: Bool, lens: (device: AVCaptureDevice, zoom: Double)? = nil, ready: (@MainActor @Sendable () -> Void)? = nil) {
        endBatch()
        queue.async {
            self.fusedWanted = on
            if let lens { self.asked = lens }
            self.place(ready)
        }
    }

    private var isFused: Bool { fused != nil && input?.device == fused?.device }

    /// The camera `asked` belongs on.
    private func wantedDevice() -> AVCaptureDevice? {
        guard let asked else { return nil }
        guard let fused, fusedWanted, videoSettings == nil, fuses(format), fused.factor(of: asked.device) != nil else { return asked.device }
        return fused.device
    }

    /// Put in the camera that `asked` belongs on, at its zoom. `ready` runs on the main queue once its frames arrive
    /// (at once when the camera stays, or has to wait for a shot to land).
    private func place(_ ready: (@MainActor @Sendable () -> Void)? = nil) {
        func now() { if let ready { DispatchQueue.main.async { ready() } } }
        guard let want = wantedDevice(), let old = input?.device else { now(); return }
        guard old != want else { waiting = false; applyZoom(); now(); return }
        // Swapping the camera under a shot still being read out fails that shot: wait for it.
        guard inFlight.isEmpty else { waiting = true; now(); return }
        waiting = false
        let t0 = CACurrentMediaTime()
        session.beginConfiguration()          // the new camera and its zoom in one: no frame at 1× between
        let problem = configure(want)
        applyZoom()
        session.commitConfiguration()
        settled()
        if want == fused?.device, problem != nil || (format == .proRAW && !output.isAppleProRAWSupported) || !hasTwelve(want) {
            NSLog("SpektraLab capture: no %@ on the virtual camera here", format.rawValue)
            flags.withLock { _ = fusedFails.insert(format) }
            guard problem != nil, let single = asked?.device else { place(ready); return }
            _ = configure(single)             // nothing is in
            settled()
            levelFront()
            applyZoom()
            afterFrames(3, ready)
            return
        }
        if let now = input?.device, now != old {
            if old.position == now.position { carryManual(from: old, to: now) }
            // A focus point or an AE/AF lock was the old camera's (the page kept saying 锁定 while the new one ran free).
            aeafLocked = false
            backToAuto(keepingBias: true)
        }
        levelFront()
        applyZoom()                           // a new format starts at 1× once committed
        NSLog("SpektraLab capture: to %@ in %.0f ms", want.localizedName, (CACurrentMediaTime() - t0) * 1000)
        afterFrames(3, ready)
    }

    /// After a commit: the preset's format is in only then, and the sizes read inside the configuration may be the old one's.
    private func settled() {
        guard let d = input?.device else { return }
        if videoSettings == nil { applySize() }
        if !d.isVirtualDevice, videoSettings == nil { facts[d.uniqueID] = LensFacts(bayer: bayerSupported, sizes: Self.sizes(d)) }
    }

    private func hasTwelve(_ d: AVCaptureDevice) -> Bool {
        d.activeFormat.supportedMaxPhotoDimensions.contains { Self.megapixels($0) == 12 }
    }

    /// Runs `ready` on the main queue once this many more frames have come (or after 0.8 s: a stopped session sends none).
    private final class Arrival: @unchecked Sendable {
        var left: Int
        let ready: @MainActor @Sendable () -> Void
        let since = CACurrentMediaTime()
        init(_ n: Int, _ r: @escaping @MainActor @Sendable () -> Void) { left = n; ready = r }
    }
    private var arrivals: [Arrival] = []      // under `flags`

    private func afterFrames(_ n: Int, _ ready: (@MainActor @Sendable () -> Void)?) {
        guard let ready else { return }
        let a = Arrival(n, ready)
        flags.withLock { arrivals.append(a) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.arrive { $0 === a } }
    }

    private func arrive(_ which: (Arrival) -> Bool) {
        let done = flags.withLock { () -> [Arrival] in
            let d = arrivals.filter(which)
            arrivals.removeAll { a in d.contains { $0 === a } }
            return d
        }
        for a in done {
            NSLog("SpektraLab capture: new frames after %.0f ms", (CACurrentMediaTime() - a.since) * 1000)
            let ready = a.ready
            DispatchQueue.main.async { ready() }
        }
    }

    private func countArrivals() {
        let any = flags.withLock { () -> Bool in
            for a in arrivals { a.left -= 1 }
            return arrivals.contains { $0.left <= 0 }
        }
        if any { arrive { $0.left <= 0 } }
    }

    // MARK: a dial under a finger

    /// Commands waiting for the camera queue, the newest of each kind only: a finger sends more than the camera can take,
    /// and every stale one in between was a step behind the dial.
    private final class Batch: @unchecked Sendable { var items: [(kind: String, run: () -> Void)] = [] }
    private var batch: Batch?                 // under `flags`

    private func latest(_ kind: String, replacing: [String] = [], _ run: @escaping () -> Void) {
        let fresh: Batch? = flags.withLock {
            let b = batch ?? Batch(), new = batch == nil
            b.items.removeAll { $0.kind == kind || replacing.contains($0.kind) }
            b.items.append((kind, run))
            batch = b
            return new ? b : nil
        }
        guard let fresh else { return }
        queue.async {
            let items = self.flags.withLock { () -> [(kind: String, run: () -> Void)] in
                if self.batch === fresh { self.batch = nil }
                return fresh.items
            }
            for i in items { i.run() }
        }
    }

    /// Something that has to keep its turn goes to the queue next: later commands must not slip in ahead of it.
    private func endBatch() { flags.withLock { batch = nil } }

    /// The lenses, named as Apple names them (13, 24, 100 mm on an iPhone 17 Pro). The field of
    /// view alone lands a few mm off (96 or 104 for the 100), so each is snapped to Apple's figure.
    static func lenses(position: AVCaptureDevice.Position) -> [Lens] {
        let types: [AVCaptureDevice.DeviceType] = [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera]
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: position).devices
        func halfFOV(_ d: AVCaptureDevice) -> Double { max(Double(d.activeFormat.videoFieldOfView) * .pi / 360, 0.01) }
        let wide = found.first { $0.deviceType == .builtInWideAngleCamera }
        // The main camera is 24 mm on the Pro phones with a 48 MP sensor (14 Pro on), 26 mm everywhere else — the
        // 48 MP main of the 15 / 16 / 17 / 16e / Air is 26 mm too, and none of them has a telephoto.
        // Any of its formats, not the active one: before the session is set up the active format is
        // a 16:9 video one with no 48 MP still (logged on an iPhone 17 Pro Max), which read as 26 mm.
        let hasTele = found.contains { $0.deviceType == .builtInTelephotoCamera }
        let wideMM = wide.map { w in
            hasTele && w.formats.contains { $0.supportedMaxPhotoDimensions.contains { megapixels($0) >= 40 } } ? 24.0 : 26.0
        } ?? 24
        return found.map { d -> Lens in
            switch d.deviceType {
            case .builtInUltraWideCamera:
                return Lens(device: d, millimetres: 13)
            case .builtInTelephotoCamera:
                // The telephoto against the main camera, then Apple's nearest figure.
                let estimate = wide.map { wideMM * tan(halfFOV($0)) / tan(halfFOV(d)) } ?? 18 / tan(halfFOV(d))
                let named = [48.0, 52, 65, 77, 100, 120].min { abs($0 - estimate) < abs($1 - estimate) } ?? estimate
                return Lens(device: d, millimetres: Int(named))
            default:
                return Lens(device: d, millimetres: position == .front ? Int((18 / tan(halfFOV(d))).rounded()) : Int(wideMM))
            }
        }
        .sorted { $0.millimetres < $1.millimetres }
    }

    // MARK: session

    /// One camera for the app's life: the session stays configured between visits, so reopening the camera only
    /// starts it running (configuring a 48 MP ProRAW pipeline from nothing is what made opening pause on black).
    static let shared = CameraController()

    /// Discover the lenses and configure the main camera ahead of the first visit, without starting it (nothing
    /// is captured and the camera light stays off). Only with access already granted.
    func prepare(format f: Format, mp: Int) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        preferredMP = mp
        queue.async {
            self.format = f
            guard self.input == nil else { return }
            let t0 = CACurrentMediaTime()
            guard let main = self.findLenses() else { return }
            self.fusedWanted = mp == 12
            self.asked = (main.device, 1)
            // The single lens first, which says what the page can offer (`facts`); then the one that will run.
            _ = self.configure(main.device)
            self.settled()
            self.place()
            NSLog("SpektraLab capture: prepared in %.0f ms", (CACurrentMediaTime() - t0) * 1000)
        }
    }

    /// Ask for access, configure on `lens` (or the main camera), start. Returns an error text, or nil.
    func start() async -> String? {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { break }
            fallthrough
        case .denied, .restricted: return String(localized: "没有相机权限，请在“设置 > Spektra Cam”里打开相机")
        default: break
        }
        return await withCheckedContinuation { done in
            queue.async {
                if self.input == nil {
                    guard let main = self.findLenses() else {
                        done.resume(returning: String(localized: "找不到后置相机")); return
                    }
                    self.asked = (main.device, 1)
                    if let problem = self.configure(main.device) { done.resume(returning: problem); return }
                    self.settled()
                    self.place()
                }
                self.levelFront()
                let t0 = CACurrentMediaTime()
                if !self.session.isRunning { self.session.startRunning() }
                NSLog("SpektraLab capture: running in %.0f ms", (CACurrentMediaTime() - t0) * 1000)
                done.resume(returning: nil)
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    /// The microphone into the session for 视频模式, and out again after: kept out while shooting stills so the app never
    /// holds the mic (the orange dot) for nothing. Asks for access the first time; without it the video is silent.
    func setMicrophone(_ on: Bool) async {
        if on, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        let allowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                self.session.beginConfiguration()
                defer { self.session.commitConfiguration(); done.resume() }
                if on, allowed, self.micInput == nil, let mic = AVCaptureDevice.default(for: .audio),
                   let input = try? AVCaptureDeviceInput(device: mic), self.session.canAddInput(input) {
                    self.session.addInput(input)
                    self.micInput = input
                    if !self.session.outputs.contains(self.audio), self.session.canAddOutput(self.audio) {
                        self.audio.setSampleBufferDelegate(self, queue: self.audioQueue)
                        self.session.addOutput(self.audio)
                    }
                } else if !on, let input = self.micInput {
                    self.session.removeInput(input)
                    self.micInput = nil
                }
            }
        }
    }
    private let audioQueue = DispatchQueue(label: "SpektraLab.camera.audio")

    /// `zoom` is the lens's digital zoom (1 = its own field of view), set once the lens is in.
    /// `ready` runs on the main queue once the lens's pictures arrive (at once when no camera changes, or when it has to
    /// wait for a shot to land).
    func use(_ device: AVCaptureDevice, zoom: Double = 1, ready: (@MainActor @Sendable () -> Void)? = nil) {
        endBatch()
        queue.async {
            self.asked = (device, zoom)
            self.place(ready)
        }
    }

    /// A new visit to the camera: no focus point or AE/AF lock left from the last one.
    func recentre() {
        queue.async { self.aeafLocked = false; self.backToAuto(keepingBias: true) }
    }

    /// Preview and viewfinder frames turn with the window, from Apple's rotation coordinator: upright on a phone (90°
    /// on the back camera), on its side on a wide window turned sideways (an iPhone Duo open, an iPad), so the
    /// viewfinder is as wide as the shot. The front camera's square sensor needs it too (faces lay on their side), and
    /// its shots take the coordinator's capture angle; the back camera's shots keep gravity's (`heldAngle`).
    private var frontRotation: AVCaptureDevice.RotationCoordinator?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationWatch: NSKeyValueObservation?

    private func levelFront() {
        guard let d = input?.device else { return }
        let layer = session.connections.compactMap(\.videoPreviewLayer).first
        if rotation?.device != d || (layer != nil && rotation?.previewLayer == nil) {
            let rc = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: layer)
            rotation = rc
            rotationWatch = rc.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in
                self?.queue.async { self?.applyPreviewAngle() }
            }
        }
        frontRotation = d.position == .front ? rotation : nil
        applyPreviewAngle()
    }

    private func applyPreviewAngle() {
        guard let a = rotation?.videoRotationAngleForHorizonLevelPreview else { return }
        for c in session.connections where c.videoPreviewLayer != nil && c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        if let c = video.connection(with: .video), c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
    }

    /// A smooth zoom to `zoom` (the front camera's framings, as Camera glides between them), on `device`'s own field of view
    /// when the lenses are one camera.
    func rampZoom(_ zoom: Double, on device: AVCaptureDevice? = nil, rate: Float = 3) {
        endBatch()
        queue.async {
            self.asked = (device ?? self.asked?.device).map { ($0, zoom) }
            // Not while another lens waits for a shot to land: its zoom is set when it comes in.
            guard !self.waiting, !self.holdsAtOne, let d = self.input?.device, d == self.wantedDevice(),
                  (try? d.lockForConfiguration()) != nil else { return }
            d.ramp(toVideoZoomFactor: self.deviceZoom(on: d), withRate: rate)   // rate = doublings a second: 3 → 1 → 1.59× in about 0.2 s
            d.unlockForConfiguration()
        }
    }

    /// The digital zoom, from the main actor (a pinch, a dial): on `device`, or the lens in use.
    func setZoom(_ zoom: Double, on device: AVCaptureDevice? = nil) {
        latest("zoom") {
            self.asked = (device ?? self.asked?.device).map { ($0, zoom) }
            guard !self.waiting else { return }
            if let want = self.wantedDevice(), want == self.input?.device { self.applyZoom() } else { self.place() }
        }
    }

    /// Bayer RAW refuses any digital zoom (an ObjC exception), and setting 1× just before the shot
    /// caught the sensor still in its 2× read-out: the CFA shifted, the file came out purple. So under
    /// RAW the lens stays at 1×; the page enlarges its picture instead, and the zoom asked for (`asked`)
    /// becomes the shot's crop.
    private var holdsAtOne: Bool { format == .raw && bayerSupported && videoSettings == nil }

    /// `asked` as the zoom factor of the camera that is in.
    private func deviceZoom(on d: AVCaptureDevice) -> CGFloat {
        var z = holdsAtOne ? 1 : asked?.zoom ?? 1
        if let fused, d == fused.device, let asked, let mm = lenses.first(where: { $0.device == asked.device })?.millimetres {
            z = fused.zoom(Double(mm) * asked.zoom)
        }
        return min(max(CGFloat(z), d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
    }

    private func applyZoom() {
        guard let d = input?.device, (try? d.lockForConfiguration()) != nil else { return }
        d.videoZoomFactor = deviceZoom(on: d)
        d.unlockForConfiguration()
    }

    private func configure(_ device: AVCaptureDevice) -> String? {
        guard let newInput = try? AVCaptureDeviceInput(device: device) else { return String(localized: "相机无法启动") }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        if let input, session.inputs.contains(input) { session.removeInput(input) }
        guard session.canAddInput(newInput) else { return String(localized: "相机无法启动") }
        session.addInput(newInput)
        input = newInput
        if device.position == .front { useSquareSensor(device) }
        // The virtual camera changes lens only as the zoom passes one, never by itself in the dark: the lens the dial names
        // is the lens that shoots.
        if device.primaryConstituentDeviceSwitchingBehavior != .unsupported, (try? device.lockForConfiguration()) != nil {
            device.setPrimaryConstituentDeviceSwitchingBehavior(.restricted, restrictedSwitchingBehaviorConditions: .videoZoomChanged)
            device.unlockForConfiguration()
        }
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else { return String(localized: "相机无法启动") }
            session.addOutput(output)
            output.maxPhotoQualityPrioritization = .quality
        }
        if !session.outputs.contains(video), session.canAddOutput(video) {
            video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            video.alwaysDiscardsLateVideoFrames = true
            video.setSampleBufferDelegate(self, queue: videoQueue)
            session.addOutput(video)
        }
        if let c = video.connection(with: .video), c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = device.position == .front
        }
        applySize()
        // The new lens's angle inside this configuration: set after the commit, the first frames came out turned
        // (a back → front → back flip showed the picture on its side for a moment).
        levelFront()
        NSLog("SpektraLab capture: lens %@ in-sensor zoom at %@", device.localizedName,
              device.activeFormat.secondaryNativeResolutionZoomFactors.map { String(format: "%.1fx", $0) }.joined(separator: ", "))
        // Bayer RAW formats are listed only while ProRAW is off: look, then set what the format wants.
        output.isAppleProRAWEnabled = false
        if device.isVirtualDevice {
            bayerSupported = asked.flatMap { facts[$0.device.uniqueID] }?.bayer ?? facts.values.contains(where: \.bayer)
        } else {
            bayerSupported = output.availableRawPhotoPixelFormatTypes.contains { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
            facts[device.uniqueID] = LensFacts(bayer: bayerSupported, sizes: Self.sizes(device))
        }
        output.isAppleProRAWEnabled = format == .proRAW && output.isAppleProRAWSupported
        if videoSettings != nil { applyVideo() }
        // An iPad with another window beside this one: the camera stops there unless asked for.
        if session.isMultitaskingCameraAccessSupported { session.isMultitaskingCameraAccessEnabled = true }
        return nil
    }

    /// The format shots will take; ProRAW and Bayer RAW cannot both be on.
    private(set) var format: Format = .proRAW
    private var bayerSupported = false

    func setFormat(_ f: Format) {
        queue.async {
            self.format = f
            guard self.input != nil, self.videoSettings == nil else { return }
            let wanted = f == .proRAW && self.output.isAppleProRAWSupported
            if self.output.isAppleProRAWEnabled != wanted { self.output.isAppleProRAWEnabled = wanted }
        }
    }

    /// Megapixels as Apple names a size: 8064 × 6048 is "48 MP", not 49.
    static func megapixels(_ d: CMVideoDimensions) -> Int {
        // The front camera's square sensor (4896² / 4032²) shoots a 4:3 picture out of it: named by that (18 / 12 MP,
        // as Apple names them), so the size and ProRAW rules (12 or ≥ 40 MP) are the back camera's.
        let crop = d.width == d.height ? 0.75 : 1
        return Int((Double(d.width) * Double(d.height) * crop / 1_000_000).rounded(.down))
    }

    private static func sizes(_ d: AVCaptureDevice) -> [Int] {
        Array(Set(d.activeFormat.supportedMaxPhotoDimensions.map(megapixels).filter { $0 >= 5 })).sorted()
    }

    /// Portrait or landscape framing on the front camera (the phone held upright either way).
    private var frontLandscape = false

    func setFrontLandscape(_ on: Bool) {
        queue.async {
            self.frontLandscape = on
            if let d = self.input?.device, d.position == .front { self.applyFraming(d) }
        }
    }

    /// The front camera as the Camera app uses it: the square sensor's full format (a 16:9 one was what `.photo`
    /// gave: no framing turn, smaller files), framed 4:3 portrait or landscape.
    private func useSquareSensor(_ d: AVCaptureDevice) {
        guard #available(iOS 26.0, *) else { return }
        func area(_ f: AVCaptureDevice.Format) -> Int {
            f.supportedMaxPhotoDimensions.map { Int($0.width) * Int($0.height) }.max() ?? 0
        }
        let square = d.formats.filter { $0.isSmartFramingSupported && $0.supportedDynamicAspectRatios.count > 1 }
        guard let f = square.max(by: { area($0) < area($1) }), (try? d.lockForConfiguration()) != nil else { return }
        d.activeFormat = f
        d.unlockForConfiguration()
        applyFraming(d)
    }

    private func applyFraming(_ d: AVCaptureDevice) {
        guard #available(iOS 26.0, *) else { return }
        // Measured on the 17 Pro Max (2026-11-17), at the rotation coordinator's angle (0°: this sensor is mounted
        // upright): 4:3 gives 3024×4032 frames (portrait), 3:4 gives 4032×3024 (landscape).
        let want = frontLandscape ? "3x4" : "4x3"
        guard let r = d.activeFormat.supportedDynamicAspectRatios.first(where: { $0.rawValue.hasSuffix(want) }),
              (try? d.lockForConfiguration()) != nil else { return }
        d.setDynamicAspectRatio(r) { [weak self] _, _ in self?.queue.async { self?.levelFront() } }
        d.unlockForConfiguration()
        let framings = d.smartFramingMonitor?.supportedFramings.map { "\($0.aspectRatio.rawValue)@\($0.zoomFactor)" } ?? []
        NSLog("SpektraLab capture: front %@ framing, ProRAW %d, framings %@", want, output.isAppleProRAWSupported ? 1 : 0,
              framings.joined(separator: " "))
    }

    private func applySize() {
        guard let device = input?.device else { return }
        let sizes = device.activeFormat.supportedMaxPhotoDimensions
            .sorted { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }
        if let pick = sizes.last(where: { Self.megapixels($0) == preferredMP }) ?? sizes.last,
           pick.width != output.maxPhotoDimensions.width || pick.height != output.maxPhotoDimensions.height {
            output.maxPhotoDimensions = pick
        }
    }

    func setSize(_ mp: Int) {
        queue.async { self.preferredMP = mp; self.applySize() }
    }

    /// Format and size together, in one configuration: each of them rebuilds the photo pipeline
    /// on its own (ProRAW on/off most of all), and two rebuilds in a row made the switch stall.
    func setMode(_ f: Format, mp: Int) {
        queue.async {
            let t0 = CACurrentMediaTime()
            self.format = f
            self.preferredMP = mp
            // In 视频 the photo pipeline waits: the format and size are put back when the mode ends (`applyVideo`).
            guard let device = self.input?.device, self.videoSettings == nil else { return }
            let wanted = f == .proRAW && self.output.isAppleProRAWSupported
            self.session.beginConfiguration()
            if self.output.isAppleProRAWEnabled != wanted { self.output.isAppleProRAWEnabled = wanted }
            self.applySize()
            self.session.commitConfiguration()
            // RAW holds the lens at 1× (`applyZoom`); leaving it, the zoom comes back from the page.
            if self.holdsAtOne, !device.isVirtualDevice, device.videoZoomFactor != 1 { self.applyZoom() }
            // Already on the virtual camera, and it has no ProRAW: `place` looks only when it goes in.
            if f == .proRAW, self.isFused, !self.output.isAppleProRAWSupported {
                self.flags.withLock { _ = self.fusedFails.insert(f) }
                self.place()
            }
            NSLog("SpektraLab capture: mode %@ %d MP in %.0f ms", f.rawValue, mp, (CACurrentMediaTime() - t0) * 1000)
        }
    }

    // MARK: video (实验性功能)

    /// 视频模式's settings; nil = photos. On the camera queue.
    private var videoSettings: VideoSettings?

    /// Into 视频 with these settings (again with new ones), or back to photos with nil.
    func setVideo(_ v: VideoSettings?) {
        queue.async {
            guard v != self.videoSettings else { return }
            self.videoSettings = v
            // Video is one lens's: swapping the camera sets its format too (`configure`).
            if let want = self.wantedDevice(), want != self.input?.device { self.place() } else { self.applyVideo() }
        }
    }

    /// The lens's format for the video size and rate (or the photo preset back), its stabilisation, and the zoom asked
    /// for (a new format starts at 1×).
    private func applyVideo() {
        guard let d = input?.device else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        let connection = video.connection(with: .video)
        if let v = videoSettings {
            // The rate asked for, else 30, else 1080p at 30.
            let f = VideoSettings.format(on: d, size: v.size, fps: v.fps).map { ($0, v.fps) }
                ?? VideoSettings.format(on: d, size: v.size, fps: 30).map { ($0, 30) }
                ?? VideoSettings.format(on: d, size: .hd, fps: 30).map { ($0, 30) }
            guard let (format, fps) = f else { NSLog("SpektraLab video: no format for %@", v.label); return }
            if output.isAppleProRAWEnabled { output.isAppleProRAWEnabled = false }
            guard (try? d.lockForConfiguration()) != nil else { return }
            d.activeFormat = format
            let frame = CMTime(value: 1, timescale: CMTimeScale(fps))
            d.activeVideoMinFrameDuration = frame
            d.activeVideoMaxFrameDuration = frame
            d.unlockForConfiguration()
            if let largest = format.supportedMaxPhotoDimensions.last { output.maxPhotoDimensions = largest }
            if let c = connection, c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = v.stabilization.mode }
            NSLog("SpektraLab video: %@ at %d fps, stabilisation %@", v.size.title, fps, v.stabilization.rawValue)
        } else {
            if let c = connection, c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .off }
            session.sessionPreset = .photo
            if d.position == .front { useSquareSensor(d) }
            applySize()
            output.isAppleProRAWEnabled = format == .proRAW && output.isAppleProRAWSupported
        }
        levelFront()
        applyZoom()
    }

    /// How far a recording must turn (degrees, clockwise) to stand as the phone is held: its frames come at the
    /// preview's angle (upright on a phone), the shot's angle is gravity's (the front camera: the coordinator's).
    func recordingTurn() async -> CGFloat {
        await withCheckedContinuation { done in
            queue.async {
                let preview = self.video.connection(with: .video)?.videoRotationAngle ?? 90
                guard let d = self.input?.device else { done.resume(returning: 0); return }
                if d.position == .front {
                    // Mirrored frames turn the other way.
                    let capture = self.frontRotation?.videoRotationAngleForHorizonLevelCapture ?? preview
                    done.resume(returning: preview - capture)
                } else {
                    done.resume(returning: Self.heldAngle - preview)
                }
            }
        }
    }

    // MARK: exposure, white balance, focus

    private func adjust(_ body: @escaping (AVCaptureDevice) -> Void) {
        endBatch()
        queue.async { self.adjustNow(body) }
    }

    private func adjustNow(_ body: (AVCaptureDevice) -> Void) {
        guard let d = input?.device, (try? d.lockForConfiguration()) != nil else { return }
        body(d)
        d.unlockForConfiguration()
    }

    /// As `adjust`, but only the newest of its kind (a dial under a finger).
    private func adjustLatest(_ kind: String, replacing: [String] = [], _ body: @escaping (AVCaptureDevice) -> Void) {
        latest(kind, replacing: replacing) { self.adjustNow(body) }
    }

    func setBias(_ ev: Float) {
        adjustLatest("bias") { d in d.setExposureTargetBias(min(max(ev, d.minExposureTargetBias), d.maxExposureTargetBias)) }
    }

    /// Manual shutter and ISO; nil for either keeps the current value. `auto` goes back to the meter.
    func setManual(shutter: Double?, iso: Float?) {
        adjustLatest(shutter == nil ? "iso" : iso == nil ? "shutter" : "manual", replacing: ["auto"]) { d in
            // Throws an ObjC exception (a crash, 2026-12-12) on a camera without custom exposure.
            guard d.isExposureModeSupported(.custom) else { return }
            let f = d.activeFormat
            // In 视频 no longer than a frame: a longer exposure would slow the frame rate down.
            let longest = self.videoSettings.map { min(f.maxExposureDuration.seconds, 1 / Double($0.fps)) } ?? f.maxExposureDuration.seconds
            let s = shutter.map { min(max($0, f.minExposureDuration.seconds), longest) }
            let i = iso.map { min(max($0, f.minISO), f.maxISO) }
            d.setExposureModeCustom(duration: s.map { CMTime(seconds: $0, preferredTimescale: 1_000_000) }
                                        ?? AVCaptureDevice.currentExposureDuration,
                                    iso: i ?? AVCaptureDevice.currentISO)
        }
    }

    func setAutoExposure() {
        adjustLatest("auto", replacing: ["iso", "shutter", "manual"]) { d in if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure } }
    }

    /// A lens change: the new lens takes the settings made by hand — shutter, ISO, white balance, exposure bias (it came
    /// in automatic, and the page still showed the old values — zooming across lenses with the card open went wrong).
    private func carryManual(from old: AVCaptureDevice, to new: AVCaptureDevice) {
        guard (try? new.lockForConfiguration()) != nil else { return }
        defer { new.unlockForConfiguration() }
        if old.exposureMode == .custom, new.isExposureModeSupported(.custom) {
            let f = new.activeFormat
            let t = min(max(old.exposureDuration.seconds, f.minExposureDuration.seconds), f.maxExposureDuration.seconds)
            new.setExposureModeCustom(duration: CMTime(seconds: t, preferredTimescale: 1_000_000),
                                      iso: min(max(old.iso, f.minISO), f.maxISO))
        }
        if old.whiteBalanceMode == .locked, old.isLockingWhiteBalanceWithCustomDeviceGainsSupported,
           new.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
            // Gains outside 1…max throw (an ObjC exception): clamp both ways.
            var g = old.deviceWhiteBalanceGains
            let m = old.maxWhiteBalanceGain
            g.redGain = min(max(g.redGain, 1), m); g.greenGain = min(max(g.greenGain, 1), m); g.blueGain = min(max(g.blueGain, 1), m)
            var n = new.deviceWhiteBalanceGains(for: old.temperatureAndTintValues(for: g))
            let nm = new.maxWhiteBalanceGain
            n.redGain = min(max(n.redGain, 1), nm); n.greenGain = min(max(n.greenGain, 1), nm); n.blueGain = min(max(n.blueGain, 1), nm)
            new.setWhiteBalanceModeLocked(with: n)
        }
        new.setExposureTargetBias(min(max(old.exposureTargetBias, new.minExposureTargetBias), new.maxExposureTargetBias))
    }

    func setTemperature(_ kelvin: Float?) {
        adjustLatest("white") { d in
            guard let kelvin else {
                if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { d.whiteBalanceMode = .continuousAutoWhiteBalance }
                return
            }
            guard d.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return }
            var g = d.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: kelvin, tint: 0))
            let m = d.maxWhiteBalanceGain
            g.redGain = min(max(g.redGain, 1), m); g.greenGain = min(max(g.greenGain, 1), m); g.blueGain = min(max(g.blueGain, 1), m)
            d.setWhiteBalanceModeLocked(with: g)
        }
    }

    /// Set once a tap or a hold moves focus off the centre; the scene's next big change takes it back
    /// (`subjectAreaDidChange`), as Camera does. A hold (AE/AF lock) is never taken back.
    private var subjectObserver: NSObjectProtocol?
    private var aeafLocked = false
    /// When the last tap focused: the lens's own travel can read as a "subject change", which pulled focus back to
    /// the centre right after the tap (a second, jerky focus). Changes this soon after a tap are ignored.
    private var tappedAt = Date.distantPast

    private func watchSubject(_ d: AVCaptureDevice) {
        d.isSubjectAreaChangeMonitoringEnabled = true
        guard subjectObserver == nil else { return }
        subjectObserver = NotificationCenter.default.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification,
                                                                 object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard Date().timeIntervalSince(self.tappedAt) > 2 else { return }
                self.backToAuto()
            }
        }
    }

    /// Focus and meter on the centre again, continuously, with no exposure bias (or the one there is).
    private func backToAuto(keepingBias: Bool = false) {
        adjust { d in
            guard !self.aeafLocked else { return }
            let centre = CGPoint(x: 0.5, y: 0.5)
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = centre }
            if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = centre }
            if d.exposureMode != .custom, d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            if !keepingBias { d.setExposureTargetBias(0) }
            d.isSubjectAreaChangeMonitoringEnabled = false
        }
    }

    /// Focus and meter at a point in device coordinates (0…1, the sensor's landscape frame). As in Camera, a new
    /// point starts at no exposure bias, and a big change in the scene later returns to the centre.
    func focus(at point: CGPoint) {
        adjust { d in
            self.aeafLocked = false
            d.setExposureTargetBias(0)
            self.watchSubject(d)
            // One focus at the point (`.autoFocus`), as Camera and Apple's AVCam do: re-setting continuous autofocus
            // with a new point did not move the lens — only the exposure followed the tap. The subject-area change
            // (`watchSubject`) hands focus back to the continuous centre later.
            self.tappedAt = Date()
            // A slower, steadier pull to the new distance, as Camera's (meant for video; on stills it only eases the move).
            if d.isSmoothAutoFocusSupported { d.isSmoothAutoFocusEnabled = true }
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = point }
            if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus }
            else if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = point }
            if d.exposureMode != .custom, d.isExposureModeSupported(.continuousAutoExposure) {
                d.exposureMode = .continuousAutoExposure
            }
            NSLog("SpektraLab camera: focus at %.2f,%.2f (focus point %@, mode %d)", point.x, point.y,
                  d.isFocusPointOfInterestSupported ? "yes" : "NO", d.focusMode.rawValue)
        }
    }

    /// AE/AF lock, as Camera's long press: focus and meter once at the point, then hold both (a tap unlocks:
    /// `focus(at:)` goes back to continuous).
    func lock(at point: CGPoint) {
        adjust { d in
            self.aeafLocked = true
            d.isSubjectAreaChangeMonitoringEnabled = false
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = point }
            if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus }        // one focus, then held
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = point }
            if d.exposureMode != .custom, d.isExposureModeSupported(.autoExpose) { d.exposureMode = .autoExpose }
        }
    }

    /// The current state, for the page's readouts and controls.
    func status() async -> Status {
        await withCheckedContinuation { done in
            queue.async {
                var s = Status()
                if let d = self.input?.device {
                    let f = d.activeFormat
                    s.shutter = d.exposureDuration.seconds
                    s.iso = d.iso
                    s.bias = d.exposureTargetBias
                    s.manual = d.exposureMode == .custom
                    s.minISO = f.minISO; s.maxISO = f.maxISO
                    s.minShutter = f.minExposureDuration.seconds
                    s.maxShutter = min(f.maxExposureDuration.seconds, 1.0 / 3)
                    s.minBias = d.minExposureTargetBias; s.maxBias = d.maxExposureTargetBias
                    s.wbLocked = d.whiteBalanceMode == .locked
                    // The conversion throws (an ObjC exception, a crash) for gains outside 1…max, which a
                    // camera reports while it settles or on a lens that cannot lock custom gains.
                    if d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
                        var g = d.deviceWhiteBalanceGains
                        let m = d.maxWhiteBalanceGain
                        g.redGain = min(max(g.redGain, 1), m); g.greenGain = min(max(g.greenGain, 1), m)
                        g.blueGain = min(max(g.blueGain, 1), m)
                        s.temperature = d.temperatureAndTintValues(for: g).temperature
                    }
                    s.flash = d.hasFlash
                    s.megapixels = Self.megapixels(self.output.maxPhotoDimensions)
                    // The virtual camera stands for a lens that can do more on its own.
                    s.sizes = d.isVirtualDevice
                        ? (self.asked.flatMap { self.facts[$0.device.uniqueID] } ?? self.facts.values.max { ($0.sizes.last ?? 0) < ($1.sizes.last ?? 0) })?.sizes ?? Self.sizes(d)
                        : Self.sizes(d)
                }
                s.proRAW = self.output.isAppleProRAWSupported
                if #available(iOS 26.0, *), let d = self.input?.device, d.position == .front {
                    s.turnsFraming = d.activeFormat.supportedDynamicAspectRatios.count > 1
                    let want = self.frontLandscape ? "3x4" : "4x3"
                    s.frontZooms = Array(Set((d.smartFramingMonitor?.supportedFramings ?? [])
                        .filter { $0.aspectRatio.rawValue.hasSuffix(want) }.map { Double($0.zoomFactor) })).sorted()
                }
                s.bayer = self.bayerSupported
                if let d = self.input?.device {
                    // Looked up once a lens: it goes through every format, on the queue the dials' commands wait for.
                    let lens = d.isVirtualDevice ? self.asked?.device ?? d : d
                    let rates = self.videoRates[lens.uniqueID] ?? (VideoSettings.rates(on: lens, size: .uhd), VideoSettings.rates(on: lens, size: .hd))
                    self.videoRates[lens.uniqueID] = rates
                    (s.rates4K, s.rates1080) = rates
                }
                if let a = self.rotation?.videoRotationAngleForHorizonLevelPreview { s.framesLandscape = Int(a.rounded()) % 180 == 0 }
                done.resume(returning: s)
            }
        }
    }

    // MARK: capture

    /// One exposure. The file is ProRAW DNG, Bayer RAW DNG or HEIF, exactly as the camera wrote it.
    func capture(_ format: Format, flash: Flash) async throws -> Shot {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Shot, Error>) in
            queue.async {
                // No live video connection (the session interrupted or stopped): capturePhoto would raise an ObjC
                // exception, which ends the app.
                guard self.session.isRunning, let live = self.output.connection(with: .video), live.isActive, live.isEnabled else {
                    done.resume(throwing: DecodeError.unreadable(String(localized: "相机没有准备好，请再按一次")))
                    return
                }
                var rawSettings: AVCapturePhotoSettings?
                var raw = false
                let types = self.output.availableRawPhotoPixelFormatTypes
                if format == .proRAW, self.output.isAppleProRAWEnabled,
                   let type = types.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) {
                    rawSettings = AVCapturePhotoSettings(rawPixelFormatType: type)
                    raw = true
                } else if format == .raw, !self.output.isAppleProRAWEnabled,
                          let type = types.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }) {
                    // One sensor frame has no highlight room of its own (ProRAW's fusion has): taken 1 EV under the
                    // meter, a one-frame bracket so the viewfinder keeps its brightness. The film's own meter
                    // (auto exposure) brings the picture back up. Not with flash: a bracket takes none. Nor with a shutter
                    // or ISO set by hand: the shot is taken with those.
                    if flash == .off, self.output.maxBracketedCapturePhotoCount >= 1,
                       let d = self.input?.device, d.exposureMode != .custom {
                        let bias = max(d.exposureTargetBias - 1, d.minExposureTargetBias)
                        rawSettings = AVCapturePhotoBracketSettings(
                            rawPixelFormatType: type, processedFormat: nil,
                            bracketedSettings: [AVCaptureAutoExposureBracketedStillImageSettings
                                .autoExposureSettings(exposureTargetBias: bias)])
                    } else {
                        rawSettings = AVCapturePhotoSettings(rawPixelFormatType: type)
                    }
                    raw = true
                }
                let settings = rawSettings ?? (self.output.availablePhotoCodecTypes.contains(.hevc)
                    ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                    : AVCapturePhotoSettings())
                if format == .raw && raw {
                    // One frame off the sensor: its own (binned) size, and no multi-frame pipeline.
                    if let twelve = self.input?.device.activeFormat.supportedMaxPhotoDimensions
                        .first(where: { Self.megapixels($0) >= 11 }) { settings.maxPhotoDimensions = twelve }
                    settings.photoQualityPrioritization = .speed
                } else {
                    settings.maxPhotoDimensions = self.output.maxPhotoDimensions
                    settings.photoQualityPrioritization = .quality
                }
                let mode: AVCaptureDevice.FlashMode = flash == .on ? .on : flash == .auto ? .auto : .off
                if self.output.supportedFlashModes.contains(mode) { settings.flashMode = mode }
                if let connection = self.output.connection(with: .video) {
                    let front = self.input?.device.position == .front
                    let angle = front ? self.frontRotation?.videoRotationAngleForHorizonLevelCapture ?? Self.heldAngle : Self.heldAngle
                    if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }      // raises on any other
                    // A selfie as it was seen in the viewfinder (the Camera app's default, 镜像前置镜头).
                    if connection.isVideoMirroringSupported {
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = front
                    }
                }
                // One lens's picture, the one the dial names, not two lenses blended.
                if self.isFused, settings.isAutoVirtualDeviceFusionEnabled { settings.isAutoVirtualDeviceFusionEnabled = false }
                let id = settings.uniqueID
                let zoom = raw && self.holdsAtOne ? self.asked?.zoom ?? 1 : Double(self.input?.device.videoZoomFactor ?? 1)
                // On the virtual camera the crop is against the lens that took the picture, which the photo names.
                let bases = self.isFused ? Dictionary(self.fused?.steps.map { ($0.lens.device.deviceType, $0.factor) } ?? [], uniquingKeysWith: { a, _ in a }) : [:]
                let asked = Int(max(settings.maxPhotoDimensions.width, settings.maxPhotoDimensions.height))
                let delegate = PhotoDelegate(isRAW: raw, zoom: zoom, bases: bases, asked: asked) { [weak self] result in
                    self?.queue.async {
                        guard let self else { return }
                        self.inFlight[id] = nil
                        if self.inFlight.isEmpty, self.waiting { self.place() }
                    }
                    done.resume(with: result)
                }
                self.inFlight[id] = delegate
                self.output.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }

    /// The photo's rotation from how the phone is held (portrait 90°, landscape 0° / 180°).
    nonisolated(unsafe) static var heldAngle: CGFloat = 90
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audio { onAudioSample?(sampleBuffer); return }
        onVideoSample?(sampleBuffer)
        if let onFrame, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) { onFrame(pixels) }
        countArrivals()
        frameCount += 1
        // The film viewfinder's exposure ten times a second, so that it keeps up with the exposure dial; the histogram five.
        let drawn = frameCount % 6 == 0
        guard frameCount % 3 == 0, drawn || onLevels != nil, onHistogram != nil || onLevels != nil, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let p = base.assumingMemoryBound(to: UInt8.self)
        var bins = [Float](repeating: 0, count: 64)
        var levels = [Int](repeating: 0, count: 256)
        let step = max(1, Int((Double(w * h) / 20_000).squareRoot()))
        var y = 0
        while y < h {
            var x = 0
            while x < w {
                let o = y * row + x * 4   // BGRA
                let l = (Int(p[o + 2]) * 54 + Int(p[o + 1]) * 183 + Int(p[o]) * 19) >> 8
                bins[min(63, l >> 2)] += 1
                levels[min(255, l)] += 1
                x += step
            }
            y += step
        }
        if drawn {
            let top = max(bins.max() ?? 1, 1)
            onHistogram?(bins.map { $0 / top })
        }
        onLevels?(levels)
    }
}

private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let isRAW: Bool
    private(set) var zoom: Double
    /// Where each lens of a virtual camera starts on its zoom; empty for a single lens.
    let bases: [AVCaptureDevice.DeviceType: Double]
    let asked: Int
    let finish: (Result<CameraController.Shot, Error>) -> Void
    private let full: Double
    private var data: Data?

    init(isRAW: Bool, zoom: Double, bases: [AVCaptureDevice.DeviceType: Double], asked: Int, finish: @escaping (Result<CameraController.Shot, Error>) -> Void) {
        self.isRAW = isRAW
        self.zoom = zoom / (bases.values.filter { $0 <= zoom + 1e-6 }.max() ?? 1)
        self.full = zoom
        self.bases = bases
        self.asked = asked
        self.finish = finish
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let base = photo.sourceDeviceType.flatMap({ bases[$0] }) {
            zoom = max(full / base, 1)
            NSLog("SpektraLab capture: shot by %@, %.2f× of its own view", photo.sourceDeviceType?.rawValue ?? "?", zoom)
        }
        if error == nil, !isRAW || photo.isRawPhoto { data = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let data {
            finish(.success(CameraController.Shot(data: data, isRAW: isRAW, zoom: zoom, askedLongEdge: asked)))
        } else {
            finish(.failure(error ?? DecodeError.unreadable(String(localized: "相机没有返回照片"))))
        }
    }
}

/// The phone's roll, for the level and for which way up a photo is written.
@MainActor
final class LevelMeter: ObservableObject {
    /// Degrees the horizon is tilted, −180…180 (0 = level in portrait).
    @Published private(set) var roll: Double = 0
    /// How far the camera's controls turn so they read upright, degrees (0, 90, -90): changes only when the phone
    /// is turned past 45° to a landscape side (upside down keeps portrait, as the Camera app does).
    @Published private(set) var uiTurn: Double = 0
    private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let g = m?.gravity else { return }
            let angle = atan2(g.x, -g.y) * 180 / .pi
            MainActor.assumeIsolated {
                // Where the interface itself turns (an iPad, the Duo open), it is already upright: the controls stay
                // put and the level reads against the nearest side (they lay sideways, 2026-12-08).
                let turns = AppDelegate.turns(UIApplication.shared.connectedScenes.first as? UIWindowScene)
                self?.roll = turns ? angle - (angle / 90).rounded() * 90 : angle
                let turn: Double = turns || abs(angle) < 45 || abs(angle) > 135 ? 0 : (angle > 0 ? -90 : 90)
                if self?.uiTurn != turn { self?.uiTurn = turn }
                // Which way up the photo is: portrait 90°, landscape left 0°, right 180°, upside down 270°.
                CameraController.heldAngle = abs(angle) < 45 ? 90 : abs(angle) > 135 ? 270 : angle > 0 ? 180 : 0
            }
        }
    }

    func stop() { motion.stopDeviceMotionUpdates() }
}

/// One way to shoot: a format at a size, with what it costs. ProRAW comes at 12 and 48 MP only.
struct CaptureMode: Identifiable, Hashable {
    let format: CameraController.Format
    let megapixels: Int
    var id: String { "\(format.rawValue)-\(megapixels)" }
    var title: String { "\(format.title) · \(megapixels) MP" }

    /// Rough file size and what the mode is for, in words a newcomer can choose by — the camera's format menu is
    /// the only place most people meet these (ProRAW ~1.6 MB a MP, HEIF ~0.2, single-frame RAW ~0.85, measured).
    var detail: String {
        let mb = Double(megapixels) * (format == .heif ? 0.2 : format == .raw ? 0.85 : 1.6)
        let size = mb >= 10 ? String(format: String(localized: "约 %.0f MB"), mb) : String(format: String(localized: "约 %.1f MB"), mb)
        switch (format, megapixels) {
        case (.heif, 40...): return size + String(localized: " · 细节最多")
        case (.heif, 20...): return size + String(localized: " · 细节和体积平衡")
        case (.heif, _): return size + String(localized: " · 最省空间")
        case (.proRAW, 40...): return size + String(localized: " · 后期空间最大")
        case (.proRAW, _): return size + String(localized: " · 原始数据，文件小一些")
        case (.raw, _): return size
        }
    }

    /// The modes a lens offers: largest first, ProRAW, then single-frame RAW, then HEIF.
    static func available(sizes: [Int], proRAW: Bool, bayer: Bool = false) -> [CaptureMode] {
        let big = sizes.sorted(by: >)
        let pro = proRAW ? big.filter { $0 == 12 || $0 >= 40 }.map { CaptureMode(format: .proRAW, megapixels: $0) } : []
        let raw = bayer ? [CaptureMode(format: .raw, megapixels: 12)] : []
        return pro + raw + big.map { CaptureMode(format: .heif, megapixels: $0) }
    }

    /// Every mode an iPhone with a 48 MP camera has (for Settings, where no lens is open).
    static let all: [CaptureMode] = available(sizes: [48, 24, 12], proRAW: true, bayer: true)
}
