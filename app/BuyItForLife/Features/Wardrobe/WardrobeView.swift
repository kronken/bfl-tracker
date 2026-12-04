import SwiftData
import SwiftUI

struct WardrobeView: View {
    private enum Shelf: Hashable { case owned, toSell, sold, wishlist }

    /// The chip row: everything, favorites, or one category.
    private enum Filter: Hashable {
        case all, favorites
        case category(UUID)
    }

    /// The second row under a category: its types.
    private enum TypeFilter: Hashable {
        case all, untyped
        case type(UUID)
    }

    @Environment(AppSettings.self) private var settings
    @Query(sort: \Item.purchaseDate, order: .reverse) private var items: [Item]
    @Query private var brands: [Brand]
    @Query private var categories: [ClothingCategory]
    @Query private var stores: [Store]
    @Query private var occasions: [Occasion]
    @Query(sort: \WishItem.createdAt, order: .reverse) private var wishes: [WishItem]

    /// Remembered on this device.
    @AppStorage("wardrobeSort") private var sort: WardrobeSort = .newest
    @State private var shelf: Shelf = .owned
    @State private var filter: Filter = .all
    @State private var typeFilter: TypeFilter = .all
    /// The filter sheet's choices, for this session only; combine with `filter`.
    @State private var filters = WardrobeFilters()
    /// The open filter sheet, and the list it opens on (debug).
    @State private var filterSheet: FilterSheetRequest?
    @State private var search = ""
    @State private var showNewItem = false
    @State private var showNewWish = false
    @State private var editing: Item?
    @State private var path = NavigationPath()

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack(path: $path) {
            TabScreen {
                ScreenHeader(subtitle: items.isEmpty ? nil : summary, title: "Wardrobe") {
                    addMenu
                }

                if items.isEmpty && wishes.isEmpty {
                    emptyWardrobe
                } else {
                    SearchField(prompt: "Brand, model or category", text: $search)
                    SegmentedControl(
                        options: [
                            (Shelf.owned, "Owned · \(owned.count)"),
                            (Shelf.toSell, "To sell · \(toSell.count)"),
                            (Shelf.sold, "Sold · \(sold.count)"),
                            (Shelf.wishlist, "Wishlist · \(wishes.count)"),
                        ],
                        selection: $shelf
                    )
                    if shelf == .toSell {
                        sellList
                    } else if shelf == .wishlist {
                        wishChips
                        wishGrid
                    } else {
                        categoryChips
                        typeChips
                        filterTokens
                        grid
                    }
                }
            }
            .navigationTitle("Wardrobe")
            .navigationDestination(for: Item.self) { item in
                ItemDetailView(item: item)
            }
            .navigationDestination(for: WishItem.self) { wish in
                WishDetailView(wish: wish) { item in
                    // Bought: show it where it now lives.
                    shelf = .owned
                    path = NavigationPath([item])
                }
            }
        }
        .onChange(of: filter) { typeFilter = .all }
        .onChange(of: shelf) {
            filter = .all
            typeFilter = .all
            // Keep a brand, country or store only if it has items in the new tab.
            guard shelf != .toSell && shelf != .wishlist else { return }
            let facts = onShelf.map { $0.wardrobeFacts(builtInID: builtInOccasionID) }
            if let id = filters.brandID, !facts.contains(where: { $0.brandID == id }) { filters.brandID = nil }
            if let code = filters.madeInCountryCode, !facts.contains(where: { $0.madeInCountryCode == code }) {
                filters.madeInCountryCode = nil
            }
            if let id = filters.storeID, !facts.contains(where: { $0.storeID == id }) { filters.storeID = nil }
        }
        .onChange(of: brands.map(\.id)) {
            // The brand was deleted.
            if let id = filters.brandID, !brands.contains(where: { $0.id == id }) { filters.brandID = nil }
        }
        .onChange(of: stores.map(\.id)) {
            if let id = filters.storeID, !stores.contains(where: { $0.id == id }) { filters.storeID = nil }
        }
        .onChange(of: occasions.map(\.id)) {
            if let id = filters.occasionID, !occasions.contains(where: { $0.id == id }) { filters.occasionID = nil }
        }
        .sheet(item: $filterSheet) { request in
            WardrobeFilterSheet(facts: unfiltered.map { $0.wardrobeFacts(builtInID: builtInOccasionID) },
                                brands: brands, stores: stores, occasions: OccasionRules.sorted(occasions.map(\.info)),
                                filters: $filters.animation(.snappy(duration: 0.2)), initialFacet: request.facet)
        }
        #if DEBUG
        // `-openItemForm new|edit|<name prefix>` or `-openItemDetail` on launch, for screenshots.
        .onAppear {
            switch UserDefaults.standard.string(forKey: "openItemForm") {
            case "new": showNewItem = true
            case "edit": editing = items.first
            case let name?: editing = items.first { $0.name.hasPrefix(name) }
            case nil: break
            }
            // `-wardrobeShelf toSell|sold` opens another segment.
            switch UserDefaults.standard.string(forKey: "wardrobeShelf") {
            case "toSell": shelf = .toSell
            case "sold": shelf = .sold
            case "wishlist": shelf = .wishlist
            default: break
            }
            // `-openWish <name prefix>` opens a wish; `-openWishForm new` the New wish form.
            if let name = UserDefaults.standard.string(forKey: "openWish"),
               let wish = wishes.first(where: { $0.name.hasPrefix(name) }) {
                shelf = .wishlist
                path = NavigationPath([wish])
            }
            if UserDefaults.standard.string(forKey: "openWishForm") == "new" { showNewWish = true }
            // Filters: `-wardrobeBrand <name>`, `-wardrobeStore <name>`, `-wardrobeMadeIn <code>`,
            // `-wardrobeAcquisition new|secondHand|gift`. Sort: `-wardrobeSort mostWorn` (AppStorage).
            let defaults = UserDefaults.standard
            if let name = defaults.string(forKey: "wardrobeBrand") { filters.brandID = brands.first { $0.name == name }?.id }
            if let name = defaults.string(forKey: "wardrobeStore") { filters.storeID = stores.first { $0.name == name }?.id }
            if let code = defaults.string(forKey: "wardrobeMadeIn") { filters.madeInCountryCode = code }
            // `-wardrobeOccasion <name>` filters by that occasion.
            if let name = defaults.string(forKey: "wardrobeOccasion") {
                filters.occasionID = occasions.first { $0.name == name }?.id
            }
            if let raw = defaults.string(forKey: "wardrobeAcquisition"), let value = Acquisition(rawValue: raw) {
                filters.acquisition = value
            }
            // `-openWardrobeFilter YES|brand|madeIn|store` opens the sheet, or one of its lists.
            switch defaults.string(forKey: "openWardrobeFilter") {
            case "brand": filterSheet = FilterSheetRequest(facet: .brand)
            case "madeIn": filterSheet = FilterSheetRequest(facet: .madeIn)
            case "store": filterSheet = FilterSheetRequest(facet: .store)
            case _?: filterSheet = FilterSheetRequest()
            case nil: break
            }
            // `-wardrobeCategory <name>` picks that category chip.
            if let name = UserDefaults.standard.string(forKey: "wardrobeCategory"),
               let category = categories.first(where: { $0.name == name }) {
                filter = .category(category.id)
            }
            // `-openItemDetail YES` opens the most worn item; any other value
            // opens the first item whose name starts with it.
            if let wanted = UserDefaults.standard.string(forKey: "openItemDetail") {
                let match = wanted == "YES"
                    ? items.max(by: { $0.stats.wearCount < $1.stats.wearCount })
                    : items.first(where: { $0.name.hasPrefix(wanted) })
                if let match { path = NavigationPath([match]) }
            }
        }
        #endif
        .sheet(isPresented: $showNewItem) {
            ItemFormView(mode: .new) { item in path = NavigationPath([item]) }
        }
        .sheet(isPresented: $showNewWish) {
            WishFormView(mode: .new)
        }
        .sheet(item: $editing) { item in
            ItemFormView(mode: .edit(item))
        }
    }

    // MARK: Data

    private var owned: [Item] { items.filter { !$0.isSold } }
    private var sold: [Item] { items.filter(\.isSold) }
    private var onShelf: [Item] { shelf == .sold ? sold : owned }

    /// Owned items unworn for the limit set in Settings, longest unworn first.
    private var toSell: [Item] {
        owned.filter { $0.isSellSuggestion(months: settings.sellSuggestionMonths) }
            .map { ($0, $0.monthsUnworn()) }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    /// The selected brand and store; renamed ones show their new names.
    private var selectedBrand: Brand? { filters.brandID.flatMap { id in brands.first { $0.id == id } } }
    private var selectedStore: Store? { filters.storeID.flatMap { id in stores.first { $0.id == id } } }
    private var selectedOccasion: Occasion? { filters.occasionID.flatMap { id in occasions.first { $0.id == id } } }
    /// Untagged items count as this occasion (Everyday).
    private var builtInOccasionID: UUID? { OccasionRules.builtIn(occasions.map(\.info))?.id }

    /// This tab's items that pass the filter sheet. To sell has no filter
    /// row, so the filters don't apply there.
    private var inFilters: [Item] {
        guard !filters.isEmpty, shelf != .toSell else { return onShelf }
        let builtInID = builtInOccasionID
        return onShelf.filter { filters.matches($0.wardrobeFacts(builtInID: builtInID)) }
    }

    /// What the grid would show without the filter sheet: what it counts from.
    private var unfiltered: [Item] {
        onShelf.filter { matches($0, filter) && matchesType($0) && matchesSearch($0) }
    }

    private var visible: [Item] {
        let shown = inFilters.filter { matches($0, filter) && matchesType($0) && matchesSearch($0) }
        // Stats are only worked out when the order needs them.
        let needsStats = sort.emphasis != nil
        return sort.sorted(shown) { item in
            let stats = needsStats ? item.stats : nil
            return WardrobeSortKey(name: item.name, purchaseDate: item.purchaseDate,
                                   costCents: stats?.totalCostCents ?? 0, wears: stats?.wearCount ?? 0)
        }
    }

    private func matchesType(_ item: Item) -> Bool {
        switch typeFilter {
        case .all: true
        case .untyped: item.itemType == nil
        case .type(let id): item.itemType?.id == id
        }
    }

    private func matches(_ item: Item, _ filter: Filter) -> Bool {
        switch filter {
        case .all: true
        case .favorites: item.isFavorite
        case .category(let id): item.category?.id == id
        }
    }

    private func matchesSearch(_ item: Item) -> Bool {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return item.name.range(of: query, options: options) != nil
            || item.categoryName.range(of: query, options: options) != nil
            || item.itemType?.name.range(of: query, options: options) != nil
            || item.brand?.name.range(of: query, options: options) != nil
            || item.store?.name.range(of: query, options: options) != nil
    }

    private var summary: String {
        switch shelf {
        case .owned where settings.hidesTotals:
            WardrobeCopy.ownedLine(items: owned.count, wears: owned.reduce(0) { $0 + $1.stats.wearCount })
        case .sold where settings.hidesTotals:
            sold.count == 1 ? "1 item sold" : "\(sold.count) items sold"
        case .owned:
            "\(Money.format(cents: owned.reduce(0) { $0 + $1.stats.spendCents })) spent on what you own"
        case .toSell:
            settings.sellSuggestionMonths == 12
                ? "Unworn for a year or more"
                : "Unworn for \(settings.sellSuggestionMonths) months or more"
        case .sold:
            "\(Money.format(cents: sold.reduce(0) { $0 + ($1.soldPriceCents ?? 0) })) back from sales"
        case .wishlist:
            WishlistCopy.summary(count: wishes.count, totalCents: wishes.compactMap(\.priceFacts.current).reduce(0, +),
                                 hidesTotals: settings.hidesTotals)
        }
    }

    // MARK: Wishlist

    /// "+": add an item you own, or a wish.
    private var addMenu: some View {
        Menu {
            Button { showNewItem = true } label: {
                Label("Add item", systemImage: "hanger")
            }
            Button { showNewWish = true } label: {
                Label("Add to wishlist", systemImage: "star")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.textPrimary)
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .accessibilityLabel("Add")
    }

    @State private var wishCategoryID: UUID?

    private var shownWishes: [WishItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return wishes.filter { wish in
            (wishCategoryID == nil || wish.category?.id == wishCategoryID)
                && (query.isEmpty || wish.name.range(of: query, options: options) != nil
                    || wish.brand?.name.range(of: query, options: options) != nil
                    || wish.category?.name.range(of: query, options: options) != nil)
        }
    }

    /// "All", then the categories that have wishes.
    @ViewBuilder
    private var wishChips: some View {
        let present = ClothingCategory.sorted(categories).compactMap { category -> (ClothingCategory, Int)? in
            let count = wishes.count { $0.category?.id == category.id }
            return count > 0 || wishCategoryID == category.id ? (category, count) : nil
        }
        if !present.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Chip(title: "All \(wishes.count)", isOn: wishCategoryID == nil, height: 36) { wishCategoryID = nil }
                    ForEach(present, id: \.0.id) { category, count in
                        Chip(title: "\(category.name) \(count)", isOn: wishCategoryID == category.id, height: 36) {
                            wishCategoryID = category.id
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -16)
        }
    }

    @ViewBuilder
    private var wishGrid: some View {
        if wishes.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Things you’re thinking about buying")
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                Text("Add photos, the size you tried and prices as they change. When you buy it, it moves to your wardrobe.")
                    .font(.rowDetail)
                    .foregroundStyle(.textSecondary)
                Button("Add a wish") { showNewWish = true }
                    .buttonStyle(.secondary)
            }
            .card()
        } else if shownWishes.isEmpty {
            Text("No wishes match “\(search)”.")
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
        } else {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(shownWishes) { wish in
                    NavigationLink(value: wish) { WishCard(wish: wish) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        }
    }

    // MARK: Pieces

    /// "All", "Favorites" (owned only), then the categories that have items on
    /// this shelf.
    private var categoryChips: some View {
        let shown = inFilters
        let present = ClothingCategory.sorted(categories).compactMap { category -> (ClothingCategory, Int)? in
            let count = shown.count { $0.category?.id == category.id }
            // The picked category stays, even at 0, so it can be seen and changed.
            return count > 0 || filter == .category(category.id) ? (category, count) : nil
        }
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                WardrobeSortMenu(sort: $sort.animation(.snappy(duration: 0.25)))
                Button { filterSheet = FilterSheetRequest() } label: {
                    WardrobeControlLabel(systemImage: "line.3.horizontal.decrease", title: "Filter",
                                         badge: filters.activeCount, isOn: !filters.isEmpty)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(filters.isEmpty ? "Filter" : "Filter, \(filters.activeCount) on")
                Rectangle()
                    .fill(.stroke)
                    .frame(width: 1, height: 24)
                Chip(title: "All \(shown.count)", isOn: filter == .all, height: 36) { filter = .all }
                if shelf == .owned {
                    Chip(title: "Favorites \(shown.count(where: \.isFavorite))", isOn: filter == .favorites,
                         height: 36) { filter = .favorites }
                }
                ForEach(present, id: \.0.id) { category, count in
                    Chip(title: "\(category.name) \(count)", isOn: filter == .category(category.id), height: 36) {
                        filter = .category(category.id)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -16)
    }

    /// Types of the picked category, when some of its items in view have one.
    @ViewBuilder
    private var typeChips: some View {
        if case .category(let id) = filter, let category = categories.first(where: { $0.id == id }) {
            let inCategory = inFilters.filter { $0.category?.id == id && matchesSearch($0) }
            let typed = inCategory.filter { $0.itemType != nil }
            if !typed.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        TypeChip(title: "All \(inCategory.count)", isOn: typeFilter == .all) { typeFilter = .all }
                        ForEach(category.sortedTypes) { type in
                            let count = inCategory.count { $0.itemType?.id == type.id }
                            if count > 0 {
                                TypeChip(title: "\(type.name) \(count)", isOn: typeFilter == .type(type.id)) {
                                    typeFilter = .type(type.id)
                                }
                            }
                        }
                        if typed.count < inCategory.count {
                            TypeChip(title: "No type \(inCategory.count - typed.count)", isOn: typeFilter == .untyped) {
                                typeFilter = .untyped
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -16)
                .padding(.top, -6)
            }
        }
    }

    /// The filter sheet's choices as removable tags, then Clear.
    @ViewBuilder
    private var filterTokens: some View {
        if !filters.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    if filters.acquisition != .any {
                        FilterToken(title: filters.acquisition.title, spokenTitle: filters.acquisition.title) {
                            withAnimation(.snappy(duration: 0.2)) { filters.acquisition = .any }
                        }
                    }
                    if let brand = selectedBrand {
                        FilterToken(title: brand.name, spokenTitle: "brand \(brand.name)") {
                            withAnimation(.snappy(duration: 0.2)) { filters.brandID = nil }
                        }
                    }
                    if let code = filters.madeInCountryCode {
                        let made = "Made in \(Countries.name(for: code))"
                        FilterToken(title: made, spokenTitle: made) {
                            withAnimation(.snappy(duration: 0.2)) { filters.madeInCountryCode = nil }
                        }
                    }
                    if let store = selectedStore {
                        FilterToken(title: store.name, spokenTitle: "store \(store.name)") {
                            withAnimation(.snappy(duration: 0.2)) { filters.storeID = nil }
                        }
                    }
                    if let occasion = selectedOccasion {
                        FilterToken(title: occasion.name, spokenTitle: "occasion \(occasion.name)") {
                            withAnimation(.snappy(duration: 0.2)) { filters.occasionID = nil }
                        }
                    }
                    Button("Clear") { withAnimation(.snappy(duration: 0.2)) { filters = WardrobeFilters() } }
                        .font(.rowDetail.weight(.semibold))
                        .foregroundStyle(.dataBlue)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Clear filters")
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -16)
            .padding(.vertical, -6)
        }
    }

    @ViewBuilder
    private var grid: some View {
        if visible.isEmpty, !filters.isEmpty, search.trimmingCharacters(in: .whitespaces).isEmpty {
            VStack(spacing: 12) {
                Text("Nothing in \(filterTitle) matches your filters.")
                    .font(.rowDetail)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                Button("Clear filters") {
                    withAnimation(.snappy(duration: 0.2)) {
                        filters = WardrobeFilters()
                        filter = .all
                    }
                }
                .font(.rowDetail.weight(.semibold))
                .foregroundStyle(.dataBlue)
                .frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else if visible.isEmpty {
            Text(emptyMessage)
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
        } else {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(visible) { item in
                    NavigationLink(value: item) { WardrobeCard(item: item, emphasis: sort.emphasis) }
                        .buttonStyle(.plain)
                        // Outside the link, so tapping the star doesn't open the item.
                        .overlay(alignment: .topTrailing) {
                            if !item.isSold { FavoriteStarButton(item: item).padding(8) }
                        }
                }
            }
            .padding(.top, 4)
        }
    }

    /// "Tops", "Favorites", or the tab's name for All.
    private var filterTitle: String {
        switch filter {
        case .all: shelf == .sold ? "Sold" : "Owned"
        case .favorites: "Favorites"
        case .category(let id): categories.first { $0.id == id }?.name ?? "this category"
        }
    }

    private var emptyMessage: String {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty { return "No items match “\(search)”." }
        if shelf == .sold { return "Items you sell show up here." }
        return filter == .favorites
            ? "No favorites yet. Tap the star on an item to add it."
            : "Nothing owned in this category."
    }

    // MARK: To sell

    private var sellList: some View {
        let list = toSell.filter(matchesSearch)
        let limit = settings.sellSuggestionMonths
        return VStack(alignment: .leading, spacing: 12) {
            Text("Not worn in \(limit == 12 ? "12 months" : "\(limit) months") or more. Change the limit in Settings.")
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, 4)
            if list.isEmpty {
                Text(toSell.isEmpty ? "Nothing to sell. Everything has been worn recently." : "No items match “\(search)”.")
                    .font(.rowDetail)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .card(padding: nil)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { RowDivider() }
                        NavigationLink(value: item) { SellSuggestionRow(item: item) }
                            .buttonStyle(.plain)
                    }
                }
                .card(padding: nil)
            }
        }
        .padding(.top, 4)
    }

    private var emptyWardrobe: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your wardrobe is empty")
                .font(.rowTitle)
                .foregroundStyle(.textPrimary)
            Text("Add the things you wear most, like your boots, a jacket or your jeans.")
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
            Button("Add your first item") { showNewItem = true }
                .buttonStyle(.primary)
        }
        .card()
    }
}

