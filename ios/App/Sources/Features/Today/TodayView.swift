import SwiftUI
import OfferboundCore

struct TodayView: View {
    let snapshot: TodaySnapshot
    @State private var showRoles = false

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header.entrance(0)
                    ReadinessCard(readiness: snapshot.readiness).entrance(1)
                    if let next = snapshot.upNext {
                        UpNextCard(item: next).entrance(2)
                    }
                    planHeader.padding(.top, 10).entrance(3)
                    PlanList(items: snapshot.later).entrance(4)
                    MockInterviewCard().padding(.top, 8).entrance(5)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showRoles) {
            RoleSheet(roles: SampleData.roles, activeID: snapshot.role.id)
                .presentationDetents([.medium])
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.sub)
                Text("Today")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            RolePill(role: snapshot.role) { showRoles = true }
            AvatarButton()
        }
        .padding(.horizontal, 4)
        .padding(.top, 8)
    }

    private var planHeader: some View {
        HStack {
            Text("Today's plan").font(.headline).foregroundStyle(Palette.ink)
            Spacer()
            SegmentBar(done: snapshot.doneCount, total: snapshot.plan.count)
            Text("\(snapshot.doneCount) of \(snapshot.plan.count)")
                .font(.footnote)
                .foregroundStyle(Palette.sub)
        }
        .padding(.horizontal, 6)
    }
}

private struct ReadinessCard: View {
    let readiness: Readiness

    var body: some View {
        HStack(spacing: 20) {
            ReadinessRing(value: readiness.fraction, target: readiness.targetFraction, label: readiness.current)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(readiness.daysLeft)")
                        .font(.system(size: 52, weight: .bold))
                        .monospacedDigit()
                    Text("days left").font(.subheadline).foregroundStyle(Palette.sub)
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

private struct UpNextCard: View {
    let item: PlanItem

    var body: some View {
        Button {} label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if item.isWeak { Chip(text: "Weak", tone: .coral) }
                        Chip(text: "\(item.minutes) min")
                    }
                    Text(item.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Text("\(item.domain) · up next")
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

private struct PlanList: View {
    let items: [PlanItem]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 12) {
                    EmptyRadio()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink)
                        Text(item.domain).font(.caption).foregroundStyle(Palette.sub)
                    }
                    Spacer()
                    Text("\(item.minutes) min").font(.footnote).foregroundStyle(Palette.faint)
                }
                .frame(minHeight: 54)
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

/// Always dark, like stepping into the interview room.
private struct MockInterviewCard: View {
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Mock interview").font(.headline)
                Text("With Alex · 15 min · 1 free").font(.footnote).foregroundStyle(Color(white: 0.65))
            }
            Spacer()
            Button {} label: {
                Text("Start")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .frame(height: 42)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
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
    TodayView(snapshot: SampleData.today)
}
