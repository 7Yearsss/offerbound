import SwiftUI
import OfferboundCore

/// Settings in the system grouped style: the interview, how practice behaves, and the data on this phone.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.Key.handsFree) private var handsFree = true
    @AppStorage(Preferences.Key.voiceRate) private var voiceRate = 1.0
    @AppStorage(Preferences.Key.haptics) private var haptics = true
    @AppStorage(Preferences.Key.autoRead) private var autoRead = false
    @State private var draft: UserProfile?
    @State private var confirmDelete = false
    @State private var confirmRestart = false
    @State private var preview = InterviewerVoice()
    @AppStorage(Reminders.enabledKey) private var reminders = false
    @AppStorage(Reminders.timeKey) private var reminderMinutes = 19 * 60
    @State private var notificationsDenied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                if AIGrading.available {
                    Section {
                        NavigationLink {
                            MaterialsView()
                        } label: {
                            Label("Materials", systemImage: "person.text.rectangle")
                        }
                        .accessibilityIdentifier("materials")
                    }
                }
                if let profile = draft { interview(profile) }
                practice
                reminderSection
                data
                about
            }
            .scrollContentBackground(.hidden)
            .background(Palette.paper)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save(); dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .tint(Palette.coral)
        }
        .onAppear { draft = model.profile }
        .onDisappear {
            save()
            preview.stop()
        }
        .confirmationDialog("Delete all data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                Haptics.warning()
                dismiss()
                model.deleteAllData()
            }
        } message: {
            Text("Answers, interviews and your plan are removed from this iPhone.")
        }
        .confirmationDialog("Set up again?", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button("Set up again") {
                dismiss()
                model.restartOnboarding()
            }
        }
    }

    private func save() {
        if let draft, draft != model.profile { model.updateProfile(draft) }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<UserProfile, T>) -> Binding<T>? {
        guard draft != nil else { return nil }
        return Binding(get: { draft![keyPath: keyPath] }, set: { draft![keyPath: keyPath] = $0 })
    }

    // MARK: Sections

    @ViewBuilder
    private func interview(_ profile: UserProfile) -> some View {
        Section {
            LabeledContent("Role", value: model.library.track(profile.trackID)?.title ?? profile.trackID)
            if let level = binding(\.level) {
                Picker("Level", selection: level) {
                    ForEach(Role.Level.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Toggle("Interview date", isOn: Binding(
                get: { draft?.interviewDate != nil },
                set: { on in
                    withAnimation(Motion.smooth) {
                        draft?.interviewDate = on ? (Calendar.current.date(byAdding: .day, value: 14, to: .now)) : nil
                    }
                }
            ))
            if draft?.interviewDate != nil {
                DatePicker("Date", selection: Binding(
                    get: { draft?.interviewDate ?? .now },
                    set: { draft?.interviewDate = $0 }
                ), in: Date.now..., displayedComponents: .date)
            }
            if let target = binding(\.targetReadiness) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Target")
                        Spacer()
                        Text("\(target.wrappedValue)")
                            .monospacedDigit()
                            .foregroundStyle(Palette.sub)
                            .contentTransition(.numericText(value: Double(target.wrappedValue)))
                            .animation(Motion.snappy, value: target.wrappedValue)
                    }
                    Slider(value: Binding(get: { Double(target.wrappedValue) }, set: { target.wrappedValue = Int($0) }), in: 60...95, step: 5)
                        .sensoryFeedback(.selection, trigger: target.wrappedValue)
                }
            }
        } header: {
            Text("Interview")
        }
    }

    private var practice: some View {
        Section {
            Toggle(isOn: $handsFree) {
                Label("Hands-free", systemImage: "waveform")
            }
            Toggle(isOn: $autoRead) {
                Label("Read questions aloud", systemImage: "speaker.wave.2")
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Interviewer speed", systemImage: "metronome")
                    Spacer()
                    Text(voiceRate, format: .number.precision(.fractionLength(1)))
                        .monospacedDigit()
                        .foregroundStyle(Palette.sub)
                    Text("×").foregroundStyle(Palette.sub)
                }
                Slider(value: $voiceRate, in: 0.8...1.2, step: 0.1, onEditingChanged: { editing in
                    if !editing { preview.speak("Tell me about a time you made a system faster.") }
                })
            }
            Toggle(isOn: $haptics) {
                Label("Haptics", systemImage: "hand.tap")
            }
        } header: {
            Text("Practice")
        } footer: {
            Text(handsFree ? "Answers end after a short pause." : "Answers end when you tap Done.")
        }
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: { Calendar.current.date(byAdding: .minute, value: reminderMinutes, to: Calendar.current.startOfDay(for: .now)) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                reminderMinutes = (parts.hour ?? 19) * 60 + (parts.minute ?? 0)
                Task { await Reminders.reschedule(model: model) }
            }
        )
    }

    private var reminderSection: some View {
        Section {
            Toggle(isOn: Binding(get: { reminders }, set: { on in
                if on {
                    Task {
                        let allowed = await Reminders.requestPermission()
                        withAnimation(Motion.smooth) {
                            reminders = allowed
                            notificationsDenied = !allowed
                        }
                        await Reminders.reschedule(model: model)
                    }
                } else {
                    withAnimation(Motion.smooth) { reminders = false }
                    Task { await Reminders.reschedule(model: model) }
                }
            })) {
                Label("Daily reminder", systemImage: "bell.badge")
            }
            if reminders {
                DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
            }
            if notificationsDenied {
                Button("Allow notifications in Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("Reminders")
        }
    }

    private var data: some View {
        Section {
            LabeledContent("Answers", value: "\(model.log.attempts.count)")
            LabeledContent("Mock interviews", value: "\(model.mocks.count)")
            if !model.log.attempts.isEmpty {
                ShareLink(item: AnswerExport.make(model: model), preview: SharePreview("Offerbound answers", image: Image(systemName: "doc.text"))) {
                    Label("Export answers", systemImage: "square.and.arrow.up")
                }
            }
            NavigationLink {
                PrivacyView()
            } label: {
                Label("Privacy", systemImage: "hand.raised")
            }
            Button("Set up again") { confirmRestart = true }
            Button("Delete all data", role: .destructive) { confirmDelete = true }
        } header: {
            Text("Data")
        }
    }

    private var about: some View {
        Section {
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            LabeledContent("Question bank", value: "\(model.library.bundle.points.count) topics")
        }
    }
}
