import Foundation
import Observation
import UIKit
import OfferboundCore

/// Loads and changes the candidate's materials; the view only renders `state` and `phase`.
@MainActor
@Observable
final class MaterialsModel {
    enum Phase: Equatable {
        case loading, idle
        /// Reading a file or photo on the phone.
        case reading
        /// The server is rebuilding the profile.
        case building
        /// The server is writing questions from the profile.
        case writing
        case failed(String)
    }

    private(set) var state = MaterialsState.empty {
        didSet {
            guard !DemoAI.isOn, phase != .loading || state != .empty else { return }
            if state.questions != oldValue.questions { PersonalCache.save(state.questions) }
            if state.profile?.focus != oldValue.profile?.focus { PersonalCache.saveFocus(state.profile?.focus ?? []) }
        }
    }
    private(set) var phase: Phase = .loading

    var busy: Bool { phase == .reading || phase == .building || phase == .writing }

    func load() async {
        if DemoAI.isOn {
            state = DemoMaterials.state
            phase = .idle
            return
        }
        do {
            state = try await AIClient.shared.materials()
            phase = .idle
        } catch {
            phase = .failed("Couldn't reach your materials")
        }
    }

    func add(_ kind: MaterialsState.Kind, title: String, text: String) async {
        phase = .building
        if DemoAI.isOn {
            try? await Task.sleep(for: .seconds(2))
            state = DemoMaterials.adding(kind: kind, title: title, text: text, to: state)
            phase = .idle
            Haptics.success()
            return
        }
        do {
            state = try await AIClient.shared.addDocument(kind: kind, title: title, text: text)
            phase = .idle
            Haptics.success()
        } catch AIClient.Failure.server(409) {
            phase = .failed("Ten documents is the limit")
        } catch {
            phase = .failed("Couldn't add it")
        }
    }

    func addPDF(_ url: URL, kind: MaterialsState.Kind) async {
        phase = .reading
        do {
            let text = try await TextExtraction.text(fromPDF: url)
            await add(kind, title: url.deletingPathExtension().lastPathComponent, text: text)
        } catch {
            phase = .failed("No text found in that PDF")
        }
    }

    func addImage(_ image: UIImage, kind: MaterialsState.Kind) async {
        phase = .reading
        do {
            let text = try await TextExtraction.text(fromImage: image)
            await add(kind, title: kind.title, text: text)
        } catch {
            phase = .failed("No text found in that photo")
        }
    }

    func writeQuestions() async {
        phase = .writing
        if DemoAI.isOn {
            try? await Task.sleep(for: .seconds(2.5))
            state.questions = DemoMaterials.questions
            phase = .idle
            Haptics.success()
            return
        }
        do {
            state = try await AIClient.shared.writeQuestions()
            phase = .idle
            Haptics.success()
        } catch AIClient.Failure.quotaExhausted {
            phase = .failed("Today's AI answers are used up")
        } catch {
            phase = .failed("Couldn't write questions")
        }
    }

    func delete(_ document: MaterialsState.Document) async {
        let before = state
        state.documents.removeAll { $0.id == document.id }
        if DemoAI.isOn {
            if state.documents.isEmpty { state = .empty }
            return
        }
        phase = .building
        do {
            state = try await AIClient.shared.deleteDocument(id: document.id)
            phase = .idle
        } catch {
            state = before
            phase = .failed("Couldn't delete it")
        }
    }

    func forget() async {
        let before = state
        state = .empty
        guard !DemoAI.isOn else { return }
        do {
            try await AIClient.shared.forgetMaterials()
        } catch {
            state = before
            phase = .failed("Couldn't delete your materials")
        }
    }

    func dismissError() { if case .failed = phase { phase = .idle } }
}

