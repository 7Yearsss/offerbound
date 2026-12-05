import SwiftUI
import OfferboundCore

/// Interview: start a mock with Alex, see what Alex knows about you, act on the last interview, answer a quick question.
/// The full history and score trend live on Progress.
struct InterviewView: View {
    @Environment(AppModel.self) private var model
    @State private var setup = Preferences.mockSetup
    @State private var showSetup = false
    @State private var showMock = false
    @State private var showRoles = false
    @State private var showMaterials = false
    /// Bumped when Materials closes, so the cached résumé and job-post summary is read again.
    @State private var materialsVersion = 0

    var body: some View {
        let role = (model.today ?? SampleData.today).role
        let materials = MaterialsSummary.current
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Interview")
                            .font(.title.bold())
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        RolePill(role: role) { showRoles = true }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    .entrance(0)
                    MockHero(setup: setup, subtitle: materials.subtitle, edit: { showSetup = true }, start: {
                        Haptics.tap()
                        showMock = true
                    })
                    .entrance(1)
                    if AIGrading.available {
                        MaterialsRow(summary: materials) { showMaterials = true }
                            .entrance(2)
                            .id(materialsVersion)
                    }
                    if let last = model.mocks.first {
                        LastInterviewCard(session: last, previous: model.mocks.dropFirst().first)
                            .entrance(3)
                    }
                    Text("Quick question")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 6)
                        .padding(.top, 6)
                        .entrance(4)
                    QuickQuestionCard().entrance(5)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showSetup) {
            InterviewSetupSheet(setup: $setup)
                .presentationDetents([.fraction(0.75), .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showRoles) {
            RoleSheet(roles: [role], activeID: role.id).presentationDetents([.medium])
        }
        .sheet(isPresented: $showMaterials, onDismiss: { materialsVersion += 1 }) {
            NavigationStack {
                MaterialsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showMaterials = false }
                        }
                    }
            }
        }
        .fullScreenCover(isPresented: $showMock) { MockRoomView(setup: setup) }
    }
}

/// What the phone knows of the candidate's material, from the cache Materials keeps.
private struct MaterialsSummary {
    let projects: Int
    let hasResume: Bool
    let hasJobPost: Bool

    static var current: MaterialsSummary {
        let questions = PersonalCache.questions
        return MaterialsSummary(projects: Set(questions.compactMap(\.project)).count,
                                hasResume: !questions.isEmpty,
                                hasJobPost: !PersonalCache.focus.isEmpty)
    }

    var subtitle: String {
        switch (hasResume, projects) {
        case (false, _): "Your interviewer"
        case (true, 0): "Knows your résumé"
        case (true, 1): "Knows your résumé and 1 project"
        case (true, let n): "Knows your résumé and \(n) projects"
        }
    }
}

/// The way into a mock interview: Alex's light over two soft glows, the setup in one line, and Start.
/// Follows light and dark like every other card; only the call itself is always dark.
private struct MockHero: View {
    let setup: MockInterview.Setup
    let subtitle: String
    let edit: () -> Void
    let start: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            InterviewerOrb(speaking: false, listening: false, level: 0)
                .frame(width: 132, height: 132)
                .padding(.top, 26)
            Text("Alex")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .padding(.top, 14)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Palette.sub)
                .padding(.top, 2)
            Button(action: edit) {
                HStack(spacing: 7) {
                    Text(setup.focus.title)
                    Text("·").foregroundStyle(Palette.faint)
                    Text("\(setup.length.rawValue) min").monospacedDigit()
                    Text("·").foregroundStyle(Palette.faint)
                    Text(setup.pressure.title)
                        .foregroundStyle(setup.pressure == .demanding ? Palette.coralText : Palette.ink)
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption.weight(.bold))
                        .frame(width: 28, height: 28)
                        .background(Palette.mute, in: Circle())
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .frame(height: 40)
                .glassCapsule()
                .contentTransition(.interpolate)
            }
            .buttonStyle(PressStyle())
            .padding(.top, 18)
            .accessibilityIdentifier("mock-setup")
            .accessibilityLabel("Interview setup: \(setup.focus.title), \(setup.length.rawValue) minutes, \(setup.pressure.title) pressure")
            .accessibilityHint("Change focus, length and pressure")
            Button(action: start) {
                Label("Start mock interview", systemImage: "phone.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Palette.ink, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("start-mock")
            .padding(.top, 14)
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
        .background {
            HeroGlow().clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
        .cardSurface(radius: 30, sheen: false)
        .motion(Motion.snappy, value: setup)
    }
}

/// Blue top left, coral bottom right, both blurred: the same two lights as the page, closer in.
private struct HeroGlow: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Palette.glowBlue, .clear], center: .center, startRadius: 0, endRadius: 170))
                    .frame(width: 340, height: 340)
                    .position(x: 20, y: 20)
                Circle()
                    .fill(RadialGradient(colors: [Palette.glowCoral, .clear], center: .center, startRadius: 0, endRadius: 150))
                    .frame(width: 300, height: 300)
                    .position(x: geo.size.width - 20, y: geo.size.height - 10)
            }
            .blur(radius: 12)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One line: what Alex has to go on, and what's missing.
private struct MaterialsRow: View {
    let summary: MaterialsSummary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("What Alex knows")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if summary.hasResume {
                    Chip(text: summary.projects > 0 ? "\(summary.projects) project\(summary.projects == 1 ? "" : "s")" : "Résumé", tone: .green)
                } else {
                    Chip(text: "+ Résumé", tone: .coral)
                }
                Chip(text: summary.hasJobPost ? "Job post" : "+ Job post", tone: summary.hasJobPost ? .green : .coral)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.faint)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .cardSurface(radius: 22, sheen: false)
        .accessibilityIdentifier("materials-row")
    }
}
