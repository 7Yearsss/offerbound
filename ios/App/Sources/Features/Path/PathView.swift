import SwiftUI
import OfferboundCore

struct PathView: View {
    let role: Role
    let domains: [DomainProgress]
    @State private var showRoles = false

    private var done: Int { 18 }
    private var total: Int { 45 }

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Path")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Palette.ink)
                        .padding(.top, 8)
                        .entrance(0)
                    RolePill(role: role) { showRoles = true }.entrance(1)
                    progressRow.entrance(2)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(domains.enumerated()), id: \.element.id) { index, domain in
                            DomainRow(domain: domain).entrance(3 + index)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showRoles) {
            RoleSheet(roles: SampleData.roles, activeID: role.id).presentationDetents([.medium])
        }
    }

    private var progressRow: some View {
        HStack(spacing: 14) {
            (Text("\(done)").font(.title2.bold()) + Text(" / \(total)").font(.subheadline).foregroundStyle(Palette.sub))
                .foregroundStyle(Palette.ink)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    Capsule().fill(Palette.ink).frame(width: geo.size.width * 0.4)
                    Capsule().fill(Palette.coral).frame(width: geo.size.width * 0.07)
                    Capsule().fill(Palette.mute)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) topics done")
    }
}

private struct DomainRow: View {
    let domain: DomainProgress

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            DomainRing(percent: domain.percent, weak: domain.weakCount > 0)
            if domain.points.isEmpty {
                HStack {
                    Text(domain.name)
                        .font(.headline)
                        .foregroundStyle(domain.percent == 0 ? Palette.sub : Palette.ink)
                    Spacer()
                    if domain.weakCount > 0 { Chip(text: "\(domain.weakCount) weak", tone: .coral) }
                }
                .frame(minHeight: 46)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(domain.name).font(.headline)
                        Spacer()
                        Chip(text: "\(domain.weakCount) weak", tone: .coral)
                    }
                    ForEach(domain.points) { point in
                        HStack(spacing: 10) {
                            Circle().fill(color(point.state)).frame(width: 7, height: 7)
                            Text(point.title).font(.subheadline)
                        }
                    }
                }
                .foregroundStyle(Palette.ink)
                .padding(16)
                .cardSurface(radius: 20)
            }
        }
    }

    private func color(_ state: KnowledgePoint.State) -> Color {
        switch state {
        case .weak: Palette.coral
        case .new: Palette.ring
        case .familiar, .solid: Palette.ink
        }
    }
}

#Preview {
    PathView(role: SampleData.today.role, domains: SampleData.path)
}
