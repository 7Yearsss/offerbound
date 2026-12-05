import Foundation
import Observation
import UIKit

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
        case failed(String)
    }

    private(set) var state = MaterialsState.empty
    private(set) var phase: Phase = .loading

    var busy: Bool { phase == .reading || phase == .building }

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

    func delete(_ document: MaterialsState.Document) async {
        let before = state
        state.documents.removeAll { $0.id == document.id }
        if DemoAI.isOn {
            if state.documents.isEmpty { state.profile = nil }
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

    static func adding(kind: MaterialsState.Kind, title: String, text: String, to state: MaterialsState) -> MaterialsState {
        var next = state
        next.documents.append(.init(id: UUID().uuidString, kind: kind, title: title, characters: text.count,
                                    createdAt: ISO8601DateFormatter().string(from: .now)))
        next.profile = profile
        return next
    }
}
