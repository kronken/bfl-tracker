import SwiftUI

/// Every journal photo full-screen, swiping in date order, with its date,
/// wears and note. Compare puts the photo next to the newest one on the item
/// screen.
struct PatinaViewer: View {
    let item: Item
    var startID: UUID
    var onCompare: (PatinaEntry) -> Void
    var onEdit: (PatinaEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?

    var body: some View {
        let journal = item.patinaJournal
        let index = journal.firstIndex { $0.id == selection } ?? 0
        VStack(spacing: 16) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Close")
                Spacer()
                if !journal.isEmpty {
                    Text("\(index + 1) of \(journal.count)")
                        .font(.number(.subheadline, weight: .regular))
                        .foregroundStyle(.textSecondary)
                }
                Spacer()
                Button("Edit") {
                    if journal.indices.contains(index) { onEdit(journal[index]) }
                }
                .tint(.textPrimary)
                .buttonStyle(.glass)
                .disabled(journal.isEmpty)
            }

            TabView(selection: $selection) {
                ForEach(journal) { entry in
                    ItemImageView(content: entry.imageContent(name: item.name, iconName: item.categoryIconName, full: true),
                                  cornerRadius: Radius.card, iconSize: 56, fillsFrame: false)
                        .tag(Optional(entry.id))
                        .accessibilityLabel("Patina photo, \(entry.date.formatted(date: .long, time: .omitted))")
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            if journal.indices.contains(index) {
                let entry = journal[index]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(entry.date.formatted(date: .long, time: .omitted))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.textPrimary)
                        Text(PatinaCopy.wears(entry.wearCount))
                            .font(.number(.body, weight: .regular))
                            .foregroundStyle(.textSecondary)
                    }
                    if !entry.note.isEmpty {
                        Text(entry.note)
                            .font(.rowDetail)
                            .foregroundStyle(.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)

                if entry.id != journal.last?.id {
                    Button {
                        onCompare(entry)
                        dismiss()
                    } label: {
                        Label("Compare with newest", systemImage: "rectangle.split.2x1")
                    }
                    .buttonStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.black.ignoresSafeArea())
        .onAppear { selection = startID }
        .onChange(of: journal.map(\.id)) { _, ids in
            // The shown photo was deleted.
            if let selection, !ids.contains(selection) { self.selection = ids.last }
            if ids.isEmpty { dismiss() }
        }
    }
}
