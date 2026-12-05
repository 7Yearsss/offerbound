import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import OfferboundCore

/// The candidate's own material: who the AI thinks they are (from their documents), the projects it will ask
/// about, and the documents themselves.
struct MaterialsView: View {
    @State private var model = MaterialsModel()
    @State private var importing: MaterialsState.Kind?
    @State private var photoKind: MaterialsState.Kind = .resume
    @State private var photo: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var pasting: MaterialsState.Kind?
    @State private var confirmForget = false
    @State private var deleting: MaterialsState.Document?
    @State private var practising: PersonalQuestion?

    var body: some View {
        ZStack(alignment: .bottom) {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.phase {
                    case .loading:
                        ProfileCard(profile: DemoMaterials.profile, building: true).redacted(reason: .placeholder)
                    default:
                        if let profile = model.state.profile {
                            ProfileCard(profile: profile, building: model.phase == .building).entrance(0)
                            PersonalQuestions(questions: model.state.questions, writing: model.phase == .writing,
                                              disabled: model.busy, write: { Task { await model.writeQuestions() } },
                                              open: { practising = $0 })
                                .entrance(1)
                            if !profile.projects.isEmpty { ProjectCarousel(projects: profile.projects).entrance(1) }
                            if !profile.requirements.isEmpty { RequirementsCard(requirements: profile.requirements).entrance(2) }
                        } else if model.state.documents.isEmpty {
                            EmptyMaterials(busy: model.busy, add: add).entrance(0)
                        } else {
                            ProfileCard(profile: DemoMaterials.profile, building: true).redacted(reason: .placeholder)
                        }
                        if !model.state.documents.isEmpty {
                            DocumentList(documents: model.state.documents) { deleting = $0 }.entrance(3)
                            Button("Delete all materials", role: .destructive) { confirmForget = true }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Palette.coralText)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 12)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .animation(Motion.smooth, value: model.state)
            }
            .scrollIndicators(.hidden)
            if case .failed(let message) = model.phase {
                Toast(text: message)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(for: .seconds(2.5))
                        model.dismissError()
                    }
            }
        }
        .animation(Motion.smooth, value: model.phase)
        .navigationTitle("Materials")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                AddMenu(busy: model.busy, add: add)
            }
        }
        .task { await model.load() }
        .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                      allowedContentTypes: [.pdf]) { result in
            let kind = importing ?? .resume
            if case .success(let url) = result { Task { await model.addPDF(url, kind: kind) } }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            let kind = photoKind
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                await model.addImage(image, kind: kind)
            }
        }
        .sheet(item: $pasting) { kind in
            PasteSheet(kind: kind) { title, text in Task { await model.add(kind, title: title, text: text) } }
        }
        .confirmationDialog("Delete \(deleting?.title ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let document = deleting { Task { await model.delete(document) } }
            }
        }
        .confirmationDialog("Delete all materials?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                Haptics.warning()
                Task { await model.forget() }
            }
        } message: {
            Text("Your documents and the profile drawn from them are removed from our server.")
        }
        .sensoryFeedback(.selection, trigger: model.state.documents.count)
        .fullScreenCover(item: $practising) { question in
            let point = ContentBundle.Point.personal(model.state.questions)
            if let start = point.question(question.id) {
                PracticeFlowView(point: point, question: start)
            }
        }
    }

    enum Source { case pdf, photo, paste }

    private func add(_ kind: MaterialsState.Kind, _ source: Source) {
        switch source {
        case .pdf: importing = kind
        case .photo:
            photoKind = kind
            pickingPhoto = true
        case .paste: pasting = kind
        }
    }
}

extension MaterialsState.Kind: Identifiable {
    var id: String { rawValue }
}

private struct AddMenu: View {
    let busy: Bool
    let add: (MaterialsState.Kind, MaterialsView.Source) -> Void

    var body: some View {
        Menu {
            Section("Resume") {
                Button("PDF", systemImage: "doc") { add(.resume, .pdf) }
                Button("Photo", systemImage: "photo") { add(.resume, .photo) }
            }
            Button("Job description", systemImage: "briefcase") { add(.job, .paste) }
            Button("Project notes", systemImage: "note.text") { add(.notes, .paste) }
        } label: {
            if busy {
                ProgressView()
            } else {
                Image(systemName: "plus")
            }
        }
        .disabled(busy)
        .accessibilityLabel("Add material")
    }
}

