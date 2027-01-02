//  EditorView+Dials.swift — the phone's editing page, laid out as the filming page: film and paper at the top right, every
//  tool at the top left, the five edits used most at the bottom right, and the coral button saves. A tool picked from
//  the tools dial opens its own panel (`EditTool.panel`) over the page's foot. Wide windows keep the deck (`EditorDeck`).

import SwiftUI

/// The edits on the bottom right dial.
enum DialEdit: Int, CaseIterable {
    case light, warmth, contrast, colour, grain

    var name: String {
        switch self {
        case .light: String(localized: "光线")
        case .warmth: String(localized: "冷暖")
        case .contrast: String(localized: "对比度")
        case .colour: String(localized: "鲜艳")
        case .grain: String(localized: "颗粒")
        }
    }
    var symbol: String {
        switch self {
        case .light: "sun.max"
        case .warmth: "thermometer.medium"
        case .contrast: "circle.lefthalf.filled"
        case .colour: "drop"
        case .grain: "circle.grid.3x3"
        }
    }

    /// The ring's marks, and the one that changes nothing.
    var values: [Double] {
        switch self {
        case .light: (-9...9).map { Double($0) / 3 }
        case .warmth, .colour: stride(from: -100, through: 100, by: 5).map { $0 }
        case .contrast: stride(from: -50, through: 50, by: 5).map { $0 }
        case .grain: (0...20).map { Double($0) / 10 }
        }
    }
    var rest: Double { self == .grain ? 1 : 0 }

    func text(_ v: Double) -> String {
        switch self {
        case .light: abs(v) < 0.05 ? "0" : String(format: abs(v - v.rounded()) < 0.05 ? "%+.0f" : "%+.1f", v)
        case .grain: String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "")
        default: abs(v) < 0.5 ? "0" : String(format: "%+.0f", v)
        }
    }

    /// With no film the light is the finish's own exposure, and there is no grain.
    @MainActor func value(_ m: ViewModel) -> Double {
        switch self {
        case .light: m.editor.noFilm ? m.adjustments.exposure : m.params[FilmParam.exposureCompensation.key] ?? 0
        case .warmth: m.adjustments.temperature
        case .contrast: m.adjustments.contrast
        case .colour: m.adjustments.saturation
        case .grain: m.params[FilmParam.grainAmount.key] ?? 1
        }
    }

    @MainActor func set(_ v: Double, _ m: ViewModel) {
        var a = m.adjustments
        switch self {
        case .light:
            guard m.editor.noFilm else { return m.parameterChanged(FilmParam.exposureCompensation.key, v) }
            a.exposure = v
        case .warmth: a.temperature = v
        case .contrast: a.contrast = v
        case .colour: a.saturation = v
        case .grain: return m.parameterChanged(FilmParam.grainAmount.key, v)
        }
        m.setAdjustments(a)
    }

    @MainActor static func usable(_ m: ViewModel) -> [DialEdit] { m.editor.noFilm ? allCases.filter { $0 != .grain } : allCases }
}

extension EditorView {
    enum TopDial { case film, tools }

    // MARK: the page

    var dialPage: some View {
        GeometryReader { g in
            let size = g.size, s = size.width / 440
            ZStack(alignment: .topLeading) {
                AnyView(watchedPicture)
                    .padding(.top, immersive ? 0 : 150 * s)
                    .padding(.bottom, immersive ? 0 : openTool == nil ? 222 * s : Self.panelHeight + 8)
                if !immersive {
                    AnyView(dialControls(size)).disabled(model.exporting).transition(.opacity)
                }
            }
        }
        // To the screen's own corners; on the folded Duo beside its status strip, which would cover the tools dial.
        .ignoresSafeArea(.container, edges: LabLayout.cameraInStrip(width: windowSize.width, trailing: trailingInset) ? [.top, .bottom, .leading] : .all)
        .background(Color.labInk.ignoresSafeArea())
        .animation(.smooth(duration: 0.3), value: openTool)
        .sheet(isPresented: $showingExport) {
            ExportSheet(model: model).presentationDetents([.medium, .large]).labSheetBackground()
        }
        .sheet(isPresented: $showingInfo) { if let id = model.editingPhotoID { InfoSheet(model: model, id: id) } }
        .onChange(of: model.editor.noFilm) { _, off in
            if off, let tool = openTool, !EditTool.noFilmTools.contains(tool) { closeTool() }
            if off, dialEdit == .grain { dialEdit = .light }
        }
        .onChange(of: model.editingPhotoID) { closeTool() }
    }

