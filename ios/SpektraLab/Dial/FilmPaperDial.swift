//  FilmPaperDial.swift — the top right dial, the same while filming and while editing: films on the outer ring, papers on
//  the inner one. And what each film is good for, in a few plain words.

import SwiftUI

/// A film, a saved combination or a paper on the dial.
struct DialStock: Identifiable, Equatable {
    let id: String
    let name: String
    /// Nil: nothing to draw (no film, or a film that is not printed).
    var tint: Color?
}

struct FilmPaperDial: View {
    let films: [DialStock]
    let film: Int
    let papers: [DialStock]
    let paper: Int
    let scale: CGFloat
    /// How much larger the open dial is than on the filming page.
    var grow: CGFloat = 1
    @Binding var open: Bool
    let pickFilm: (String) -> Void
    let pickPaper: (String) -> Void
    /// Films and papers as the finger passes them, before one is picked.
    var passFilm: ((String) -> Void)?
    var passPaper: ((String) -> Void)?
    let all: () -> Void

    var body: some View {
        CornerDial(corner: .topTrailing, rings: [filmRing, paperRing], hub: 84 * grow, scale: scale, isOpen: open,
                   name: String(localized: "胶卷和相纸"), open: { open = true }, shut: shut)
            .overlay(alignment: .topTrailing) {
                if open {
                    Button(action: all) {
                        Text(String(localized: "全部")).font(.system(size: 15 * grow * scale))
                            .foregroundStyle(Color.labCream)
                            .frame(width: 72 * grow * scale, height: 72 * grow * scale)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "全部胶卷"))
                    .offset(x: -5 * scale, y: 5 * scale)
                    .transition(.opacity)
                }
            }
    }

    private func shut(_ pen: inout DialPen) {
        if films.indices.contains(film) {
            let f = films[film]
            pen.arc(f.name, 121, 143, font: DialType.serif(f.name.count > 13 ? 14 : 16, medium: true), .labCream, fit: f.tint == nil ? 74 : 52)
            if let tint = f.tint { pen.filmRoll(115, 110, turn: 20, size: 0.8, tint: tint) }
        }
        if papers.indices.contains(paper) {
            let p = papers[paper]
            pen.arc(p.name, 78, 135, font: DialType.serif(p.name.count > 14 ? 11 : 12.5), .labCream, fit: 78)
            if let tint = p.tint { pen.print(48, 135, turn: 45, size: 0.86, tint: tint) }
        }
    }

    /// `on`: 1 for the chosen mark, 0 for the two beside it. `seen`: gone two marks away.
    private static func near(_ angle: Double, _ ring: (rest: Double, step: Double)) -> (on: Double, seen: Double) {
        let away = abs(angle - ring.rest) / ring.step
        return (max(0, 1 - away), min(1, max(0, (1.7 - away) / 0.6)))
    }

    /// 1 while something this many degrees to either side of its middle is all on the page, fading as an edge cuts it.
    private static func whole(_ angle: Double, _ half: Double) -> Double {
        min(1, max(0, 1 + (min(angle - 90, 180 - angle) - half) / 3))
    }

    private var filmRing: DialRing {
        DialRing(id: "film", inner: 164 * grow, outer: 240 * grow, count: films.count, index: film, step: -25, rest: 126, live: false,
                 follow: passFilm.map { pass in { at in pass(films[min(max(Int(at.rounded()), 0), films.count - 1)].id) } },
                 name: String(localized: "胶卷"), value: { films[$0].name }, pick: { pickFilm(films[$0].id) }) { pen, i, angle, on in
            let pen = pen.grown(grow)
            let (big, seen) = Self.near(angle, (126, 25))
            guard seen > 0, films.indices.contains(i) else { return }
            let f = films[i]
            if let tint = f.tint {
                pen.filmRoll(186, angle, turn: angle - 90, size: 0.85 + 0.25 * big, tint: tint, opacity: (0.6 + 0.4 * big) * seen * Self.whole(angle, 6))
            }
            let fit = 19 + 8.5 * big
            let size = f.name.count > 13 ? 12.5 + 2.5 * big : 14 + 4 * big
            pen.arc(f.name, 221, angle, font: DialType.serif(size, medium: on), (on ? Color.labCream : .labDim).opacity(seen * Self.whole(angle, fit / 2)), fit: fit)
        }
    }

    private var paperRing: DialRing {
        DialRing(id: "paper", inner: 84 * grow, outer: 164 * grow, count: papers.count, index: paper, step: -34, rest: 135, live: false,
                 follow: passPaper.map { pass in { at in pass(papers[min(max(Int(at.rounded()), 0), papers.count - 1)].id) } },
                 name: String(localized: "相纸"), value: { papers[$0].name }, pick: { pickPaper(papers[$0].id) }) { pen, i, angle, on in
            let pen = pen.grown(grow)
            let (big, seen) = Self.near(angle, (135, 34))
            guard seen > 0, papers.indices.contains(i) else { return }
            let p = papers[i]
            if let tint = p.tint {
                pen.print(112, angle, turn: angle - 90, size: 0.8 + 0.2 * big, tint: tint, opacity: (0.6 + 0.4 * big) * seen * Self.whole(angle, 9))
            }
            // Beside the chosen paper there is room for a print, not for its name: that comes as the print nears the middle.
            let fit = 18 + 32 * big, named = min(1, big / 0.4) * Self.whole(angle, fit / 2)
            guard named > 0 else { return }
            let size = p.name.count > 14 ? 11 + 2.5 * big : 12 + 3.5 * big
            pen.arc(p.name, 152, angle, font: DialType.serif(size, medium: on), (on ? Color.labCream : .labDim).opacity(named), fit: fit)
        }
    }
}

