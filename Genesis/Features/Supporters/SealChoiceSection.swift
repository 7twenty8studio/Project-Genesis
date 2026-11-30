import SwiftUI

/// Support Versely › Seal to Show: for a Founder who also tipped, which of
/// their seals shows beside their name (here, in Settings and, when they show
/// their seal, in their groups): the gold, the copper, or both, gold first.
/// Both show until they choose (`SealChoice`).
struct SealChoiceSection: View {
    @Environment(SupporterService.self) private var supporters
    @Environment(\.palette) private var palette
    @State private var error: String?

    private var selected: SealChoice { supporters.sealChoice ?? .both }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                ForEach(SealChoice.allCases) { choice in
                    option(choice)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Seal to Show")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let error {
                    Text(error).foregroundStyle(.red)
                }
                Text("You hold both seals. Choose the one shown beside your name, or show both.")
            }
        }
        .listRowBackground(palette.surface)
    }

    private func option(_ choice: SealChoice) -> some View {
        let isSelected = choice == selected
        return Button {
            choose(choice)
        } label: {
            VStack(spacing: 8) {
                SupporterSeals(levels: SealChoice.seals(held: [.founder, .supporter], choice: choice), size: choice == .both ? 30 : 40)
                    .frame(height: 44)
                Text(choice.title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(palette.text)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? palette.accent.opacity(0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? palette.accent : palette.secondaryText.opacity(0.25), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("support.seal.\(choice.rawValue)")
    }

    private func choose(_ choice: SealChoice) {
        guard choice != supporters.sealChoice else { return }
        error = nil
        Task {
            do {
                try await supporters.chooseSeal(choice)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
