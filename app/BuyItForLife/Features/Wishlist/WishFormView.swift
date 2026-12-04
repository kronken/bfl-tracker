import PhotosUI
import SwiftData
import SwiftUI
import UserNotifications

/// What the New wish / Edit wish form edits, kept apart from the `WishItem`
/// until Add or Save.
struct WishDraft: Equatable {
    var name = ""
    var categoryID: UUID?
    var brandID: UUID?
    var storeID: UUID?
    var link = ""
    var sizeText = ""
    var fitNote = ""
    /// Only for a new wish: its first price. Later prices are added on its page.
    var priceText = ""
    var waits = false
    var waitDays = 30
    var notes = ""
    var photos: [DraftPhoto] = []

    static let waitChoices = [7, 14, 30, 90]

    init() {}

    init(wish: WishItem) {
        name = wish.name
        categoryID = wish.category?.id
        brandID = wish.brand?.id
        storeID = wish.store?.id
        link = wish.link ?? ""
        sizeText = wish.size ?? ""
        fitNote = wish.fitNote ?? ""
        waits = wish.waitDays != nil
        waitDays = wish.waitDays ?? 30
        notes = wish.notes
        photos = wish.sortedPhotos.compactMap { photo in
            photo.photoOriginal.map {
                DraftPhoto(original: $0, cutout: photo.photoCutout, usesCutout: photo.usesCutout,
                           thumbnail: photo.thumbnail, tint: photo.tintHex)
            }
        }
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var priceCents: Int? { Money.parseCents(priceText) }
    var isValid: Bool { !trimmedName.isEmpty }

    /// Writes everything but the relationships and photos to `wish`.
    func apply(to wish: WishItem) {
        wish.name = trimmedName
        wish.link = BrandRules.cleaned(link)
        wish.size = BrandRules.cleaned(sizeText)
        wish.fitNote = BrandRules.cleaned(fitNote)
        wish.waitDays = waits ? waitDays : nil
        wish.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The New wish / Edit wish sheet.
struct WishFormView: View {
    enum Mode {
        case new
        case edit(WishItem)
    }

    let mode: Mode

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var brands: [Brand]
    @Query private var stores: [Store]
    @Query private var categoryRecords: [ClothingCategory]

    @State private var draft: WishDraft
    @State private var initialDraft: WishDraft
    @State private var isProcessingPhoto = false
    @State private var photoFailed = false
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var showBrandPicker = false
    @State private var showStorePicker = false
    @State private var confirmDelete = false
    @FocusState private var focusedField: Field?

    private enum Field { case name, link, price, size, fit, notes }

    init(mode: Mode) {
        self.mode = mode
        let draft = switch mode {
        case .new: WishDraft()
        case .edit(let wish): WishDraft(wish: wish)
        }
        _draft = State(initialValue: draft)
        _initialDraft = State(initialValue: draft)
    }

    private var isNew: Bool {
        if case .new = mode { true } else { false }
    }

    private var selectedBrand: Brand? { draft.brandID.flatMap { id in brands.first { $0.id == id } } }
    private var selectedStore: Store? { draft.storeID.flatMap { id in stores.first { $0.id == id } } }
    private var selectedCategory: ClothingCategory? {
        draft.categoryID.flatMap { id in categoryRecords.first { $0.id == id } }
    }

    private var previewContent: ItemImageContent {
        let photo = draft.photos.first
        return ItemImageContent(imageData: photo?.chosenThumbnail ?? photo?.chosen, isCutout: photo?.usesCutout ?? false,
                                tintHex: photo?.chosenTint, name: draft.name,
                                iconName: selectedCategory?.iconName ?? ClothingCategory.genericIcon)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    photosRow
                    detailsSection
                    categorySection
                    priceSection
                    waitSection
                    notesSection
                    if !isNew {
                        Button("Remove from wishlist", role: .destructive) { confirmDelete = true }
                            .font(.body)
                            .foregroundStyle(.destructive)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.appBackground)
            .navigationTitle(isNew ? "New wish" : "Edit wish")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.tint(.textPrimary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Save") { Task { await save() } }
                        .buttonStyle(.glassProminent)
                        .disabled(!draft.isValid || isProcessingPhoto)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
            .confirmationDialog("Remove \(draft.trimmedName) from your wishlist?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Remove", role: .destructive, action: delete)
            }
        }
        .presentationBackground(.appBackground)
        .interactiveDismissDisabled(draft != initialDraft)
        .photosPicker(isPresented: $showLibrary, selection: $libraryItem, matching: .images)
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            libraryItem = nil
            Task { await loadLibraryItem(item) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { Task { await process(image) } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showBrandPicker) {
            BrandPicker(selectedID: draft.brandID, item: previewContent) { draft.brandID = $0?.id }
        }
        .sheet(isPresented: $showStorePicker) {
            StorePicker(selectedID: draft.storeID, item: previewContent) { draft.storeID = $0?.id }
        }
    }

    // MARK: Photos

    /// Photo tiles in a row, then an Add photo tile. Long-press a photo to
    /// remove it or switch between original and cutout.
    private var photosRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(Array(draft.photos.enumerated()), id: \.offset) { index, photo in
                        ItemImageView(
                            content: ItemImageContent(imageData: photo.chosenThumbnail ?? photo.chosen,
                                                      isCutout: photo.usesCutout, tintHex: photo.chosenTint,
                                                      name: draft.name, iconName: ClothingCategory.genericIcon),
                            cornerRadius: Radius.tile, iconSize: 28
                        )
                        .frame(width: 112, height: 112)
                        .contextMenu {
                            if photo.cutout != nil {
                                Button(photo.usesCutout ? "Use original" : "Use cutout", systemImage: "scissors") {
                                    draft.photos[index].usesCutout.toggle()
                                }
                            }
                            Button("Remove photo", systemImage: "trash", role: .destructive) {
                                draft.photos.remove(at: index)
                            }
                        }
                        .accessibilityLabel("Photo \(index + 1)")
                    }
                    addPhotoTile
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -16)
            Text(photoFailed ? "That photo couldn't be used. Try another."
                             : draft.photos.isEmpty ? "Your own photos, or screenshots from the store."
                                                    : "Touch and hold a photo to remove it.")
                .font(.footnote)
                .foregroundStyle(photoFailed ? .warning : .textSecondary)
                .padding(.horizontal, 4)
        }
    }