/// Canned materials for -demoAI screenshots.
enum DemoMaterials {
    static let profile = MaterialsState.Profile(
        headline: "Backend engineer · 4 years · payments",
        targetRole: "Senior Backend Engineer",
        seniority: "mid",
        skills: ["Go", "PostgreSQL", "Kafka", "Redis", "Kubernetes", "gRPC", "Event sourcing", "AWS"],
        projects: [
            .init(name: "Ledger rewrite", summary: "Moved the payments ledger from nightly batch jobs to an event-sourced service.",
                  role: "Tech lead, team of 4", tech: ["Go", "Kafka", "PostgreSQL"], outcomes: ["Reconciliation from 6 h to 20 min"]),
            .init(name: "Idempotent payouts API", summary: "Made payouts safe to retry across three bank partners.",
                  role: "Owner", tech: ["Go", "Redis"], outcomes: ["Duplicate payouts to zero"]),
        ],
        experiences: [.init(company: "PayCo", title: "Software Engineer II", period: "2021 – now", highlights: [])],
        requirements: ["Distributed systems", "Go or Java", "On-call ownership"]
    )

    static let state = MaterialsState(
        documents: [.init(id: "demo-1", kind: .resume, title: "Resume 2026", characters: 4180, createdAt: "2026-12-01T09:00:00Z")],
        profile: profile
    )

    static let questions: [PersonalQuestion] = [
        .init(id: "pq-demo1", kind: .deepDive, project: "Ledger rewrite",
              prompt: "You moved the ledger from nightly batches to event sourcing. Why that over making the batch job incremental?",
              referenceAnswer: "A strong answer names what the batch design couldn't do, weighs the incremental option and says what event sourcing cost.",
              rubric: [.init(id: "pq-demo1.r1", text: "Names what the batch design couldn't do", weight: 3, core: true, keywords: ["batch", "latency", "audit"]),
                       .init(id: "pq-demo1.r2", text: "Weighs the incremental alternative", weight: 2, core: false, keywords: ["incremental", "alternative"]),
                       .init(id: "pq-demo1.r3", text: "Says what event sourcing cost", weight: 2, core: false, keywords: ["replay", "storage", "complexity"])]),
        .init(id: "pq-demo2", kind: .deepDive, project: "Ledger rewrite",
              prompt: "Reconciliation went from 6 hours to 20 minutes. How did you measure that, and what else changed at the same time?",
              referenceAnswer: "A strong answer gives the baseline, the measurement and the confounders.",
              rubric: [.init(id: "pq-demo2.r1", text: "Gives the baseline and how it was measured", weight: 3, core: true, keywords: ["baseline", "measured"]),
                       .init(id: "pq-demo2.r2", text: "Names confounding changes", weight: 2, core: false, keywords: ["same time", "also changed"])]),
        .init(id: "pq-demo3", kind: .deepDive, project: "Idempotent payouts API",
              prompt: "Walk me through what happens when a payout request is retried after a timeout from the bank.",
              referenceAnswer: "A strong answer covers the idempotency key, where it's stored and how the bank's state is reconciled.",
              rubric: [.init(id: "pq-demo3.r1", text: "Explains the idempotency key and its scope", weight: 3, core: true, keywords: ["idempotency key", "key"]),
                       .init(id: "pq-demo3.r2", text: "Handles the unknown bank state", weight: 3, core: true, keywords: ["unknown", "status", "reconcile"])]),
        .init(id: "pq-demo4", kind: .behavioral, project: nil,
              prompt: "Tell me about a time you pushed back on a deadline as tech lead.",
              referenceAnswer: "A strong answer gives the situation, the trade-off offered and the outcome.",
              rubric: [.init(id: "pq-demo4.r1", text: "Offers a concrete trade-off", weight: 3, core: true, keywords: ["trade-off", "scope"]),
                       .init(id: "pq-demo4.r2", text: "States the outcome", weight: 2, core: false, keywords: ["result", "shipped"])]),
    ]

    static func adding(kind: MaterialsState.Kind, title: String, text: String, to state: MaterialsState) -> MaterialsState {
        var next = state
        next.documents.append(.init(id: UUID().uuidString, kind: kind, title: title, characters: text.count,
                                    createdAt: ISO8601DateFormatter().string(from: .now)))
        next.profile = profile
        return next
    }
}