private struct EmptyMaterials: View {
    let busy: Bool
    let add: (MaterialsState.Kind, MaterialsView.Source) -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.text.rectangle")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(Palette.coral)
                .symbolEffect(.pulse, isActive: busy)
                .padding(.top, 36)
            Text("Interview questions from your own work")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button { add(.resume, .pdf) } label: {
                    Label("Resume PDF", systemImage: "doc")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.paper)
                        .padding(.horizontal, 18)
                        .frame(height: 46)
                        .background(Palette.ink, in: Capsule())
                }
                .buttonStyle(PressStyle())
                Button { add(.resume, .photo) } label: {
                    Label("Photo", systemImage: "camera")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 18)
                        .frame(height: 46)
                        .background(Palette.chip, in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
            .disabled(busy)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(radius: 28, sheen: true)
    }
}

private struct ProfileCard: View {
    let profile: MaterialsState.Profile
    let building: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if !profile.targetRole.isEmpty {
                        Label(profile.targetRole, systemImage: "scope")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.coralText)
                    }
                    Text(profile.headline.isEmpty ? "Your profile" : profile.headline)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if building {
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .foregroundStyle(Palette.coral)
                        .symbolEffect(.variableColor.iterative.reversing, isActive: true)
                        .accessibilityLabel("Updating")
                } else if let seniority = profile.seniority {
                    Chip(text: seniority.capitalized)
                }
            }
            if !profile.skills.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(profile.skills, id: \.self) { Chip(text: $0) }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 28, sheen: true)
        .opacity(building ? 0.75 : 1)
    }
}

/// Questions written about the candidate's own work. Before there are any, one button writes them.
private struct PersonalQuestions: View {
    let questions: [PersonalQuestion]
    let writing: Bool
    let disabled: Bool
    let write: () -> Void
    let open: (PersonalQuestion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("For you").font(.headline).foregroundStyle(Palette.ink)
                if !questions.isEmpty {
                    Text("\(questions.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Palette.sub)
                }
                Spacer()
                if !questions.isEmpty {
                    Button(action: write) {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .symbolEffect(.rotate, isActive: writing)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.coralText)
                    .disabled(disabled)
                    .accessibilityLabel("New questions")
                    .accessibilityIdentifier("rewrite-questions")
                }
            }
            .padding(.horizontal, 6)
            if questions.isEmpty {
                WriteQuestionsCard(writing: writing, disabled: disabled, write: write)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { index, question in
                        if index > 0 { Divider().padding(.leading, 56) }
                        PersonalQuestionRow(question: question) { open(question) }
                    }
                }
                .cardSurface(radius: 24, sheen: false)
                .opacity(writing ? 0.5 : 1)
                .overlay {
                    if writing { ProgressView().controlSize(.large).tint(Palette.coral) }
                }
            }
        }
    }
}

private struct WriteQuestionsCard: View {
    let writing: Bool
    let disabled: Bool
    let write: () -> Void

    var body: some View {
        Button(action: write) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Palette.coral.opacity(0.14))
                    Image(systemName: "sparkles")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.coral)
                        .symbolEffect(.variableColor.iterative.reversing, isActive: writing)
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(writing ? "Writing your questions" : "Questions on your projects")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.opacity)
                    Text("Deep dives · behavioral")
                        .font(.subheadline)
                        .foregroundStyle(Palette.sub)
                }
                Spacer(minLength: 0)
                if !writing {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Palette.coral)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .cardSurface(radius: 24, sheen: true)
        .disabled(disabled)
        .animation(Motion.smooth, value: writing)
        .accessibilityIdentifier("write-questions")
    }
}

