//  BarTile.swift — one action of the wall's selection bars.

import SwiftUI

/// One action of a selection bar: icon over word, every tile the same width (as Photos' toolbar); dimmed when off.
struct BarTile: View {
    let title: String
    let symbol: String
    var destructive = false
    /// One height for every symbol, or the titles under them stand at different heights.
    @ScaledMetric(relativeTo: .body) private var icon: CGFloat = 24
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(.body, weight: .semibold)).frame(height: icon)
            // "Double exposure" a word a line where seven tiles leave no room, shrunk rather than cut.
            ViewThatFits(in: .horizontal) {
                Text(title).lineLimit(1)
                Text(title.replacingOccurrences(of: " ", with: "\n"))
                    .lineLimit(title.split(separator: " ").count).minimumScaleFactor(0.7)
                    .accessibilityLabel(title)
            }
            .font(.system(.caption2, weight: .medium)).multilineTextAlignment(.center)
        }
        .foregroundStyle(destructive ? Color(red: 1, green: 0.55, blue: 0.5) : Color.labCream)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(destructive && enabled ? Color.red.opacity(0.22) : Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(enabled ? 1 : 0.5)
        .contentShape(Rectangle())
    }
}
