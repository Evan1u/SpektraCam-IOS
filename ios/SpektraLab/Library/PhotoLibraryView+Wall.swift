//  PhotoLibraryView+Wall.swift — the filter chips and sort menu, and what the wall (`PhotoGrid`) shows of the library: its
//  photos in order, their tiles, sections and menus. Split out of PhotoLibraryView.swift (2026-12-03).

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

extension PhotoLibraryView {
    /// Under the switch: the album shown, or the filter that is on, with the way off it.
    @ViewBuilder var sectionHeader: some View {
        if selecting {
            Text(showingSystemPhotos ? String(localized: "轻点选择") : String(localized: "轻点选择 · 横向滑动连选"))   // 系统相册: taps only
                .font(.subheadline)
                .foregroundStyle(Color.labDim)
        } else if showingSystemPhotos {
            PhotoAlbumMenu(feed: photosFeed).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } else if filter != "all" {
            Button { withAnimation(.snappy(duration: 0.2)) { filter = "all" } } label: {
                HStack(spacing: 6) {
                    Text("\(filterTitle) \(visiblePhotos.count)")
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .font(.system(.footnote, weight: .medium))
                .foregroundStyle(Color.labOnCream)
                .padding(.horizontal, 13).frame(height: 32)
                .background(Color.labCream, in: Capsule())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "显示全部照片"))
        }
    }

    /// The menu's filters, and the films some photo is on, by how many.
    @ViewBuilder var filterItems: some View {
        Picker(String(localized: "筛选"), selection: Binding(get: { filter }, set: { new in withAnimation(.snappy(duration: 0.2)) { filter = new } })) {
            Text(String(localized: "全部照片")).tag("all")
            Text(String(localized: "收藏")).tag("favorite")
            Text(String(localized: "拍摄")).tag("captured")
            Text(String(localized: "导入")).tag("imported")
            Text(String(localized: "已调色")).tag("edited")
            Text("RAW").tag("raw")
            if count("pair") > 0 { Text(String(localized: "双拼")).tag("pair") }
        }
        .pickerStyle(.inline)
        Menu(String(localized: "胶片")) {
            let films = Dictionary(grouping: model.library, by: \.recipe.filmID).sorted { $0.value.count > $1.value.count }
            ForEach(films, id: \.key) { film, photos in
                Button("\(model.filmName(for: film)) · \(photos.count)") { filter = "film:" + film }
            }
        }
    }

    // MARK: - filters

    func matches(_ p: LibraryPhoto, _ f: String) -> Bool {
        switch f {
        case "imported": return !p.captured && p.pair == nil && p.double == nil
        case "captured": return p.captured
        case "favorite": return p.favorite
        case "raw": return p.isRAW
        case "edited": return p.isEdited
        case "pair": return p.pair != nil
        default:
            if f.hasPrefix("film:") { return p.recipe.filmID == String(f.dropFirst(5)) }
            return true
        }
    }

    var visiblePhotos: [LibraryPhoto] {
        let shown = model.library.filter { matches($0, filter) }
        func date(_ p: LibraryPhoto) -> Date { sort == "shot" ? p.takenAt : p.createdAt }
        let newest: [LibraryPhoto]
        if sort == "film" {
            // The films in order of their names, once: comparing the names of every two photos held a large wall up.
            var films: [(id: String, name: String)] = Set(shown.map(\.recipe.filmID)).map { ($0, model.filmName(for: $0)) }
            films.sort { a, b in a.name == b.name ? a.id < b.id : a.name.localizedStandardCompare(b.name) == .orderedAscending }
            var place: [String: Int] = [:]
            for (i, film) in films.enumerated() { place[film.id] = i }
            newest = shown.sorted {
                let a = place[$0.recipe.filmID] ?? 0, b = place[$1.recipe.filmID] ?? 0
                return a == b ? $0.createdAt > $1.createdAt : a < b
            }
            return oldestFirst ? Array(newest.reversed()) : newest
        }
        newest = shown.sorted { date($0) > date($1) }
        return oldestFirst ? Array(newest.reversed()) : newest
    }

