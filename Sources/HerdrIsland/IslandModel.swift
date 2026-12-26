import HerdrIslandCore
import Observation
import SwiftUI

@MainActor @Observable
final class IslandModel {
    static let maxRows = 6

    var items: [IslandItem] = []
    var isExpanded = false
    var notchWidth: CGFloat = 0
    var barHeight: CGFloat = 32

    var lead: Phase? { items.first?.phase }
    var leadCount: Int { items.filter { $0.phase == lead }.count }
    var hiddenCount: Int { max(0, items.count - Self.maxRows) }

    static func maxHeight(barHeight: CGFloat) -> CGFloat {
        return barHeight + CGFloat(maxRows) * IslandView.rowHeight + IslandView.footerHeight + 20
    }

    /// Reaches below the notch, which would otherwise hide the bottom border.
    private var collapsedHeight: CGFloat { barHeight + (notchWidth > 0 ? IslandView.borderWidth + 1 : 0) }

    /// Shared by the view and the hover test, so the hover area always matches what is drawn.
    var size: CGSize {
        if items.isEmpty { return CGSize(width: notchWidth, height: barHeight) }
        let collapsedWidth = notchWidth + 2 * IslandView.wingWidth
        guard isExpanded else { return CGSize(width: collapsedWidth, height: collapsedHeight) }
        let rows = CGFloat(min(items.count, Self.maxRows)) * IslandView.rowHeight
        let footer = hiddenCount > 0 ? IslandView.footerHeight : 0
        return CGSize(width: max(collapsedWidth, 400), height: barHeight + rows + footer + 10)
    }
}
