//  LabTheme.swift — the darkroom palette (`Color.lab*`), Liquid Glass helpers with their material fallback, and
//  the graphite backdrop with its grain. Split out of ContentView.swift (2026-12-03).

import SwiftUI
import PhotosUI
import MetalKit
import UIKit
import UniformTypeIdentifiers

extension Color {
    /// A colour for each theme. Pages that stay dark whatever the theme (the light table, cropping, the picture's own
    /// notes) set `colorScheme` to dark and get the second one.
    static func lab(_ light: UInt32, _ dark: UInt32) -> Color {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        let (l, d) = (ui(light), ui(dark))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
    }

    /// The pages' ground ("ink" from the old, dark-only palette): cream paper, or warm charcoal.
    static let labInk = lab(0xfaf9f5, 0x262624)
    /// A surface on the ground: cards, round buttons, a dial's outer ring.
    static let labPanel = lab(0xefe9de, 0x30302e)
    /// A surface on a surface: a dial's inner ring.
    static let labPanelStrong = lab(0xe8e0d2, 0x3d3d3a)
    static let labHairline = lab(0xe6dfd8, 0x3d3d3a)
    /// Words and icons ("cream" from the old palette): near-black on paper, paper on charcoal.
    static let labCream = lab(0x141413, 0xfaf9f5)
    /// Words on a surface filled with `labCream`.
    static let labOnCream = lab(0xfaf9f5, 0x141413)
    /// Second-rank words.
    static let labDim = lab(0x6c6a64, 0xa3a199)
    /// The accent: coral. Named `labRed` from the old palette (every screen uses it).
    static let labRed = lab(0xcc785c, 0xcc785c)
    /// Words that say something failed.
    static let labAlarm = lab(0xa63d24, 0xff9980)
    /// A faint surface of the words' own colour, where a dark page would lay a little white.
    static func labTint(_ opacity: Double) -> Color { labCream.opacity(opacity) }
}

/// Light by default (Evan, 2027-01-01); dark or the phone's own in Settings › General.
struct LabScheme: ViewModifier {
    static let key = "SpektraLab.appearance"
    @AppStorage(LabScheme.key) private var appearance = "light"
    func body(content: Content) -> some View {
        content.preferredColorScheme(appearance == "dark" ? .dark : appearance == "system" ? nil : .light)
    }
}

extension View {
    func labScheme() -> some View { modifier(LabScheme()) }
}

extension View {
    /// Liquid Glass on iOS 26 and later; the same layout in a material on iOS 18 (Apple went from 18 to 26; 18 is the minimum).
    /// Under `labBare` (controls drawn straight on the camera's picture) no surface at all.
    nonisolated func labGlass<S: Shape>(_ active: Bool = true, in shape: S) -> some View {
        modifier(LabGlassSurface(active: active, interactive: false, shape: shape))
    }

    nonisolated func labGlassInteractive<S: Shape>(_ active: Bool = true, in shape: S) -> some View {
        modifier(LabGlassSurface(active: active, interactive: true, shape: shape))
    }

    /// Words over a photo: the glass on a dark ground, so they read on a white sky too.
    nonisolated func labGlassNote<S: Shape>(in shape: S) -> some View {
        background(Color.labInk.opacity(0.72), in: shape).labGlass(in: shape)
    }

    /// A tinted glass surface. Used for the one primary action on a screen
    /// (add photos, paste a recipe), so the rest of the chrome stays neutral.
    @ViewBuilder
    nonisolated func labGlassTint<S: Shape>(_ tint: Color, in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            background(tint, in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.labTint(0.12), lineWidth: 1))
        }
    }
}

extension View {
    /// Sheets and popovers: the system's Liquid Glass on iOS 26 and later (the darkroom ink shows through it);
    /// the opaque ink before it.
    @ViewBuilder
    func labSheetBackground() -> some View {
        if #available(iOS 26.0, *) { self } else { presentationBackground(Color.labInk) }
    }
}

extension EnvironmentValues {
    /// Controls drawn straight on the camera's picture, as Camera's zoom numbers: no glass, no fill (the iPad on its side).
    @Entry var labBare = false
}

struct LabGlassSurface<S: Shape>: ViewModifier {
    let active: Bool
    let interactive: Bool
    let shape: S
    @Environment(\.labBare) private var bare

    nonisolated init(active: Bool, interactive: Bool, shape: S) {
        self.active = active; self.interactive = interactive; self.shape = shape
    }

    @ViewBuilder func body(content: Content) -> some View {
        if bare {
            content
        } else if #available(iOS 26.0, *) {
            content.glassEffect(active ? (interactive ? .regular.interactive() : .regular) : .clear, in: shape)
        } else if active {
            content.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.labTint(0.10), lineWidth: 1))
        } else {
            content
        }
    }
}

/// Glass buttons that blend into each other on iOS 26; a plain group before it.
struct LabGlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Every page's ground.
struct LabBackdrop: View {
    var body: some View { Color.labInk.ignoresSafeArea() }
}

// MARK: - one layout for every screen

