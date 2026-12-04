import SwiftUI
import OfferboundCore

struct PathView: View {
    let role: Role
    @Environment(AppModel.self) private var model
    @State private var showRoles = false
    @State private var expanded: String?

    var body: some View {
        let domains = model.path
        NavigationStack {
            ZStack {
                AmbientBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Path")
                            .font(.display)
                            .foregroundStyle(Palette.ink)
                            .padding(.top, 8)
                            .entrance(0)
                        RolePill(role: role) { showRoles = true }.entrance(1)
                        ProgressRow(domains: domains).entrance(2)
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(domains.enumerated()), id: \.element.id) { index, domain in
                                DomainSection(domain: domain, isExpanded: expanded == domain.id) {
                                    withAnimation(Motion.smooth) { expanded = expanded == domain.id ? nil : domain.id }
                                }
                                .entrance(3 + index)
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
            .navigationDestination(for: String.self) { id in
                if let point = model.point(id) { KnowledgePointView(point: point) }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showRoles) {
            RoleSheet(roles: [role], activeID: role.id).presentationDetents([.medium])
        }
        .sensoryFeedback(.selection, trigger: expanded)
        .onAppear {
            if expanded == nil { expanded = domains.first { $0.weakCount > 0 }?.id ?? domains.first?.id }
        }
    }
}

private struct ProgressRow: View {
    let domains: [DomainProgress]

    private var total: Int { domains.reduce(0) { $0 + $1.points.count } }
    private var done: Int { domains.reduce(0) { $0 + $1.points.filter { $0.state == .solid || $0.state == .familiar }.count } }
    private var weak: Int { domains.reduce(0) { $0 + $1.weakCount } }

    var body: some View {
        HStack(spacing: 14) {
            (Text("\(done)").font(.title2.bold()) + Text(" / \(total)").font(.subheadline).foregroundStyle(Palette.sub))
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
            GeometryReader { geo in
                let unit = total == 0 ? 0 : geo.size.width / CGFloat(total)
                HStack(spacing: 2) {
                    Capsule().fill(Palette.ink).frame(width: max(0, unit * CGFloat(done) - 2))
                    if weak > 0 { Capsule().fill(Palette.coral).frame(width: max(4, unit * CGFloat(weak) - 2)) }
                    Capsule().fill(Palette.mute)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) topics done, \(weak) weak")
    }
}

private struct DomainSection: View {
    let domain: DomainProgress
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 14) {
                    DomainRing(percent: domain.percent, weak: domain.weakCount > 0)
                    Text(domain.name)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    if domain.weakCount > 0 { Chip(text: "\(domain.weakCount) weak", tone: .coral) }
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.faint)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(isExpanded ? 16 : 0)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(isExpanded ? .isSelected : [])

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(domain.points) { point in
                        NavigationLink(value: point.id) {
                            HStack(spacing: 12) {
                                Circle().fill(color(point.state)).frame(width: 8, height: 8)
                                Text(point.title)
                                    .font(.subheadline)
                                    .foregroundStyle(Palette.ink)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Palette.faint)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("point-\(point.id)")
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background {
            if isExpanded { Color.clear.cardSurface(radius: 22, sheen: false) }
        }
    }

    private func color(_ state: KnowledgePoint.State) -> Color {
        switch state {
        case .weak: Palette.coral
        case .new: Palette.ring
        case .familiar: Palette.ink.opacity(0.5)
        case .solid: Palette.ink
        }
    }
}

#Preview {
    PathView(role: SampleData.today.role).environment(AppModel.live())
}