/// One item in the Wardrobe grid.
struct WardrobeCard: View {
    let item: Item
    /// The figure the grid is sorted by, shown brighter.
    var emphasis: WardrobeCardEmphasis?

    @Environment(AppSettings.self) private var settings

    var body: some View {
        let stats = item.stats
        VStack(alignment: .leading, spacing: 10) {
            ItemImageView(content: item.thumbnailContent, cornerRadius: 18, iconSize: 32)
                .frame(height: 140)
                .overlay(alignment: .topLeading) {
                    if item.isSold {
                        PhotoTag(text: "SOLD").padding(8)
                    } else if item.isAddOn {
                        PhotoTag(text: "ADD-ON").padding(8)
                    } else if item.isGift {
                        PhotoTag(text: "GIFT").padding(8)
                    } else if item.boughtSecondHand {
                        PhotoTag(text: "SECOND-HAND").padding(8)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if item.isMultiPiece && !item.isSold { PieceCountBadge(count: item.piecesInUse).padding(8) }
                }
                .overlay(alignment: .bottomTrailing) {
                    let count = item.isSold ? 0 : item.ownedAddOns.count
                    if count > 0 {
                        Label(count == 1 ? "1 add-on" : "\(count) add-ons", systemImage: "plus")
                            .labelStyle(AddOnBadgeLabelStyle())
                            .padding(8)
                    }
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.listName)
                    .font(.rowDetail.weight(.semibold))
                    .foregroundStyle(.textPrimary)
                    .lineLimit(2, reservesSpace: true)
                // An add-on says what it belongs to instead of brand and size.
                if let tagline = item.addOnTo.map({ "For \($0.listName)" }) ?? item.tagline {
                    Text(tagline)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.textPrimary.opacity(0.8))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.top, 2)
                        .accessibilityLabel(item.isAddOn ? tagline : (item.spokenTagline ?? tagline))
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(stats.costPerWearCents.map { Money.format(fractionalCents: $0) } ?? "–")
                        .font(.number(.body))
                        .foregroundStyle(.textPrimary)
                    Text("/ wear")
                        .font(.footnote)
                        .foregroundStyle(.textSecondary)
                    if !item.isSold, stats.isPaidOff(targetCents: settings.paidOffTargetCents) {
                        Spacer(minLength: 4)
                        Image(systemName: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.positive)
                            .accessibilityLabel("Paid off")
                    }
                }
                .padding(.top, 4)
                meta(stats)
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .padding(8)
        .card(padding: nil)
        .accessibilityElement(children: .combine)
    }