    private var addPhotoTile: some View {
        Menu {
            if CameraPicker.isAvailable {
                Button("Take photo", systemImage: "camera") { showCamera = true }
            }
            Button("Choose from library", systemImage: "photo.on.rectangle") { showLibrary = true }
        } label: {
            VStack(spacing: 6) {
                if isProcessingPhoto {
                    ProgressView().tint(.textSecondary)
                } else {
                    Image(systemName: "camera")
                        .font(.system(size: 22, weight: .light))
                }
                Text(isProcessingPhoto ? "Preparing…" : "Add photo")
                    .font(.footnote.weight(.medium))
            }
            .foregroundStyle(.textSecondary)
            .frame(width: 112, height: 112)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.tile)
                    .strokeBorder(.stroke, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
            .contentShape(.rect)
        }
        .disabled(isProcessingPhoto)
    }

    private func loadLibraryItem(_ item: PhotosPickerItem) async {
        isProcessingPhoto = true
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            isProcessingPhoto = false
            photoFailed = true
            return
        }
        await process(image)
    }

    private func process(_ image: UIImage) async {
        isProcessingPhoto = true
        photoFailed = false
        if let processed = await PhotoProcessor.process(image) {
            draft.photos.append(DraftPhoto(processed))
        } else {
            photoFailed = true
        }
        isProcessingPhoto = false
    }

    // MARK: Sections

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Wish")
            VStack(spacing: 0) {
                FormRow(label: "Name") {
                    TextField("Name", text: $draft.name, prompt: Text("Brand and model").foregroundStyle(.textTertiary))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                        .focused($focusedField, equals: .name)
                }
                RowDivider()
                pickerRow("Brand", value: selectedBrand?.name) { showBrandPicker = true }
                RowDivider()
                pickerRow("Store", value: selectedStore?.name) { showStorePicker = true }
                RowDivider()
                FormRow(label: "Link") {
                    TextField("Link", text: $draft.link, prompt: Text("Store page").foregroundStyle(.textTertiary))
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .link)
                }
                RowDivider()
                FormRow(label: "Size tried") {
                    TextField("Size", text: $draft.sizeText, prompt: Text("Optional").foregroundStyle(.textTertiary))
                        .multilineTextAlignment(.trailing)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .focused($focusedField, equals: .size)
                }
                RowDivider()
                FormRow(label: "Fit") {
                    TextField("Fit", text: $draft.fitNote, prompt: Text("How it fit").foregroundStyle(.textTertiary))
                        .multilineTextAlignment(.trailing)
                        .focused($focusedField, equals: .fit)
                }
            }
            .card(padding: nil)
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Category")
            FlowLayout(spacing: 8) {
                ForEach(ClothingCategory.sorted(categoryRecords)) { category in
                    Chip(title: category.name, isOn: draft.categoryID == category.id) {
                        draft.categoryID = draft.categoryID == category.id ? nil : category.id
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var priceSection: some View {
        if isNew {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Price")
                FormRow(label: "Price now") {
                    TextField("Price", text: $draft.priceText,
                              prompt: Text(Money.format(cents: 0)).foregroundStyle(.textTertiary))
                        .font(.number(.body, weight: .regular))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused($focusedField, equals: .price)
                }
                .card(padding: nil)
                Text("Add later prices on the wish’s page to follow how it changes.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var waitSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Waiting")
            VStack(alignment: .leading, spacing: 0) {
                ToggleRow(label: "Wait before buying", detail: "A reminder to decide when the time is up",
                          isOn: $draft.waits.animation(.snappy(duration: 0.2)))
                if draft.waits {
                    HStack(spacing: 8) {
                        ForEach(WishDraft.waitChoices, id: \.self) { days in
                            Chip(title: "\(days) days", isOn: draft.waitDays == days) { draft.waitDays = days }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
            .card(padding: nil)
            if draft.waits, let end = waitEnd {
                Text("You’ll get a reminder on \(end.formatted(.dateTime.month(.abbreviated).day())) to decide.")
                    .font(.footnote)
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var waitEnd: Date? {
        let start: Date = if case .edit(let wish) = mode { wish.createdAt } else { .now }
        return Calendar.current.date(byAdding: .day, value: draft.waitDays, to: Calendar.current.startOfDay(for: start))
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Notes")
            TextField("Notes", text: $draft.notes, prompt: Text("Why you want it").foregroundStyle(.textTertiary),
                      axis: .vertical)
                .lineLimit(3...10)
                .focused($focusedField, equals: .notes)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .card(padding: nil)
        }
    }

    private func pickerRow(_ label: String, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FormRow(label: label) {
                HStack(spacing: 8) {
                    Text(value ?? "Optional")
                        .foregroundStyle(value == nil ? .textTertiary : .textPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.textTertiary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: Saving

    private func save() async {
        guard draft.isValid else { return }
        let wish: WishItem
        switch mode {
        case .new:
            wish = WishItem(name: draft.trimmedName)
            modelContext.insert(wish)
            if let cents = draft.priceCents, cents > 0 {
                let price = WishPrice(date: .now, priceCents: cents, place: selectedStore?.name)
                modelContext.insert(price)
                price.wish = wish
            }
        case .edit(let existing):
            wish = existing
        }
        draft.apply(to: wish)
        wish.brand = selectedBrand
        wish.store = selectedStore
        wish.category = selectedCategory
        await savePhotos(to: wish)
        try? modelContext.save()
        if draft.waits { _ = await Reminders.requestPermission() }
        await WishReminders.schedule(for: wish)
        dismiss()
    }

    /// Replaces the wish's photos with the draft's, thumbnails made where missing.
    private func savePhotos(to wish: WishItem) async {
        guard draft.photos != initialDraft.photos || isNew else { return }
        for old in wish.photos ?? [] { modelContext.delete(old) }
        for (index, draftPhoto) in draft.photos.enumerated() {
            let photo = WishPhoto(sortOrder: index)
            photo.photoOriginal = draftPhoto.original
            photo.photoCutout = draftPhoto.cutout
            photo.usesCutout = draftPhoto.usesCutout
            var thumbnail = draftPhoto.chosenThumbnail
            if thumbnail == nil {
                thumbnail = await PhotoProcessor.thumbnail(from: draftPhoto.chosen, hasAlpha: draftPhoto.usesCutout)
            }
            var tint = draftPhoto.chosenTint
            if tint == nil { tint = await PhotoProcessor.tintHex(from: draftPhoto.chosen) }
            photo.thumbnail = thumbnail
            photo.tintHex = tint
            modelContext.insert(photo)
            photo.wish = wish
        }
    }

    private func delete() {
        guard case .edit(let wish) = mode else { return }
        WishReminders.cancel(for: wish)
        modelContext.delete(wish)
        try? modelContext.save()
        dismiss()
    }
}

/// The "your waiting time is up" notification, one per wish.
@MainActor
enum WishReminders {
    static func identifier(_ wish: WishItem) -> String { "wish-\(wish.id.uuidString)" }

    /// Schedules the reminder at 10:00 on the day the wait ends, or removes
    /// it when there is no wait or the day has passed.
    static func schedule(for wish: WishItem) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier(wish)])
        guard let end = wish.waitUntil,
              let fire = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: end), fire > .now,
              await center.notificationSettings().authorizationStatus == .authorized
        else { return }
        let content = UNMutableNotificationContent()
        content.title = "Still want \(wish.name)?"
        content.body = "Your \(wish.waitDays ?? 0) days are up. Buy it, or let it go."
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: identifier(wish), content: content, trigger: trigger))
    }

    static func cancel(for wish: WishItem) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(wish)])
    }
}
