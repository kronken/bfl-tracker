import Charts
import SwiftData
import SwiftUI

/// A wish's page: photos, price history, waiting time, what it would cost per
/// wear, the budget, and Mark as bought.
struct WishDetailView: View {
    let wish: WishItem
    /// Called with the new item after Mark as bought; the wish is gone by then.
    var onBought: (Item) -> Void = { _ in }

    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @Query private var items: [Item]

    @State private var showEdit = false
    @State private var priceSheet: PriceSheetTarget?
    @State private var showBuy = false
    @State private var boughtItem: Item?

    private enum PriceSheetTarget: Identifiable {
        case new
        case edit(WishPrice)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let price): price.id.uuidString
            }
        }
    }

    var body: some View {
        let facts = wish.priceFacts
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                photos
                titleBlock
                priceCard(facts)
                if wish.waitDays != nil { waitingCard.id("waiting") }
                if let price = facts.current { ifYouBuyCard(priceCents: price) }
                if settings.buyLessEnabled, let price = facts.current { budgetCard(priceCents: price) }
                if !wish.notes.isEmpty { notesCard }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        #if DEBUG
        .modifier(DebugScrollTo(proxy: proxy))
        #endif
        }
        .scrollIndicators(.hidden)
        .background(.appBackground)
        .safeAreaInset(edge: .bottom) {
            Button { showBuy = true } label: {
                Label("Mark as bought", systemImage: "checkmark")
            }
            .buttonStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(.appBackground.opacity(0.92))
        }
        .toolbarVisibility(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showEdit = true }.tint(.textPrimary)
            }
        }
        .sheet(isPresented: $showEdit) { WishFormView(mode: .edit(wish)) }
        .sheet(item: $priceSheet) { target in
            switch target {
            case .new: WishPriceSheet(wish: wish, price: nil)
            case .edit(let price): WishPriceSheet(wish: wish, price: price)
            }
        }
        .sheet(isPresented: $showBuy, onDismiss: finishBuying) {
            ItemFormView(mode: .new, fromWish: wish) { item in boughtItem = item }
        }
    }

    /// After the item is saved: the wish is done.
    private func finishBuying() {
        guard let item = boughtItem else { return }
        WishReminders.cancel(for: wish)
        modelContext.delete(wish)
        try? modelContext.save()
        onBought(item)
    }

    // MARK: Header

    @ViewBuilder
    private var photos: some View {
        let photos = wish.sortedPhotos
        if photos.isEmpty {
            ItemImageView(content: wish.thumbnailContent, cornerRadius: Radius.card, iconSize: 48)
                .frame(height: 220)
        } else {
            TabView {
                ForEach(photos) { photo in
                    ItemImageView(
                        content: ItemImageContent(imageData: photo.usesCutout ? (photo.photoCutout ?? photo.photoOriginal)
                                                                             : photo.photoOriginal,
                                                  isCutout: photo.usesCutout, tintHex: photo.tintHex, name: wish.name,
                                                  iconName: wish.category?.iconName ?? ClothingCategory.genericIcon),
                        cornerRadius: Radius.card, iconSize: 48
                    )
                    .padding(.bottom, photos.count > 1 ? 28 : 0)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
            .frame(height: photos.count > 1 ? 340 : 312)
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(wish.name)
                .font(.cardTitle)
                .foregroundStyle(.textPrimary)
            Text(subtitle)
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
            if let link = wish.link, let url = URL(string: link.contains("://") ? link : "https://\(link)") {
                Link(destination: url) {
                    Label("Store page", systemImage: "arrow.up.right")
                        .font(.rowDetail.weight(.semibold))
                        .foregroundStyle(.dataBlue)
                        .frame(minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    /// "Hollis & Vane · Footwear · tried 43, a bit tight at the toe".
    private var subtitle: String {
        var parts: [String] = []
        if let brand = wish.brand?.name { parts.append(brand) }
        if let category = wish.category?.name { parts.append(category) }
        let size = wish.size.map { "tried \($0)" }
        // "a bit tight at the toe" mid-sentence.
        let fitNote = wish.fitNote.map { $0.prefix(1).lowercased() + $0.dropFirst() }
        if let fit = [size, fitNote].compactMap({ $0 }).joined(separator: ", ").nilIfEmpty { parts.append(fit) }
        let wanted = WishMath.daysWanted(since: wish.createdAt)
        parts.append(wanted == 0 ? "added today" : wanted == 1 ? "wanted 1 day" : "wanted \(wanted) days")
        return parts.joined(separator: " · ")
    }

    // MARK: Price

    private func priceCard(_ facts: WishPriceFacts) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PRICE").font(.label).tracking(0.3).foregroundStyle(.textSecondary)
            if let current = facts.current {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Money.format(cents: current))
                        .font(.heroNumber)
                        .foregroundStyle(.textPrimary)
                    if let change = facts.change, change != 0 {
                        Text(changeText(change, lowest: facts.isLowestSeen))
                            .font(.number(.subheadline))
                            .foregroundStyle(change < 0 ? .positive : .warning)
                    }
                }
                if facts.prices.count > 1 { priceChart(facts) }
                VStack(spacing: 0) {
                    ForEach(Array(wish.sortedPrices.reversed().enumerated()), id: \.element.id) { index, price in
                        if index > 0 { RowDivider() }
                        Button { priceSheet = .edit(price) } label: { priceRow(price) }
                            .buttonStyle(.plain)
                    }
                }
            } else {
                Text("No price yet. Add one to follow how it changes.")
                    .font(.rowDetail)
                    .foregroundStyle(.textSecondary)
            }
            Button { priceSheet = .new } label: {
                Label("Add a price", systemImage: "plus")
                    .font(.rowDetail.weight(.semibold))
                    .foregroundStyle(.dataBlue)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    /// "↓ €71 · lowest seen", "↑ €20".
    private func changeText(_ change: Int, lowest: Bool) -> String {
        let arrow = change < 0 ? "↓" : "↑"
        let text = "\(arrow) \(Money.format(cents: abs(change)))"
        return lowest ? "\(text) · lowest seen" : text
    }

    private func priceChart(_ facts: WishPriceFacts) -> some View {
        Chart(Array(facts.prices.enumerated()), id: \.offset) { _, point in
            LineMark(x: .value("Date", point.date), y: .value("Price", Double(point.cents) / 100))
                .foregroundStyle(.dataBlue)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            PointMark(x: .value("Date", point.date), y: .value("Price", Double(point.cents) / 100))
                .foregroundStyle(.dataBlue)
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [2, 4])).foregroundStyle(.stroke)
                AxisValueLabel().foregroundStyle(.textSecondary)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 90)
        .accessibilityLabel("Price over time")
    }

    private func priceRow(_ price: WishPrice) -> some View {
        HStack(spacing: 12) {
            Text(price.date.formatted(.dateTime.day().month(.abbreviated)))
                .foregroundStyle(.textSecondary)
                .frame(width: 64, alignment: .leading)
            Text(price.place ?? "")
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
            Spacer()
            Text(Money.format(cents: price.priceCents))
                .foregroundStyle(.textPrimary)
                .monospacedDigit()
        }
        .font(.rowDetail)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    // MARK: Waiting

    private var waitingCard: some View {
        let total = wish.waitDays ?? 0
        let day = min(total, WishMath.daysWanted(since: wish.createdAt))
        let left = WishMath.daysLeft(waitDays: wish.waitDays, since: wish.createdAt)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("WAITING").font(.label).tracking(0.3).foregroundStyle(.textSecondary)
                Spacer()
                Text(left == nil ? "Done" : "Day \(day) of \(total)")
                    .font(.rowDetail)
                    .monospacedDigit()
                    .foregroundStyle(.textSecondary)
            }
            ProgressView(value: Double(day), total: Double(max(total, 1)))
                .tint(.textPrimary)
            Text(left != nil
                 ? "Still want it on \(wish.waitUntil?.formatted(.dateTime.month(.abbreviated).day()) ?? "")? Then it’s earned its place."
                 : "The wait is over. Still want it?")
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
        }
        .card()
    }

    // MARK: If you buy it

    @ViewBuilder
    private func ifYouBuyCard(priceCents: Int) -> some View {
        let target = settings.paidOffTargetCents
        if let wears = WishMath.wearsToTarget(priceCents: priceCents, targetCents: target) {
            VStack(alignment: .leading, spacing: 8) {
                Text("IF YOU BUY IT").font(.label).tracking(0.3).foregroundStyle(.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(wears == 1 ? "1 wear" : "\(wears.formatted()) wears")
                        .font(.number(.title2))
                        .foregroundStyle(.textPrimary)
                    Text("to reach \(Money.format(fractionalCents: Double(target))) / wear")
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)
                }
                if let line = paceLine(wears: wears) {
                    Text(line)
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    /// "At your pace for footwear, 3.4 wears a week, that's about 2 years.
    /// Your Leather work boots: €1.18 / wear after 296 wears."
    private func paceLine(wears: Int) -> String? {
        guard let category = wish.category else { return nil }
        let kin = items.filter { !$0.isSold && !$0.isAddOn && $0.category?.id == category.id }
        var sentences: [String] = []
        if let pace = WishMath.weeklyPace(loggedDayKeys: kin.map(\.loggedDayKeys)) {
            let perWeek = pace.formatted(.number.precision(.fractionLength(0...1)))
            sentences.append("At your pace for \(category.name.lowercased()), \(perWeek) wears a week, that’s \(WishMath.durationText(weeks: Double(wears) / pace)).")
        }
        let best = kin.map { ($0, $0.stats) }.max { $0.1.wearCount < $1.1.wearCount }
        if let (item, stats) = best, let cpw = stats.costPerWearCents, stats.wearCount > 0 {
            sentences.append("Your \(item.listName): \(Money.format(fractionalCents: cpw)) / wear after \(stats.wearCount.formatted()) wears.")
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    // MARK: Budget

    private func budgetCard(priceCents: Int) -> some View {
        let stats = BuyLessStats(purchases: items.flatMap(\.purchases), enabledDate: settings.buyLessEnabledDate ?? .now)
        let month = WishMath.leftAfterBuying(limit: settings.monthlyLimitCents, spent: stats.spentThisMonthCents,
                                             priceCents: priceCents)
        let year = WishMath.leftAfterBuying(limit: settings.yearlyBudgetCents, spent: stats.spentThisYearCents,
                                            priceCents: priceCents)
        return VStack(alignment: .leading, spacing: 10) {
            Text("BUDGET").font(.label).tracking(0.3).foregroundStyle(.textSecondary)
            budgetRow("This month", left: month)
            budgetRow("This year", left: year)
        }
        .card()
    }

    private func budgetRow(_ title: String, left: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(.textPrimary)
            Spacer()
            Group {
                if settings.hidesTotals {
                    Text(left >= 0 ? "Fits" : "Over budget")
                } else {
                    Text(left >= 0 ? "Fits · \(Money.format(cents: left)) left after" : "\(Money.format(cents: -left)) over")
                }
            }
            .foregroundStyle(left >= 0 ? .textPrimary : .warning)
            .fontWeight(left >= 0 ? .regular : .semibold)
            .monospacedDigit()
        }
        .font(.rowDetail)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("NOTES").font(.label).tracking(0.3).foregroundStyle(.textSecondary)
            Text(wish.notes).font(.body).foregroundStyle(.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Price sheet

/// Add or edit a price: amount, date, where.
struct WishPriceSheet: View {
    let wish: WishItem
    let price: WishPrice?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var priceText = ""
    @State private var date = Date.now
    @State private var place = ""
    @FocusState private var priceFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 0) {
                    FormRow(label: "Price") {
                        TextField("Price", text: $priceText,
                                  prompt: Text(Money.format(cents: 0)).foregroundStyle(.textTertiary))
                            .font(.number(.body, weight: .regular))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($priceFocused)
                    }
                    RowDivider()
                    FormRow(label: "Seen") {
                        DatePicker("Seen", selection: $date, in: ...Date.now, displayedComponents: .date)
                            .labelsHidden()
                    }
                    RowDivider()
                    FormRow(label: "Where") {
                        TextField("Where", text: $place, prompt: Text("Store or site").foregroundStyle(.textTertiary))
                            .multilineTextAlignment(.trailing)
                    }
                }
                .card(padding: nil)
                if price != nil {
                    Button("Delete price", role: .destructive) {
                        if let price { modelContext.delete(price) }
                        try? modelContext.save()
                        dismiss()
                    }
                    .font(.body)
                    .foregroundStyle(.destructive)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .background(.appBackground)
            .navigationTitle(price == nil ? "Add a price" : "Edit price")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.tint(.textPrimary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(price == nil ? "Add" : "Save", action: save)
                        .buttonStyle(.glassProminent)
                        .disabled(Money.parseCents(priceText) == nil)
                }
            }
        }
        .presentationDetents([.height(price == nil ? 330 : 390)])
        .presentationBackground(.appBackground)
        .onAppear {
            if let price {
                priceText = Money.inputText(cents: price.priceCents)
                date = price.date
                place = price.place ?? ""
            } else {
                place = wish.sortedPrices.last?.place ?? wish.store?.name ?? ""
                priceFocused = true
            }
        }
    }

    private func save() {
        guard let cents = Money.parseCents(priceText) else { return }
        let trimmed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = price ?? {
            let new = WishPrice(date: date, priceCents: cents)
            modelContext.insert(new)
            new.wish = wish
            return new
        }()
        target.priceCents = cents
        target.date = date
        target.place = trimmed.isEmpty ? nil : trimmed
        try? modelContext.save()
        dismiss()
    }
}

// MARK: - Card

/// One wish in the Wishlist grid.
struct WishCard: View {
    let wish: WishItem

    var body: some View {
        let facts = wish.priceFacts
        let left = WishMath.daysLeft(waitDays: wish.waitDays, since: wish.createdAt)
        let wanted = WishMath.daysWanted(since: wish.createdAt)
        VStack(alignment: .leading, spacing: 10) {
            ItemImageView(content: wish.thumbnailContent, cornerRadius: 18, iconSize: 32)
                .frame(height: 140)
                .overlay(alignment: .topLeading) {
                    if let left {
                        PhotoTag(text: left == 1 ? "1 DAY TO WAIT" : "\(left) DAYS TO WAIT").padding(8)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(wish.listName)
                    .font(.rowDetail.weight(.semibold))
                    .foregroundStyle(.textPrimary)
                    .lineLimit(2, reservesSpace: true)
                if let tagline = wish.tagline {
                    Text(tagline)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.textPrimary.opacity(0.8))
                        .lineLimit(1)
                        .padding(.top, 2)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(facts.current.map { Money.format(cents: $0) } ?? "No price")
                        .font(.number(.body))
                        .foregroundStyle(facts.current == nil ? .textSecondary : .textPrimary)
                    if let change = facts.change, change != 0 {
                        Text("\(change < 0 ? "↓" : "↑") \(Money.format(cents: abs(change)))")
                            .font(.number(.footnote))
                            .foregroundStyle(change < 0 ? .positive : .warning)
                    }
                }
                .padding(.top, 4)
                Text(wanted == 0 ? "Added today" : wanted == 1 ? "Wanted 1 day" : "Wanted \(wanted) days")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .padding(8)
        .card(padding: nil)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - From the wishlist

/// Top of the item form when a wish is marked as bought.
struct WishOriginBanner: View {
    let wish: WishItem

    var body: some View {
        let facts = wish.priceFacts
        let days = WishMath.daysWanted(since: wish.createdAt)
        HStack(spacing: 14) {
            ItemImageView(content: wish.thumbnailContent, cornerRadius: Radius.thumb, iconSize: 22)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text("FROM YOUR WISHLIST").font(.label).tracking(0.3).foregroundStyle(.textSecondary)
                Text(days == 1 ? "Considered for 1 day" : "Considered for \(days) days")
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                if let line = WishOrigin.priceLine(first: facts.first, last: facts.current) {
                    Text(line)
                        .font(.rowDetail)
                        .monospacedDigit()
                        .foregroundStyle(.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .card(padding: nil)
    }
}

/// The "From your wishlist" line on an item bought from it.
nonisolated enum WishOrigin {
    /// "€420 → €349 · saved €71"; just "€349" when the price never changed.
    static func priceLine(first: Int?, last: Int?) -> String? {
        guard let last else { return nil }
        guard let first, first != last else { return Money.format(cents: last) }
        let change = first - last
        let base = "\(Money.format(cents: first)) → \(Money.format(cents: last))"
        return change > 0 ? "\(base) · saved \(Money.format(cents: change))" : base
    }
}
