import SwiftUI
import UIKit

/// What an item's image square shows. Built from an `Item` or from a form
/// draft, so the form preview matches the rest of the app.
struct ItemImageContent: Equatable {
    var imageData: Data?
    var isCutout: Bool
    var tintHex: String?
    var name: String
    /// The category's icon, shown when there's no photo.
    var iconName: String
}

extension Item {
    var thumbnailContent: ItemImageContent {
        ItemImageContent(imageData: thumbnail, isCutout: usesCutout, tintHex: tintHex, name: name,
                         iconName: categoryIconName)
    }
}

/// The square that represents an item: its photo, its cutout on its tint, or
/// a colour block with the category icon when there is no photo.
struct ItemImageView: View {
    var content: ItemImageContent
    var cornerRadius: CGFloat
    /// Size of the category icon in the no-photo state.
    var iconSize: CGFloat = 24
    /// Fill and crop (lists, cards), or show the whole photo (the viewer).
    var fillsFrame = true

    @State private var image: UIImage?

    var body: some View {
        // The rectangle sets the size; the photo is laid over it, so a filled
        // photo that isn't square is cropped instead of growing the view.
        Rectangle().fill(tint)
            .overlay {
                if let image {
                    if content.isCutout {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(cutoutPadding)
                    } else if fillsFrame {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
                } else if content.imageData == nil {
                    CategoryIcon(iconName: content.iconName, size: iconSize)
                        .foregroundStyle(.textSecondary)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
        .task(id: content.imageData) {
            image = await ImageCache.shared.image(for: content.imageData)
        }
        .accessibilityHidden(true)
    }

    private var tint: Color {
        content.tintHex.flatMap(Color.init(hexString:)) ?? Self.fallbackTint(for: content.name)
    }

    private var cutoutPadding: CGFloat { iconSize * 0.4 }

    /// Dark tints from the designs, picked by a stable hash of the name so an
    /// item without a photo always gets the same colour.
    static let fallbackTints: [UInt32] = [
        0x2A1F16, 0x2B1B1B, 0x151B2B, 0x1C2216, 0x25231D,
        0x2A2219, 0x22221E, 0x1F2119, 0x261C14, 0x1C1714,
    ]

    static func fallbackTint(for name: String) -> Color {
        Color(hex: fallbackTints[Int(stableHash(name) % UInt64(fallbackTints.count))])
    }

    /// FNV-1a. Swift's `hashValue` changes between launches, so it can't be used.
    nonisolated static func stableHash(_ string: String) -> UInt64 {
        string.utf8.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
    }
}

/// A category's line icon, drawn in the current foreground style.
/// A category's icon: the app's own artwork for the starter categories, an
/// SF Symbol for the user's own.
struct CategoryIcon: View {
    var iconName: String
    var size: CGFloat = 24

    var body: some View {
        if UIImage(named: iconName) != nil {
            Image(iconName)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: iconName)
                .font(.system(size: size * 0.8, weight: .regular))
                .frame(width: size, height: size)
        }
    }
}

/// Decodes stored images off the main thread and keeps recent ones in memory.
actor ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSData, UIImage>()

    init() {
        cache.countLimit = 200
    }

    func image(for data: Data?) async -> UIImage? {
        guard let data else { return nil }
        let key = data as NSData
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = await UIImage(data: data)?.byPreparingForDisplay() else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