    @ViewBuilder var sortItems: some View {
            Picker(String(localized: "排序"), selection: $sort) {
                Label(String(localized: "拍摄时间"), systemImage: "camera").tag("shot")
                Label(String(localized: "添加时间"), systemImage: "plus.square.on.square").tag("added")
                Label(String(localized: "胶片"), systemImage: "film").tag("film")
            }
            Picker(String(localized: "顺序"), selection: $oldestFirst) {
                Text(sort == "film" ? "A → Z" : String(localized: "新的在前")).tag(false)
                Text(sort == "film" ? "Z → A" : String(localized: "旧的在前")).tag(true)
            }
    }

    func count(_ f: String) -> Int { model.library.filter { matches($0, f) }.count }

    var filterTitle: String {
        switch filter {
        case "imported": return String(localized: "导入")
        case "captured": return String(localized: "拍摄")
        case "favorite": return String(localized: "收藏")
        case "raw": return "RAW"
        case "edited": return String(localized: "已调色")
        case "pair": return String(localized: "双拼")
        case "photos": return String(localized: "系统相册")
        default:
            if filter.hasPrefix("film:") { return model.filmName(for: String(filter.dropFirst(5))) }
            return String(localized: "全部照片")
        }
    }

    // MARK: - the wall

    /// Tiles a row. The steps there were before 2026-12-27 (2, 4, 7, 10, 14) come to the nearest there is.
    var level: Binding<Int> {
        func away(_ n: Int) -> Double { abs(log(Double(n) / Double(max(columnCount, 1)))) }
        return Binding { PhotoGrid.levels.min { away($0) < away($1) } ?? 3 } set: { columnCount = $0 }
    }

    var foot: CGFloat { selecting ? 148 : 100 }

    /// The photo's large develop; made, if there is none, once its tile has stood there a moment.
    func large(_ id: UUID) async -> UIImage? {
        if let kept = model.keptLargeDevelop(for: id) { return kept }
        try? await Task.sleep(for: .seconds(0.5))
        return Task.isCancelled ? nil : await model.largeDevelop(for: id)
    }

    var libraryWall: PhotoGrid {
        let photos = visiblePhotos
        return PhotoGrid(
            header: AnyView(top(photos.count)), photos: .kept(photos), level: level, foot: foot,
            face: { face(photos[$0], $1) }, large: { await large(photos[$0].id) }, words: { words(photos[$0]) },
            section: { section(photos[$0], months: $1) }, heading: { heading(photos[$0], months: $1) }, named: sort == "film",
            sought: model.editor.closedPhotoID.flatMap { id in photos.firstIndex { $0.id == id } },
            going: going.flatMap { g in photos.firstIndex { $0.id == g.id }.map { ($0, g.turn) } },
            tap: { i in
                let id = photos[i].id
                if selecting {
                    if selected.remove(id) == nil { selected.insert(id) }
                } else {
                    model.editor.wallOrder = photos.map(\.id)
                    Task { @MainActor in await model.openLibraryPhoto(id) }
                }
            },
            // Straight into editing, no page between (Evan, 2027-01-01); a swipe there goes to the next photo of this wall.
            viewer: nil,
            menu: { selecting ? nil : menu(photos[$0], at: $1) },       // while selecting, a finger held and moved is a slide
            // Every photo from the first to the finger (in the wall's order) is selected, or taken out when the first one was.
            slide: !selecting ? nil : { from, to, begins in
                if begins { sliding = (selected, !selected.contains(photos[from].id)) }
                guard let sliding else { return }
                let range = photos[min(from, to)...max(from, to)].map(\.id)
                let next = sliding.adding ? sliding.base.union(range) : sliding.base.subtracting(range)
                if next != selected { selected = next }
            })
    }

    func face(_ photo: LibraryPhoto, _ level: Int) -> TileFace {
        var face = TileFace(picture: .kept(photo.thumbnail))
        face.selected = selecting ? selected.contains(photo.id) : nil
        face.developing = model.developingIDs.contains(photo.id)
        // Clean tiles (Evan, 2027-01-01): only the heart stands on a photo, and where a copied recipe came from.
        if level < 10 { face.favorite = photo.favorite }
        if level < 5 { face.source = model.recipeSourcePhotoID == photo.id }
        return face
    }

    func words(_ photo: LibraryPhoto) -> (label: String, value: String) {
        (photo.name, [model.recipeSourcePhotoID == photo.id ? String(localized: "配方来源") : nil,
                      model.filmName(for: photo.recipe.filmID),
                      photo.isEdited ? String(localized: "已调色") : nil,
                      photo.favorite ? String(localized: "已收藏") : nil].compactMap { $0 }.joined(separator: ", "))
    }

