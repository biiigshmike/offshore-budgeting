import SwiftUI

struct BudgetDetailOverviewLayout: Layout {
    let twoColumnCardWidth: CGFloat
    let threeColumnCardWidth: CGFloat

    private let spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let idealWidth = 3 * threeColumnCardWidth + 2 * spacing
        let proposedWidth = proposal.width ?? idealWidth
        let width = proposedWidth.isFinite ? proposedWidth : idealWidth
        let rows = measureRows(width: width, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * spacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = measureRows(width: bounds.width, subviews: subviews)
        var y = bounds.minY

        for row in rows {
            var x = bounds.minX + row.cardWidth / 2
            let cardProposal = ProposedViewSize(width: row.cardWidth, height: row.height)
            for index in row.indices {
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .top, proposal: cardProposal)
                x += row.cardWidth + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        let indices: Range<Int>
        let cardWidth: CGFloat
        let height: CGFloat
    }

    private func measureRows(width: CGFloat, subviews: Subviews) -> [Row] {
        let columns: Int
        if width >= 3 * threeColumnCardWidth + 2 * spacing {
            columns = 3
        } else if width >= 2 * twoColumnCardWidth + spacing {
            columns = 2
        } else {
            columns = 1
        }

        return stride(from: subviews.startIndex, to: subviews.endIndex, by: columns).map { start in
            let indices = start..<min(start + columns, subviews.endIndex)
            let cardWidth = (width - CGFloat(indices.count - 1) * spacing) / CGFloat(indices.count)
            let cardProposal = ProposedViewSize(width: cardWidth, height: nil)
            let height = indices.map { subviews[$0].sizeThatFits(cardProposal).height }.max() ?? 0
            return Row(indices: indices, cardWidth: cardWidth, height: height)
        }
    }
}
