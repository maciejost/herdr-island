import HerdrIslandCore
import SwiftUI

extension Phase {
    var label: String {
        switch self {
        case .blocked: "Needs you"
        case .done: "Done"
        case .working: "Working"
        }
    }

    var symbol: String {
        switch self {
        case .blocked: "exclamationmark.circle.fill"
        case .done: "checkmark.circle.fill"
        case .working: "circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .blocked: .orange
        case .done: .white
        case .working: .green
        }
    }
}

struct IslandView: View {
    static let wingWidth: CGFloat = 84
    static let rowHeight: CGFloat = 46
    static let subagentHeight: CGFloat = 20
    static let subagentPadding: CGFloat = 6
    static let footerHeight: CGFloat = 20
    static let borderWidth: CGFloat = 2

    let model: IslandModel
    let onSelect: (IslandItem) -> Void

    var body: some View {
        let shape = UnevenRoundedRectangle(
            bottomLeadingRadius: model.isExpanded ? 22 : 11,
            bottomTrailingRadius: model.isExpanded ? 22 : 11,
            style: .continuous
        )
        VStack(spacing: 0) {
            if let lead = model.lead {
                header(lead).frame(height: model.barHeight)
                if model.isExpanded { rows }
            }
        }
        .frame(width: model.size.width, height: model.size.height, alignment: .top)
        .background(.black)
        .clipShape(shape)
        .overlay {
            if model.lead == .blocked {
                // Drawn inside the edge, with the top line pushed off the screen.
                shape.strokeBorder(.orange, lineWidth: Self.borderWidth)
                    .padding(.top, -Self.borderWidth)
                    .blinking()
            }
        }
        .contentShape(shape)
        .contextMenu { Button("Quit Herdr Island") { NSApp.terminate(nil) } }
        .opacity(model.items.isEmpty ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private func header(_ phase: Phase) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                StatusIcon(phase: phase)
                if model.leadCount > 1 {
                    Text("\(model.leadCount)").monospacedDigit()
                }
            }
            .frame(width: Self.wingWidth)
            Spacer(minLength: 0)
            Text(phase.label)
                .lineLimit(1)
                .frame(width: Self.wingWidth)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(phase.color)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.items.prefix(IslandModel.maxRows)) { item in
                Button { onSelect(item) } label: { AgentRow(item: item) }
                    .buttonStyle(RowButtonStyle())
            }
            if model.hiddenCount > 0 {
                Text("+\(model.hiddenCount) more")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(height: Self.footerHeight)
            }
        }
        .padding(.horizontal, 8)
        .transition(.opacity)
    }
}

private struct RowButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                .white.opacity(configuration.isPressed ? 0.24 : isHovered ? 0.14 : 0),
                in: .rect(cornerRadius: 12, style: .continuous)
            )
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

private struct AgentRow: View {
    let item: IslandItem

    var body: some View {
        VStack(spacing: 0) {
            agent.frame(height: IslandView.rowHeight)
            ForEach(item.visibleSubagents) { SubagentLine(subagent: $0) }
            if item.hiddenSubagentCount > 0 {
                Text("+\(item.hiddenSubagentCount) more")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 26 + 14)
                    .frame(height: IslandView.subagentHeight)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: item.rowHeight, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    private var agent: some View {
        HStack(spacing: 10) {
            StatusIcon(phase: item.phase)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                Text(item.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(item.phase.label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(item.phase.color)
                if let since = item.since { ElapsedTime(since: since) }
            }
            .fixedSize()
        }
    }
}

private struct SubagentLine: View {
    let subagent: Subagent

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(subagent.isActive ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .frame(width: 6, height: 6)
            Text(subagent.title)
                .foregroundStyle(.white.opacity(0.8))
            if let kind = subagent.kind {
                Text(kind).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            ElapsedTime(since: subagent.startedAt)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .padding(.leading, 26)
        .frame(height: IslandView.subagentHeight)
    }
}

private struct ElapsedTime: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { context in
            Text(elapsed(context.date.timeIntervalSince(since)))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func elapsed(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h \(seconds / 60 % 60)m"
    }
}

private struct StatusIcon: View {
    let phase: Phase

    var body: some View {
        let icon = Image(systemName: phase.symbol)
            .foregroundStyle(phase.color)
            .imageScale(phase == .working ? .small : .large)
            .accessibilityLabel(phase.label)
        if phase == .blocked { icon.blinking() } else { icon }
    }
}

private extension View {
    func blinking() -> some View {
        phaseAnimator([1.0, 0.15]) { view, opacity in
            view.opacity(opacity)
        } animation: { _ in .easeInOut(duration: 0.5) }
    }
}