private struct PersonalQuestionRow: View {
    let question: PersonalQuestion
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: question.kind == .behavioral ? "person.2.fill" : "scope")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(question.kind == .behavioral ? Palette.green : Palette.coral)
                    .frame(width: 28, height: 28)
                    .background((question.kind == .behavioral ? Palette.green : Palette.coral).opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    Text(question.project ?? "Behavioral")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.sub)
                        .textCase(.uppercase)
                    Text(question.prompt)
                        .font(.subheadline)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.sub.opacity(0.6))
                    .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("personal-question")
    }
}

private struct ProjectCarousel: View {
    let projects: [MaterialsState.Profile.Project]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Projects").font(.headline).foregroundStyle(Palette.ink).padding(.horizontal, 6)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(projects) { project in
                        ProjectCard(project: project)
                            .containerRelativeFrame(.horizontal) { width, _ in projects.count > 1 ? width * 0.84 : width }
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content.scaleEffect(phase.isIdentity ? 1 : 0.95).opacity(phase.isIdentity ? 1 : 0.7)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

private struct ProjectCard: View {
    let project: MaterialsState.Profile.Project

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(project.name).font(.headline).foregroundStyle(Palette.ink)
            if !project.role.isEmpty {
                Text(project.role).font(.footnote.weight(.medium)).foregroundStyle(Palette.sub)
            }
            Text(project.summary)
                .font(.subheadline)
                .foregroundStyle(Palette.ink2)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(project.outcomes, id: \.self) { outcome in
                Label(outcome, systemImage: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.green)
            }
            Spacer(minLength: 0)
            FlowLayout(spacing: 5, lineSpacing: 5) {
                ForEach(project.tech, id: \.self) { tech in
                    Text(tech)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.sub)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Palette.chip, in: Capsule())
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .cardSurface(radius: 24, sheen: false)
    }
}

private struct RequirementsCard: View {
    let requirements: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("The job asks for", systemImage: "briefcase")
                .font(.headline)
                .foregroundStyle(Palette.ink)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(requirements, id: \.self) { Chip(text: $0, tone: .coral) }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 24, sheen: false)
    }
}

private struct DocumentList: View {
    let documents: [MaterialsState.Document]
    let delete: (MaterialsState.Document) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Documents").font(.headline).foregroundStyle(Palette.ink).padding(.horizontal, 6)
            VStack(spacing: 0) {
                ForEach(Array(documents.enumerated()), id: \.element.id) { index, document in
                    HStack(spacing: 12) {
                        Image(systemName: document.kind.symbol)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 36, height: 36)
                            .background(Palette.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(document.title).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(1)
                            Text("\(document.kind.title) · \(document.characters.formatted(.number.notation(.compactName))) characters")
                                .font(.caption)
                                .foregroundStyle(Palette.sub)
                        }
                        Spacer()
                        Menu {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(document) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.faint)
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("More for \(document.title)")
                    }
                    .frame(minHeight: 58)
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(document) }
                    }
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                    if index < documents.count - 1 { Rectangle().fill(Palette.line).frame(height: 1).padding(.leading, 48) }
                }
            }
            .padding(.horizontal, 14)
            .cardSurface(radius: 22, sheen: false)
        }
    }
}

private struct PasteSheet: View {
    let kind: MaterialsState.Kind
    let save: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var text = ""
    @FocusState private var focused: Bool

    private var ready: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextField(kind == .job ? "Company · role" : "Title", text: $title)
                    .font(.headline)
                    .padding(14)
                    .background(Palette.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                TextEditor(text: $text)
                    .focused($focused)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(Palette.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(kind == .job ? "Paste the job description" : "Paste your notes")
                                .foregroundStyle(Palette.faint)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }
            }
            .padding(16)
            .background(Palette.paper)
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let name = title.trimmingCharacters(in: .whitespaces)
                        save(name.isEmpty ? kind.title : name, text)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!ready)
                }
                ToolbarItem(placement: .bottomBar) {
                    // The system paste button: no "allow paste" prompt.
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { text = pasted }
                    }
                    .labelStyle(.titleAndIcon)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.large])
        .tint(Palette.coral)
    }
}

private struct Toast: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.paper)
            .padding(.horizontal, 18)
            .frame(height: 46)
            .background(Palette.ink, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .sensoryFeedback(.warning, trigger: text)
    }
}