    private func meta(_ stats: ItemStats) -> Text {
        let price = Money.format(cents: stats.totalCostCents)
        if let soldDate = item.soldDate {
            let soldFor = Money.format(cents: item.soldPriceCents ?? 0)
            let line = "Sold \(soldFor) · \(soldDate.formatted(.dateTime.month(.abbreviated).year()))"
            return emphasis == .price ? Text("\(bright(price)) · \(line)") : Text(line)
        }
        let wearsString = stats.wearCount == 1 ? "1 wear" : "\(stats.wearCount.formatted()) wears"
        // Sorted by price or wears: that figure leads, in place of the item's
        // label ("Daily driver"), so the line fits.
        if emphasis == .price { return Text("\(bright(price)) · \(wearsString)") }
        if emphasis == .wears { return Text("\(bright(wearsString)) · \(price)") }
        let wears = Text(wearsString)
        if item.isMultiPiece {
            return item.piecesInUse == 0 ? Text("All retired · \(wears)") : Text("\(item.piecesInUse) in use · \(wears)")
        }
        if item.isInactive { return Text("Inactive · \(wears)") }
        if item.isDailyDriver { return Text("Daily driver · \(wears)") }
        return Text("\(wears) · \(price)")
    }

    private func bright(_ string: String) -> Text {
        Text(string).foregroundStyle(.textPrimary).fontWeight(.semibold)
    }
}

