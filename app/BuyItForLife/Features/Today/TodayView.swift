import Combine
import StoreKit
import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @Environment(AppSettings.self) private var settings
    @Environment(WeatherStore.self) private var weather
    @Environment(DailyInsightStore.self) private var insights

    @Query(sort: \Item.purchaseDate, order: .reverse) private var items: [Item]
    @Query private var logs: [DayLog]
    @Query private var occasions: [Occasion]
    @Query private var categories: [ClothingCategory]

    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    /// "Today" when the app last looked; a different value means a new day began.
    @State private var lastSeenToday = Calendar.current.startOfDay(for: .now)
    @State private var pastWeather: WeatherSnapshot?
    @State private var showPicker = false
    @State private var showCityChoice = false
    @State private var showNewItem = false
    @State private var toggleCount = 0

    private let calendar = Calendar.current

    var body: some View {
        TabScreen {
            ScreenHeader(subtitle: dateLabel, title: title) {
                GlassIconButton(systemImage: "calendar", accessibilityLabel: "Pick a day") { showPicker = true }
            }
            let dayOccasion = makeDayOccasion()
            if dayOccasion.choices.count > 1, let showing = dayOccasion.showing, let automatic = dayOccasion.automatic {
                occasionSwitcher(dayOccasion, showing: showing, automatic: automatic)
            }
            WeekStrip(selectedDay: $selectedDay, loggedDayKeys: loggedDayKeys)
            weatherSection
            insightLine
            let outfit = makeOutfit(occasion: dayOccasion)
            if outfit.offered.isEmpty {
                emptyWardrobe
            } else if outfit.shown.isEmpty, let showing = dayOccasion.showing {
                emptyOccasion(showing)
            } else {
                outfitSections(outfit)
            }
        }
        .sensoryFeedback(.selection, trigger: toggleCount)
        #if DEBUG
        // `-benchToggle <file>`: taps the first item six times and writes
        // how long each tap takes until the next frame is drawn.
        .task {
            guard let file = UserDefaults.standard.string(forKey: "benchToggle") else { return }
            try? await Task.sleep(for: .seconds(3))
            var report = ""
            for _ in 0..<6 {
                guard let item = makeOutfit().clothes.first else { break }
                let start = ContinuousClock.now
                toggle(item, makeOutfit())
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.async { continuation.resume() } // runs after the frame is committed
                }
                let elapsed = ContinuousClock.now - start
                report += "\(elapsed.components.attoseconds / 1_000_000_000_000_000 + elapsed.components.seconds * 1000) ms\n"
                try? await Task.sleep(for: .milliseconds(700))
            }
            try? report.write(toFile: file, atomically: true, encoding: .utf8)
        }
        // `-openTodaySheet picker|city` and `-todayOccasion <name>` on launch, for screenshots.
        .onAppear {
            switch UserDefaults.standard.string(forKey: "openTodaySheet") {
            case "picker": showPicker = true
            case "city": showCityChoice = true
            default: break
            }
            let day = makeDayOccasion()
            if let name = UserDefaults.standard.string(forKey: "todayOccasion"),
               let occasion = day.choices.first(where: { $0.name == name }), let automatic = day.automatic {
                pickOccasion(occasion, automatic: automatic)
            }
        }
        #endif
        .task(id: settings.weatherLocation) {
            await weather.refreshToday(locationSetting: settings.weatherLocation)
        }
        .task(id: "\(dayKey)|\(settings.weatherLocation ?? "")") {
            await loadPastWeather()
        }
        .onChange(of: weather.today) { storeTodaysWeather() }
        .onChange(of: scenePhase) {
            guard scenePhase == .active else { return }
            // A new day may have started while the app was in the background.
            rollOverDay()
            Task { await weather.refreshToday(locationSetting: settings.weatherLocation) }
        }
        // Midnight passed with the app open.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
            guard rollOverDay() else { return }
            Task { await weather.refreshToday(locationSetting: settings.weatherLocation) }
        }
        .sheet(isPresented: $showPicker) {
            PickDaySheet(selectedDay: $selectedDay)
        }
        .sheet(isPresented: $showCityChoice) {
            NavigationStack {
                CityChoiceView(showsFooter: false) { showCityChoice = false }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showCityChoice = false }.tint(.textPrimary)
                        }
                    }
            }
            .presentationBackground(.appBackground)
        }
        .sheet(isPresented: $showNewItem) {
            ItemFormView(mode: .new)
        }
    }

    // MARK: Day

    /// Moves to the new day if the date changed; true if it did.
    @discardableResult
    private func rollOverDay() -> Bool {
        let now = Date.now
        let newDay = DayRollover.day(selected: selectedDay, lastSeenToday: lastSeenToday, now: now, calendar: calendar)
        lastSeenToday = calendar.startOfDay(for: now)
        guard let newDay else { return false }
        selectedDay = newDay
        return true
    }

    private var dayKey: String { DayKey.make(for: selectedDay) }
    private var isToday: Bool { calendar.isDateInToday(selectedDay) }

    private var title: String {
        if isToday { return "Today" }
        if calendar.isDateInYesterday(selectedDay) { return "Yesterday" }
        return selectedDay.formatted(.dateTime.weekday(.wide))
    }

    private var dateLabel: String {
        selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var loggedDayKeys: Set<String> {
        Set(logs.filter { !($0.items ?? []).isEmpty }.map(\.dayKey))
    }

    /// The selected day's logs; more than one only if sync created duplicates.
    private var dayLogs: [DayLog] { logs.filter { $0.dayKey == dayKey } }

    // MARK: Weather

    private var dayWeather: WeatherSnapshot? {
        if isToday, case .loaded(let snapshot) = weather.today { return snapshot }
        return dayLogs.lazy.compactMap(\.weather).first ?? pastWeather
    }

    @ViewBuilder
    private var weatherSection: some View {
        if let dayWeather {
            WeatherCard(snapshot: dayWeather, isToday: isToday)
        } else if isToday {
            switch weather.today {
            case .needsLocation:
                WeatherPromptCard(
                    title: "Where should the forecast come from?",
                    message: "Pick your city or use your location, and Today puts the right clothes first.",
                    actionTitle: "Choose city"
                ) { showCityChoice = true }
            case .locationDenied:
                WeatherPromptCard(
                    title: "Location access is off",
                    message: "Allow location for Buy It For Life in the Settings app, or pick a city instead.",
                    actionTitle: "Choose a city"
                ) { showCityChoice = true }
            case .failed:
                WeatherPromptCard(
                    title: "Weather unavailable",
                    message: "The forecast couldn’t be loaded. Your clothes are listed without it.",
                    actionTitle: "Try again"
                ) {
                    Task { await weather.refreshToday(locationSetting: settings.weatherLocation, force: true) }
                }
            case .loading, .loaded:
                WeatherCard.placeholder
            }
        }
    }

    /// The day's insight, when it's about today or tomorrow and the user wants
    /// it here. Always the same pick as on Insights.
    @ViewBuilder
    private var insightLine: some View {
        if isToday, settings.insightsEnabled, settings.insightsOnToday, let insight = insights.today,
           !insight.isEmpty, insight.isTimely, !insights.isHiddenOnToday() {
            TodayInsightLine(insight: insight, onOpen: { AppRouter.shared.tab = .insights }) {
                withAnimation(.snappy) { insights.hideOnToday() }
            }
            .transition(.opacity)
        }
    }

    private func storeTodaysWeather() {
        guard case .loaded(let snapshot) = weather.today,
              let log = try? DayLog.fetchOrCreate(dayKey: DayKey.make(for: .now), in: modelContext),
              log.weather != snapshot
        else { return }
        log.store(snapshot)
        try? modelContext.save()
    }

    /// For a past day without a stored snapshot, fetch its noon weather once
    /// and keep it on the day.
    private func loadPastWeather() async {
        pastWeather = nil
        guard !isToday, dayLogs.allSatisfy({ $0.weather == nil }) else { return }
        let key = dayKey
        guard let snapshot = await weather.history(for: key, locationSetting: settings.weatherLocation),
              key == dayKey
        else { return }
        pastWeather = snapshot
        if let log = try? DayLog.fetchOrCreate(dayKey: key, in: modelContext) {
            log.store(snapshot)
            try? modelContext.save()
        }
    }

    // MARK: Occasion

    /// The occasions Today can switch between, and which one the selected
    /// day shows.
    private struct DayOccasion {
        /// Visible occasions, in order.
        var choices: [OccasionInfo]
        var builtInID: UUID?
        /// What the day shows: its override, or else the automatic pick.
        var showing: OccasionInfo?
        /// What a day rule or the default would pick.
        var automatic: OccasionInfo?
    }

    private func makeDayOccasion() -> DayOccasion {
        let all = occasions.map(\.info)
        let override = dayLogs.lazy.compactMap(\.occasionID).first.flatMap(UUID.init(uuidString:))
        return DayOccasion(
            choices: OccasionRules.visible(all),
            builtInID: OccasionRules.builtIn(all)?.id,
            showing: OccasionRules.occasion(on: selectedDay, override: override, all),
            automatic: OccasionRules.automatic(on: selectedDay, all)
        )
    }

    private func occasionSwitcher(_ day: DayOccasion, showing: OccasionInfo, automatic: OccasionInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            OccasionSwitcher(occasions: day.choices, selectedID: showing.id, automaticID: automatic.id) { occasion in
                pickOccasion(occasion, automatic: automatic)
            }
            Text(OccasionRules.note(showing: showing, automatic: automatic, on: selectedDay))
                .font(.footnote)
                .foregroundStyle(.textSecondary)
                .padding(.horizontal, 4)
                .contentTransition(.opacity)
        }
        .padding(.top, -4)
    }

    /// Switching on Today lasts for the displayed day only. Picking the usual
    /// occasion again clears the override.
    private func pickOccasion(_ occasion: OccasionInfo, automatic: OccasionInfo) {
        let newValue = occasion.id == automatic.id ? nil : occasion.id.uuidString
        let current = dayLogs.lazy.compactMap(\.occasionID).first
        guard newValue != current else { return }
        guard let log = try? DayLog.fetchOrCreate(dayKey: dayKey, in: modelContext) else { return }
        withAnimation(.snappy(duration: 0.25)) { log.occasionID = newValue }
        try? modelContext.save()
        toggleCount += 1
    }

    private func emptyOccasion(_ occasion: OccasionInfo) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nothing in \(occasion.name) yet")
                .font(.rowTitle)
                .foregroundStyle(.textPrimary)
            Text("Tag clothes with \(occasion.name) when you add or edit them.")
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
            Button("Open Wardrobe") { AppRouter.shared.tab = .wardrobe }
                .buttonStyle(.secondary)
        }
        .card()
        .padding(.top, 8)
    }

    // MARK: Outfit

    /// Everything Today shows for the selected day, worked out once per redraw.
    /// (Computing it per row made every tap re-sort all items and re-count
    /// every item's wears thousands of times.)
    private struct DayOutfit {
        /// Items offered on the day (owned then, not inactive), favorites
        /// first, then most worn.
        var offered: [Item]
        /// The offered items in the day's occasion: what the screen lists.
        var shown: [Item]
        var stats: [UUID: ItemStats]
        /// Everything worn that day, whatever its occasion.
        var selection: Set<UUID>
        /// Add-ons offered on the day, by their main item's ID. Add-ons get no
        /// row of their own: they're chips under their main item.
        var addOns: [UUID: [Item]]
        /// Every add-on's main item, add-on ID → main ID.
        var mainOf: [UUID: UUID]

        var dailyDrivers: [Item] { shown.filter(\.isDailyDriver) }
        var clothes: [Item] { shown.filter { !$0.isDailyDriver } }
        var wornCount: Int { selection.count }

        func isWorn(_ item: Item) -> Bool { selection.contains(item.id) }
    }

    private func makeOutfit(occasion: DayOccasion? = nil) -> DayOutfit {
        let candidates = items.filter { !$0.isAddOn && $0.isOfferedOnToday(on: selectedDay) }
        let candidateIDs = Set(candidates.map(\.id))
        var mainOf: [UUID: UUID] = [:]
        var addOns: [UUID: [Item]] = [:]
        for item in items {
            guard let main = item.addOnTo else { continue }
            mainOf[item.id] = main.id
            if candidateIDs.contains(main.id), item.isOfferedOnToday(on: selectedDay) {
                addOns[main.id, default: []].append(item)
            }
        }
        for (main, list) in addOns {
            addOns[main] = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        let stats = Dictionary(candidates.map { ($0.id, $0.stats) }, uniquingKeysWith: { first, _ in first })
        let offered = candidates.sorted {
            OutfitRules.isOrderedBefore(favoriteA: $0.isFavorite, wearsA: stats[$0.id]?.wearCount ?? 0,
                                        favoriteB: $1.isFavorite, wearsB: stats[$1.id]?.wearCount ?? 0)
        }
        let logs = dayLogs
        let selection = AddOnRules.withoutOrphans(OutfitRules.effectiveSelection(
            saved: Set(logs.flatMap { ($0.items ?? []).map(\.id) }),
            isSaved: logs.contains(where: \.isSaved),
            dailyDrivers: Set(offered.filter(\.isDailyDriver).map(\.id))
        ), mainOf: mainOf)
        let day = occasion ?? makeDayOccasion()
        let shown = day.showing.map { showing in
            offered.filter { $0.occasionIDs(builtInID: day.builtInID).contains(showing.id) }
        } ?? offered
        return DayOutfit(offered: offered, shown: shown, stats: stats, selection: selection,
                         addOns: addOns, mainOf: mainOf)
    }

    /// Whether the item suits the day's weather, counting what its add-ons add.
    private func suits(_ item: Item, _ outfit: DayOutfit) -> Bool {
        guard let dayWeather else { return true }
        return item.suits(temperatureC: dayWeather.temperatureC, conditions: dayWeather.conditions,
                          lowestTempC: item.lowestTempC(with: outfit.addOns[item.id] ?? []))
    }

    /// One row, with its add-ons as chips underneath.
    @ViewBuilder
    private func outfitRow(_ item: Item, outfit: DayOutfit, detail: String, dimmed: Bool) -> some View {
        let worn = outfit.isWorn(item)
        OutfitRow(item: item, detail: detail, isWorn: worn, dimmed: dimmed) { toggle(item, outfit) }
        if let addOns = outfit.addOns[item.id], !addOns.isEmpty {
            AddOnChipRow(addOns: addOns, mainIsWorn: worn, isWorn: { outfit.isWorn($0) },
                         hint: addOnHint(item, addOns), toggle: { toggle($0, outfit) })
        }
    }

    /// "Needed below 5°" when it's colder than the main item manages alone but
    /// an add-on makes up for it.
    private func addOnHint(_ main: Item, _ addOns: [Item]) -> String? {
        guard let dayWeather, dayWeather.temperatureC < Double(main.minTempC),
              dayWeather.temperatureC >= Double(main.lowestTempC(with: addOns))
        else { return nil }
        return "Needed below \(Temperature.format(celsius: main.minTempC))"
    }

    @ViewBuilder
    private func outfitSections(_ outfit: DayOutfit) -> some View {
        if !outfit.dailyDrivers.isEmpty { dailyDriversCard(outfit) }

        let clothes = outfit.clothes
        let suited = clothes.filter { suits($0, outfit) }
        let unsuited = clothes.filter { !suits($0, outfit) }
        if !clothes.isEmpty {
            SectionLabel(
                "\(dayWeather == nil ? "Your wardrobe" : isToday ? "Suits today" : "Suits that day") · favorites first",
                trailing: "\(outfit.wornCount) worn"
            )
            .padding(.top, 8)
        }
        ForEach(groups(suited)) { group in
            groupSection(group, outfit: outfit).id(group.title)
        }
        if !unsuited.isEmpty, let dayWeather {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Not for this weather")
                VStack(spacing: 0) {
                    ForEach(Array(unsuited.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { RowDivider() }
                        outfitRow(
                            item, outfit: outfit,
                            detail: item.unsuitedReason(
                                temperatureC: dayWeather.temperatureC, conditions: dayWeather.conditions,
                                lowestTempC: item.lowestTempC(with: outfit.addOns[item.id] ?? [])),
                            dimmed: true
                        )
                    }
                }
                .card(padding: nil)
            }
            .padding(.top, 8)
        }
    }

    // MARK: Daily drivers

    private func dailyDriversCard(_ outfit: DayOutfit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("DAILY DRIVERS").tracking(0.3)
                Spacer()
                Text("ON BY DEFAULT · ANY WEATHER")
            }
            .font(.label)
            .foregroundStyle(.textSecondary)
            FlowLayout(spacing: 8) {
                ForEach(outfit.dailyDrivers) { item in
                    DailyDriverChip(item: item, isOn: outfit.isWorn(item)) { toggle(item, outfit) }
                    ForEach(outfit.addOns[item.id] ?? []) { addOn in
                        AddOnChip(item: addOn, isOn: outfit.isWorn(addOn), isEnabled: outfit.isWorn(item)) {
                            toggle(addOn, outfit)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .card(padding: nil)
    }

    // MARK: Groups

    /// A category and its items for the day.
    private struct Group: Identifiable {
        var id: UUID
        var title: String
        var items: [Item]
    }

    /// The user's categories in their order, empty ones left out. Items
    /// without a category (synced from an older version) go under Basics.
    private func groups(_ items: [Item]) -> [Group] {
        let ordered = ClothingCategory.sorted(categories)
        let basicsID = ordered.first(where: \.isBuiltInBasics)?.id
        let byCategory = Dictionary(grouping: items) { $0.category?.id ?? basicsID }
        return ordered.compactMap { category in
            guard let members = byCategory[category.id], !members.isEmpty else { return nil }
            return Group(id: category.id, title: category.name, items: members)
        }
    }

    /// One category section: a title and its items. Pick as many as you like.
    private func groupSection(_ group: Group, outfit: DayOutfit) -> some View {
        let picked = group.items.count { outfit.isWorn($0) }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(group.title)
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                Text(picked == 0 ? "Pick any" : "\(picked) picked")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            VStack(spacing: 0) {
                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { RowDivider() }
                    outfitRow(item, outfit: outfit,
                              detail: statsLine(outfit.stats[item.id] ?? item.stats, short: item.tagline != nil),
                              dimmed: false)
                }
            }
            .card(padding: nil)
        }
    }

    /// "€1.17 / wear · 412 wears"; just the cost per wear when the row also
    /// shows brand and size (`short`), so it fits on one line.
    private func statsLine(_ stats: ItemStats, short: Bool) -> String {
        let wears = stats.wearCount == 1 ? "1 wear" : "\(stats.wearCount) wears"
        guard let cpw = stats.costPerWearCents else { return wears }
        return short ? "\(Money.format(fractionalCents: cpw)) / wear" : "\(Money.format(fractionalCents: cpw)) / wear · \(wears)"
    }

    // MARK: Saving

    /// Uses the outfit already worked out for this redraw (see `DayOutfit`).
    private func toggle(_ item: Item, _ outfit: DayOutfit) {
        save(AddOnRules.toggle(item.id, in: outfit.selection, mainOf: outfit.mainOf))
    }

    /// Stores the day's outfit; from now on the day counts as saved.
    private func save(_ newSelection: Set<UUID>) {
        guard let log = try? DayLog.fetchOrCreate(dayKey: dayKey, in: modelContext) else { return }
        if log.weather == nil, let dayWeather { log.store(dayWeather) }
        withAnimation(.snappy(duration: 0.2)) {
            log.items = items.filter { newSelection.contains($0.id) }
            log.userEdited = true
        }
        try? modelContext.save()
        toggleCount += 1
        if isToday {
            Task { await Reminders.reschedule(settings: settings, context: modelContext) }
            askForReviewIfDue()
        }
    }

    /// After a week of logging every day, ask for a rating once per version.
    private func askForReviewIfDue() {
        let logged = Set(logs.filter { !($0.items ?? []).isEmpty }.map(\.dayKey))
        let streak = ReviewPrompt.streak(loggedDayKeys: logged, today: .now)
        let version = ReviewPrompt.currentVersion
        guard ReviewPrompt.shouldAsk(streak: streak, askedVersion: ReviewPrompt.askedVersion, currentVersion: version)
        else { return }
        ReviewPrompt.askedVersion = version
        Task {
            // Let the checkmark land first.
            try? await Task.sleep(for: .seconds(1))
            requestReview()
        }
    }

    private var emptyWardrobe: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(items.isEmpty ? "Nothing to wear yet" : "Nothing owned on this day")
                .font(.rowTitle)
                .foregroundStyle(.textPrimary)
            Text(items.isEmpty
                 ? "Add your clothes, then tap what you wear each day."
                 : "Items show up here from the day you bought them.")
                .font(.rowDetail)
                .foregroundStyle(.textSecondary)
            if items.isEmpty {
                Button("Add an item") { showNewItem = true }
                    .buttonStyle(.primary)
            }
        }
        .card()
        .padding(.top, 8)
    }
}

#Preview {
    NavigationStack { TodayView() }
        .environment(AppSettings())
        .environment(DailyInsightStore())
        .environment(WeatherStore())
        .modelContainer(for: [Item.self, DayLog.self], inMemory: true)
        .preferredColorScheme(.dark)
}
