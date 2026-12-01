import Charts
import SwiftUI

struct SavingsTrendChart: View {
    let points: [SavingsChartPoint]

    @State private var zeroLocation: CGFloat?

    var body: some View {
        Chart(points) { point in
            AreaMark(
                x: .value("Date", point.date),
                y: .value("Total", point.total)
            )
            .foregroundStyle(trendStyle)
            .alignsMarkStylesWithPlotArea()
            .opacity(0.2)

            LineMark(
                x: .value("Date", point.date),
                y: .value("Total", point.total)
            )
            .foregroundStyle(trendStyle)
            .alignsMarkStylesWithPlotArea()

            PointMark(
                x: .value("Date", point.date),
                y: .value("Total", point.total)
            )
            .foregroundStyle(point.color)
            .symbolSize(points.count == 1 ? 90 : 45)
        }
        .chartBackground { proxy in
            GeometryReader { _ in
                Color.clear.onChange(of: zeroLocation(in: proxy), initial: true) { _, location in
                    zeroLocation = location
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) {
                AxisGridLine()
                AxisTick()
                AxisValueLabel(format: CurrencyFormatter.currencyStyle())
            }
        }
        .frame(height: 240)
    }

    private var trendStyle: AnyShapeStyle {
        guard let zeroLocation else { return AnyShapeStyle(Color.gray) }

        // Duplicate stops put the color change exactly on the chart's zero line.
        return AnyShapeStyle(LinearGradient(
            stops: [
                .init(color: .green, location: 0),
                .init(color: .green, location: zeroLocation),
                .init(color: .red, location: zeroLocation),
                .init(color: .red, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        ))
    }

    private func zeroLocation(in proxy: ChartProxy) -> CGFloat? {
        let height = proxy.plotSize.height
        guard height > 0, let zeroY = proxy.position(forY: 0.0) else { return nil }
        return min(max(zeroY / height, 0), 1)
    }
}

struct SavingsChartPoint: Identifiable {
    let date: Date
    let total: Double

    var id: Date { date }

    fileprivate var color: Color {
        if total > 0 { return .green }
        if total < 0 { return .red }
        return .gray
    }
}
