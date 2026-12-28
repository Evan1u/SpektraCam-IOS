//  CullView.swift — 挑片: the shots from SpektraLab's camera that were never exported, by day.
//  Tap the ones to keep; export them, and/or delete the rest. Nothing is removed without a confirm.

import SwiftUI

struct CullView: View {
    var model: ViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.labWindowWidth) private var windowWidth
    @State private var settingsOpen = false
    @State private var keep: Set<UUID> = []
    @State private var looking: LibraryPhoto?
    @State private var confirmingDelete = false
    @State private var working = false

    private var shots: [LibraryPhoto] { model.unexportedShots() }

    /// Newest day first; inside a day, in shooting order.
    private var days: [(Date, [LibraryPhoto])] {
        let calendar = Calendar.current
        return Dictionary(grouping: shots) { calendar.startOfDay(for: $0.createdAt) }
            .map { ($0.key, $0.value.sorted { $0.createdAt < $1.createdAt }) }
            .sorted { $0.0 > $1.0 }
    }

    /// Three a row on a phone; a wide window holds more, still large enough to judge.
    private var perRow: Int { max(3, Int(windowWidth / 200)) }

    private var rest: [LibraryPhoto] { shots.filter { !keep.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                // Which shots are here: the 挑片 badge counts these, not the day's shots (the owner asked why 13 were 6).
                Text(String(localized: "这里列出用 Spektra Cam 相机拍的、还没导出到“照片”的照片（拍完只在 App 里冲洗，不会自动导出）。挑出要留的导出到“照片”，其余可以删掉省空间。从相册导入的照片不在这里。"))
                    .font(.footnote).foregroundStyle(Color.labDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.top, 6)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: perRow), spacing: 4,
                          pinnedViews: [.sectionHeaders]) {
                    ForEach(days, id: \.0) { day, photos in
                        Section {
                            ForEach(photos) { photo in tile(photo) }
                        } header: {
                            HStack {
                                Text(day.formatted(.dateTime.month().day().weekday()))
                                Text(String(localized: "· \(photos.count) 张")).foregroundStyle(Color.labDim)
                                Spacer()
                                Button(photos.allSatisfy { keep.contains($0.id) } ? String(localized: "取消全选") : String(localized: "全选这天")) {
                                    let ids = Set(photos.map(\.id))
                                    if ids.isSubset(of: keep) { keep.subtract(ids) } else { keep.formUnion(ids) }
                                }
                                .font(.caption)
                            }
                            .font(.footnote.weight(.semibold))
                            .padding(.vertical, 8)
                            .padding(.horizontal, 4)
                            .background(Color.labInk)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 120)
            }
            .staysInContent()
            .overlay {
                if shots.isEmpty {
                    Text(String(localized: "没有待挑的照片")).font(.headline).foregroundStyle(Color.labDim)
                }
            }
            .overlay(alignment: .bottom) { if !shots.isEmpty { actions } }
            .background(Color.labInk.ignoresSafeArea())
            .navigationTitle(String(localized: "挑片"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "完成")) { dismiss() }.disabled(working) }
                ToolbarItem(placement: .primaryAction) {
                    // Those with at least so many stars, and only those, are the ones to keep.
                    Menu {
                        Section(String(localized: "按星级保留")) {
                            ForEach([5, 4, 3, 2, 1], id: \.self) { n in
                                let ids = shots.filter { $0.rating >= n }.map(\.id)
                                Button("\(PhotoLibraryView.starsTitle(n)) · \(ids.count)") { keep = Set(ids) }.disabled(ids.isEmpty)
                            }
                        }
                    } label: { Label(String(localized: "按星级保留"), systemImage: "star") }
                    .disabled(working || !shots.contains { $0.rating > 0 })
                }
            }
            .sheet(isPresented: $settingsOpen) { ExportSettingsSheet(model: model) }
            .sheet(item: $looking) { photo in CullLook(model: model, photo: photo) { looking = nil } }
        }
        .tint(Color.labRed)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(working)
        .libraryNote(model)
    }

    private func tile(_ photo: LibraryPhoto) -> some View {
        let on = keep.contains(photo.id)
        return Color.labPanel
            .aspectRatio(1, contentMode: .fit)
            .overlay { WallPicture(picture: photo.thumbnail, side: windowWidth / CGFloat(perRow)) }
            .overlay { if !on && !keep.isEmpty { Color.black.opacity(0.35) } }
            .overlay(alignment: .topTrailing) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(on ? Color.labRed : .white.opacity(0.8))
                    .background(on ? Circle().fill(.white) : nil)
                    .padding(6)
            }
            .overlay(alignment: .bottomLeading) {
                if photo.rating > 0 {
                    Label("\(photo.rating)", systemImage: "star.fill").labelStyle(StarMark())
                        .font(.system(.caption2, weight: .bold))
                        .foregroundStyle(Color.labRed)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(6)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if on { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.labRed, lineWidth: 2) }
            }
            .contentShape(Rectangle())
            .onTapGesture { if on { keep.remove(photo.id) } else { keep.insert(photo.id) } }
            .contextMenu {
                Button { looking = photo } label: { Label(String(localized: "放大看"), systemImage: "magnifyingglass") }
                Menu { StarChoices { model.rate([photo.id], $0) } } label: { Label(String(localized: "星级"), systemImage: "star") }
            }
            .accessibilityElement()
            .accessibilityLabel(photo.name)
            .accessibilityValue((on ? String(localized: "保留") : String(localized: "未选"))
                + (photo.rating > 0 ? ", " + String(localized: "\(photo.rating) 星") : ""))
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Text(keep.isEmpty ? String(localized: "点照片标记要保留的；长按可以放大看、评星") : String(localized: "保留 \(keep.count) 张 · 其余 \(rest.count) 张"))
                .font(.caption)
                .foregroundStyle(Color.labCream.opacity(0.75))
            // What 导出 writes, and where to change it (the editor's 导出 settings, shared).
            Button { settingsOpen = true } label: {
                HStack(spacing: 4) {
                    Text(String(localized: "导出到“照片”：") + ExportSettingsSheet.summary(model.exportOptions))
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.labCream.opacity(0.85))
            }
            .buttonStyle(.plain)
            .disabled(working)
            HStack(spacing: 8) {
                Button {
                    working = true
                    Task {
                        let ids = shots.filter { keep.contains($0.id) }.map(\.id)
                        _ = await model.exportPhotos(ids)
                        keep.formIntersection(shots.map(\.id))      // one that failed is still a keeper, not one of the rest
                        working = false
                    }
                } label: {
                    Label(working ? String(localized: "正在导出…") : String(localized: "导出保留的 \(keep.count) 张"), systemImage: "square.and.arrow.up")
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
                .disabled(keep.isEmpty || working)
                Button { confirmingDelete = true } label: {
                    Label(String(format: String(localized: "删除其余 %d 张 · %@"), rest.count,
                                 ExportSheet.format(bytes: model.negativeBytes(rest))), systemImage: "trash")
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.labRed.opacity(0.3), in: Capsule())
                }
                .disabled(rest.isEmpty || working)
                .confirmationDialog(String(localized: "删除 \(rest.count) 张？"), isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button(String(localized: "删除 \(rest.count) 张"), role: .destructive) {
                        model.trashPhotos(Set(rest.map(\.id)))
                    }
                } message: {
                    Text(String(localized: "这些照片还没导出过，Spektra Cam 里的底片是唯一的一份。删除后先放在“最近删除”，\(ViewModel.trashKeepDays) 天内可以恢复。"))
                }
            }
            .font(.system(.footnote, weight: .semibold))
            .foregroundStyle(Color.labCream)
            .buttonStyle(.plain)
            if working, let progress = model.libraryBusy {
                Text(progress).font(.caption2).foregroundStyle(Color.labCream.opacity(0.75))
            }
        }
        .padding(14)
        .labGlassNote(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

/// "★3" as one word.
private struct StarMark: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 2) { configuration.icon; configuration.title } }
}

/// 放大看: whether it is in focus. The wall's picture until the sharp develop lands; pinch to zoom, tap to close.
private struct CullLook: View {
    var model: ViewModel
    let photo: LibraryPhoto
    let close: () -> Void
    @State private var sharp: UIImage?
    @State private var zoom: CGFloat = 1

    var body: some View {
        ZoomingImage(image: sharp ?? photo.picture, zoom: $zoom, reset: 0, tap: close)
            .accessibilityElement().accessibilityLabel(photo.name).accessibilityAddTraits(.isImage)
            .overlay(alignment: .bottom) {
                StarRow(stars: model.library.first { $0.id == photo.id }?.rating ?? 0) { model.rate([photo.id], $0) }
                    .frame(maxWidth: 190)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .labGlassNote(in: Capsule())
                    .padding(.bottom, 12)
            }
            .presentationBackground(.black)
            .task(id: model.engineIdle) { if sharp == nil { sharp = await model.largeDevelop(for: photo.id) } }
    }
}
