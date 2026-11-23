import SwiftUI

/// Asked when patina tracking is turned on for an item that already has a
/// photo: start the journal with it (and say when it was taken), or start
/// empty and keep it until the first journal photo.
struct StartJournalSheet: View {
    var photo: ItemImageContent
    /// When the photo was most likely taken: the day the item was added.
    var suggestedDate: Date
    var earliestDate: Date
    var wearsAt: (Date) -> Int
    var onChoose: (ItemDraft.JournalStart) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        ItemImageView(content: photo, cornerRadius: Radius.tile, iconSize: 28)
                            .frame(width: 84, height: 84)
                        Text("Start the journal with the current photo?")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("It becomes the first entry. When was it taken?")
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)

                    VStack(spacing: 0) {
                        FormRow(label: "Taken") {
                            DatePicker("Taken", selection: $date, in: earliestDate...Date.now, displayedComponents: .date)
                                .labelsHidden()
                        }
                        RowDivider()
                        FormRow(label: "Wears by then", detail: "Worked out from your log") {
                            Text(PatinaCopy.wears(wearsAt(date)))
                                .font(.number(.body))
                                .foregroundStyle(.textPrimary)
                        }
                    }
                    .foregroundStyle(.textPrimary)
                    .card(padding: nil)

                    VStack(spacing: 10) {
                        Button("Use current photo") {
                            onChoose(.currentPhoto(date: date, wears: wearsAt(date)))
                            dismiss()
                        }
                        .buttonStyle(.primary)
                        Button("Start empty") {
                            onChoose(.empty)
                            dismiss()
                        }
                        .buttonStyle(.secondary)
                    }
                    Text("Start empty keeps the current photo until your first journal photo.")
                        .font(.footnote)
                        .foregroundStyle(.textSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(.appBackground)
            .navigationTitle("Patina journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(.textPrimary)
                }
            }
        }
        .presentationBackground(.appBackground)
        .onAppear { date = min(max(suggestedDate, earliestDate), .now) }
    }
}

/// Shared wording for the patina journal.
nonisolated enum PatinaCopy {
    static func wears(_ count: Int) -> String { count == 1 ? "1 wear" : "\(count.formatted()) wears" }
    static func photos(_ count: Int) -> String { count == 1 ? "1 photo" : "\(count) photos" }
}
