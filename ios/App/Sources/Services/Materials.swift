import Foundation
import OfferboundCore
import PDFKit
import Vision
import UIKit

/// The candidate's documents and the profile the server draws from them (docs/13). Text is extracted here, on the
/// phone; the files themselves never leave it.
struct MaterialsState: Codable, Sendable, Equatable {
    struct Document: Codable, Sendable, Equatable, Identifiable {
        let id: String
        let kind: Kind
        let title: String
        let characters: Int
        let createdAt: String
    }

    enum Kind: String, Codable, Sendable, CaseIterable {
        case resume, job, notes
        var title: String {
            switch self {
            case .resume: "Resume"
            case .job: "Job description"
            case .notes: "Project notes"
            }
        }
        var symbol: String {
            switch self {
            case .resume: "person.text.rectangle"
            case .job: "briefcase"
            case .notes: "note.text"
            }
        }
    }

    struct Profile: Codable, Sendable, Equatable {
        struct Project: Codable, Sendable, Equatable, Identifiable {
            let name: String
            let summary: String
            let role: String
            let tech: [String]
            let outcomes: [String]
            var id: String { name }
        }
        struct Experience: Codable, Sendable, Equatable, Identifiable {
            let company: String
            let title: String
            let period: String
            let highlights: [String]
            var id: String { company + title + period }
        }
        let headline: String
        let targetRole: String
        let seniority: String?
        let skills: [String]
        let projects: [Project]
        let experiences: [Experience]
        let requirements: [String]
        /// Bank points the target job is likely to be interviewed on, most important first.
        var focus: [String] = []

        init(headline: String, targetRole: String, seniority: String?, skills: [String], projects: [Project],
             experiences: [Experience], requirements: [String], focus: [String] = []) {
            self.headline = headline
            self.targetRole = targetRole
            self.seniority = seniority
            self.skills = skills
            self.projects = projects
            self.experiences = experiences
            self.requirements = requirements
            self.focus = focus
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            headline = try c.decode(String.self, forKey: .headline)
            targetRole = try c.decode(String.self, forKey: .targetRole)
            seniority = try c.decodeIfPresent(String.self, forKey: .seniority)
            skills = try c.decode([String].self, forKey: .skills)
            projects = try c.decode([Project].self, forKey: .projects)
            experiences = try c.decode([Experience].self, forKey: .experiences)
            requirements = try c.decode([String].self, forKey: .requirements)
            focus = try c.decodeIfPresent([String].self, forKey: .focus) ?? []
        }
    }

    var documents: [Document]
    var profile: Profile?
    /// Written from the profile on request (P2); kept until the candidate asks for a new set.
    var questions: [PersonalQuestion]

    init(documents: [Document], profile: Profile?, questions: [PersonalQuestion] = []) {
        self.documents = documents
        self.profile = profile
        self.questions = questions
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        documents = try c.decode([Document].self, forKey: .documents)
        profile = try c.decodeIfPresent(Profile.self, forKey: .profile)
        questions = try c.decodeIfPresent([PersonalQuestion].self, forKey: .questions) ?? []
    }

    static let empty = MaterialsState(documents: [], profile: nil)
}

enum TextExtraction {
    enum Failure: Error { case unreadable, empty }

    /// The text layer of a PDF; scanned pages without one are read with on-device text recognition.
    static func text(fromPDF url: URL) async throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url) else { throw Failure.unreadable }
        var pages: [String] = []
        for index in 0..<min(document.pageCount, 12) {
            guard let page = document.page(at: index) else { continue }
            let layer = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if layer.count > 40 {
                pages.append(layer)
            } else {
                let image = page.thumbnail(of: CGSize(width: 1700, height: 2200), for: .mediaBox)
                pages.append(try await text(fromImage: image))
            }
        }
        return try nonEmpty(pages.joined(separator: "\n\n"))
    }

    static func text(fromImage image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else { throw Failure.unreadable }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let observations = try await request.perform(on: cgImage)
        return try nonEmpty(observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
    }

    private static func nonEmpty(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 20 else { throw Failure.empty }
        return String(trimmed.prefix(30_000))
    }
}

/// The last personal questions seen, kept on the phone so a mock interview can use them offline.
enum PersonalCache {
    private static let key = "personalQuestions"
    private static let focusKey = "jobFocus"

    static var focus: [String] {
        DemoAI.isOn ? [] : UserDefaults.standard.stringArray(forKey: focusKey) ?? []
    }

    static func saveFocus(_ focus: [String]) {
        UserDefaults.standard.set(focus, forKey: focusKey)
    }

    static var questions: [PersonalQuestion] {
        if DemoAI.isOn { return [] }
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PersonalQuestion].self, from: data)) ?? []
    }

    static func save(_ questions: [PersonalQuestion]) {
        if questions.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(questions) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
