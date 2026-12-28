//  LightTableSlideShow.swift — 幻灯: the films on the light table one at a time, full screen on black, like a
//  slide projector (after the other project's 全屏幻灯; our own code). Swipe or tap the sides to change slide,
//  the middle to show or hide the controls; 自动 advances every 5 s; 随机 shuffles. Each slide is its large develop
//  (`ViewModel.largeDevelop`), the thumbnail standing in until it lands, and the next one is made ahead. A change of slide is a carrier's: the old one out, a beat of dark, the new
//  one in with a little settle, a click.

import AudioToolbox
import SwiftUI

struct LightTableSlideShow: View {
    var model: ViewModel
    let ids: [UUID]
    @Environment(\.dismiss) private var dismiss
    @State private var order: [UUID] = []
    @State private var index = 0
    @State private var images: [UUID: UIImage] = [:]
    @State private var chrome = true
    @State private var auto = false
    @State private var shuffled = false
    @State private var dark = false
    @State private var offset: CGFloat = 0
    @State private var settle: CGFloat = 1
    @State private var drag: CGFloat = 0
    /// Looking closer: pinch or double-tap; while zoomed a drag pans instead of changing slide.
    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var panBase: CGSize = .zero

    private var current: UUID? { order.indices.contains(index) ? order[index] : nil }
    private var picture: UIImage? { current.flatMap { id in images[id] ?? model.library.first { $0.id == id }?.picture } }

    /// Only as far as the picture's edges reach the screen's.
    private func held(_ p: CGSize, in size: CGSize) -> CGSize {
        PictureFit(picture: picture?.size ?? .zero, view: size, zoom: zoom, pan: p).held
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                if let id = current, let image = picture {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(settle * zoom)
                        .offset(x: offset + drag + pan.width, y: pan.height)
                        .padding(.vertical, 8)
                        .id(id)
                        .accessibilityLabel(model.library.first { $0.id == id }?.name ?? "")
                        .accessibilityAdjustableAction { advance($0 == .decrement ? -1 : 1, width: geo.size.width) }
                }
                Color.black.opacity(dark ? 1 : 0).ignoresSafeArea().allowsHitTesting(false)
                if chrome { controls }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20)
                .onChanged { v in
                    if zoom > 1.01 {
                        pan = held(CGSize(width: panBase.width + v.translation.width,
                                          height: panBase.height + v.translation.height), in: geo.size)
                    } else {
                        drag = v.translation.width * 0.6
                    }
                }
                .onEnded { v in
                    if zoom > 1.01 { panBase = pan; return }
                    let dx = v.translation.width
                    withAnimation(.easeOut(duration: 0.12)) { drag = 0 }
                    if dx < -60 { advance(1, width: geo.size.width) } else if dx > 60 { advance(-1, width: geo.size.width) }
                })
            .simultaneousGesture(MagnifyGesture()
                .onChanged { v in
                    zoom = min(max(zoomBase * v.magnification, 1), 6)
                    pan = held(pan, in: geo.size)
                }
                .onEnded { _ in
                    zoomBase = zoom
                    panBase = pan
                    if zoom <= 1.01 { withAnimation(.snappy) { resetZoom() } }
                })
            .onTapGesture(count: 2) {
                withAnimation(.snappy) {
                    if zoom > 1.01 { resetZoom() } else { zoom = 2.5; zoomBase = 2.5 }
                }
            }
            .onTapGesture { p in
                if zoom > 1.01 { return }
                if p.x < geo.size.width * 0.25 { advance(-1, width: geo.size.width) }
                else if p.x > geo.size.width * 0.75 { advance(1, width: geo.size.width) }
                else { withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() } }
            }
            // Five seconds from the slide's own coming in, a swipe's too.
            .task(id: auto ? index : -1) {
                guard auto else { return }
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { advance(1, width: geo.size.width) }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear { order = ids }
        .task(id: current) { await develop() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: auto) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(.subheadline, weight: .semibold)).frame(width: 40, height: 40)
                        .labGlassInteractive(in: Circle())
                        .background(Color.labInk.opacity(0.72), in: Circle())      // over a slide as bright as a sky
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "关闭"))
                Spacer()
                Text(order.isEmpty ? "" : "\(index + 1) / \(order.count)")
                    .font(.footnote.monospacedDigit())
                    .padding(.horizontal, 12).frame(height: 28).labGlassNote(in: Capsule())
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            Spacer()
            HStack(spacing: 12) {
                Button { shuffle() } label: {
                    Label(String(localized: "随机"), systemImage: "shuffle").padding(.horizontal, 14).frame(height: 40)
                        .background(shuffled ? Color.labRed.opacity(0.4) : .clear, in: Capsule())
                        .labGlassInteractive(in: Capsule())
                        .background(Color.labInk.opacity(0.72), in: Capsule())
                }
                .accessibilityAddTraits(shuffled ? .isSelected : [])
                Button { auto.toggle() } label: {
                    Label(auto ? String(localized: "暂停") : String(localized: "自动"), systemImage: auto ? "pause.fill" : "play.fill").padding(.horizontal, 14).frame(height: 40)
                        .background(auto ? Color.labRed.opacity(0.4) : .clear, in: Capsule())
                        .labGlassInteractive(in: Capsule())
                        .background(Color.labInk.opacity(0.72), in: Capsule())
                }
            }
            .font(.system(.footnote, weight: .semibold))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.labCream)
        .padding(16)
    }

    private func resetZoom() {
        zoom = 1; zoomBase = 1; pan = .zero; panBase = .zero
    }

    private func shuffle() {
        shuffled.toggle()
        let keep = current
        order = shuffled ? ids.shuffled() : ids
        index = keep.flatMap { order.firstIndex(of: $0) } ?? 0
    }

    /// The carrier: the old slide out, a beat of dark, the new one in and settling.
    private func advance(_ step: Int, width: CGFloat) {
        guard order.count > 1 else { return }
        AudioServicesPlaySystemSound(1104)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.6)
        withAnimation(.easeIn(duration: 0.14)) { offset = -CGFloat(step) * width; dark = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            index = (index + step + order.count) % order.count      // counted here: two quick swipes are two slides
            resetZoom()
            offset = CGFloat(step) * width * 0.35
            settle = 1.02
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) { offset = 0; settle = 1 }
            withAnimation(.easeOut(duration: 0.18)) { dark = false }
        }
    }

    /// This slide's large develop, then the next one's ahead; at most three kept.
    private func develop() async {
        guard let id = current else { return }
        await load(id)
        guard !Task.isCancelled, order.count > 1 else { return }
        let ahead = order[(index + 1) % order.count]
        await load(ahead)
        guard !Task.isCancelled else { return }      // another slide by now: this one's neighbours are not its own
        let keep = Set([id, ahead, order[(index - 1 + order.count) % order.count]])
        for k in images.keys where !keep.contains(k) { images[k] = nil }
    }

    private func load(_ id: UUID) async {
        guard images[id] == nil, let image = await model.largeDevelop(for: id) else { return }
        images[id] = await image.byPreparingForDisplay() ?? image      // decoded here, not in the slide's first frame
    }
}
