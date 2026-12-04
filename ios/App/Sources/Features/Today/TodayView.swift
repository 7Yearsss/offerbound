import SwiftUI
import OfferboundCore

/// Today: readiness, the one thing to do next, the rest of the day's plan, and the mock interview.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var showRoles = false
    @State private var practising: Practice?
    @State private var showMock = false
    @State private var showSettings = false

    private struct Practice: Identifiable {
        let point: ContentBundle.Point
        let question: ContentBundle.Question
        var id: String { point.id + "/" + question.id }
    }

    var body: some View {
        let snapshot = model.today ?? SampleData.today
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(snapshot).entrance(0)
                    ReadinessCard(readiness: snapshot.readiness, activity: model.log.activity(days: 7)).entrance(1)
                    if let next = snapshot.upNext {
                        UpNextCard(item: next) { open(next.id) }
                            .entrance(2)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .scale(scale: 0.95).combined(with: .opacity)))
                            .id(next.id)
                    } else if !snapshot.plan.isEmpty {
                        DayDoneCard(streak: model.log.streak()).entrance(2)
                    }
                    planHeader(snapshot).padding(.top, 10).entrance(3)
                    PlanList(items: snapshot.plan.filter { $0.id != snapshot.upNext?.id }) { open($0) }
                        .entrance(4)
                    MockInterviewCard(lastScore: model.mocks.first?.score) { showMock = true }.padding(.top, 8).entrance(5)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(Motion.smooth, value: snapshot.plan)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showRoles) {
            RoleSheet(roles: [snapshot.role], activeID: snapshot.role.id)
                .presentationDetents([.medium])
        }
        .fullScreenCover(isPresented: $showMock) { MockRoomView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(item: $practising) { practice in
            PracticeFlowView(point: practice.point, question: practice.question)
        }
    }

    private func open(_ pointID: String) {
        guard let point = model.point(pointID), let question = model.nextQuestion(in: point) else { return }
        practising = Practice(point: point, question: question)
    }

    private func header(_ snapshot: TodaySnapshot) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.sub)
                    StreakChip(days: model.log.streak(), active: model.log.practisedToday())
                }
                Text("Today")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            RolePill(role: snapshot.role) { showRoles = true }
            AvatarButton { showSettings = true }
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    private func planHeader(_ snapshot: TodaySnapshot) -> some View {
        HStack {
            Text("Today's plan").font(.headline).foregroundStyle(Palette.ink)
            Spacer()
            SegmentBar(done: snapshot.doneCount, total: snapshot.plan.count)
            Text("\(snapshot.doneCount) of \(snapshot.plan.count)")
                .font(.footnote)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(Palette.sub)
        }
        .padding(.horizontal, 6)
    }
}

/// Flame and day count; dim until today's first answer.
private struct StreakChip: View {
    let days: Int
    let active: Bool

    var body: some View {
        if days > 0 {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill")
                    .symbolEffect(.bounce, value: active)
                Text("\(days)").monospacedDigit().contentTransition(.numericText())
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(active ? Palette.coralText : Palette.faint)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(active ? Palette.tint : Palette.chip, in: Capsule())
            .accessibilityLabel("\(days) day streak")
        }
    }
}

private struct ReadinessCard: View {
    let readiness: Readiness
    let activity: [(day: Date, answers: Int)]

    var body: some View {
        HStack(spacing: 20) {
            ReadinessRing(value: readiness.fraction, target: readiness.targetFraction, label: readiness.current)
            VStack(alignment: .leading, spacing: 10) {
                if let days = readiness.daysLeft {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(days)")
                            .font(.system(size: 52, weight: .bold))
                            .monospacedDigit()
                        Text(days == 1 ? "day left" : "days left").font(.subheadline).foregroundStyle(Palette.sub)
                    }
                } else {
                    WeekBars(activity: activity).frame(height: 44)
                }
                Label {
                    Text("Target \(readiness.target)")
                } icon: {
                    Circle().fill(Palette.coral).frame(width: 8, height: 8)
                }
                .font(.footnote)
                .foregroundStyle(Palette.sub)
                if readiness.weeklyChange != 0 {
                    Chip(text: "\(readiness.weeklyChange > 0 ? "↑" : "↓") \(abs(readiness.weeklyChange)) this week",
                         tone: readiness.weeklyChange > 0 ? .green : .coral)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.ink)
        .padding(20)
        .cardSurface(radius: 30)
        .accessibilityElement(children: .combine)
    }
}

/// Seven small bars, today on the right.
private struct WeekBars: View {
    let activity: [(day: Date, answers: Int)]
    @State private var grown = false

