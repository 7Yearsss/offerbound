import SwiftUI
import OfferboundCore

/// Today: one obvious next step. The countdown and readiness in a line, then the next thing to do (a mock
/// interview when one is due), then the rest of the day's plan. Trends live on Progress.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var showRoles = false
    @State private var practising: Practice?

    private struct Practice: Identifiable {
        let point: ContentBundle.Point
        let question: ContentBundle.Question
        var id: String { point.id + "/" + question.id }
    }

    var body: some View {
        let snapshot = model.today ?? SampleData.today
        let due = MockDue(mocks: model.mocks, answers: model.log.attempts.count, daysLeft: snapshot.readiness.daysLeft)
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(snapshot).entrance(0)
                    CountdownCard(readiness: snapshot.readiness).entrance(1)
                    if due != nil || snapshot.upNext != nil {
                        Text("UP NEXT")
                            .font(.caption.weight(.semibold))
                            .tracking(0.4)
                            .foregroundStyle(Palette.sub)
                            .padding(.horizontal, 6)
                            .padding(.top, 6)
                            .entrance(2)
                    }
                    if let due {
                        MockDueCard(due: due, setup: Preferences.mockSetup) { Router.shared.pending = .mock }
                            .entrance(2)
                    } else if let next = snapshot.upNext {
                        UpNextCard(item: next) { open(next.id) }
                            .entrance(2)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .scale(scale: 0.95).combined(with: .opacity)))
                            .id(next.id)
                    } else if !snapshot.plan.isEmpty {
                        DayDoneCard(streak: model.log.streak()).entrance(2)
                    }
                    planHeader(snapshot).padding(.top, 10).entrance(3)
                    PlanList(items: snapshot.plan.filter { due != nil || $0.id != snapshot.upNext?.id }) { open($0) }
                        .entrance(4)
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

/// Days left and readiness against the target, in one line.
private struct CountdownCard: View {
    let readiness: Readiness

    var body: some View {
        HStack(spacing: 14) {
            if let days = readiness.daysLeft {
                Text("\(days)")
                    .font(.score(30))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(days == 1 ? "day to your\ninterview" : "days to your\ninterview")
                    .font(.footnote)
                    .foregroundStyle(Palette.sub)
                    .fixedSize()
                Rectangle().fill(Palette.line).frame(width: 1).frame(maxHeight: 36)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    (Text("Readiness ").foregroundStyle(Palette.sub)
                     + Text("\(readiness.current)").bold().foregroundStyle(Palette.ink)
                     + Text(" / \(readiness.target)").foregroundStyle(Palette.sub))
                        .font(.footnote)
                        .monospacedDigit()
                    if readiness.weeklyChange != 0 {
                        Text("\(readiness.weeklyChange > 0 ? "↑" : "↓") \(abs(readiness.weeklyChange))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(readiness.weeklyChange > 0 ? Palette.green : Palette.coralText)
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.mute)
                        Capsule().fill(Palette.ink).frame(width: geo.size.width * min(1, readiness.fraction))
                        Capsule().fill(Palette.coral)
                            .frame(width: 2, height: 12)
                            .offset(x: geo.size.width * min(1, readiness.targetFraction) - 1)
                    }
                }
                .frame(height: 6)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .cardSurface(radius: 22, sheen: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([readiness.daysLeft.map { "\($0) days to your interview" }, "Readiness \(readiness.current) of \(readiness.target)"].compactMap { $0 }.joined(separator: ", "))
    }
}

/// When a mock interview should be the next thing: three days after the last one, or every other day in the
/// final week; the first one once there are a few answers to build on.
struct MockDue: Equatable {
    let message: String

    init?(mocks: [MockSession], answers: Int, daysLeft: Int?, now: Date = .now, calendar: Calendar = .current) {
        guard let last = mocks.first else {
            guard answers >= 5 else { return nil }
            message = "You've practised enough for a first mock. Run one with Alex."
            return
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last.date), to: calendar.startOfDay(for: now)).day ?? 0
        let gap = (daysLeft ?? .max) <= 7 ? 2 : 3
        guard days >= gap else { return nil }
        message = "It's been \(days) days since your last mock. Run one with Alex."
    }
}

/// Up next when a mock is due: the same glows as Alex's card on Interview, and one button.
private struct MockDueCard: View {
    let due: MockDue
    let setup: MockInterview.Setup
    let start: () -> Void

    var body: some View {
        Button(action: start) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Chip(text: "Mock interview", tone: .coral)
                    Chip(text: "\(setup.length.rawValue) min · \(setup.pressure.title)")
                }
                Text(due.message)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                Text("\(setup.focus.title): \(setup.focus.detail)")
                    .font(.footnote)
                    .foregroundStyle(Palette.sub)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                Label("Start mock", systemImage: "phone.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Palette.ink, in: Capsule())
                    .padding(.top, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Palette.glowCoral, .clear], center: .center, startRadius: 0, endRadius: 150))
                        .frame(width: 300, height: 300)
                        .offset(x: 150, y: -120)
                    Circle()
                        .fill(RadialGradient(colors: [Palette.glowBlue, .clear], center: .center, startRadius: 0, endRadius: 130))
                        .frame(width: 260, height: 260)
                        .offset(x: -150, y: 110)
                }
                .blur(radius: 10)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .accessibilityHidden(true)
            }
            .cardSurface(radius: 28, sheen: false)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("mock-due")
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
                                if item.fromMock && !item.isDone {
                                    Text("From last mock").font(.caption.weight(.medium)).foregroundStyle(Palette.coralText)
                                } else {
                                    if item.isWeak && !item.isDone { Circle().fill(Palette.coral).frame(width: 5, height: 5) }
                                    Text(item.domain).font(.caption).foregroundStyle(Palette.sub)
                                }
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

#Preview {
    TodayView().environment(AppModel.live())
}