    /// The date the wall's order goes by.
    private func date(_ photo: LibraryPhoto) -> Date { sort == "shot" ? photo.takenAt : photo.createdAt }

    private func section(_ photo: LibraryPhoto, months: Bool) -> AnyHashable {
        sort == "film" ? photo.recipe.filmID : Self.start(date(photo), months: months)
    }

    private func heading(_ photo: LibraryPhoto, months: Bool) -> String {
        sort == "film" ? model.filmName(for: photo.recipe.filmID) : Self.title(date(photo), months: months)
    }

    /// The day a photo stands under; zoomed out, the month.
    static func start(_ date: Date, months: Bool) -> Date {
        let calendar = Calendar.current
        return months ? calendar.dateInterval(of: .month, for: date)?.start ?? date : calendar.startOfDay(for: date)
    }

    static func title(_ date: Date, months: Bool) -> String {
        let calendar = Calendar.current
        return months ? date.formatted(.dateTime.year().month(.wide))
            : calendar.isDateInToday(date) ? String(localized: "今天") : calendar.isDateInYesterday(date) ? String(localized: "昨天")
            // Date only: `.year(.omitted)` on a date style brought the time back ("0:00").
            : calendar.isDate(date, equalTo: .now, toGranularity: .year)
                ? date.formatted(.dateTime.month().day().weekday())
                : date.formatted(.dateTime.year().month().day().weekday())
    }

    /// A photo's long-press menu; `frame` is its tile's, in the window.
    func menu(_ photo: LibraryPhoto, at frame: CGRect) -> UIMenu {
        func item(_ title: String, _ symbol: String, _ attributes: UIMenuElement.Attributes = [], _ run: @escaping @MainActor () async -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol), attributes: attributes) { _ in Task { await run() } }
        }
        func group(_ items: [UIMenuElement]) -> UIMenu { UIMenu(options: .displayInline, children: items) }
        func isHere(_ id: UUID) -> Bool { model.library.contains { $0.id == id } }

        // The three used most, as a row of icons on top (as Photos does).
        let first = group([
            item(String(localized: "编辑"), "slider.horizontal.3") { await model.openLibraryPhoto(photo.id) },
            item(photo.favorite ? String(localized: "取消收藏") : String(localized: "加入收藏"), photo.favorite ? "heart.slash" : "heart") { model.toggleFavorite(photo.id) },
            item(String(localized: "信息"), "info.circle") { infoFor = photo.id }
        ])
        first.preferredElementSize = .medium

        var recipe = [item(String(localized: "复制配方"), "doc.on.doc") { copyRecipe(from: photo.id) }]
        if let copied = model.clipboardRecipe {
            if model.recipeSourcePhotoID != photo.id {
                recipe.append(item(String(localized: "粘贴配方 · \(model.filmName(for: copied.filmID))"), "doc.on.clipboard") { await model.pasteRecipe(to: [photo.id]) })
            }
            recipe.append(item(String(localized: "清除复制的配方"), "xmark.circle") { model.clearClipboard() })
        }

        var more: [UIMenuElement] = [UIMenu(title: String(localized: "建立副本"), image: UIImage(systemName: "plus.square.on.square"), children: [
            item(String(localized: "复制当前调整"), "square.on.square") { model.makeVariant(of: photo.id, clone: true) },
            item(String(localized: "从头开始"), "square.dashed") { model.makeVariant(of: photo.id, clone: false) }
        ])]
        // Made again only while the two pictures it is of are still here.
        if let spec = photo.double, isHere(spec.bottom), isHere(spec.top) {
            more.append(item(String(localized: "编辑多重曝光"), "square.2.layers.3d") { doubling = Composing(spec: spec, replacing: photo.id) })
        }
        if let spec = photo.pair, isHere(spec.left), isHere(spec.right) {
            more.append(item(String(localized: "编辑双拼"), "rectangle.split.2x1") { pairing = Composing(spec: spec, replacing: photo.id) })
        }

        return UIMenu(children: [
            first, group(recipe), group(more),
            group([item(String(localized: "导出原片"), "doc.badge.arrow.up") { await model.shareOriginal(photo.id) }]),
            group([item(String(localized: "删除"), "trash", .destructive) { (deleteIDs, deleteFrom, showingDelete) = ([photo.id], frame, true) }])
        ])
    }
}