    @ViewBuilder private func dialControls(_ size: CGSize) -> some View {
        let s = size.width / 440
        ZStack(alignment: .topLeading) {
            // The open tools dial needs the line's room.
            if openDial != .tools {
                EditorLine(model: model, film: openDial == .film, scale: s)
                    .dialSpot(openDial == .film ? 102 : 220, openDial == .film ? 192 : 112, in: size)
            }
            if let id = openTool, let tool = EditTool.all.first(where: { $0.id == id }) {
                AnyView(toolCard(tool)).frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom))
            } else {
                AnyView(editorButtons(size)).transition(.opacity)
                EditDial(model: model, edit: $dialEdit, scale: s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.opacity)
            }
            ToolsDial(model: model, scale: s, open: dialOpen(.tools), pick: openTool(_:)) { AnyView(editorMenu(s)) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .zIndex(openDial == .tools ? 2 : 1)
            EditorFilmDial(model: model, scale: s, open: dialOpen(.film), all: { browsingPapers = false })
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .zIndex(openDial == .film ? 2 : 1)
        }
    }

    private func dialOpen(_ dial: TopDial) -> Binding<Bool> {
        Binding(get: { openDial == dial }, set: { openDial = $0 ? dial : nil })
    }

    private func editorButtons(_ size: CGSize) -> some View {
        let s = size.width / 440
        return ZStack {
            Button { model.closeEditor() } label: { DialBackFace(scale: s) }
                .accessibilityLabel(String(localized: "返回照片墙"))
                .dialSpot(52, -155, in: size)
            Button(action: startCrop) { DialButtonFace(symbol: "crop", scale: s) }
                .accessibilityLabel(String(localized: "裁剪"))
                .dialSpot(120, -155, in: size)
            DialUndo(model: model, back: true, scale: s).dialSpot(52, -87, in: size)
            DialUndo(model: model, back: false, scale: s).dialSpot(120, -87, in: size)
            Button { showingExport = true } label: { CoralFace(symbol: "square.and.arrow.down", scale: s) }
                .disabled(model.editor.pictureSize == nil)
                .opacity(model.editor.pictureSize == nil ? 0.4 : 1)
                .accessibilityLabel(String(localized: "导出"))
                .dialSpot(204, -121, in: size)
        }
        .buttonStyle(.plain)
    }

    private func editorMenu(_ s: CGFloat) -> some View {
        Menu {
            if let id = model.editingPhotoID {
                let favorite = model.library.first { $0.id == id }?.favorite == true
                Section {
                    Button { model.toggleFavorite(id) } label: {
                        Label(favorite ? String(localized: "取消收藏") : String(localized: "加入收藏"), systemImage: favorite ? "heart.slash" : "heart")
                    }
                    Button { showingInfo = true } label: { Label(String(localized: "信息"), systemImage: "info.circle") }
                    Button { showingHistory = true } label: { Label(String(localized: "编辑历史"), systemImage: "clock.arrow.circlepath") }
                }
                Section(String(localized: "配方")) {
                    Button { model.copyRecipe(from: id) } label: { Label(String(localized: "复制这张照片的配方"), systemImage: "doc.on.doc") }
                    if let copied = model.clipboardRecipe, model.recipeSourcePhotoID != id {
                        Button { model.pasteRecipeInEditor(copied) } label: {
                            Label(String(localized: "粘贴配方 · \(model.filmName(for: copied.filmID))"), systemImage: "doc.on.clipboard")
                        }
                    }
                    if !model.savedRecipes.isEmpty {
                        Menu {
                            ForEach(model.savedRecipes) { saved in Button(saved.name) { model.applySavedRecipe(saved) } }
                        } label: { Label(String(localized: "套用配方"), systemImage: "wand.and.stars") }
                    }
                    Button { recipeName = model.currentLookName; savingRecipe = true } label: {
                        Label(String(localized: "存为配方…"), systemImage: "plus.square.on.square")
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { showHistogram }, set: { showHistogram = $0; model.refreshHistogram() })) {
                        Label(String(localized: "直方图"), systemImage: "chart.bar.xaxis")
                    }
                    Button { Task { await model.shareOriginal(id) } } label: { Label(String(localized: "导出原片"), systemImage: "doc.badge.arrow.up") }
                    Button { showingDiagnostics = true } label: { Label(String(localized: "诊断信息"), systemImage: "stethoscope") }
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18 * s)).foregroundStyle(Color.labCream)
                .frame(width: 60 * s, height: 60 * s).contentShape(Circle())
        }
        .accessibilityLabel(String(localized: "更多"))
    }

    // MARK: one tool

    /// Room for the tallest panel (the stocks' two rows) under its title, over the home indicator.
    static let panelHeight: CGFloat = 308

    private func openTool(_ tool: EditTool) {
        openDial = nil
        if tool.id == "crop" { return startCrop() }
        stage = tool.stage
        chosenTool[tool.stage] = tool.id
        openTool = tool.id
    }

    func closeTool() {
        guard openTool != nil else { return }
        openTool = nil
        chosenTool = [:]
        model.pickingNeutral = false
    }

    private func toolCard(_ tool: EditTool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(tool.title).font(DialType.title(24)).foregroundStyle(Color.labCream).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let reset = tool.reset { ToolReset(model: model, tool: tool, reset: reset) }
                Button(action: closeTool) {
                    Text(String(localized: "完成")).font(.system(.subheadline, weight: .medium))
                        .foregroundStyle(Color.labOnCream)
                        .padding(.horizontal, 16).frame(height: 34)
                        .background(Color.labCream, in: Capsule())
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 20).padding(.trailing, 14).padding(.top, 10)
            tool.panel(model, EditContext(openCrop: startCrop, browseStocks: { browsingPapers = $0 }))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .id(tool.id)
            Color.clear.frame(height: 30)
        }
        .frame(height: Self.panelHeight)
        .frame(maxWidth: .infinity)
        .background(Color.labPanel, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
    }
}

