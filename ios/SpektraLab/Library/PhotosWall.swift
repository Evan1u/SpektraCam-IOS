//  PhotosWall.swift — 系统相册: the system's Photos library on the wall (`PhotoGrid`), newest first, by album. Pictures are
//  asked for as tiles come on screen, so a library of tens of thousands scrolls like a small one; the wall follows
//  changes made in Photos while it is open. A photo with a SpektraLab look shows its developed picture and its film.

import Photos
import SwiftUI

/// An album to browse: all photos, a smart album (favourites, RAW…), or one of the person's own.
struct PhotoAlbum: Identifiable, Hashable {
    let id: String              // "" for all photos, else the collection's local identifier
    let title: String
    let symbol: String

    static let all = PhotoAlbum(id: "", title: String(localized: "全部照片"), symbol: "photo.on.rectangle")
}

@MainActor
final class PhotosFeed: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    /// One for the app: the wall is made anew after the editor, and finds the album as it was.
    static let shared = PhotosFeed()
    @Published private(set) var assets: PHFetchResult<PHAsset>?
    @Published private(set) var denied = false
    @Published private(set) var albums: [PhotoAlbum] = []
    @Published var album = PhotoAlbum.all
    let images = PHCachingImageManager()
    private var observing = false
    /// Told after Photos changed (the wall uses it to drop entries of deleted photos).
    var onChange: (@MainActor () -> Void)?

    func load() async {
        guard await PhotoAssets.authorize() else { denied = true; return }
        denied = false
        if !observing { PHPhotoLibrary.shared().register(self); observing = true }
        albums = Self.listAlbums()
        refetch()
    }

    func choose(_ a: PhotoAlbum) { album = a; refetch() }

    private func refetch() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        if album.id.isEmpty {
            assets = PHAsset.fetchAssets(with: options)
        } else if let c = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album.id], options: nil).firstObject {
            assets = PHAsset.fetchAssets(in: c, options: options)
        } else {
            album = .all
            assets = PHAsset.fetchAssets(with: options)
        }
    }

    /// Favourites, RAW and the camera's own smart albums first, then the person's albums.
    private static func listAlbums() -> [PhotoAlbum] {
        var out = [PhotoAlbum.all]
        let smart: [(PHAssetCollectionSubtype, String, String)] = [
            (.smartAlbumFavorites, String(localized: "个人收藏"), "heart"), (.smartAlbumRAW, "RAW", "r.square"),
            (.smartAlbumSelfPortraits, String(localized: "自拍"), "person.crop.square"), (.smartAlbumScreenshots, String(localized: "截屏"), "camera.viewfinder"),
        ]
        for (subtype, title, symbol) in smart {
            if let c = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil).firstObject {
                out.append(PhotoAlbum(id: c.localIdentifier, title: title, symbol: symbol))
            }
        }
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil).enumerateObjects { c, _, _ in
            out.append(PhotoAlbum(id: c.localIdentifier, title: c.localizedTitle ?? String(localized: "相簿"), symbol: "rectangle.stack"))
        }
        return out
    }

    nonisolated func photoLibraryDidChange(_ change: PHChange) {
        Task { @MainActor in
            self.onChange?()
            guard let assets, let details = change.changeDetails(for: assets) else { return }
            self.assets = details.fetchResultAfterChanges
        }
    }

    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
}

extension PhotoLibraryView {
    // No slide selection here (taps and 全选 only, the owner's choice): each slide step looked photos up in the
    // Photos library and was slow.
    var albumWall: PhotoGrid {
        let assets = photosFeed.denied ? nil : photosFeed.assets
        guard let assets else {
            return PhotoGrid(header: AnyView(top(0)), photos: .kept([]), level: level, foot: foot, face: { _, _ in TileFace(picture: .kept(UIImage())) },
                             words: { _ in ("", "") }, section: { _, _ in 0 }, heading: { _, _ in "" }, tap: { _ in })
        }
        // One lookup per draw, not one scan of the library per tile.
        let developed = Dictionary(model.library.compactMap { p in p.assetID.map { ($0, p) } }, uniquingKeysWith: { a, _ in a })
        let chosen = Set(selectedAssets)
        func date(_ i: Int) -> Date { assets.object(at: i).creationDate ?? .distantPast }
        return PhotoGrid(
            header: AnyView(top(assets.count)), photos: .album(assets, photosFeed.images), level: level, foot: foot,
            face: { i, level in
                let asset = assets.object(at: i), photo = developed[asset.localIdentifier]
                // A photo with a look shows how it develops; the rest show the original.
                var face = TileFace(picture: photo.map { .kept($0.thumbnail) } ?? .asset(asset))
                face.selected = selecting ? chosen.contains(asset.localIdentifier) : nil
                if let photo, level < 10 { face.edited = photo.isEdited }
                if let photo, level < 5 { face.name = model.shortFilmName(for: photo.recipe.filmID) }
                return face
            },
            large: { i in
                guard let photo = developed[assets.object(at: i).localIdentifier] else { return nil }
                return await large(photo.id)
            },
            words: { i in
                let asset = assets.object(at: i)
                return (developed[asset.localIdentifier].map { String(localized: "已冲洗，\(model.filmName(for: $0.recipe.filmID))") } ?? String(localized: "相册照片"),
                        asset.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "")
            },
            section: { Self.start(date($0), months: $1) }, heading: { Self.title(date($0), months: $1) }, counted: false,
            tap: { i in
                let id = assets.object(at: i).localIdentifier
                if !selecting {
                    Task { @MainActor in await model.openAsset(id) }
                } else if let k = selectedAssets.firstIndex(of: id) {
                    selectedAssets.remove(at: k)
                } else {
                    selectedAssets.append(id)
                }
            })
    }

    /// Where the album's photos would be, before they are there.
    @ViewBuilder var albumNote: some View {
        if photosFeed.denied {
            VStack(spacing: 10) {
                Text(String(localized: "没有相册权限")).font(.headline).foregroundStyle(Color.labCream)
                Text(String(localized: "在“设置 > Spektra Cam > 照片”里选“所有照片”，或把来源改回 Spektra Cam 图库。"))
                    .font(.footnote)
                    .foregroundStyle(Color.labDim)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        } else if photosFeed.assets == nil {
            ProgressView().tint(Color.labCream).frame(maxWidth: .infinity).padding(.vertical, 60)
        } else if photosFeed.assets?.count == 0 {
            empty(photosFeed.album.title, showAll: photosFeed.album == .all ? nil : { photosFeed.choose(.all) })
        }
    }
}

/// The album menu, for the wall's section header.
struct PhotoAlbumMenu: View {
    @ObservedObject var feed: PhotosFeed
    var body: some View {
        Menu {
            Picker(String(localized: "相簿"), selection: Binding(get: { feed.album }, set: { feed.choose($0) })) {
                ForEach(feed.albums) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: feed.album.symbol).font(.system(size: 10, weight: .semibold))
                Text(feed.album.title).lineLimit(1)
                if let n = feed.assets?.count { Text("\(n)").foregroundStyle(Color.labDim) }
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .font(.system(.caption, weight: .semibold))
            .foregroundStyle(Color.labCream.opacity(0.8))
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(Color.white.opacity(0.07), in: Capsule())
        }
        .accessibilityLabel(String(localized: "相簿：\(feed.album.title)"))
    }
}
