import Foundation

/// How a person's questions are split across modules, e.g. backend fundamentals 55 / AI engineering 30 / behavioral 15.
/// The role sets the default; the resume and job post adjust it; the person can drag it (docs/08-flows-pages.md, O4).
public struct InterviewMix: Sendable, Hashable {
    public struct Share: Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let weight: Double
        public let reasons: [String]

        public init(id: String, name: String, weight: Double, reasons: [String] = []) {
            self.id = id
            self.name = name
            self.weight = weight
            self.reasons = reasons
        }
    }

    public let shares: [Share]

    public init(shares: [Share]) {
        self.shares = shares
    }

    /// Weights scaled to whole percentages that add up to exactly 100 (largest remainder method).
    /// Negative weights count as 0; if everything is 0 the split is even.
    public func percentages() -> [String: Int] {
        guard !shares.isEmpty else { return [:] }
        let weights = shares.map { max($0.weight, 0) }
        let total = weights.reduce(0, +)
        let raw = total > 0 ? weights.map { $0 / total * 100 } : Array(repeating: 100 / Double(shares.count), count: shares.count)
        var whole = raw.map { Int($0.rounded(.down)) }
        let left = 100 - whole.reduce(0, +)
        let order = raw.indices.sorted { (raw[$0] - Double(whole[$0]), $1) > (raw[$1] - Double(whole[$1]), $0) }
        for i in order.prefix(left) { whole[i] += 1 }
        return Dictionary(uniqueKeysWithValues: zip(shares.map(\.id), whole))
    }

    /// Returns a copy with one share set to `percent` and the others scaled to fill the rest, keeping their ratio.
    public func setting(_ id: String, to percent: Double) -> InterviewMix {
        let p = min(max(percent, 0), 100)
        let others = shares.filter { $0.id != id }
        let othersTotal = others.reduce(0) { $0 + max($1.weight, 0) }
        return InterviewMix(shares: shares.map { share in
            if share.id == id { return Share(id: share.id, name: share.name, weight: p, reasons: share.reasons) }
            let w = othersTotal > 0 ? max(share.weight, 0) / othersTotal * (100 - p) : (100 - p) / Double(others.count)
            return Share(id: share.id, name: share.name, weight: w, reasons: share.reasons)
        })
    }
}
