import SwiftUI
import Charts
import OfferboundCore

/// Past mock interviews: the score trend, then the latest few, each opening its report.
struct MockHistory: View {
    let sessions: [MockSession]
    @Environment(AppModel.self) private var model
    @State private var opened: Opened?

    private struct Opened: Identifiable {
        let id: UUID
        let report: MockInterview.Report
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mock interviews").font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                if sessions.count > 1 {
                    let scores = Array(sessions.prefix(10).reversed().map(\.score))
                    Chart(scores.indices, id: \.self) { i in
                        LineMark(x: .value("#", i), y: .value("Score", scores[i]))
                            .foregroundStyle(Palette.coral)
                            .interpolationMethod(.monotone)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartYScale(domain: 0...100)
                    .frame(width: 70, height: 24)
                }
            }
            if sessions.count > 1 {
                let scores = sessions.map(\.score)
                HStack(spacing: 22) {
                    stat("\(sessions.count)", "interviews")
                    stat("\(scores.reduce(0, +) / scores.count)", "average")
                    stat("\(scores.max() ?? 0)", "best")
                }
            }
            ForEach(sessions.prefix(5)) { session in
                let report = session.report(in: model.library)
                Button {
                    if let report { opened = Opened(id: session.id, report: report) }
                } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.ink)
                        Text(([session.focus?.title, session.pressure?.title].compactMap { $0 } + ["\(session.minutes) min"]).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(Palette.sub)
                    }
                    Spacer()
                    Text("\(session.score)")
                        .font(.score(22))
                        .foregroundStyle(session.score >= 70 ? Palette.green : Palette.ink)
                    if report != nil {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.faint)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(report == nil)
                .accessibilityIdentifier("past-mock")
            }
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
        .fullScreenCover(item: $opened) { opened in
            MockReportView(report: opened.report) { self.opened = nil }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.score(22)).foregroundStyle(Palette.ink)
            Text(label).font(.caption).foregroundStyle(Palette.sub)
        }
        .accessibilityElement(children: .combine)
    }
}
