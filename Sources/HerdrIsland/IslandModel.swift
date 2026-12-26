import HerdrIslandCore
import Observation
import SwiftUI

@MainActor
extension IslandItem {
    static let maxSubagentLines = 4

    /// When they don't all fit, the last line says how many are missing.
    var visibleSubagents: ArraySlice<Subagent> {
        subagents.prefix(subagents.count > Self.maxSubagentLines ? Self.maxSubagentLines - 1 : Self.maxSubagentLines)
    }
    var hiddenSubagentCount: Int { subagents.count - visibleSubagents.count }

    var rowHeight: CGFloat {
        guard !subagents.isEmpty else { return IslandView.rowHeight }
        let lines = min(subagents.count, Self.maxSubagentLines)
        return IslandView.rowHeight + CGFloat(lines) * IslandView.subagentHeight + IslandView.subagentPadding
    }
}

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
        let row = IslandView.rowHeight + CGFloat(IslandItem.maxSubagentLines) * IslandView.subagentHeight + IslandView.subagentPadding
        return barHeight + CGFloat(maxRows) * row + IslandView.footerHeight + 20
    }

    /// Reaches below the notch, which would otherwise hide the bottom border.
    private var collapsedHeight: CGFloat { barHeight + (notchWidth > 0 ? IslandView.borderWidth + 1 : 0) }

    /// Shared by the view and the hover test, so the hover area always matches what is drawn.
    var size: CGSize {
        if items.isEmpty { return CGSize(width: notchWidth, height: barHeight) }
        let collapsedWidth = notchWidth + 2 * IslandView.wingWidth
        guard isExpanded else { return CGSize(width: collapsedWidth, height: collapsedHeight) }
        let rows = items.prefix(Self.maxRows).reduce(0) { $0 + $1.rowHeight }
        let footer = hiddenCount > 0 ? IslandView.footerHeight : 0
        return CGSize(width: max(collapsedWidth, 400), height: barHeight + rows + footer + 10)
    }
}