// MARK: - pieces, each redrawn by what it reads

private struct ToolReset: View {
    var model: ViewModel
    let tool: EditTool
    let reset: @MainActor (ViewModel) -> Void
    var body: some View {
        let moved = tool.modified(model)
        Button { reset(model) } label: {
            Text(String(localized: "重置")).font(.system(.subheadline))
                .foregroundStyle(moved ? Color.labCream : Color.labDim.opacity(0.5))
                .padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!moved)
        .accessibilityLabel(String(localized: "重置\(tool.title)"))
    }
}

private struct DialUndo: View {
    var model: ViewModel
    let back: Bool
    let scale: CGFloat
    var body: some View {
        let on = (back ? model.canUndo : model.canRedo) && !model.exporting
        Button { if back { model.undo() } else { model.redo() } } label: {
            DialButtonFace(symbol: back ? "arrow.uturn.backward" : "arrow.uturn.forward", scale: scale)
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .accessibilityLabel(back ? String(localized: "撤销") : String(localized: "重做"))
    }
}

/// The line between the top dials: the first edits' values, or what the film being chosen is good for.
private struct EditorLine: View {
    var model: ViewModel
    let film: Bool
    let scale: CGFloat
    var body: some View {
        Group {
            if film {
                Text(FilmWords.narrow(model.editor.noFilm ? "" : model.filmStock, model.catalog.stock(model.filmStock)))
                    .lineLimit(3).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                    // Over the picture, between the open dial and the closed one.
                    .frame(width: 164 * scale, height: 50 * scale)
                    .padding(.horizontal, 10 * scale).padding(.vertical, 5 * scale)
                    .background(Color.labInk.opacity(0.92), in: RoundedRectangle(cornerRadius: 14 * scale, style: .continuous))
            } else {
                HStack(spacing: 12 * scale) {
                    ForEach(shown, id: \.self) { edit in
                        let v = edit.value(model)
                        Text(edit.name + " " + edit.text(v)).fontWeight(abs(v - edit.rest) > 0.01 ? .medium : .regular)
                    }
                }
                .lineLimit(1).fixedSize()
            }
        }
        .monospacedDigit()
        .font(.system(size: (film ? 14 : 15) * scale))
        .foregroundStyle(Color.labCream)
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .combine)
    }

