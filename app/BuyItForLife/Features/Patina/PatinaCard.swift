import SwiftUI

/// The two photos in the compare slider; nil means the default (first and
/// newest).
struct PatinaPair: Equatable {
    var olderID: UUID?
    var newerID: UUID?

    /// The entries to compare, older first, falling back to first and newest.
    func resolve(in journal: [PatinaEntry]) -> (older: PatinaEntry, newer: PatinaEntry)? {
        guard let first = journal.first, let last = journal.last, journal.count >= 2 else { return nil }
        let older = journal.first { $0.id == olderID } ?? first
        var newer = journal.first { $0.id == newerID } ?? last
        if newer.id == older.id { newer = older.id == last.id ? first : last }
        let a = journal.firstIndex { $0.id == older.id } ?? 0
        let b = journal.firstIndex { $0.id == newer.id } ?? 0
        return a < b ? (older, newer) : (newer, older)
    }

    /// Puts `entry` in place of whichever photo is nearer in the journal.
    mutating func choose(_ entry: PatinaEntry, in journal: [PatinaEntry]) {
        guard let current = resolve(in: journal),
              let index = journal.firstIndex(where: { $0.id == entry.id }),
              let a = journal.firstIndex(where: { $0.id == current.older.id }),
              let b = journal.firstIndex(where: { $0.id == current.newer.id }),
              index != a, index != b
        else { return }
        if abs(index - a) <= abs(index - b) {
            olderID = entry.id
            newerID = current.newer.id
        } else {
            olderID = current.older.id
            newerID = entry.id
        }
    }
}

/// "Patina journal" on the item screen: compare two photos with a slider,
/// pick them from the row below, open the viewer or add a photo.
struct PatinaCard: View {
    let item: Item
    @Binding var pair: PatinaPair
    var onAdd: () -> Void
    var onOpen: (PatinaEntry) -> Void

    var body: some View {
        let journal = item.patinaJournal
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Patina journal")
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                Spacer()
                if let last = journal.last {
                    Button(PatinaCopy.photos(journal.count)) { onOpen(last) }
                        .font(.rowDetail)
                        .foregroundStyle(.dataBlue)
                        .buttonStyle(.plain)
                }
            }

            if let compared = pair.resolve(in: journal) {
                PatinaCompareSlider(older: compared.older, newer: compared.newer, item: item)
                thumbnails(journal, compared: compared)
                HStack {
                    HStack(spacing: 4) {
                        Text("Tap a photo to compare")
                        if pair != PatinaPair() {
                            Text("·")
                            Button("Reset") { withAnimation(.snappy) { pair = PatinaPair() } }
                                .foregroundStyle(.dataBlue)
                                .buttonStyle(.plain)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    Spacer(minLength: 8)
                    addButton
                }
            } else if let only = journal.first {
                // The big photo above already shows it, so just a thumbnail here.
                HStack(spacing: 12) {
                    Button { onOpen(only) } label: {
                        ItemImageView(content: only.imageContent(name: item.name, iconName: item.categoryIconName),
                                      cornerRadius: Radius.thumb, iconSize: 18)
                            .frame(width: 58, height: 58)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Patina photo, \(only.date.formatted(date: .abbreviated, time: .omitted))")
                    .accessibilityHint("Opens the photo")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(only.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.rowDetail.weight(.semibold))
                            .foregroundStyle(.textPrimary)
                        Text(PatinaCopy.wears(only.wearCount))
                            .font(.number(.subheadline, weight: .regular))
                            .foregroundStyle(.textSecondary)
                    }
                    Spacer(minLength: 8)
                    addButton
                }
                Text("Add another photo later to compare.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
            } else {
                HStack {
                    Text("Add the first photo to start the journal.")
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)
                    Spacer(minLength: 8)
                    addButton
                }
            }
        }
        .card()
    }

    private var addButton: some View {
        Button(action: onAdd) {
            Label("Add photo", systemImage: "plus")
                .font(.rowDetail.weight(.semibold))
                .foregroundStyle(.onAccent)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(.accentGold, in: .capsule)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.plain)
    }

