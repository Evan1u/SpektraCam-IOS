//  PhotoGrid+Names.swift — the names of days, months and films over the photos.

import SwiftUI
import UIKit

extension PhotoGridController {
    /// The section at the top of the window, on a plate that stays there; and where the wall's own names are wanted, one where
    /// every other section begins: at the photo, or for months, as in Photos, at the left of its row.
    func nameSections() {
        guard lattice.count > 0 else {
            pinned?.isHidden = true
            return
        }
        let s = lattice.sheet, y = scroll.contentOffset.y, width = lattice.width
        let months = PhotoGrid.levels[lattice.stops.firstIndex(of: s.columns) ?? 0] >= 10, atLeft = months && !grid.named
        let line = max(y + scroll.adjustedContentInset.top + 6, header.view.frame.maxY - 34)
        let left = max(lattice.origin.x + CGFloat(s.col) * lattice.pitch, 0) + 1, rise = min(6, (lattice.pitch - 28) / 2)
        // The name at the top is the next one's as soon as that has come up to its place.
        var top = lattice.photo(at: CGPoint(x: left, y: line - rise), nearest: true) ?? 0
        if atLeft, lattice.edge < line - rise { top = min((top / s.columns + 1) * s.columns, lattice.count) - 1 }
        let here = grid.section(top, months)

        var wanted: [Int: (name: WallName, at: CGPoint, width: CGFloat)] = [:]
        if grid.named || months {
            let seen = lattice.photos(s, from: line, to: y + window)
            for a in stride(from: seen.lowerBound, to: seen.upperBound, by: s.columns) {
                let b = min(a + s.columns, lattice.count) - 1
                if a > 0, grid.section(a - 1, months) == grid.section(b, months) { continue }
                // From the right: each has the room up to the next.
                var limit = width - 6
                for i in (a...b).reversed() where i > 0 && grid.section(i, months) != grid.section(i - 1, months) {
                    guard grid.section(i, months) != here else { continue }
                    let f = lattice.frame(i, s), name = name(i, months), natural = NamePlate.width(name)
                    let x = atLeft ? 12 : max(limit == width - 6 ? min(f.minX + 6, limit - natural) : f.minX + 6, 12)      // the last may begin further left
                    guard limit - x >= min(natural, 56) else { continue }
                    wanted[i] = (name, CGPoint(x: x, y: f.minY + rise), min(natural, limit - x))
                    if atLeft { break }
                    limit = x - 4
                }
            }
        }
        for (i, plate) in plates where wanted[i] == nil {
            plates[i] = nil
            if grid.section(i, months) == here { put(away: plate); continue }        // the one at the top stands in its place
            UIView.animate(withDuration: 0.15) { plate.alpha = 0 } completion: { [self] _ in put(away: plate) }
        }
        let name = name(top, months)
        var at = line, natural = min(NamePlate.width(name), width - 12)
        UIView.performWithoutAnimation {
            for (i, w) in wanted {
                let plate = plates[i] ?? {
                    let new = plate(w.name)
                    plates[i] = new
                    if link != nil { new.alpha = 0; UIView.animate(withDuration: 0.2) { new.alpha = 1 } }
                    return new
                }()
                plate.name = w.name
                plate.frame = CGRect(origin: w.at, size: CGSize(width: w.width, height: 28))
                // The next one pushes the one at the top out, or stands beside it.
                guard w.at.y > line - 28, w.at.y < line + 32 else { continue }
                if w.at.x < 72 { at = min(at, w.at.y - 32) } else { natural = min(natural, w.at.x - 16) }
            }
        }
        let plate = pinned ?? plate(name)
        pinned = plate
        plate.isHidden = false
        plate.name = name
        plate.frame = CGRect(x: 12, y: at, width: natural, height: 28)
    }

    func plate(_ name: WallName) -> NamePlate {
        if let used = sparePlates.popLast() {
            (used.isHidden, used.alpha) = (false, 1)
            return used
        }
        let new = NamePlate(name)
        names.addSubview(new)
        return new
    }

    func put(away plate: NamePlate) {
        plate.isHidden = true
        sparePlates.append(plate)
    }

    func name(_ photo: Int, _ months: Bool) -> WallName {
        let section = grid.section(photo, months), key = SectionKey(months: months, section: section)
        if let made = titles[key] { return made }
        let count = grid.counted ? WallLattice.run(around: photo, of: lattice.count) { grid.section($0, months) == section }.count : nil
        let made = WallName(title: grid.heading(photo, months), count: count)
        titles[key] = made
        return made
    }
}

/// A section's name on glass, over the photos.
struct WallName: View, Equatable {
    let title: String
    let count: Int?

    var counted: String? { count.map { String(localized: "\($0) 张") } }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(.footnote, weight: .semibold))
            if let counted {
                Text(counted).font(.system(.caption2, design: .monospaced, weight: .medium))
                    .foregroundStyle(Color.labDim).layoutPriority(-1)
            }
        }
        .lineLimit(1)
        .foregroundStyle(Color.labCream)
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity)
        .frame(height: 28)
        .labGlassNote(in: Capsule())
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

final class NamePlate: UIView {
    private let content: any UIView & UIContentView
    var name: WallName { didSet { if name != oldValue { content.configuration = Self.shown(name) } } }

    init(_ name: WallName) {
        self.name = name
        content = Self.shown(name).makeContentView()
        super.init(frame: .zero)
        content.backgroundColor = .clear
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.frame = bounds
    }

    private static func shown(_ name: WallName) -> some UIContentConfiguration {
        UIHostingConfiguration { name }.margins(.all, 0).minSize(width: 0, height: 0)
    }

    /// As wide as its words: measured here, for SwiftUI takes milliseconds over it, in the middle of a pinch.
    static func width(_ name: WallName) -> CGFloat {
        let type = UITraitCollection(preferredContentSizeCategory: min(UIApplication.shared.preferredContentSizeCategory, .extraLarge))
        func wide(_ words: String, _ style: UIFont.TextStyle, _ font: (CGFloat) -> UIFont) -> CGFloat {
            (words as NSString).size(withAttributes: [.font: font(UIFont.preferredFont(forTextStyle: style, compatibleWith: type).pointSize)]).width.rounded(.up)
        }
        let title = wide(name.title, .footnote) { .systemFont(ofSize: $0, weight: .semibold) }
        let count = name.counted.map { 6 + wide($0, .caption2) { .monospacedSystemFont(ofSize: $0, weight: .medium) } } ?? 0
        return 22 + title + count + 1
    }
}