/// Pages follow the room their window gives them, never the device: an iPhone, an iPhone Duo's outer or inner screen
/// and an iPad share one set of pages, laid out wider where there is room (2026-12-06).
enum LabLayout {
    /// From here on a page puts its tools beside the picture instead of under it.
    static let wideWidth: CGFloat = 600
    /// The width of the phone-shaped column the camera and the tool decks keep on a wide window.
    static let columnWidth: CGFloat = 420

    /// A phone-width window with a wide right inset (the folded iPhone Duo's status bar strip): the camera's
    /// settings column stands in that strip (`CameraView.sideStrip`).
    static func cameraInStrip(width: CGFloat, trailing: CGFloat) -> Bool { !isWide(width) && trailing >= 50 }

    static func isWide(_ width: CGFloat) -> Bool { width >= wideWidth }
    /// Tools beside the picture: a wide window that is also on its side. A tall wide one (an iPad upright) keeps
    /// them under the picture, which leaves the picture more room there.
    static func toolsBeside(_ size: CGSize) -> Bool { isWide(size.width) && size.width >= size.height }
    /// The wall's tiles a row: the chosen count on a phone, scaled by how many 440 pt phone widths fit on a wide
    /// window (so a tile stays about the size it is on a phone).
    static func tilesPerRow(_ chosen: Int, width: CGFloat) -> Int {
        isWide(width) ? max(chosen, Int((CGFloat(chosen) * width / 440).rounded())) : chosen
    }
}

extension EnvironmentValues {
    /// The window's width in points, measured once at the root (`LabWindowWidth`).
    @Entry var labWindowWidth: CGFloat = 400
    /// The window's size in points (`LabWindowWidth`).
    @Entry var labWindowSize = CGSize(width: 400, height: 800)
    /// The window's right safe inset (`LabWindowWidth`): the folded iPhone Duo's status bar strip. Measured at the
    /// root so a page that lays itself out into the strip does not change the number it reads.
    @Entry var labTrailingInset: CGFloat = 0
    /// The editor's deck is a full-height column (`EditorDeck(sidebar:)`): panels may lay out vertically.
    @Entry var labDeckSidebar = false
}

/// Measures the window and hands its size down (`EnvironmentValues.labWindowWidth`, `labWindowSize`).
struct LabWindowWidth: ViewModifier {
    @State private var size = CGSize(width: 400, height: 800)
    @State private var trailing: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing } action: { trailing = $0 }
            .environment(\.labWindowWidth, size.width)
            .environment(\.labWindowSize, size)
            .environment(\.labTrailingInset, trailing)
    }
}

/// A secondary menu: on a wide window a popover beside the button that opened it (a sheet rose from the bottom edge
/// of a whole iPad, far from the control); on a phone the sheet it always was.
struct AnchoredPanel<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    var anchored: Bool
    var arrowEdge: Edge = .top
    @ViewBuilder var panel: () -> Panel

    func body(content: Content) -> some View {
        content
            .popover(isPresented: anchored ? $isPresented : .constant(false), arrowEdge: arrowEdge) {
                panel()
                    .frame(minWidth: 340, idealWidth: 400, maxWidth: 440, minHeight: 360, idealHeight: 560)
                    .labSheetBackground()
                    .presentationCompactAdaptation(.popover)
            }
            .sheet(isPresented: anchored ? .constant(false) : $isPresented) {
                panel()
                    .presentationDetents([.medium, .large])
                    .labSheetBackground()
            }
    }
}

extension View {
    func anchoredPanel<P: View>(isPresented: Binding<Bool>, anchored: Bool, arrowEdge: Edge = .top,
                                @ViewBuilder panel: @escaping () -> P) -> some View {
        modifier(AnchoredPanel(isPresented: isPresented, anchored: anchored, arrowEdge: arrowEdge, panel: panel))
    }
}

/// Photos deleted from far down a page: with everything that was on screen gone at once, SwiftUI leaves the page where it stood,
/// past its own end, and its lazy grid draws nothing until the next touch (scrolling it back from code does not wake the grid).
/// Such a page, at rest and past its end, is made anew at its end, or at its top when less than two screens are left.
private struct StaysInContent: ViewModifier {
    @State private var position = ScrollPosition()
    @State private var end = End(past: false, short: false)
    @State private var resting = true
    @State private var round = 0

    private struct End: Equatable { var past: Bool, short: Bool }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollPhaseChange { _, new in resting = new == .idle }
            .onScrollGeometryChange(for: End.self) { g in
                let last = max(g.contentSize.height + g.contentInsets.bottom - g.containerSize.height, -g.contentInsets.top)
                return End(past: g.contentOffset.y > last + 1, short: g.contentSize.height < g.containerSize.height * 2)
            } action: { _, new in end = new }
            .id(round)
            .task(id: resting && end.past) {
                guard resting, end.past else { return }
                try? await Task.sleep(for: .milliseconds(80))      // it comes back by itself when a photo on screen is left
                guard !Task.isCancelled else { return }
                position = ScrollPosition(edge: end.short ? .top : .bottom)
                round += 1
            }
    }
}

extension ScrollView {
    func staysInContent() -> some View { modifier(StaysInContent()) }
}
