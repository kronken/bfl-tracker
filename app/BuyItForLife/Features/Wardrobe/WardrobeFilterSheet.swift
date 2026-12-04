import SwiftUI

// MARK: - Controls in the chip row

/// The look of Wardrobe's Sort and Filter buttons: a 36pt chip with an icon
/// and an optional count badge.
struct WardrobeControlLabel: View {
    var systemImage: String
    var title: String
    var badge = 0
    var isOn: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
            Text(title)
                .lineLimit(1)
            if badge > 0 {
                Text(badge.formatted())
                    .font(.number(.caption, weight: .bold))
                    .foregroundStyle(.appBackground)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(.textPrimary, in: .capsule)
            }
        }
        .font(.rowDetail.weight(.medium))
        .foregroundStyle(isOn ? .textPrimary : .textSecondary)
        .padding(.leading, 14)
        .padding(.trailing, badge > 0 ? 8 : 14)
        .frame(minHeight: 36)
        .background(isOn ? AnyShapeStyle(.fillSelected) : AnyShapeStyle(.clear), in: .capsule)
        .overlay { Capsule().strokeBorder(.stroke, lineWidth: 1) }
        .contentShape(.capsule)
    }
}

/// "⇅ Newest": a pull-down menu of the six orders.
struct WardrobeSortMenu: View {
    @Binding var sort: WardrobeSort

    var body: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                ForEach(WardrobeSort.groups, id: \.self) { group in
                    Section {
                        ForEach(group, id: \.self) { option in
                            Text(option.menuTitle).tag(option)
                        }
                    }
                }
            }
            .pickerStyle(.inline)
        } label: {
            WardrobeControlLabel(systemImage: "arrow.up.arrow.down", title: sort.shortTitle, isOn: sort != .newest)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: sort)
        .accessibilityLabel("Sort: \(sort.menuTitle)")
    }
}

/// A removable active filter under the chip row: "Second-hand ×". The capsule
/// is 32pt, the tap target 44pt.
struct FilterToken: View {
    var title: String
    var spokenTitle: String
    var onRemove: () -> Void

    var body: some View {
        Button(action: onRemove) {
            HStack(spacing: 2) {
                Text(title)
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.textSecondary)
                    .frame(width: 24, height: 24)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.textPrimary)
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(minHeight: 32)
            .background(.surfaceRaised, in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove filter: \(spokenTitle)")
    }
}

// MARK: - Filter sheet

/// One showing of the filter sheet.
struct FilterSheetRequest: Identifiable {
    let id = UUID()
    var facet: WardrobeFilters.Facet?
}

/// "Filter": how items were got, and brand, country of manufacture and store.
/// Changes apply at once; counts always include the other filters.
struct WardrobeFilterSheet: View {
    /// The items the grid would show with no filters (shelf, category, search).
    var facts: [WardrobeFacts]
    var brands: [Brand]
    var stores: [Store]
    /// All occasions, in order; the section shows only when there are several.
    var occasions: [OccasionInfo]
    @Binding var filters: WardrobeFilters
    /// Opens one of the lists straight away (debug launch argument).
    var initialFacet: WardrobeFilters.Facet?

    @Environment(\.dismiss) private var dismiss
    @State private var path: [WardrobeFilters.Facet]

    init(facts: [WardrobeFacts], brands: [Brand], stores: [Store], occasions: [OccasionInfo],
         filters: Binding<WardrobeFilters>, initialFacet: WardrobeFilters.Facet? = nil) {
        self.facts = facts
        self.brands = brands
        self.stores = stores
        self.occasions = occasions
        _filters = filters
        self.initialFacet = initialFacet
        _path = State(initialValue: initialFacet.flatMap { $0 == .acquisition || $0 == .occasion ? nil : [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section("How you got it") {
                        let counts = WardrobeFilters.counts(facts, filters: filters, facet: .acquisition) { $0.acquisition }
                        FlowLayout(spacing: 8) {
                            ForEach(Acquisition.allCases, id: \.self) { option in
                                let count = option == .any ? counts.values.reduce(0, +) : counts[option] ?? 0
                                Chip(title: "\(option.title) \(count.formatted())", isOn: filters.acquisition == option) {
                                    withAnimation(.snappy(duration: 0.2)) { filters.acquisition = option }
                                }
                            }
                        }
                    }
                    if occasions.count > 1 {
                        section("Worn for") {
                            let counts = WardrobeFilters.counts(facts, filters: filters, facet: .occasion) { $0.occasionIDs }
                            let total = facts.count { filters.matches($0, ignoring: .occasion) }
                            FlowLayout(spacing: 8) {
                                Chip(title: "Any \(total.formatted())", isOn: filters.occasionID == nil) {
                                    withAnimation(.snappy(duration: 0.2)) { filters.occasionID = nil }
                                }
                                ForEach(occasions) { occasion in
                                    Chip(title: "\(occasion.name) \((counts[occasion.id] ?? 0).formatted())",
                                         isOn: filters.occasionID == occasion.id) {
                                        withAnimation(.snappy(duration: 0.2)) { filters.occasionID = occasion.id }
                                    }
                                }
                            }
                        }
                    }
                    section("Where it’s from") {
                        VStack(spacing: 0) {
                            row(.brand, title: "Brand", value: brandName)
                            RowDivider()
                            row(.madeIn, title: "Made in", value: filters.madeInCountryCode.map { Countries.name(for: $0) })
                            RowDivider()
                            row(.store, title: "Store", value: storeName)
                        }
                        .card(padding: nil)
                        Text("Counts are items in view, with the other filters applied. Filters combine with the category chips and search.")
                            .font(.footnote)
                            .foregroundStyle(.textSecondary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                Button(showTitle) { dismiss() }
                    .buttonStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .background(.appBackground)
            }
            .background(.appBackground)
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { withAnimation(.snappy(duration: 0.2)) { filters = WardrobeFilters() } }
                        .tint(.dataBlue)
                        .disabled(filters.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .tint(.textPrimary)
                }
            }
            .navigationDestination(for: WardrobeFilters.Facet.self) { facet in
                optionList(facet)
            }
        }
        .presentationBackground(.appBackground)
    }

    // MARK: Pieces

    private var matching: Int { facts.count { filters.matches($0) } }

    private var showTitle: String {
        switch matching {
        case 0: "No items match"
        case 1: "Show 1 item"
        default: "Show \(matching.formatted()) items"
        }
    }

    private var brandName: String? {
        filters.brandID.flatMap { id in brands.first { $0.id == id }?.name }
    }

    private var storeName: String? {
        filters.storeID.flatMap { id in stores.first { $0.id == id }?.name }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, 4)
            content()
        }
    }