// MARK: - what stands on it

extension ViewModel {
    /// A stock's name without its maker and the words that say nothing ("Kodak Professional Portra Endura" → "Portra Endura").
    func dialName(_ id: String) -> String {
        guard let stock = catalog.stock(id) else { return filmName(for: id) }
        var words = stock.name.split(separator: " ").map(String.init)
        if words.count > 1, ["Kodak", "Fujifilm", "Fuji", "Ilford", "CineStill", "Agfa"].contains(words[0]) { words.removeFirst() }
        let bare = words.filter { !["Professional", "Paper", "Color", "Film"].contains($0) }
        if bare.contains(where: { $0.contains(where: \.isLetter) }) { words = bare }
        return words.prefix(4).joined(separator: " ")
    }

    func dialTint(_ id: String) -> Color {
        guard let s = catalog.stock(id) else { return .dialPeach }
        if s.monochrome { return .dialGrey }
        if s.type == .positive { return .dialLilac }
        if s.isCine || id.hasPrefix("fujifilm") || id.hasPrefix("kodak_23") { return .dialMint }
        if ["gold", "ektar", "ultra", "edge"].contains(where: id.contains) { return .dialAmber }
        return .dialPeach
    }

    func dialStock(_ id: String) -> DialStock { DialStock(id: id, name: dialName(id), tint: dialTint(id)) }

    /// Every roll, as the camera's shelf had them: none, the saved combinations, the films (favourites first).
    /// `roll`: the one in the camera, on the dial even when it is a film the list leaves out.
    func dialRolls(loaded roll: String) -> [DialStock] {
        let rolls = [DialStock(id: "", name: String(localized: "无胶卷"))]
            + savedRecipes.map { DialStock(id: $0.roll, name: $0.name, tint: dialTint($0.recipe.filmStock)) }
            + filmsFavouritesFirst.map { dialStock($0.id) }
        return catalog.stock(roll) == nil || rolls.contains { $0.id == roll } ? rolls : rolls + [dialStock(roll)]
    }

    /// The papers a film can be printed on, the ones it is known for first.
    func dialPapers(for film: String) -> [DialStock] {
        let usable = papers.map(\.id).filter { catalog.canPrint(film: film, on: $0) }
        let known = StockCatalog.recommendedPapers(for: film).filter(usable.contains)
        return (known + usable.filter { !known.contains($0) }).map(dialStock)
    }
}

/// What a film is good for, in words that need no knowledge of film.
enum FilmWords {
    /// For the narrow place between the dials: Chinese breaks after its commas, not inside a word.
    static func narrow(_ id: String, _ stock: Stock?) -> String {
        line(id, stock).replacingOccurrences(of: "，", with: "，\n")
    }

