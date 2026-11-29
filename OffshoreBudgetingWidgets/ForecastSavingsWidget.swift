import SwiftUI
import WidgetKit

struct ForecastSavingsWidgetSnapshot: Codable, Hashable {
    let title: String
    let rangeStart: Date
    let rangeEnd: Date
    let projectedSavings: Double?
    let actualSavings: Double?
    let gapToProjected: Double?
    let statusLine: String
    let message: String?
}

struct ForecastSavingsWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: ForecastSavingsWidgetSnapshot?
}

extension ForecastSavingsWidgetSnapshot {
    static var placeholder: ForecastSavingsWidgetSnapshot {
        let start = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: .now)) ?? .now
        let end = Calendar.current.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? .now

        return ForecastSavingsWidgetSnapshot(
            title: "Forecast Savings",
            rangeStart: start,
            rangeEnd: end,
            projectedSavings: 640,
            actualSavings: 522,
            gapToProjected: -118,
            statusLine: "Forecast is currently on track.",
            message: nil
        )
    }
}

struct ForecastSavingsWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ForecastSavingsWidgetEntry {
        ForecastSavingsWidgetEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ForecastSavingsWidgetEntry) -> Void) {
        let entry = context.isPreview
            ? placeholder(in: context)
            : ForecastSavingsWidgetEntry(date: .now, snapshot: loadSnapshot())
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ForecastSavingsWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = loadSnapshot(asOf: now)
        var entries = [ForecastSavingsWidgetEntry(date: now, snapshot: snapshot)]
        entries.append(
            contentsOf: loadFutureTimelineSnapshots(after: now).map {
                ForecastSavingsWidgetEntry(date: $0.date, snapshot: $0.snapshot)
            }
        )

        let policy: TimelineReloadPolicy = entries.count > 1
            ? .atEnd
            : .after(WidgetTimelineSchedule.fallbackRefreshDate(afterRangeEnd: snapshot?.rangeEnd, now: now))

        completion(Timeline(entries: entries, policy: policy))
    }

    private func loadSnapshot(asOf date: Date? = nil) -> ForecastSavingsWidgetSnapshot? {
        guard let workspaceID = ForecastSavingsWidgetSnapshotStore.selectedWorkspaceID(), !workspaceID.isEmpty else {
            return nil
        }

        if let date {
            return ForecastSavingsWidgetSnapshotStore.loadBestSnapshot(workspaceID: workspaceID, asOf: date)
        }

        return ForecastSavingsWidgetSnapshotStore.load(workspaceID: workspaceID)
    }

    private func loadFutureTimelineSnapshots(after date: Date) -> [(date: Date, snapshot: ForecastSavingsWidgetSnapshot)] {
        guard let workspaceID = ForecastSavingsWidgetSnapshotStore.selectedWorkspaceID(), !workspaceID.isEmpty else {
            return []
        }

        return ForecastSavingsWidgetSnapshotStore.loadTimelineSnapshots(workspaceID: workspaceID)
            .filter { WidgetTimelineSchedule.isFutureEntryDate($0.date, after: date) }
            .prefix(16)
            .map { $0 }
    }
}

struct ForecastSavingsWidget: Widget {
    static let kind = "ForecastSavingsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ForecastSavingsWidgetProvider()) { entry in
            ForecastSavingsWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Forecast Savings")
        .description("See projected end-of-month savings at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct ForecastSavingsWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ForecastSavingsWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                rectangularBody
            case .systemMedium:
                mediumBody
            default:
                smallBody
            }
        }
        .widgetURL(OffshoreWidgetDeepLink.openForecastSavingsURL)
        .containerBackground(.background, for: .widget)
    }

    private var snapshot: ForecastSavingsWidgetSnapshot {
        entry.snapshot ?? .placeholder
    }

    private var rangeText: String {
        widgetCompactDateRangeText(start: snapshot.rangeStart, end: snapshot.rangeEnd)
    }

    private var projectedText: String {
        amountText(snapshot.projectedSavings)
    }

    private var actualText: String {
        amountText(snapshot.actualSavings)
    }

    private var gapText: String {
        amountText(snapshot.gapToProjected)
    }

    private var currentProgressLine: some View {
        ViewThatFits(in: .horizontal) {
            Text("Current Progress: \(actualText)")
                .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 0) {
                Text("Current Progress")
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(actualText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Current Progress"))
        .accessibilityValue(Text(actualText))
        .privacySensitive()
    }

    private var smallBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            smallHeader

            if let message = snapshot.message {
                Text(message)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            } else {
                Text(projectedText)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text("Projected")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 0)

                currentProgressLine
                    .font(.caption)
            }
        }
        .padding(12)
    }

    private var smallHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(widgetLocalized(snapshot.title))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)

            Text(rangeText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .allowsTightening(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var mediumBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeaderView(
                title: widgetLocalized(snapshot.title),
                periodToken: "",
                rangeText: rangeText,
                style: .singleLine
            )

            if let message = snapshot.message {
                Text(message)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            } else {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(projectedText)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("projected")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    summaryPill(title: "Current Progress", value: actualText)
                    summaryPill(title: "Gap", value: gapText)
                }

                Text(widgetLocalized(snapshot.statusLine))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(14)
    }

    private var rectangularBody: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let message = snapshot.message {
                rectangularHeading(Text(widgetLocalized(snapshot.title)))
                Text(message)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
            } else {
                ViewThatFits(in: .horizontal) {
                    VStack(alignment: .leading, spacing: 3) {
                        rectangularHeading(Text(widgetLocalized(snapshot.title)))
                        Text("\(projectedText) projected")
                            .font(.headline.weight(.bold))
                            .fixedSize(horizontal: true, vertical: false)
                            .privacySensitive()
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        rectangularHeading(Text("Projected Savings"))
                        Text(projectedText)
                            .font(.headline.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .privacySensitive()
                    }
                }

                currentProgressLine
                    .font(.caption2)
            }
        }
    }

    private func rectangularHeading(_ title: Text) -> some View {
        title
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private func summaryPill(title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private func amountText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return NumberFormatter.localizedString(from: NSNumber(value: value), number: .currency)
    }
}