    /// "Made in        Italy ›". The value is brighter once one is picked.
    private func row(_ facet: WardrobeFilters.Facet, title: String, value: String?) -> some View {
        NavigationLink(value: facet) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.textPrimary)
                Spacer(minLength: 8)
                Text(value ?? "Any")
                    .font(.body)
                    .foregroundStyle(value == nil ? .textSecondary : .textPrimary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.textTertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func optionList(_ facet: WardrobeFilters.Facet) -> some View {
        let total = facts.count { filters.matches($0, ignoring: facet) }
        switch facet {
        case .brand:
            let counts = WardrobeFilters.counts(facts, filters: filters, facet: .brand) { $0.brandID }
            let options = Brand.sorted(brands).compactMap { brand -> FilterOption? in
                let count = counts[brand.id] ?? 0
                guard count > 0 || brand.id == filters.brandID else { return nil }
                return FilterOption(id: brand.id.uuidString, title: brand.name,
                                    subtitle: brand.countryCode.map { Countries.name(for: $0) }, count: count)
            }
            FilterOptionList(title: "Brand", anyTitle: "All brands", searchPrompt: "Search brands", options: options,
                             total: total, selectedID: filters.brandID?.uuidString) { id in
                filters.brandID = id.flatMap(UUID.init(uuidString:))
            }
        case .madeIn:
            let counts = WardrobeFilters.counts(facts, filters: filters, facet: .madeIn) { $0.madeInCountryCode }
            let codes = Set(counts.keys).union(filters.madeInCountryCode.map { [$0] } ?? [])
            let options = codes
                .map { FilterOption(id: $0, title: Countries.name(for: $0), subtitle: nil, count: counts[$0] ?? 0) }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            FilterOptionList(title: "Made in", anyTitle: "All countries", searchPrompt: "Search countries",
                             options: options, total: total, selectedID: filters.madeInCountryCode) { id in
                filters.madeInCountryCode = id
            }
        case .store:
            let counts = WardrobeFilters.counts(facts, filters: filters, facet: .store) { $0.storeID }
            let options = Store.sorted(stores).compactMap { store -> FilterOption? in
                let count = counts[store.id] ?? 0
                guard count > 0 || store.id == filters.storeID else { return nil }
                return FilterOption(id: store.id.uuidString, title: store.name, subtitle: nil, count: count)
            }
            FilterOptionList(title: "Store", anyTitle: "All stores", searchPrompt: "Search stores", options: options,
                             total: total, selectedID: filters.storeID?.uuidString) { id in
                filters.storeID = id.flatMap(UUID.init(uuidString:))
            }
        case .acquisition, .occasion:
            EmptyView()
        }
    }
}

/// One row in a filter list.
struct FilterOption: Identifiable {
    var id: String
    var title: String
    var subtitle: String?
    var count: Int
}

/// A list of brands, countries or stores with counts. Picking one goes back.
struct FilterOptionList: View {
    var title: String
    var anyTitle: String
    var searchPrompt: String
    var options: [FilterOption]
    /// Items matching the other filters: the count next to "All …".
    var total: Int
    var selectedID: String?
    var onSelect: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var shown: [FilterOption] {
        guard !trimmed.isEmpty else { return options }
        return options.filter { $0.title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if options.count > 8 {
                    SearchField(prompt: searchPrompt, text: $query)
                }
                LazyVStack(spacing: 0) {
                    if trimmed.isEmpty {
                        row(title: anyTitle, subtitle: nil, count: total, isOn: selectedID == nil) { choose(nil) }
                    }
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, option in
                        if index > 0 || trimmed.isEmpty { RowDivider() }
                        row(title: option.title, subtitle: option.subtitle, count: option.count,
                            isOn: option.id == selectedID) { choose(option.id) }
                    }
                }
                .card(padding: nil)
                if shown.isEmpty && !trimmed.isEmpty {
                    Text("Nothing matches “\(query)”.")
                        .font(.rowDetail)
                        .foregroundStyle(.textSecondary)
                        .padding(.horizontal, 4)
                } else if options.isEmpty {
                    Text("None of the items in view has one set.")
                        .font(.footnote)
                        .foregroundStyle(.textSecondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(.appBackground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ id: String?) {
        withAnimation(.snappy(duration: 0.2)) { onSelect(id) }
        dismiss()
    }

    private func row(title: String, subtitle: String?, count: Int, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.textPrimary)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(.textSecondary)
                    }
                }
                Spacer()
                Text(count.formatted())
                    .font(.number(.subheadline, weight: .regular))
                    .foregroundStyle(.textSecondary)
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.textPrimary)
                    .opacity(isOn ? 1 : 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
