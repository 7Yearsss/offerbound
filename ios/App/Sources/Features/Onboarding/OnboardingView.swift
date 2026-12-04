import SwiftUI
import OfferboundCore

/// First run: role, job post, focus, interview date, self rating, then the starter plan.
/// One question per screen, the main action always in the same place at the bottom.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var step: Step = .welcome
    @State private var forward = true
    @State private var roleID = "backend"
    @State private var level: Role.Level = .mid
    @State private var jobPost = ""
    @State private var hasDate = true
    @State private var date = Calendar.current.date(byAdding: .day, value: 21, to: .now) ?? .now
    @State private var ratings: [String: Int] = [:]
    @State private var shares: [FocusMix.Share] = []
    @FocusState private var editingPost: Bool

    enum Step: Int, CaseIterable, Comparable {
        case welcome, role, jobPost, focus, date, ratings, plan
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    private var track: ContentBundle.Track? { model.library.track(RoleOption.all.first { $0.id == roleID }?.trackID ?? "backend") }

    /// Domains that have something to practise today.
    private var domains: [ContentBundle.Domain] {
        (track?.domains ?? []).filter { $0.points.contains(where: \.available) }
    }

    private var profile: UserProfile {
        let percents = Dictionary(uniqueKeysWithValues: shares.map { ($0.id, Double(max($0.percent, 1))) })
        return UserProfile(
            roleID: roleID,
            trackID: track?.id ?? "backend",
            level: level,
            interviewDate: hasDate ? date : nil,
            selfRatings: ratings,
            focus: percents,
            jobPost: jobPost
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome { topBar.transition(.opacity) }
            ZStack {
                page
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                    ))
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .clipped()
            // Lists scroll under a short fade instead of behind the button.
            bottomBar
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(alignment: .top) {
                    LinearGradient(colors: [Palette.paper.opacity(0), Palette.paper], startPoint: .top, endPoint: .bottom)
                        .frame(height: 32)
                        .offset(y: -32)
                        .allowsHitTesting(false)
                }
        }
        .background { AmbientBackground() }
        .motion(Motion.smooth, value: step)
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 14) {
            CircleIconButton(systemImage: "chevron.left", label: "Back", style: .glass, size: 40) { go(-1) }
            HStack(spacing: 4) {
                ForEach(Step.allCases.dropFirst(), id: \.self) { s in
                    Capsule()
                        .fill(s <= step ? Palette.ink : Palette.mute)
                        .frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue) of \(Step.allCases.count - 1)")
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var bottomBar: some View {
        switch step {
        case .welcome:
            PrimaryButton(title: "Get started") { go(1) }
        case .jobPost:
            HStack(spacing: 10) {
                if jobPost.isEmpty {
                    PrimaryButton(title: "Skip", style: .quiet) { go(1) }
                }
                PrimaryButton(title: jobPost.isEmpty ? "Paste" : "Continue", systemImage: jobPost.isEmpty ? "doc.on.clipboard" : nil) {
                    if jobPost.isEmpty { pasteJobPost() } else { go(1) }
                }
            }
            .motion(Motion.snappy, value: jobPost.isEmpty)
        case .ratings:
            PrimaryButton(title: "Build my plan", systemImage: "sparkles") { go(1) }
                .disabled(ratings.count < domains.count)
                .opacity(ratings.count < domains.count ? 0.4 : 1)
        case .plan:
            PrimaryButton(title: "Start practising", style: .coral) { finish() }
        default:
            PrimaryButton(title: "Continue") { go(1) }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .welcome: WelcomePage()
        case .role: rolePage
        case .jobPost: jobPostPage
        case .focus: focusPage
        case .date: datePage
        case .ratings: ratingsPage
        case .plan: PlanPage(plan: StarterPlan.make(profile: profile, library: model.library))
        }
    }

    // MARK: Pages

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.display)
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .entrance(0)
    }

    private func scroll<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content() }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var rolePage: some View {
        scroll {
            header("What's the role?")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(Array(RoleOption.all.enumerated()), id: \.element.id) { index, option in
                    RoleCard(option: option, selected: roleID == option.id, available: model.library.hasContent(option.trackID)) {
                        roleID = option.id
                    }
                    .entrance(index + 1)
                }
            }
            Picker("Level", selection: $level) {
                ForEach(Role.Level.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .entrance(RoleOption.all.count + 1)
        }
    }

    private var jobPostPage: some View {
        scroll {
            header("Got the job post?")
            ZStack(alignment: .topLeading) {
                if jobPost.isEmpty {
                    Text("Paste it here")
                        .font(.body)
                        .foregroundStyle(Palette.faint)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $jobPost)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                    .scrollContentBackground(.hidden)
                    .focused($editingPost)
                    .frame(minHeight: 220)
            }
            .padding(14)
            .cardSurface(radius: 22, sheen: false)
            .overlay(alignment: .topTrailing) {
                if !jobPost.isEmpty {
                    CircleIconButton(systemImage: "xmark", label: "Clear", style: .mute, size: 30) { jobPost = "" }
                        .padding(10)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .entrance(1)
            if !detected.isEmpty {
                FlowChips(items: detected)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(Motion.smooth, value: detected)
    }

    /// Terms recognised so far, shown live as the post is pasted or typed.
    private var detected: [String] {
        guard let track, !jobPost.isEmpty else { return [] }
        return Array(FocusMix.suggest(for: track, jobPost: jobPost).flatMap(\.reasons).prefix(10))
    }

    private var focusPage: some View {
        scroll {
            header(jobPost.isEmpty ? "Your mix" : "Tuned to the post")
            VStack(spacing: 10) {
                ForEach(Array(shares.enumerated()), id: \.element.id) { index, share in
                    FocusRow(share: share, max: shares.map(\.percent).max() ?? 1)
                        .entrance(index + 1)
                }
            }
        }
        .onAppear(perform: refreshShares)
    }

    private var datePage: some View {
        scroll {
            header("When's the interview?")
            VStack(spacing: 0) {
                DatePicker("Interview", selection: $date, in: Date.now..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Palette.coral)
                    .disabled(!hasDate)
                    .opacity(hasDate ? 1 : 0.35)
            }
            .padding(12)
            .cardSurface(radius: 22, sheen: false)
            .entrance(1)
            Toggle(isOn: Binding(get: { !hasDate }, set: { hasDate = !$0 })) {
                Text("Not scheduled yet").font(.body.weight(.medium)).foregroundStyle(Palette.ink)
            }
            .tint(Palette.coral)
            .padding(.horizontal, 4)
            .entrance(2)
        }
        .animation(Motion.smooth, value: hasDate)
    }

    private var ratingsPage: some View {
        scroll {
            header("How well do you know…")
            VStack(spacing: 10) {
                ForEach(Array(domains.enumerated()), id: \.element.id) { index, domain in
                    RatingRow(title: domain.title, value: Binding(
                        get: { ratings[domain.id] },
                        set: { ratings[domain.id] = $0 }
                    ))
                    .entrance(index + 1)
                }
            }
        }
    }

    // MARK: Actions

    private func go(_ delta: Int) {
        editingPost = false
        guard let next = Step(rawValue: step.rawValue + delta) else { return }
        if next == .focus { refreshShares() }
        forward = delta > 0
        withAnimation(Motion.smooth) { step = next }
    }

    private func refreshShares() {
        guard let track else { return }
        let available = Set(domains.map(\.id))
        let all = FocusMix.suggest(for: track, jobPost: jobPost).filter { available.contains($0.id) }
        // Re-normalise over the domains that have content.
        let total = max(all.reduce(0) { $0 + $1.percent }, 1)
        let mix = InterviewMix(shares: all.map { .init(id: $0.id, name: $0.title, weight: Double($0.percent) / Double(total) * 100, reasons: $0.reasons) })
        let percents = mix.percentages()
        shares = all.map { .init(id: $0.id, title: $0.title, percent: percents[$0.id] ?? 0, reasons: $0.reasons) }
            .sorted { $0.percent > $1.percent }
    }

    private func pasteJobPost() {
        if let text = UIPasteboard.general.string, !text.isEmpty {
            withAnimation(Motion.smooth) { jobPost = text }
            Haptics.success()
        } else {
            editingPost = true
        }
    }

    private func finish() {
        Haptics.success()
        withAnimation(Motion.smooth) { model.completeOnboarding(profile) }
    }
}

// MARK: - Roles

struct RoleOption: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String
    let trackID: String

    static let all: [RoleOption] = [
        .init(id: "backend", title: "Backend", systemImage: "server.rack", trackID: "backend"),
        .init(id: "ai-engineer", title: "AI Engineer", systemImage: "brain", trackID: "ai-engineer"),
        .init(id: "frontend", title: "Frontend", systemImage: "macwindow", trackID: "frontend"),
        .init(id: "ios", title: "iOS", systemImage: "iphone", trackID: "ios"),
        .init(id: "data", title: "Data", systemImage: "chart.xyaxis.line", trackID: "data"),
        .init(id: "pm", title: "Product", systemImage: "square.stack.3d.up", trackID: "pm"),
    ]
}

private struct RoleCard: View {
    let option: RoleOption
    let selected: Bool
    let available: Bool
    let action: () -> Void
    @State private var nudges = 0

    var body: some View {
        Button {
            guard available else {
                Haptics.warning()
                nudges += 1
                return
            }
            Haptics.selection()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: option.systemImage)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(selected ? Palette.paper : Palette.ink)
                        .symbolEffect(.bounce, value: selected)
                    Spacer()
                    if !available { Chip(text: "Soon") }
                    else if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Palette.paper)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(option.title)
                    .font(.headline)
                    .foregroundStyle(selected ? Palette.paper : Palette.ink)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(selected ? Palette.ink : Color.clear)
            }
            .cardSurface(radius: 22, sheen: false)
            .opacity(available ? 1 : 0.5)
        }
        .buttonStyle(PressStyle())
        .keyframeAnimator(initialValue: 0.0, trigger: nudges) { content, x in
            content.offset(x: x)
        } keyframes: { _ in
            KeyframeTrack {
                SpringKeyframe(-7, duration: 0.07)
                SpringKeyframe(6, duration: 0.07)
                SpringKeyframe(-4, duration: 0.07)
                SpringKeyframe(0, duration: 0.12)
            }
        }
        .motion(Motion.snappy, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(available ? "" : "Coming soon")
    }
}

// MARK: - Rows

private struct FocusRow: View {
    let share: FocusMix.Share
    let max: Int
    @State private var fill = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(share.title).font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Text("\(share.percent)%")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(share.reasons.isEmpty ? Palette.sub : Palette.ink)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.mute)
                    Capsule()
                        .fill(share.reasons.isEmpty ? Palette.ink.opacity(0.55) : Palette.coral)
                        .frame(width: geo.size.width * fill)
                }
            }
            .frame(height: 6)
            if !share.reasons.isEmpty {
                HStack(spacing: 6) {
                    ForEach(share.reasons, id: \.self) { Chip(text: $0, tone: .coral) }
                }
            }
        }
        .padding(16)
        .cardSurface(radius: 20, sheen: false)
        .onAppear {
            withAnimation(Motion.fill.delay(0.25)) { fill = Double(share.percent) / Double(Swift.max(max, 1)) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RatingRow: View {
    let title: String
    @Binding var value: Int?
    private let labels = ["New to it", "Read about it", "Used it", "Use it daily"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                if let value {
                    Text(labels[value])
                        .font(.subheadline)
                        .foregroundStyle(Palette.sub)
                        .contentTransition(.opacity)
                        .id(value)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { level in
                    Button {
                        Haptics.selection()
                        value = level
                    } label: {
                        Capsule()
                            .fill(fill(for: level))
                            .frame(height: 30)
                            .overlay {
                                if value == level {
                                    Circle().fill(Palette.paper).frame(width: 8, height: 8)
                                        .transition(.scale)
                                }
                            }
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(labels[level])
                    .accessibilityAddTraits(value == level ? .isSelected : [])
                }
            }
        }
        .padding(16)
        .cardSurface(radius: 20, sheen: false)
        .motion(Motion.snappy, value: value)
    }

    private func fill(for level: Int) -> Color {
        guard let value, level <= value else { return Palette.mute }
        return Palette.ink.opacity(0.4 + 0.2 * Double(level))
    }
}

private struct FlowChips: View {
    let items: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips }
            ScrollView(.horizontal) { HStack(spacing: 6) { chips } }.scrollIndicators(.hidden)
        }
    }

    private var chips: some View {
        ForEach(items, id: \.self) { item in
            Label(item, systemImage: "checkmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.coralText)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Palette.tint, in: Capsule())
                .transition(.scale.combined(with: .opacity))
        }
    }
}

