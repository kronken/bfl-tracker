import SwiftData
import SwiftUI

/// Add a patina photo, or edit one (with Delete). The wear count follows the
/// date until the user changes it.
struct PatinaEntrySheet: View {
    let item: Item
    /// nil for a new photo.
    var entry: PatinaEntry?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var photo: DraftPhoto?
    @State private var isProcessing = false
    @State private var date = Date.now
    @State private var wears = 0
    @State private var wearsEdited = false
    @State private var note = ""
    @State private var confirmDelete = false

    private var calculated: Int { item.patinaWears(at: date) }
    private var isLatest: Bool { date >= (item.patinaJournal.filter { $0.id != entry?.id }.last?.date ?? .distantPast) }

    var body: some View {
        EditSheet(title: entry == nil ? "Patina photo" : "Edit patina photo",
                  canSave: photo != nil && !isProcessing, onSave: save) {
            PhotoSection(photo: $photo, isProcessing: $isProcessing, name: item.name, iconName: item.categoryIconName)
            if photo == nil && !isProcessing {
                Text("Same angle and light as last time shows the change best.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.top, -8)
            }

            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    FormRow(label: "Date") {
                        DatePicker("Date", selection: $date, in: earliest...Date.now, displayedComponents: .date)
                            .labelsHidden()
                    }
                    RowDivider()
                    FormRow(label: "Wears by then",
                            detail: wearsEdited && wears != calculated
                                ? "Your number · calculated \(calculated.formatted())" : "Calculated from your log") {
                        CountStepper(value: Binding(get: { wears }, set: { wears = $0; wearsEdited = true }),
                                     range: 0...99_999, label: "Wears by then")
                    }
                    RowDivider()
                    FormRow(label: "Note") {
                        TextField("Note", text: $note,
                                  prompt: Text("Optional, e.g. after first resole").foregroundStyle(.textTertiary))
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.sentences)
                    }
                }
                .foregroundStyle(.textPrimary)
                .card(padding: nil)
                Text(isLatest ? "This becomes the item’s photo everywhere."
                              : "An earlier date puts the photo in its place in the journal. The item’s photo stays the newest one.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, 4)
            }

            if entry != nil {
                Button("Delete photo", role: .destructive) { confirmDelete = true }
                    .font(.body)
                    .foregroundStyle(.destructive)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
        }
        .onAppear(perform: load)
        .onChange(of: date) { if !wearsEdited { wears = calculated } }
        .confirmationDialog("Delete this photo?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete photo", role: .destructive, action: delete)
        } message: {
            Text("It’s removed from the patina journal.")
        }
    }

    /// No earlier than the purchase, unless an older entry says otherwise.
    private var earliest: Date {
        min(Calendar.current.startOfDay(for: item.purchaseDate), entry?.date ?? .now)
    }

    private func load() {
        if let entry {
            photo = DraftPhoto(entry: entry)
            date = entry.date
            wears = entry.wearCount
            wearsEdited = entry.wearCount != calculated
            note = entry.note
        } else {
            date = .now
            wears = calculated
        }
    }

    private func save() {
        guard let photo else { return }
        let target = entry ?? {
            let new = PatinaEntry(date: date, wearCount: wears)
            modelContext.insert(new)
            new.item = item
            return new
        }()
        target.date = date
        target.wearCount = wears
        target.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        target.setPhoto(photo)
        item.applyLatestPatinaPhoto()
        try? modelContext.save()
        // Switching between original and cutout on an old photo needs a new thumbnail.
        if photo.chosenThumbnail == nil || photo.chosenTint == nil {
            let item = item
            Task {
                target.thumbnail = await PhotoProcessor.thumbnail(from: photo.chosen, hasAlpha: photo.usesCutout)
                target.tintHex = await PhotoProcessor.tintHex(from: photo.chosen)
                item.applyLatestPatinaPhoto()
                try? target.modelContext?.save()
            }
        }
    }

    private func delete() {
        guard let entry else { return }
        modelContext.delete(entry)
        item.patinaEntries?.removeAll { $0.id == entry.id }
        item.applyLatestPatinaPhoto()
        try? modelContext.save()
        dismiss()
    }
}

extension DraftPhoto {
    init?(entry: PatinaEntry) {
        guard let original = entry.photoOriginal else { return nil }
        self.init(original: original, cutout: entry.photoCutout, usesCutout: entry.usesCutout && entry.photoCutout != nil,
                  thumbnail: entry.thumbnail, tint: entry.tintHex)
    }
}