/// The Wishlist heading.
nonisolated enum WishlistCopy {
    /// "4 wishes · €937 if you bought them all".
    static func summary(count: Int, totalCents: Int, hidesTotals: Bool) -> String {
        let wishes = count == 1 ? "1 wish" : "\(count) wishes"
        guard !hidesTotals, totalCents > 0 else { return count == 0 ? "Nothing on your wishlist" : wishes }
        return count == 1 ? "\(wishes) · \(Money.format(cents: totalCents))"
                          : "\(wishes) · \(Money.format(cents: totalCents)) if you bought them all"
    }
}

/// Feel-good wording for the Wardrobe heading.
nonisolated enum WardrobeCopy {
    /// "14 items, worn 7,400 times".
    static func ownedLine(items: Int, wears: Int) -> String {
        let itemText = items == 1 ? "1 item" : "\(items.formatted()) items"
        let wearText = wears == 1 ? "worn once" : "worn \(wears.formatted()) times"
        return "\(itemText), \(wearText)"
    }
}

/// "+ 1 add-on" over a main item's photo, styled like `PhotoTag`.
struct AddOnBadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.textPrimary)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(.black.opacity(0.55), in: .capsule)
        .overlay { Capsule().strokeBorder(.stroke, lineWidth: 1) }
    }
}