    /// What has been changed, three at most (there is no room between the dials for more), else the first ones.
    private var shown: [DialEdit] {
        let all = DialEdit.usable(model), moved = all.filter { abs($0.value(model) - $0.rest) > 0.01 }
        let few = (moved + all.filter { !moved.contains($0) }).prefix(3)
        return all.filter(few.contains)
    }
}

private struct EditorFilmDial: View {
    var model: ViewModel
    let scale: CGFloat
    @Binding var open: Bool
    let all: () -> Void

    var body: some View {
        let noFilm = model.editor.noFilm, film = model.filmStock, paper = model.printStock
        var films = [DialStock(id: "", name: String(localized: "无胶片"))] + model.filmsFavouritesFirst.map { model.dialStock($0.id) }
        // The dial has the camera's films, 全部 every one; a film picked there stands last on it.
        let _ = films.contains { $0.id == film } ? () : films.append(model.dialStock(film))
        let papers = noFilm ? [DialStock(id: "", name: String(localized: "不印相"))]
            : model.catalog.isSlide(film) ? [DialStock(id: "", name: String(localized: "幻灯片，不印相"))] : model.dialPapers(for: film)
        FilmPaperDial(films: films, film: noFilm ? 0 : films.firstIndex { $0.id == film } ?? 0,
                      papers: papers, paper: papers.firstIndex { $0.id == paper } ?? 0, scale: scale, grow: 1.2, open: $open,
                      pickFilm: { $0.isEmpty ? model.chooseNoFilm() : model.filmChanged($0) },
                      pickPaper: { if !$0.isEmpty { model.paperChanged($0) } }, all: all)
    }
}

private struct EditDial: View {
    var model: ViewModel
    @Binding var edit: DialEdit
    let scale: CGFloat

    var body: some View {
        let edits = DialEdit.usable(model)
        let now = edit.value(model), values = edit.values
        let index = values.indices.min { abs(values[$0] - now) < abs(values[$1] - now) } ?? 0
        let moved = abs(now - edit.rest) > 0.01
        CornerDial(corner: .bottomTrailing, rings: [
            DialRing(id: "value-\(edit.rawValue)", inner: 148, outer: 212, count: values.count, index: index, step: 18, rest: 225,
                     name: edit.name, value: { edit.text(values[$0]) }, pick: { edit.set(values[$0], model) }) { pen, i, angle, on in
                let seen = min(1, max(0, (48 - abs(angle - 225)) / 8))
                guard seen > 0, values.indices.contains(i) else { return }
                pen.tick(212, angle, on: on, opacity: seen)
                if i > 0 { pen.tick(212, angle - 9, on: false, opacity: seen) }
                pen.word(edit.text(values[i]), 174, angle, turn: angle - 225, size: on ? 20 : 14, medium: on, (on ? Color.labCream : .labDim).opacity(seen))
            },
            DialRing(id: "edit", inner: 88, outer: 148, motion: .stands, count: edits.count, index: edits.firstIndex(of: edit) ?? 0, step: 17, rest: 191,
                     name: String(localized: "常用调整"), value: { edits[$0].name }, pick: { edit = edits[$0] }) { pen, i, angle, on in
                guard edits.indices.contains(i) else { return }
                if on { pen.spot(118, angle, size: 18, .labCream) }
                pen.symbol(edits[i].symbol, 118, angle, size: 16, on ? .labOnCream : .labCream)
            },
        ], hub: 88, scale: scale, name: String(localized: "常用调整"))
        .overlay(alignment: .bottomTrailing) {
            // The edit by name, with its value; a tap takes it back to rest.
            Button { edit.set(edit.rest, model) } label: {
                VStack(spacing: 2 * scale) {
                    Text(edit.name).font(.system(size: 16 * scale, weight: .medium)).foregroundStyle(Color.labCream)
                    HStack(spacing: 3) {
                        if moved { Image(systemName: "arrow.counterclockwise").font(.system(size: 10 * scale)) }
                        Text(edit.text(now)).font(.system(size: 14 * scale)).monospacedDigit()
                    }
                    .foregroundStyle(Color.labDim)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 70 * scale, height: 62 * scale)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(moved)        // not `disabled`: that greys the name
            .accessibilityLabel(String(localized: "重置\(edit.name)"))
            .offset(x: -4 * scale, y: -8 * scale)
        }
    }
}

private struct ToolsDial: View {
    var model: ViewModel
    let scale: CGFloat
    @Binding var open: Bool
    let pick: (EditTool) -> Void
    let menu: () -> AnyView
    @State private var stage: EditStage = .finish
    @State private var at: [EditStage: Int] = [:]

