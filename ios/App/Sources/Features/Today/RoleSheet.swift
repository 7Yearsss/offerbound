import SwiftUI
import OfferboundCore

/// R1: switch between target roles. Each keeps its own plan and progress.
struct RoleSheet: View {
    let roles: [Role]
    let activeID: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your roles")
                .font(.title3.weight(.semibold))
                .padding(.bottom, 6)
            ForEach(roles) { role in
                Button { dismiss() } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(role.name) · \(role.level.title)").font(.body.weight(.semibold))
                            Text(role.note).font(.footnote).foregroundStyle(Palette.sub)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(role.readiness)").font(.title3.bold()).monospacedDigit()
                            Text("ready").font(.caption2).foregroundStyle(Palette.faint)
                        }
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(14)
                    .background(Palette.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(role.id == activeID ? Palette.ink : Palette.line, lineWidth: role.id == activeID ? 2 : 1)
                    }
                }
                .buttonStyle(PressStyle())
            }
            Button {} label: {
                Label("Add a role", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Palette.ring, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
            }
            .buttonStyle(PressStyle())
            Text("Each role keeps its own plan and progress.")
                .font(.footnote)
                .foregroundStyle(Palette.sub)
                .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .padding(20)
        .padding(.top, 8)
    }
}