/// A small dark capsule over a photo's corner: "SOLD", "SECOND-HAND".
struct PhotoTag: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(.black.opacity(0.55), in: .capsule)
            .overlay { Capsule().strokeBorder(.stroke, lineWidth: 1) }
    }
}

/// The star in a Wardrobe card's corner: toggles the favorite without opening
/// the item. 44pt to tap, 32pt to see.
struct FavoriteStarButton: View {
    let item: Item

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Button {
            withAnimation(.snappy) { item.isFavorite.toggle() }
            try? modelContext.save()
        } label: {
            Image(systemName: item.isFavorite ? "star.fill" : "star")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(item.isFavorite ? .textPrimary : .textSecondary)
                .frame(width: 32, height: 32)
                .background(.black.opacity(item.isFavorite ? 0.55 : 0.35), in: .circle)
                .overlay { Circle().strokeBorder(.stroke, lineWidth: 1) }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: item.isFavorite)
        .accessibilityLabel(item.isFavorite ? "Remove from favorites" : "Add to favorites")
    }
}

/// One row under To sell.
struct SellSuggestionRow: View {
    let item: Item

    var body: some View {
        let stats = item.stats
        let months = item.monthsUnworn()
        HStack(spacing: 12) {
            ItemImageView(content: item.thumbnailContent, cornerRadius: Radius.tile, iconSize: 24)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.listName)
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                Text(stats.lastWornDayKey == nil
                     ? "Not worn in \(months) months"
                     : "Last worn \(months) months ago")
                    .font(.rowDetail)
                    .foregroundStyle(.warning)
                Text(meta(stats))
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func meta(_ stats: ItemStats) -> String {
        var parts = item.tagline.map { [$0] } ?? []
        parts.append(stats.wearCount == 1 ? "1 wear" : "\(stats.wearCount) wears")
        if let cpw = stats.costPerWearCents { parts.append("\(Money.format(fractionalCents: cpw)) / wear") }
        parts.append("paid \(Money.format(cents: stats.totalCostCents))")
        return parts.joined(separator: " · ")
    }
}

#Preview {
    WardrobeView()
        .environment(AppSettings())
        .modelContainer(for: [Item.self, DayLog.self], inMemory: true)
        .preferredColorScheme(.dark)
}

/// The smaller chip in Wardrobe's type row.
struct TypeChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isOn ? Color.appBackground : .textSecondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(isOn ? AnyShapeStyle(.textPrimary) : AnyShapeStyle(.fillSelected), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
