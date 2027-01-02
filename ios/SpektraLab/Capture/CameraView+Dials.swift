//  CameraView+Dials.swift — the phone's filming page: the picture, and round it three corner dials (film and paper, the
//  camera's settings, the focal length), the shutter, and the small buttons at the bottom left.

import SwiftUI

extension CameraView {
    enum TopDial { case film, camera }
    /// The camera dial's inner ring.
    enum DialMode: Int, CaseIterable {
        case white, iso, shutter, exposure, format
        var label: String {
            switch self {
            case .white: "WB"
            case .iso: "ISO"
            case .shutter: "S"
            case .exposure: "EV"
            case .format: "RAW"
            }
        }
        var name: String {
            switch self {
            case .white: String(localized: "色温")
            case .iso: "ISO"
            case .shutter: String(localized: "快门")
            case .exposure: String(localized: "曝光")
            case .format: String(localized: "拍摄格式")
            }
        }
    }

    // MARK: the page

    var dialLayout: some View { withFormatPanels(dialPage) }

    private var dialPage: some View {
        GeometryReader { g in
            let size = g.size, s = size.width / 440
            // 3:4 under the top strip; a short phone gives the picture what the strip and the foot leave.
            let height = min(size.width * 4 / 3, max(size.height - 340 * s, 200))
            let box = CGSize(width: height * 3 / 4, height: height), edge = liveEdge(box)
            ZStack(alignment: .topLeading) {
                // The same views with the film edge and without: another branch would start the preview anew.
                AnyView(viewfinderBox())
                    .environment(\.colorScheme, .dark)
                    .frame(width: (edge?.finder ?? box).width, height: (edge?.finder ?? box).height)
                    .mask { RoundedRectangle(cornerRadius: edge?.corner ?? 0).frame(width: (edge?.frame ?? box).width, height: (edge?.frame ?? box).height) }
                    .frame(width: box.width, height: box.height)
                    .background { edge }
                    .overlay(alignment: .bottomTrailing) {
                        if front && status.turnsFraming { frameTurnButton.padding(8).finderClear("frame", $finderControls) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if !noFilm && !videoMode { edgeButton(s).padding(10 * s).finderClear("edge", $finderControls) }
                    }
                    .overlay {
                        // With a dial open, a tap on the picture only puts it away.
                        if openDial != nil {
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture { openDial = nil }
                                .finderClear("dial", $finderControls)
                                .accessibilityHidden(true)
                        }
                    }
                    .position(x: size.width / 2, y: 150 * s + height / 2)
                AnyView(dialLine(size))
                AnyView(cornerButtons(size))
                shutterButton.dialSpot(220, -121, in: size)
                modeSwitch().dialSpot(220, -192, in: size)
                AnyView(focalDial(s)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                // The open one over the other.
                AnyView(cameraDial(s)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .zIndex(openDial == .camera ? 2 : 1)
                AnyView(filmDial(s)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .zIndex(openDial == .film ? 2 : 1)
            }
        }
        .background(Color.labInk)
        .sensoryFeedback(.impact(weight: .light), trigger: openDial) { _, _ in haptics }
        .sheet(isPresented: $choosingRoll) {
            rollSheet.presentationDetents([.medium, .large]).labSheetBackground().statusBarHidden(true)
        }
    }

    /// One line between the dials: shutter, exposure and ISO; while a film is being chosen, what that film is good for.
    private func dialLine(_ size: CGSize) -> some View {
        let s = size.width / 440
        return Group {
            if openDial == .film {
                Text(FilmWords.narrow(roll, model.catalog.stock(roll)))
                    .font(.system(size: 13 * s))
                    .lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                    .frame(width: 114 * s, height: 50 * s)      // what the closed dial on the left leaves
                    .dialSpot(157, 121, in: size)
            } else {
                HStack(spacing: 12 * s) {
                    Text(shutterText(status.shutter).replacingOccurrences(of: " s", with: status.shutter >= 0.5 ? " s" : "")).fontWeight(.medium)
                    Text("EV " + Self.evText(status.bias))
                    Text("ISO \(Int(status.iso))")
                }
                .monospacedDigit()
                .font(.system(size: (openDial == nil ? 15 : 14) * s))
                .lineLimit(1).fixedSize()
                .opacity(status.iso > 0 ? 1 : 0)
                .contentShape(Rectangle())
                .onTapGesture { openDial = .camera }
                .accessibilityElement(children: .combine)
                .dialSpot(openDial == nil ? 220 : 280, openDial == nil ? 112 : 134, in: size)
            }
        }
        .foregroundStyle(Color.labCream)
        .transaction { $0.animation = nil }
    }

    static func evText(_ ev: Float) -> String {
        abs(ev) < 0.05 ? "0" : String(format: abs(ev - ev.rounded()) < 0.05 ? "%+.0f" : "%+.1f", ev)
    }

    /// The film edge round the live picture; nil where a shot gets none, or one that cannot be drawn here.
    private func liveEdge(_ box: CGSize) -> LiveFilmEdge? {
        guard filmEdge, !noFilm, !videoMode, !finderLandscape, let look = model.shotRecipe(roll, paper: rollPaper) else { return nil }
        return LiveFilmEdge(look: look, film: model.filmName(for: look.filmStock), monochrome: model.catalog.isMonochrome(look.filmStock), box: box)
    }

    /// 片边 on or off for the next shots: filled while on.
    private func edgeButton(_ s: CGFloat) -> some View {
        Button { filmEdge.toggle() } label: {
            HStack(spacing: 6 * s) {
                Image(systemName: "film")
                Text(String(localized: "片边"))
            }
            .font(.system(size: 14 * s, weight: .medium))
            .lineLimit(1).fixedSize()
            .foregroundStyle(filmEdge ? Color.black : .white)
            .padding(.horizontal, 13 * s).frame(height: 36 * s)
            .background(filmEdge ? Color.white.opacity(0.92) : Color.black.opacity(0.45), in: Capsule())
            // Clear of the strip's holes, white as it is.
            .background { Capsule().fill(.black).padding(-5 * s).opacity(filmEdge ? 1 : 0) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: filmEdge) { _, _ in haptics }
        .accessibilityLabel(String(localized: "片边"))
        .accessibilityAddTraits(filmEdge ? .isSelected : [])
    }

    // MARK: bottom left

    private func cornerButtons(_ size: CGSize) -> some View {
        let s = size.width / 440
        return ZStack {
            lastShotButton.scaleEffect(s).dialSpot(52, -155, in: size)
            Button(action: flipCamera) { DialButtonFace(symbol: "arrow.triangle.2.circlepath", scale: s, turn: turn) }
                .buttonStyle(.plain)
                .disabled(camera.frontLens == nil || recordingSince != nil)
                .opacity(recordingSince != nil ? 0.35 : 1)
                .accessibilityLabel(String(localized: "切换前后摄像头"))
                .dialSpot(120, -155, in: size)
            Button(action: cycleFlash) {
                DialButtonFace(symbol: flash == "on" ? "bolt" : flash == "auto" ? "bolt.badge.automatic" : "bolt.slash", scale: s, turn: turn)
            }
            .buttonStyle(.plain)
            .disabled(!status.flash)
            .opacity(status.flash ? 1 : 0.35)
            .accessibilityLabel(String(localized: "闪光灯"))
            .accessibilityValue(flash == "on" ? String(localized: "开") : flash == "auto" ? String(localized: "自动") : String(localized: "关"))
            .dialSpot(52, -87, in: size)
            dialMenu(s).dialSpot(120, -87, in: size)
        }
    }

    private func dialMenu(_ s: CGFloat) -> some View {
        Menu {
            if !noFilm {
                Section(String(localized: "下一格 \(CameraBody.nextFrame)")) {
                    Toggle(String(localized: "取景显示胶片效果"), isOn: Binding(get: { filmLook }, set: { filmLook = $0; previewNoteTick += 1 }))
                    if !roll.hasPrefix("recipe:") {
                        Button {
                            guard let look = model.rollRecipe(roll, paper: rollPaper) else { return }
                            comboName = "\(model.shortFilmName(for: look.filmStock)) · \(model.shortFilmName(for: look.printStock))"
                            savingCombo = true
                        } label: { Label(String(localized: "把胶卷和这张相纸存为组合…"), systemImage: "star") }
                    }
                }
            }
            moreMenuItems
        } label: { DialButtonFace(symbol: "ellipsis", scale: s, turn: turn) }
            .accessibilityLabel(String(localized: "相机设置"))
    }

    // MARK: film and paper

    private func filmDial(_ s: CGFloat) -> some View {
        let rolls = model.dialRolls(loaded: roll)
        let look = model.rollRecipe(roll, paper: rollPaper)
        let papers: [DialStock]
        if let look {
            papers = model.catalog.isSlide(look.filmStock) ? [DialStock(id: "", name: String(localized: "幻灯片，不印相"))]
                // A saved combination keeps its paper.
                : roll.hasPrefix("recipe:") ? [model.dialStock(look.printStock)] : model.dialPapers(for: look.filmStock)
        } else {
            papers = [DialStock(id: "", name: String(localized: "不印相"))]
        }
        return FilmPaperDial(films: rolls, film: rolls.firstIndex { $0.id == roll } ?? 0,
                             papers: papers, paper: papers.firstIndex { $0.id == look?.printStock } ?? 0, scale: s,
                             open: Binding(get: { openDial == .film }, set: { openDial = $0 ? .film : nil }),
                             pickFilm: { passing($0, nil); roll = $0 },
                             pickPaper: { id in
                                 guard !id.isEmpty, !roll.hasPrefix("recipe:"), !roll.isEmpty else { return }
                                 passing(roll, id)
                                 // A recommended paper becomes this film's paper from now on; another, this visit only.
                                 if StockCatalog.recommendedPapers(for: roll).contains(id) {
                                     UserDefaults.standard.set(id, forKey: StockCatalog.filmPaperKey(roll))
                                 }
                                 paperPick = (roll, id)
                             },
                             passFilm: { passing($0, nil) },
                             passPaper: { if !$0.isEmpty, !roll.hasPrefix("recipe:") { passing(roll, $0) } },
                             all: { choosingRoll = true })
    }

    /// The film or paper a finger is passing on the open dial, in the live picture at once where its look is known already
    /// (`preloadLooks`); where the finger lets go is what is loaded.
    func passing(_ film: String, _ paper: String?) {
        let paper = paper ?? (film == roll ? rollPaper : nil), now = "\(film)|\(paper ?? "")"
        guard filmLook, !film.isEmpty, byHand.passed != now else { return }
        byHand.passed = now
        guard let cube = model.knownViewfinderLUT(roll: film, paper: paper) else { return }
        finder.setCube(cube, size: ViewModel.viewfinderLUTSize)
    }

    /// With the film dial open, the looks nearest the loaded one are made ready, outward from it.
    func preloadLooks() async {
        guard filmLook, openDial == .film else { return }
        let rolls = model.dialRolls(loaded: roll).map(\.id)
        let here = rolls.firstIndex(of: roll) ?? 0
        var next: [(String, String?)] = []
        if let look = model.rollRecipe(roll, paper: rollPaper), !roll.hasPrefix("recipe:"), !model.catalog.isSlide(look.filmStock) {
            let papers = model.dialPapers(for: look.filmStock).map(\.id), p = papers.firstIndex(of: look.printStock) ?? 0
            next += [p + 1, p - 1].filter(papers.indices.contains).map { (roll, papers[$0]) }
        }
        for step in 1...6 { next += [here + step, here - step].filter(rolls.indices.contains).map { (rolls[$0], nil) } }
        // The loaded film's own look first (its task starts beside this one), and no shot kept waiting for the engine.
        try? await Task.sleep(for: .milliseconds(300))
        if Task.isCancelled { return }
        while baking || pending > 0 {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
        }
        for (film, paper) in next where !film.isEmpty {
            while pending > 0, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            _ = await model.viewfinderLUT(roll: film, paper: paper)
        }
    }

    // MARK: the camera's settings

    private static let shutters: [Double] = [1, 0.8, 0.6, 0.5, 0.4, 0.3, 1 / 4, 1 / 5, 1 / 6, 1 / 8, 1 / 10, 1 / 13, 1 / 15, 1 / 20, 1 / 25, 1 / 30,
        1 / 40, 1 / 50, 1 / 60, 1 / 80, 1 / 100, 1 / 125, 1 / 160, 1 / 200, 1 / 250, 1 / 320, 1 / 400, 1 / 500, 1 / 640, 1 / 800, 1 / 1000,
        1 / 1250, 1 / 1600, 1 / 2000, 1 / 2500, 1 / 3200, 1 / 4000, 1 / 5000, 1 / 6400, 1 / 8000, 1 / 10000, 1 / 12500, 1 / 16000]
    private static let isos: [Double] = [25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000,
                                         2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800]

    /// A setting's marks: what each says, which is on, and what choosing one does.
    /// `follow`: the camera follows the finger between the marks too, by `pick`'s own value at each.
    private struct Marks { var labels: [String]; var index: Int; var pick: (Int) -> Void; var follow: ((Double) -> Void)?; var auto: (() -> Void)?; var isAuto: Bool }

    private static func nearest(_ v: Double, in all: [Double]) -> Int {
        all.indices.min { abs(log(all[$0] / max(v, 1e-9))) < abs(log(all[$1] / max(v, 1e-9))) } ?? 0
    }

    /// The value between two marks; `log`: even steps are even ratios (shutter, ISO).
    private static func between(_ all: [Double], _ at: Double, log: Bool = true) -> Double {
        guard all.count > 1 else { return all.first ?? 0 }
        let i = min(max(Int(at), 0), all.count - 2), t = at - Double(i)
        return log ? all[i] * pow(all[i + 1] / all[i], t) : all[i] + (all[i + 1] - all[i]) * t
    }

    private func marks(_ mode: DialMode) -> Marks {
        switch mode {
        case .white:
            let all = stride(from: 2500.0, through: 9000, by: 100).map { $0 }
            return Marks(labels: all.map { "\(Int($0))" }, index: Self.nearest(Double(status.temperature), in: all), pick: {
                byHand.touch(); status.temperature = Float(all[$0]); status.wbLocked = true; camera.setTemperature(Float(all[$0]))
            }, follow: { byHand.touch(); camera.setTemperature(Float(Self.between(all, $0, log: false))) },
            auto: { byHand.touch(); status.wbLocked = false; camera.setTemperature(nil) }, isAuto: !status.wbLocked)
        case .iso:
            let fit = Self.isos.filter { $0 >= Double(status.minISO) * 0.99 && $0 <= Double(status.maxISO) * 1.01 }
            let all = fit.isEmpty ? [Double(max(status.iso, 1))] : fit
            return Marks(labels: all.map { "\(Int($0))" }, index: Self.nearest(Double(status.iso), in: all), pick: {
                byHand.touch(); status.iso = Float(all[$0]); status.manual = true; camera.setManual(shutter: nil, iso: Float(all[$0]))
            }, follow: { byHand.touch(); camera.setManual(shutter: nil, iso: Float(Self.between(all, $0))) },
            auto: { byHand.touch(); status.manual = false; camera.setAutoExposure() }, isAuto: !status.manual)
        case .shutter:
            let fit = Self.shutters.filter { $0 >= status.minShutter * 0.99 && $0 <= status.maxShutter * 1.01 }
            let all = fit.isEmpty ? [max(status.shutter, 1e-4)] : fit
            return Marks(labels: all.map { $0 >= 0.3 ? String(format: $0 == 1 ? "%.0f″" : "%.1f″", $0) : "\(Int((1 / $0).rounded()))" },
                         index: Self.nearest(status.shutter, in: all), pick: {
                byHand.touch(); status.shutter = all[$0]; status.manual = true; camera.setManual(shutter: all[$0], iso: nil)
            }, follow: { byHand.touch(); camera.setManual(shutter: Self.between(all, $0), iso: nil) },
            auto: { byHand.touch(); status.manual = false; camera.setAutoExposure() }, isAuto: !status.manual)
        case .exposure:
            let low = Int((max(status.minBias, -3) * 3).rounded(.up)), high = Int((min(status.maxBias, 3) * 3).rounded(.down))
            let all = (min(low, 0)...max(high, 0)).map { Float($0) / 3 }
            let now = all.indices.min { abs(all[$0] - status.bias) < abs(all[$1] - status.bias) } ?? 0
            return Marks(labels: all.map(Self.evText), index: now, pick: { turnBias(all[$0]) },
                         follow: { at in byHand.touch(); let ev = Float(Self.between(all.map(Double.init), at, log: false)); camera.setBias(ev); finder.setBias(status.manual ? 0 : ev) },
                         auto: { turnBias(0) }, isAuto: abs(status.bias) < 0.05)
        case .format:
            let all = CaptureMode.available(sizes: status.sizes, proRAW: status.proRAW, bayer: status.bayer)
            return Marks(labels: all.map { $0.format == .raw ? "RAW" : ($0.format == .proRAW ? "Pro " : "HEIF ") + "\($0.megapixels)" },
                         index: all.firstIndex { $0.format == chosen && ($0.format == .raw || $0.megapixels == status.megapixels) } ?? 0,
                         pick: { format = all[$0].format.rawValue; sizeMP = all[$0].megapixels }, auto: nil, isAuto: false)
        }
    }

    private func cameraDial(_ s: CGFloat) -> some View {
        let marks = marks(dialMode)
        let modes = DialMode.allCases
        let values = DialRing(id: "value-\(dialMode.label)", inner: 133, outer: 206, count: marks.labels.count, index: marks.index, step: -17, rest: 45,
                              live: dialMode != .format, follow: marks.follow, name: dialMode.name, value: { marks.labels[$0] }, pick: marks.pick) { pen, i, angle, on in
            let away = abs(angle - 45), seen = min(1, max(0, (44 - away) / 8))
            guard seen > 0, marks.labels.indices.contains(i) else { return }
            pen.tick(206, angle, on: on, opacity: seen)
            if i > 0 { pen.tick(206, angle + 8.5, on: false, opacity: seen) }
            // "HEIF 48" is longer than the ring is wide.
            pen.word(marks.labels[i], dialMode == .format ? 184 : 179, angle, turn: angle, size: on ? 18 : 15, medium: on,
                     (on ? Color.labCream : .labDim).opacity(seen), anchor: .trailing, fit: dialMode == .format ? 47 : 44)
        }
        let kinds = DialRing(id: "mode", inner: 84, outer: 133, motion: .stands, count: modes.count, index: dialMode.rawValue, step: -16.5, rest: 78,
                             name: String(localized: "相机设置"), value: { modes[$0].name }, pick: { dialMode = modes[$0] }) { pen, i, angle, on in
            if on { pen.spot(109, angle, size: 17, .labCream) }
            pen.word(modes[i].label, 109, angle, size: 13, medium: on, on ? .labOnCream : .labCream)
        }
        return CornerDial(corner: .topLeading, rings: [values, kinds], hub: 84, scale: s, isOpen: openDial == .camera,
                          name: String(localized: "相机设置"), open: { openDial = .camera }) { pen in
            pen.arc(dialMode.name, 120, 45, font: .systemFont(ofSize: 15, weight: .medium), .labCream)
            for a in [25.0, 35, 45, 55, 65] {
                var line = Path()
                line.move(to: pen.point(62, a)); line.addLine(to: pen.point(a == 45 ? 76 : 72, a))
                pen.ctx.stroke(line, with: .color(Color.labCream.opacity(a == 45 ? 1 : 0.35)),
                               style: StrokeStyle(lineWidth: (a == 45 ? 3 : 1.5) * s, lineCap: .round))
            }
        }
        .disabled(recordingSince != nil && dialMode == .format)
        .overlay(alignment: .topLeading) {
            if openDial == .camera {
                Button { if let auto = marks.auto { auto() } else { choosingFormat = true } } label: {
                    let on = marks.auto != nil && marks.isAuto
                    Text(dialMode == .format ? String(localized: "说明") : dialMode == .exposure ? "0" : String(localized: "自动"))
                        .font(.system(size: 14 * s, weight: on ? .medium : .regular))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.labOnCream : Color.labCream)
                        .padding(.horizontal, 10 * s).frame(height: 30 * s).frame(minWidth: 44 * s)
                        .background(on ? Color.labCream : Color.labPanel, in: Capsule())
                        .frame(width: 74 * s, height: 72 * s)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(dialMode == .format ? String(localized: "拍摄格式") : marks.isAuto ? String(localized: "自动") : String(localized: "恢复自动"))
                .offset(x: 3 * s, y: 5 * s)
                .transition(.opacity)
            }
        }
    }

    // MARK: the focal length

    /// A focal length's place among the stops, 0 at the first: even doublings are even steps between two of them.
    private static func dialPlace(of mm: Double, in stops: [Int]) -> Double {
        guard stops.count > 1, mm > Double(stops[0]) else { return 0 }
        guard let next = stops.firstIndex(where: { Double($0) > mm }) else { return Double(stops.count - 1) }
        let a = Double(stops[next - 1])
        return Double(next - 1) + log(mm / a) / log(Double(stops[next]) / a)
    }

    private func focalDial(_ s: CGFloat) -> some View {
        let labels: [String], index: Int, place: Double?, live: String, unit: String, pick: (Int) -> Void, follow: (Double) -> Void
        if front {
            let all = status.frontZooms, top = all.last ?? 1
            labels = all.count > 1 ? all.map { String(format: "%.1f", $0 / top).replacingOccurrences(of: ".0", with: "") } : ["1"]
            index = all.firstIndex { abs(frontZoom - $0) < 0.01 } ?? max(labels.count - 1, 0)
            (live, unit) = (String(localized: "前置"), "")
            place = nil
            follow = { at in
                guard all.count > 1 else { return }
                let i = min(max(Int(at), 0), all.count - 2)
                camera.setZoom(all[i] * pow(all[i + 1] / all[i], at - Double(i)))
            }
            pick = { i in
                guard all.indices.contains(i) else { return }
                frontZoom = all[i]
                camera.rampZoom(all[i])
            }
        } else {
            let all = stops.isEmpty ? [24] : stops
            // The dial stands where the zoom is, between two stops too (a pinch, a finger on the dial).
            let at = Self.dialPlace(of: focal, in: all)
            labels = all.map { lensText(Double($0), selected: false) }
            index = Int(at.rounded())
            place = at
            follow = { at in
                guard all.count > 1 else { return }
                let i = min(max(Int(at), 0), all.count - 2), a = Double(all[i])
                dialZoom(a * pow(Double(all[i + 1]) / a, at - Double(i)))
            }
            (live, unit) = lensLabel == "mm" ? (zoomText(focal), "×") : ("\(Int(focal.rounded()))", "mm")
            pick = { glide(to: Double(all[$0])) }
        }
        let sign = lensLabel == "mm" && !front ? "" : "×"
        let ring = DialRing(id: front ? "front" : "focal", inner: 100, outer: 203, count: labels.count, index: index, step: 19, rest: 225, live: false,
                            place: place, follow: follow, name: String(localized: "焦段"), value: { labels[$0] }, pick: pick) { pen, i, angle, on in
            let seen = min(1, max(0, (50 - abs(angle - 225)) / 8))
            guard seen > 0, labels.indices.contains(i) else { return }
            pen.tick(203, angle, on: on, opacity: seen)
            if i > 0 { pen.tick(203, angle - 9.5, on: false, opacity: seen) }
            pen.word(labels[i] + (on ? sign : ""), 159, angle, turn: angle - 225, size: on ? 24 : 17, medium: on, (on ? Color.labCream : .labDim).opacity(seen))
        }
        return CornerDial(corner: .bottomTrailing, rings: [ring], hub: 118, scale: s, name: String(localized: "焦段"))
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 0) {
                    Text(live).font(.system(size: (front ? 17 : 28) * s, weight: .medium)).monospacedDigit().foregroundStyle(Color.labCream)
                    if !unit.isEmpty { Text(unit).font(.system(size: 14 * s)).foregroundStyle(Color.labDim) }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 84 * s, height: 60 * s)
                .offset(x: -9 * s, y: -22 * s)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}
