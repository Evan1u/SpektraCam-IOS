//  EditorPicture.swift — the editor's picture: canvas with its overlays (eyedropper, watermarks, 局部 handles,
//  histogram, film card), the zoom / pan / hold-for-original gestures and the empty state. Split out of ContentView.swift (2026-12-03).

import SwiftUI
import PhotosUI
import MetalKit
import UIKit
import UniformTypeIdentifiers

extension EditorView {
    // MARK: - the picture

    var picture: some View {
        ZStack {
            if model.editor.pictureSize != nil {
                GeometryReader { proxy in
                    // Its own view: only it reads the texture, so a render redraws the canvas, not this page.
                    CanvasLayer(model: model, zoom: zoom, pan: pan)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .overlay {
                            // 白平衡's eyedropper: the tap's place on the picture, zoomed in or not.
                            if model.pickingNeutral, let t = model.editor.pictureSize {
                                Color.white.opacity(0.001)
                                    .contentShape(Rectangle())
                                    .onTapGesture(coordinateSpace: .local) { p in
                                        model.pickNeutral(at: PictureFit(picture: t, view: proxy.size, zoom: zoom, pan: pan).point(p))
                                    }
                                    .overlay(alignment: .top) {
                                        Label(String(localized: "点一块应该是灰色或白色的地方"), systemImage: "eyedropper")
                                            .font(.footnote.weight(.semibold))
                                            .padding(.horizontal, 12).frame(height: 32)
                                            .labGlassNote(in: Capsule())
                                            .padding(.top, 10)
                                            .allowsHitTesting(false)
                                    }
                            }
                        }
                        .overlay {
                            if model.pickingRepair, let t = model.editor.pictureSize {
                                RepairOverlay(model: model, fit: PictureFit(picture: t, view: proxy.size, zoom: zoom, pan: pan))
                            }
                        }
                        .overlay {
                            if let marks = model.editor.watermarks, !model.showingOriginal, let t = model.editor.pictureSize {
                                // 底片 marks are in the developed picture itself; drawn here only while being moved.
                                WatermarkOverlay(placements: editingMarks || model.editor.noFilm ? marks : marks.filter { !$0.onFilm },
                                                 shelf: model.watermarkShelf,
                                                 fit: PictureFit(picture: t, view: proxy.size, zoom: zoom, pan: pan),
                                                 edit: editingMarks ? { p in
                                                     model.edit { r in
                                                         var list = r.watermarks ?? []
                                                         if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p }
                                                         r.watermarks = list
                                                     }
                                                 } : nil)
                            }
                        }
                        .overlay {
                            if editingLocal, !model.showingOriginal, let t = model.editor.pictureSize {
                                LocalOverlay(model: model, fit: PictureFit(picture: t, view: proxy.size, zoom: zoom, pan: pan))
                            }
                        }
                        .modifier(touches(in: proxy.size))
                        // Another room for the picture (immersive, a turned window): the fingers go on from what it shows.
                        .onChange(of: proxy.size) { _, size in
                            pan = held(pan, zoom: zoom, in: size)
                            fingers = PictureFingers(zoom: zoom, pan: pan)
                        }
                }
            } else if model.editor.turning {
                ProgressView().tint(Color.labCream)      // on its way to the next photo
            } else {
                emptyState
            }

            // Under the histogram when it is on; the 原图 button and undo / redo have the bottom.
            VStack {
                DetailNote(model: model)
                    .padding(.top, showHistogram && model.histogram != nil ? 86 : 10)
                Spacer()
            }
            .allowsHitTesting(false)

            // ⋯ › 直方图: over the picture's top-left corner, out of the way of the 原图 button.
            if showHistogram, let h = model.histogram, !immersive {
                VStack {
                    HStack {
                        HistogramPlot(channels: h)
                            .frame(width: 132, height: 62)
                            .padding(12)
                            .allowsHitTesting(false)
                        Spacer()
                    }
                    Spacer()
                }
                .transition(.opacity)
            }

            // The dials' page has the film on its dial, and a hold on the picture for the original.
            if model.editor.pictureSize != nil, !dialled {
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        // The film / paper card; 无胶片 has neither (the top capsule says so).
                        if !model.editor.noFilm {
                        FilmCardText(model: model)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .labGlassNote(in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .allowsHitTesting(false)
                        }
                        Spacer()
                        if !immersive {
                            // Hold to see the imported photograph (also: long-press the picture).
                            Label(String(localized: "原图"), systemImage: model.showingOriginal ? "eye.fill" : "eye")
                                .font(.system(.caption2, weight: .semibold))
                                .foregroundStyle(model.showingOriginal ? Color.labOnCream : Color.labCream)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(model.showingOriginal ? Color.labCream : Color.labInk.opacity(0.72), in: Capsule())
                                .labGlassInteractive(!model.showingOriginal, in: Capsule())
                                .fixedSize()
                                .contentShape(Capsule())
                                .onLongPressGesture(minimumDuration: .infinity, maximumDistance: .infinity,
                                                    perform: {}, onPressingChanged: { model.setShowingOriginal($0) })
                                .accessibilityLabel(String(localized: "按住看原图"))
                                .accessibilityAddTraits(model.showingOriginal ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction { model.setShowingOriginal(!model.showingOriginal) }      // VoiceOver cannot hold
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
                .transition(.opacity)
            }

            BusyBadge(model: model, reading: openingCrop)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.labInk)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.editor.room = $0 }
        .onDisappear { model.editor.room = nil }
    }

    /// The picture's own touches. A watermark being placed takes every finger; 局部's handles one, 修复 one and the taps, the
    /// eyedropper the taps.
    private func touches(in area: CGSize) -> PictureGestures {
        PictureGestures(moves: !editingMarks, taps: !handlesOnPicture && !model.pickingNeutral && !model.pickingRepair,
                        holds: !handlesOnPicture && !model.pickingRepair,
                        drag: { dragged($0, in: area) }, pinch: { pinched($0, at: $1, in: area) },
                        tap: tapped,
                        twoTaps: { if zoom > 1 { withAnimation(.easeOut(duration: 0.2)) { showWhole() } } else { tapped() } },
                        hold: { model.setShowingOriginal($0) })
    }

    /// Full screen and back; with the keyboard up, only the keyboard away.
    private func tapped() {
        // `endEditing` also answers yes with nothing being typed, so its answer does not tell.
        if let page = ShareController.top?.view, Self.typing(in: page) { page.endEditing(true); return }
        if openDial != nil { openDial = nil; return }
        withAnimation(.snappy(duration: 0.24)) { immersive.toggle() }
    }

    private static func typing(in view: UIView) -> Bool {
        view.isFirstResponder && view is UITextInput || view.subviews.contains(where: typing)
    }

    /// The whole picture, unzoomed.
    func showWhole() {
        zoom = 1
        pan = .zero
        fingers = PictureFingers()
    }

    /// One finger moves the zoomed picture, or two, which may spread at the same time.
    func dragged(_ pan: UIPanGestureRecognizer, in area: CGSize) {
        // From the screen's left edge: back, as everywhere on the phone. First out of an open tool, then to the photos.
        if dialled, !handlesOnPicture, !model.pickingRepair, !model.exporting {
            let by = pan.translation(in: nil)
            // Settled as it begins: a second finger moves the place between them, not what the first one started.
            if pan.state == .began { edgeDrag = pan.numberOfTouches == 1 && pan.location(in: nil).x - by.x < 36 }
            if edgeDrag {
                if pan.state == .ended, by.x > 60 || pan.velocity(in: nil).x > 500, by.x > abs(by.y) {
                    if openTool != nil { closeTool() } else { model.closeEditor() }
                }
                return
            }
        }
        switch pan.state {
        case .began, .changed:
            guard !model.showingOriginal else { return }
            let by = pan.translation(in: pan.view)
            fingers.drag(CGSize(width: by.x, height: by.y))
            follow(in: area)
        case .ended, .cancelled:
            fingers.end(pinch: false, zoom: zoom, pan: self.pan)
            // The whole picture swiped aside: the wall's next photo, or the one before.
            let by = pan.translation(in: pan.view)
            if pan.state == .ended, dialled, zoom == 1, !handlesOnPicture, !model.pickingRepair, abs(by.x) > 60, abs(by.x) > 1.5 * abs(by.y) {
                model.turnPhoto(by: by.x < 0 ? 1 : -1)
            }
        default: break
        }
    }

    /// `at`: the place between the fingers, on the picture's view.
    func pinched(_ pinch: UIPinchGestureRecognizer, at: CGPoint, in area: CGSize) {
        switch pinch.state {
        case .began:
            let whole = PictureFit(picture: model.editor.pictureSize ?? area, view: area)
            most = model.mostZoom(fitted: whole.rect.width * displayScale)
            fingers.beginPinch(at: CGSize(width: at.x - area.width / 2, height: at.y - area.height / 2))
        case .changed:
            fingers.pinch(pinch.scale)
            follow(in: area)
        case .ended, .cancelled:
            fingers.end(pinch: true, zoom: zoom, pan: pan)
        default: break
        }
    }

    /// The picture where the fingers have it, its edges never inside the view's.
    private func follow(in area: CGSize) {
        let to = fingers.moved(most: most)
        zoom = to.zoom
        pan = held(to.pan, zoom: zoom, in: area)
    }

    private func held(_ pan: CGSize, zoom: CGFloat, in area: CGSize) -> CGSize {
        PictureFit(picture: model.editor.pictureSize ?? area, view: area, zoom: zoom, pan: pan).held
    }

    var emptyState: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Color.labRed.opacity(0.14)).frame(width: 92, height: 92)
                Circle().stroke(Color.labRed.opacity(0.35), lineWidth: 1).frame(width: 92, height: 92)
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(.largeTitle, weight: .light))
                    .foregroundStyle(Color.labRed)
            }
            VStack(spacing: 7) {
                Text(String(localized: "这张照片没有显示出来"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.labCream)
                Text(String(localized: "回到照片墙重新打开，或查看诊断信息。"))
                    .font(.footnote)
                    .foregroundStyle(Color.labDim)
                    .multilineTextAlignment(.center)
            }
            Button {
                model.closeEditor()
            } label: {
                Label(String(localized: "返回照片墙"), systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 22)
                    .frame(minHeight: 46)
                    .background(Color.labRed, in: Capsule())
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RadialGradient(colors: [Color.labRed.opacity(0.09), Color.clear],
                           center: .center, startRadius: 10, endRadius: 240)
        )
    }
}