    static func line(_ id: String, _ stock: Stock?) -> String {
        switch id {
        case "": String(localized: "不套胶片，直接存普通照片")
        case "kodak_portra_400": String(localized: "柔和偏暖，适合拍人")
        case "kodak_portra_160", "kodak_portra_160nc": String(localized: "细腻柔和，适合白天拍人")
        case "kodak_portra_160vc": String(localized: "细腻，颜色更浓，适合白天")
        case "kodak_portra_400nc": String(localized: "柔和自然，适合拍人")
        case "kodak_portra_400vc": String(localized: "偏暖，颜色更浓，适合拍人")
        case "kodak_portra_800": String(localized: "偏暖，适合傍晚和室内")
        case "kodak_portra_800_push1", "kodak_portra_800_push2": String(localized: "反差更强，适合夜晚")
        case "kodak_gold_200": String(localized: "金黄怀旧，适合晴天")
        case "kodak_ultramax_400": String(localized: "明亮活泼，适合日常随拍")
        case "kodak_ektar_100": String(localized: "浓郁锐利，适合风景")
        case "kodak_vision3_500t", "cinestill_800t": String(localized: "电影感，偏蓝，适合夜景灯光")
        case "kodak_vision3_50d", "kodak_vision3_250d", "kodak_verita_200d": String(localized: "电影感，柔和，适合白天")
        case "kodak_vision3_200t": String(localized: "电影感，偏冷，适合室内灯光")
        case "fujifilm_pro_400h": String(localized: "清淡偏绿，适合拍人和户外")
        case "fujifilm_c200": String(localized: "清爽偏绿，适合日常随拍")
        case "fujifilm_xtra_400": String(localized: "清爽鲜明，适合日常随拍")
        case "kodak_ektachrome_100": String(localized: "干净偏冷，适合晴天")
        case "kodak_kodachrome_64": String(localized: "浓郁复古，红色漂亮，适合晴天")
        case "fujifilm_provia_100f": String(localized: "颜色自然，适合旅行和风景")
        case "fujifilm_velvia_100": String(localized: "颜色很艳，适合风景")
        case "kodak_tri_x_400": String(localized: "经典黑白，颗粒粗，适合街拍")
        case "kodak_tmax_100": String(localized: "黑白，细腻清晰")
        case "fujifilm_neopan_acros_100_ii": String(localized: "黑白，非常细腻，适合风景")
        case "ilford_hp5_plus_400": String(localized: "黑白，柔和，适合日常随拍")
        case "fujifilm_velvia_50": String(localized: "颜色浓而沉稳，适合风景")
        case "fujifilm_astia_100f": String(localized: "柔和自然，适合拍人")
        case "kodak_kodachrome_25": String(localized: "复古，颜色克制，细腻，适合晴天")
        case "kodak_kodachrome_200": String(localized: "颜色很淡，像老照片")
        case "fujifilm_pro_160s": String(localized: "柔和，高光偏暖，适合拍人")
        case "fujifilm_pro_160c": String(localized: "浓郁偏暖，适合白天")
        case "fujifilm_pro_800z": String(localized: "反差强，偏暖，适合傍晚和室内")
        case "fujifilm_superia_reala": String(localized: "浓郁偏暖，细腻，适合日常随拍")
        case "kodak_vision2_500t": String(localized: "电影感，红色偏淡，适合夜景灯光")
        case "kodak_tmax_400": String(localized: "黑白，灰调柔和")
        case "fujifilm_neopan_400": String(localized: "黑白，颗粒粗，灰调丰富")
        case "ilford_delta_3200": String(localized: "黑白，颗粒很粗，反差强，适合夜晚")
        default: general(id, stock)
        }
    }

    private static func general(_ id: String, _ stock: Stock?) -> String {
        guard let stock else { return id.hasPrefix("recipe:") ? String(localized: "你存的胶卷和相纸组合") : "" }
        if stock.monochrome { return String(localized: "黑白") }
        if stock.type == .positive { return String(localized: "颜色浓，适合光线好的时候") }
        return stock.isCine ? String(localized: "电影感") : String(localized: "彩色，适合日常随拍")
    }
}