// MARK: - Welcome & plan

private struct WelcomePage: View {
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Palette.ink.opacity(0.12 - Double(i) * 0.03), lineWidth: 1)
                        .frame(width: 120 + CGFloat(i) * 56)
                        .scaleEffect(appeared ? 1 : 0.6)
                        .animation(.spring(duration: 1.2, bounce: 0.2).delay(Double(i) * 0.08), value: appeared)
                }
                Image(systemName: "mic.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(width: 96, height: 96)
                    .background(Palette.ink, in: Circle())
                    .shadow(color: Palette.glowCoral, radius: 30, y: 10)
                    .symbolEffect(.pulse, options: .repeating.speed(0.4), isActive: appeared)
                    .scaleEffect(appeared ? 1 : 0.3)
                    .animation(.spring(duration: 0.8, bounce: 0.4), value: appeared)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 260)
            Spacer()
            Text("Offerbound")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(Palette.ink)
                .entrance(1)
            Text("Practise out loud. Walk in ready.")
                .font(.title3.weight(.medium))
                .foregroundStyle(Palette.sub)
                .entrance(2)
            Spacer().frame(height: 96)
        }
        .padding(.horizontal, 24)
        .onAppear { appeared = true }
    }
}

private struct PlanPage: View {
    let plan: StarterPlan
    @State private var shown = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Your plan")
                    .font(.display)
                    .foregroundStyle(Palette.ink)
                    .entrance(0)
                HStack(spacing: 20) {
                    ReadinessRing(value: Double(plan.startReadiness) / 100, target: Double(plan.target) / 100, label: plan.startReadiness, size: 124)
                    VStack(alignment: .leading, spacing: 10) {
                        Stat(value: "\(plan.target)", label: "target")
                        if let days = plan.daysLeft {
                            Stat(value: "\(days)", label: days == 1 ? "day left" : "days left")
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(radius: 26)
                .entrance(1)
                Text("Start with")
                    .font(.headline)
                    .foregroundStyle(Palette.sub)
                    .entrance(2)
                VStack(spacing: 10) {
                    ForEach(Array(plan.firstPoints.enumerated()), id: \.element.id) { index, point in
                        HStack(spacing: 14) {
                            Text("\(index + 1)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Palette.paper)
                                .frame(width: 32, height: 32)
                                .background(Palette.ink, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(point.title).font(.headline).foregroundStyle(Palette.ink)
                                Text("\(point.questions.count) questions").font(.subheadline).foregroundStyle(Palette.sub)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .cardSurface(radius: 20, sheen: false)
                        .entrance(index + 3)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }
}

private struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.score(30)).foregroundStyle(Palette.ink).monospacedDigit()
            Text(label).font(.subheadline).foregroundStyle(Palette.sub)
        }
    }
}
