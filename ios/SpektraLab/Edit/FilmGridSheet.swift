//  FilmGridSheet.swift — 胶片 › 对比: every film on the open frame. Split out of EditorDeck.swift (2026-12-03).

import SwiftUI

/// 胶片 › 对比: this photo through every film, on each film's own paper, in a grid by maker; a tap takes the film.
struct FilmGridSheet: View {
    var model: ViewModel
    let close: () -> Void
    @Environment(\.labWindowWidth) private var windowWidth

    var body: some View {
        let groups = Stock.grouped(model.allFilms)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
                    ForEach(groups, id: \.0) { group in
                        Section {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: LabLayout.isWide(windowWidth) ? 150 : 104), spacing: 8)], spacing: 10) {
                                ForEach(group.1) { stock in
                                    // What is on the screen is developed first (`startFilmGrid`).
                                    card(stock)
                                        .onAppear { model.editor.filmGridSeen.insert(stock.id) }
                                        .onDisappear { model.editor.filmGridSeen.remove(stock.id) }
                                }
                            }
                            .padding(.horizontal, 12)
                        } header: {
                            // A floating label, as the wall's dates: a bar across the sheet was a black strip on its glass.
                            Text(group.0).font(.caption.weight(.semibold)).foregroundStyle(Color.labCream)
                                .padding(.horizontal, 11).padding(.vertical, 5)
                                .labGlassNote(in: Capsule())
                                .padding(.horizontal, 12)
                        }
                    }
                }
                .padding(.bottom, 20)
            }
            .navigationTitle(String(localized: "对比胶片"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if model.filmGridRunning {
                        Text(String(localized: "冲洗中 \(model.filmGrid.count)/\(model.allFilms.count)"))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.labDim)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button(String(localized: "完成"), action: close) }
            }
        }
        .labScheme()
        .onAppear { model.startFilmGrid() }
    }

    private func card(_ stock: Stock) -> some View {
        let on = stock.id == model.filmStock && model.recipe.noFilm != true
        return Button {
            model.filmChanged(stock.id)
            close()
        } label: {
            VStack(spacing: 4) {
                // The picture over the square, not in it: filling it, a wide one made the card wider than its column.
                Color.labPanel
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let image = model.filmGrid[stock.id] {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? Color.labRed : Color.clear, lineWidth: 2))
                Text(stock.name.replacingOccurrences(of: stock.brand + " ", with: ""))
                    .font(.caption2)
                    .foregroundStyle(on ? Color.labCream : Color.labDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