    var body: some View {
        let noFilm = model.editor.noFilm
        let stages = EditStage.allCases.filter { !EditTool.tools(in: $0, noFilm: noFilm).isEmpty }
        let now = stages.contains(stage) ? stage : .finish
        let tools = EditTool.tools(in: now, noFilm: noFilm)
        // The dots are read only while they show: a slider's tick redraws the dial otherwise.
        let changed = open ? Set(EditTool.all.filter { $0.modified(model) }.map(\.id)) : []
        CornerDial(corner: .topLeading, rings: [
            DialRing(id: "tool-\(now.rawValue)", inner: 222, outer: 364, count: tools.count, index: min(at[now] ?? min(2, tools.count - 1), tools.count - 1),
                     step: -15, rest: 45, name: tr(now.rawValue), value: { tools[$0].title }, pick: { at[now] = $0 },
                     tap: { at[now] = $0; pick(tools[$0]) }) { pen, i, angle, on in
                let seen = min(1, max(0, (40 - abs(angle - 45)) / 6))
                guard seen > 0, tools.indices.contains(i) else { return }
                pen.word(tools[i].title, 346, angle, turn: angle, size: on ? 19 : 17, medium: on, (on ? Color.labCream : .labDim).opacity(seen), anchor: .trailing, fit: 116)
                if changed.contains(tools[i].id) { pen.spot(355, angle, size: 3, Color.labRed.opacity(seen)) }
            },
            // The last group ends short of the Dynamic Island.
            DialRing(id: "stage", inner: 120, outer: 222, motion: .stands, count: stages.count, index: stages.firstIndex(of: now) ?? 0,
                     step: -12.4, rest: 85.5, name: String(localized: "全部工具"), value: { tr(stages[$0].rawValue) }, pick: { stage = stages[$0] }) { pen, i, angle, on in
                guard stages.indices.contains(i) else { return }
                let title = tr(stages[i].rawValue)
                if on {
                    let words = pen.ctx.resolve(Text(title).font(.system(size: 16, weight: .medium)))
                    let w = words.measure(in: CGSize(width: 200, height: 50)).width
                    pen.at(207, angle, turn: angle) { $0.fill(Path(roundedRect: CGRect(x: -min(w, 78) - 9, y: -15, width: min(w, 78) + 18, height: 30), cornerRadius: 15), with: .color(.labCream)) }
                }
                pen.word(title, 207, angle, turn: angle, size: 16, medium: on, on ? .labOnCream : .labCream, anchor: .trailing, fit: 78)
            },
        ], hub: 120, scale: scale, isOpen: open, name: String(localized: "全部工具"), open: { open = true }) { pen in
            pen.arc(String(localized: "全部工具"), 120, 45, font: .systemFont(ofSize: 15, weight: .medium), .labCream)
            pen.symbol("slider.horizontal.3", 62, 45, size: 22)
        }
        .overlay(alignment: .topLeading) {
            if open { menu().offset(x: 20 * scale, y: 24 * scale).transition(.opacity) }
        }
    }
}
