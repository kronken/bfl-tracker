import SwiftData
import SwiftUI

// MARK: - Rows

/// An item in a pick list: thumbnail, name, a detail line and a checkmark.
struct ItemPickRow: View {
    let item: Item
    var detail: String
    var isOn = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ItemImageView(content: item.thumbnailContent, cornerRadius: Radius.thumb, iconSize: 20)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.listName)
                        .font(.body)
                        .foregroundStyle(.textPrimary)
                        .lineLimit(1)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.textPrimary)
                    .opacity(isOn ? 1 : 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private func wearsText(_ count: Int) -> String {
    count == 1 ? "1 wear" : "\(count.formatted()) wears"
}

// MARK: - Picking the main item (item form)

/// "Add-on to": the items this one can be worn with, or None.
struct AddOnMainPicker: View {
    var candidates: [Item]
    var selectedID: UUID?
    var onSelect: (Item?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var shown: [Item] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return candidates }
        return candidates.filter {
            $0.listName.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || $0.categoryName.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if candidates.count > 8 { SearchField(prompt: "Search your items", text: $query) }
                    LazyVStack(spacing: 0) {
                        Button { choose(nil) } label: {
                            HStack {
                                Text("None")
                                    .font(.body)
                                    .foregroundStyle(.textPrimary)
                                Spacer()
                                Image(systemName: "checkmark")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.textPrimary)
                                    .opacity(selectedID == nil ? 1 : 0)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 50)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        ForEach(shown) { item in
                            RowDivider()
                            ItemPickRow(item: item, detail: item.categoryName, isOn: item.id == selectedID) {
                                choose(item)
                            }
                        }
                    }
                    .card(padding: nil)
                    Text("An add-on is only worn with its main item, like a lining in a coat or liners in mittens.")
                        .font(.footnote)
                        .foregroundStyle(.textSecondary)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(.appBackground)
            .navigationTitle("Add-on to")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.tint(.textPrimary)
                }
            }
        }
        .presentationBackground(.appBackground)
    }

    private func choose(_ item: Item?) {
        onSelect(item)
        dismiss()
    }
}

// MARK: - Adding an add-on (item screen)

/// "Add an add-on": a new item, or one already owned.
struct AddAddOnSheet: View {
    let main: Item

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Item.name) private var items: [Item]
    @State private var showNewAddOn = false

    private var candidates: [Item] {
        items.filter { !$0.isAddOn && $0.canBecomeAddOn(of: main) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Something only worn with \(main.listName), like a lining or liners.")
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)
                        .padding(.horizontal, 4)
                    Button { showNewAddOn = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.textPrimary)
                                .frame(width: 44, height: 44)
                                .background(.surfaceRaised, in: .rect(cornerRadius: Radius.thumb))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("New add-on")
                                    .font(.body)
                                    .foregroundStyle(.textPrimary)
                                Text("Photo, price and the rest, like any item")
                                    .font(.footnote)
                                    .foregroundStyle(.textSecondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 64)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .card(padding: nil)

                    if !candidates.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel("Or choose something you own")
                            LazyVStack(spacing: 0) {
                                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { RowDivider() }
                                    ItemPickRow(item: item,
                                                detail: "\(item.categoryName) · \(wearsText(item.stats.wearCount))") {
                                        attach(item)
                                    }
                                }
                            }
                            .card(padding: nil)
                            Text("Its wears so far stay. From now on it’s only logged together with \(main.listName).")
                                .font(.footnote)
                                .foregroundStyle(.textSecondary)
                                .padding(.horizontal, 4)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(.appBackground)
            .navigationTitle("Add an add-on")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.tint(.textPrimary)
                }
            }
        }
        .presentationBackground(.appBackground)
        .sheet(isPresented: $showNewAddOn) {
            ItemFormView(mode: .new, addOnTo: main) { _ in dismiss() }
        }
    }

    private func attach(_ item: Item) {
        item.addOnTo = main
        item.isDailyDriver = false
        try? modelContext.save()
        dismiss()
    }
}

// MARK: - Item screen cards

/// On a main item: its add-ons, how often each was attached, and Add.
struct AddOnsCard: View {
    let main: Item
    var onAdd: () -> Void

    var body: some View {
        let addOns = (main.addOns ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let mainDays = main.loggedDayKeys
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Add-ons")
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                Spacer()
                if !addOns.isEmpty {
                    Text("Worn only with this")
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)
                }
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(addOns) { addOn in
                    NavigationLink(value: addOn) {
                        AddOnRow(addOn: addOn, mainDays: mainDays)
                    }
                    .buttonStyle(.plain)
                    RowDivider()
                }
                if main.canHaveAddOns {
                    Button(action: onAdd) {
                        Label("Add an add-on", systemImage: "plus")
                            .font(.rowDetail.weight(.semibold))
                            .foregroundStyle(.dataBlue)
                            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: nil)
            if addOns.isEmpty {
                Text("A lining, a hood or liners: something only worn with this.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, 4)
            } else {
                let total = main.stats.totalCostCents + addOns.reduce(0) { $0 + $1.stats.totalCostCents }
                Text("\(Money.format(cents: total)) with add-ons. Each keeps its own cost per wear.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// "Quilted lining · Attached 34 of 120 days · €2.65 / wear".
private struct AddOnRow: View {
    let addOn: Item
    let mainDays: Set<String>

    var body: some View {
        let stats = addOn.stats
        let attached = addOn.loggedDayKeys.intersection(mainDays).count
        var parts: [String] = []
        if addOn.isSold { parts.append("Sold") }
        parts.append(mainDays.isEmpty ? wearsText(stats.wearCount) : "Attached \(attached) of \(mainDays.count) days")
        if let cpw = stats.costPerWearCents { parts.append("\(Money.format(fractionalCents: cpw)) / wear") }
        return HStack(spacing: 12) {
            ItemImageView(content: addOn.thumbnailContent, cornerRadius: Radius.thumb, iconSize: 20)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(addOn.listName)
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                Text(parts.joined(separator: " · "))
                    .font(.rowDetail)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .contentShape(.rect)
    }
}

/// On an add-on: the item it belongs to.
struct AddOnOfCard: View {
    let addOn: Item
    let main: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add-on to")
                .font(.rowTitle)
                .foregroundStyle(.textPrimary)
                .padding(.horizontal, 4)
            NavigationLink(value: main) {
                ItemLinkRow(item: main, detail: "\(main.categoryName) · \(wearsText(main.stats.wearCount))")
            }
            .buttonStyle(.plain)
            .card(padding: nil)
            Text("Only logged together with \(main.listName), and follows its weather. Change it under Edit.")
                .font(.footnote)
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, 4)
        }
    }
}

/// A tappable item row with a chevron.
private struct ItemLinkRow: View {
    let item: Item
    var detail: String

    var body: some View {
        HStack(spacing: 12) {
            ItemImageView(content: item.thumbnailContent, cornerRadius: Radius.thumb, iconSize: 20)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.listName)
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.textTertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .contentShape(.rect)
    }
}
