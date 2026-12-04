import SwiftUI
import Charts
import OfferboundCore

/// Progress: readiness over time (drag to scrub), the week in numbers, mastery mix, domains, mock history.
struct ProgressTabView: View {
    @Environment(AppModel.self) private var model
    @State private var range: Range = .month

    enum Range: String, CaseIterable, Identifiable {
        case week = "Week", month = "Month", quarter = "90 days"
        var id: Self { self }
        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .quarter: 90
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Progress")
                            .font(.largeTitle.bold())
                            .foregroundStyle(Palette.ink)
                            .padding(.top, 8)
                            .entrance(0)
                        if let planner = model.planner {
                            Picker("Range", selection: $range.animation(Motion.smooth)) {
                                ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .entrance(1)
                            TrendCard(trend: planner.readinessTrend(days: range.days), target: model.profile?.targetReadiness ?? 75)
                                .entrance(2)
                            StatGrid(log: model.log, mocks: model.mocks.count).entrance(3)
                            MasteryBar(counts: planner.masteryCounts()).entrance(4)
                            DomainList(domains: model.path).entrance(5)
                            if !model.mocks.isEmpty {
                                MockHistory(sessions: model.mocks).entrance(6)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
    }
}

// MARK: - Trend

private struct TrendCard: View {
    let trend: [(day: Date, value: Int)]
    let target: Int
    @State private var selected: Date?

    private struct Point: Identifiable {
        let day: Date
        let value: Int
        var id: Date { day }
    }

    private var points: [Point] { trend.map { Point(day: $0.day, value: $0.value) } }
    private var current: Int { trend.last?.value ?? 0 }
    private var change: Int { current - (trend.first?.value ?? current) }
    private var shown: Point? {
        guard let selected else { return nil }
        return points.min { abs($0.day.timeIntervalSince(selected)) < abs($1.day.timeIntervalSince(selected)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(shown.map { $0.day.formatted(.dateTime.month(.abbreviated).day()) } ?? "Readiness")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.sub)
                        .contentTransition(.opacity)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(shown?.value ?? current)")
                            .font(.score(44))
                            .foregroundStyle(Palette.ink)
                            .contentTransition(.numericText(value: Double(shown?.value ?? current)))
                        if shown == nil && change != 0 {
                            Chip(text: "\(change > 0 ? "↑" : "↓") \(abs(change))", tone: change > 0 ? .green : .coral)
                        }
                    }
                }
                Spacer()
                Label("\(target)", systemImage: "flag.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.coralText)
            }
            .animation(Motion.snappy, value: shown?.value)

            Chart {
                ForEach(points) { point in
                    AreaMark(x: .value("Day", point.day, unit: .day), y: .value("Readiness", point.value))
                        .foregroundStyle(LinearGradient(colors: [Palette.ink.opacity(0.18), Palette.ink.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Day", point.day, unit: .day), y: .value("Readiness", point.value))
                        .foregroundStyle(Palette.ink)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(Palette.coral.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                if let shown {
                    RuleMark(x: .value("Day", shown.day, unit: .day))
                        .foregroundStyle(Palette.ring)
                    PointMark(x: .value("Day", shown.day, unit: .day), y: .value("Readiness", shown.value))
                        .symbolSize(90)
                        .foregroundStyle(Palette.ink)
                } else if let last = points.last {
                    PointMark(x: .value("Day", last.day, unit: .day), y: .value("Readiness", last.value))
                        .symbolSize(70)
                        .foregroundStyle(Palette.coral)
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 50, 100]) { _ in
                    AxisGridLine().foregroundStyle(Palette.line)
                    AxisValueLabel().foregroundStyle(Palette.faint)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Palette.faint)
                }
            }
            .chartXSelection(value: $selected)
            .sensoryFeedback(.selection, trigger: shown?.day)
            .frame(height: 180)
        }
        .padding(20)
        .cardSurface(radius: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Readiness \(current), \(change >= 0 ? "up" : "down") \(abs(change)), target \(target)")
    }
}

// MARK: - Numbers

private struct StatGrid: View {
    let log: PracticeLog
    let mocks: Int

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Tile(systemImage: "flame.fill", tint: Palette.coral, value: log.streak(), label: "day streak")
            Tile(systemImage: "waveform", tint: Palette.ink, value: log.activity(days: 7).reduce(0) { $0 + $1.answers }, label: "answers this week")
            Tile(systemImage: "timer", tint: Palette.ink, value: log.minutesThisWeek(), label: "minutes this week")
            Tile(systemImage: "person.wave.2.fill", tint: Palette.ink, value: mocks, label: "mock interviews")
        }
    }
}

private struct Tile: View {
    let systemImage: String
    let tint: Color
    let value: Int
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(tint)
            RollingNumber(value: value, font: .score(30))
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(.footnote)
                .foregroundStyle(Palette.sub)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22, sheen: false)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Mastery

private struct MasteryBar: View {
    let counts: [KnowledgePoint.State: Int]
    @State private var grown = false

    private struct Segment: Identifiable {
        let state: KnowledgePoint.State
        let title: String
        let color: Color
        var id: KnowledgePoint.State { state }
    }

    private let order: [Segment] = [
        .init(state: .solid, title: "Solid", color: Palette.green),
        .init(state: .familiar, title: "Familiar", color: Palette.ink),
        .init(state: .weak, title: "Weak", color: Palette.coral),
        .init(state: .new, title: "New", color: Palette.mute),
    ]

    var body: some View {
        let total = max(counts.values.reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 14) {
            Text("Knowledge points").font(.headline).foregroundStyle(Palette.ink)
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(order) { segment in
                        let n = counts[segment.state] ?? 0
                        if n > 0 {
                            Capsule()
                                .fill(segment.color)
                                .frame(width: max(6, (geo.size.width - 9) * Double(n) / Double(total) * (grown || segment.state == .new ? 1 : 0.02)))
                        }
                    }
                }
            }
            .frame(height: 12)
            HStack(spacing: 14) {
                ForEach(order) { segment in
                    HStack(spacing: 5) {
                        Circle().fill(segment.color).frame(width: 8, height: 8)
                        Text("\(counts[segment.state] ?? 0)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                        Text(segment.title).font(.subheadline).foregroundStyle(Palette.sub)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
        .onAppear { withAnimation(Motion.fill.delay(0.2)) { grown = true } }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Domains

private struct DomainList: View {
    let domains: [DomainProgress]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Domains").font(.headline).foregroundStyle(Palette.ink).padding(.bottom, 8)
            ForEach(Array(domains.enumerated()), id: \.element.id) { index, domain in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(domain.name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                        Spacer(minLength: 12)
                        Text("\(domain.percent)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(domain.percent == 0 ? Palette.sub : Palette.ink)
                            .contentTransition(.numericText())
                    }
                    ProgressBar(value: Double(domain.percent) / 100, tint: domain.weakCount > 0 ? Palette.coral : Palette.ink)
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
                if index < domains.count - 1 { Rectangle().fill(Palette.line).frame(height: 1) }
            }
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
    }
}

// MARK: - Mocks

private struct MockHistory: View {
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
                        Text("\(session.questionIDs.count) questions · \(session.minutes) min")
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
}
