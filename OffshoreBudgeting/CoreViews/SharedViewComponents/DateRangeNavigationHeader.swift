import SwiftUI

struct DateRangeNavigationHeader: ViewModifier {
    let title: String
    let startDate: Date
    let endDate: Date
    var usesInlineDateRangeHeader = false

    private var subtitle: String {
        "\(AppDateFormat.abbreviatedDate(startDate)) – \(AppDateFormat.abbreviatedDate(endDate))"
    }

    private func intervalText(style: DateIntervalFormatter.Style) -> String {
        let formatter = DateIntervalFormatter()
        formatter.calendar = .autoupdatingCurrent
        formatter.locale = .autoupdatingCurrent
        formatter.dateStyle = style
        formatter.timeStyle = .none
        return formatter.string(from: startDate, to: endDate)
    }

    private var compactSubtitle: some View {
        ViewThatFits(in: .horizontal) {
            // Historical windows often cross years. Prefer numeric dates there,
            // including in older toolbars that measure their title at ideal width.
            Text(intervalText(style: Calendar.current.isDate(startDate, equalTo: endDate, toGranularity: .year)
                              ? .medium : .short)).fixedSize()
            Text(intervalText(style: .short)).fixedSize()
            Text(intervalText(style: .short))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(subtitle)
    }

    func body(content: Content) -> some View {
        if usesInlineDateRangeHeader {
            inlineHeader(content)
        } else {
            standardHeader(content)
        }
    }

    @ViewBuilder
    private func standardHeader(_ content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        // The main window owns both lines on Catalyst.
        content
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .background {
                MacDateRangeWindowSubtitle(title: title, subtitle: subtitle)
                    .frame(width: 0, height: 0)
            }
        #else
        if #available(iOS 26.0, *) {
            content
                .navigationTitle(title)
                .navigationSubtitle(intervalText(style: .medium))
                .toolbarTitleDisplayMode(.large)
                .toolbarRole(.navigationStack)
                .toolbar {
                    ToolbarItem(placement: .largeSubtitle) {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ToolbarItem(placement: .subtitle) { compactSubtitle }
                }
        } else {
            inlineHeader(content)
        }
        #endif
    }

    private func inlineHeader(_ content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 2) {
                        Text(title).font(.headline)
                        compactSubtitle
                    }
                    .accessibilityElement(children: .combine)
                }
            }
    }
}