    private func thumbnails(_ journal: [PatinaEntry],
                            compared: (older: PatinaEntry, newer: PatinaEntry)) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(journal) { entry in
                    let letter = entry.id == compared.older.id ? "A" : entry.id == compared.newer.id ? "B" : nil
                    Button {
                        withAnimation(.snappy) { pair.choose(entry, in: journal) }
                    } label: {
                        ItemImageView(content: entry.imageContent(name: item.name, iconName: item.categoryIconName),
                                      cornerRadius: Radius.thumb, iconSize: 18)
                            .frame(width: 58, height: 58)
                            .overlay(alignment: .topLeading) {
                                if let letter { badge(letter).padding(4) }
                            }
                            .overlay {
                                if letter != nil {
                                    RoundedRectangle(cornerRadius: Radius.thumb + 2)
                                        .strokeBorder(.textPrimary, lineWidth: 2)
                                        .padding(-3)
                                }
                            }
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("View", systemImage: "photo") { onOpen(entry) }
                    }
                    .accessibilityLabel("\(entry.date.formatted(date: .abbreviated, time: .omitted)), \(PatinaCopy.wears(entry.wearCount))")
                    .accessibilityHint(letter == nil ? "Compares this photo" : "Photo \(letter!) in the comparison")
                }
            }
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -3)
    }

    private func badge(_ letter: String) -> some View {
        Text(letter)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.appBackground)
            .frame(width: 18, height: 18)
            .background(.textPrimary, in: .circle)
    }
}

/// "A · Mar 2024" over "0 wears", on a dark chip.
struct PatinaCaption: View {
    let entry: PatinaEntry
    var letter: String?
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text([letter, entry.date.formatted(.dateTime.month(.abbreviated).year())].compactMap { $0 }.joined(separator: " · "))
                .font(.label.weight(.semibold))
                .foregroundStyle(.textPrimary)
            Text(PatinaCopy.wears(entry.wearCount))
                .font(.number(.caption, weight: .regular))
                .foregroundStyle(.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.appBackground.opacity(0.72), in: .rect(cornerRadius: 8))
    }
}

/// Two photos on top of each other; drag the handle to show more of either.
struct PatinaCompareSlider: View {
    let older: PatinaEntry
    let newer: PatinaEntry
    let item: Item

    @State private var position: CGFloat = 0.5

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x = width * position
            ZStack(alignment: .leading) {
                photo(older)
                photo(newer)
                    .mask(alignment: .trailing) { Rectangle().frame(width: max(0, width - x)) }
                Rectangle()
                    .fill(.textPrimary)
                    .frame(width: 2)
                    .offset(x: x - 1)
                Image(systemName: "chevron.left.chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.appBackground)
                    .frame(width: 32, height: 32)
                    .background(.textPrimary, in: .circle)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .offset(x: x - 16)
            }
            .overlay(alignment: .bottomLeading) { PatinaCaption(entry: older, letter: "A").padding(10) }
            .overlay(alignment: .bottomTrailing) {
                PatinaCaption(entry: newer, letter: "B", alignment: .trailing).padding(10)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                position = min(1, max(0, value.location.x / max(1, width)))
            })
        }
        .frame(height: 220)
        .clipShape(.rect(cornerRadius: Radius.tile))
        .accessibilityElement()
        .accessibilityLabel("Compare \(older.date.formatted(date: .abbreviated, time: .omitted)) with \(newer.date.formatted(date: .abbreviated, time: .omitted))")
        .accessibilityValue("\(Int(((1 - position) * 100).rounded())) percent of the newer photo")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: position = max(0, position - 0.1)
            case .decrement: position = min(1, position + 0.1)
            @unknown default: break
            }
        }
    }

    private func photo(_ entry: PatinaEntry) -> some View {
        ItemImageView(content: entry.imageContent(name: item.name, iconName: item.categoryIconName, full: true),
                      cornerRadius: 0, iconSize: 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