    var body: some View {
        let peak = max(activity.map(\.answers).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(activity.enumerated()), id: \.offset) { index, entry in
                Capsule()
                    .fill(index == activity.count - 1 ? Palette.coral : Palette.ink.opacity(entry.answers > 0 ? 0.8 : 0.12))
                    .frame(width: 8, height: grown ? max(6, 44 * Double(entry.answers) / Double(peak)) : 6)
                    .animation(Motion.bouncy.delay(Double(index) * 0.04), value: grown)
            }
        }
        .onAppear { grown = true }
        .accessibilityLabel("\(activity.reduce(0) { $0 + $1.answers }) answers this week")
    }
}

private struct UpNextCard: View {
    let item: PlanItem
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if item.isWeak { Chip(text: "Weak", tone: .coral) }
                        Chip(text: "\(item.minutes) min")
                    }
                    Text(item.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                    Text(item.domain)
                        .font(.footnote)
                        .foregroundStyle(Palette.sub)
                }
                Spacer(minLength: 0)
                PlayOrb()
            }
            .padding(.vertical, 18)
            .padding(.leading, 20)
            .padding(.trailing, 18)
            .cardSurface(radius: 26)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Up next: \(item.title), \(item.minutes) minutes")
    }
}

private struct DayDoneCard: View {
    let streak: Int
    @State private var pop = false

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 40))
                .foregroundStyle(Palette.green)
                .symbolEffect(.bounce, value: pop)
            VStack(alignment: .leading, spacing: 4) {
                Text("Day done").font(.title3.weight(.semibold)).foregroundStyle(Palette.ink)
                if streak > 1 {
                    Text("\(streak) days in a row").font(.subheadline).foregroundStyle(Palette.sub)
                }
            }
            Spacer()
        }
        .padding(20)
        .cardSurface(radius: 26)
        .onAppear { pop = true }
        .sensoryFeedback(.success, trigger: pop)
    }
}

private struct PlanList: View {
    let items: [PlanItem]
    let open: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button { open(item.id) } label: {
                    HStack(spacing: 12) {
                        if item.isDone {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Palette.green)
                                .transition(.scale.combined(with: .opacity))
                        } else {
                            EmptyRadio()
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(item.isDone ? Palette.sub : Palette.ink)
                                .strikethrough(item.isDone, color: Palette.faint)
                            HStack(spacing: 4) {
                                if item.isWeak && !item.isDone { Circle().fill(Palette.coral).frame(width: 5, height: 5) }
                                Text(item.domain).font(.caption).foregroundStyle(Palette.sub)
                            }
                        }
                        Spacer()
                        Text("\(item.minutes) min").font(.footnote).foregroundStyle(Palette.faint)
                    }
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                if index < items.count - 1 {
                    Rectangle().fill(Palette.line).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .cardSurface(radius: 22, sheen: false)
    }
}

private struct MockInterviewCard: View {
    let lastScore: Int?
    let start: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Mock interview").font(.headline)
                Text(lastScore.map { "With Alex · last \($0)" } ?? "With Alex · 10–25 min")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Color(white: 0.65))
            }
            Spacer()
            Button(action: start) {
                Text("Start")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .frame(height: 42)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("start-mock")
        }
        .foregroundStyle(Color(white: 0.96))
        .padding(18)
        .background {
            ZStack {
                Palette.mockBackground
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.27, green: 0.38, blue: 0.55).opacity(0.75), .clear], center: .center, startRadius: 0, endRadius: 140))
                    .frame(width: 280, height: 280)
                    .offset(x: -140, y: -90)
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.91, green: 0.33, blue: 0.23).opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: 110))
                    .frame(width: 220, height: 220)
                    .offset(x: 150, y: 70)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
        .environment(\.colorScheme, .dark)
    }
}

#Preview {
    TodayView().environment(AppModel.live())
}
