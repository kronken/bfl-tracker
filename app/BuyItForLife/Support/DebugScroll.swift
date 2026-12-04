import SwiftUI

#if DEBUG
/// `-debugScrollTo <id>` scrolls a screen to the view with that `.id` once it
/// has appeared, for screenshots of what's below the fold.
struct DebugScrollTo: ViewModifier {
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content.task {
            guard let id = UserDefaults.standard.string(forKey: "debugScrollTo") else { return }
            try? await Task.sleep(for: .seconds(1))
            proxy.scrollTo(id, anchor: .top)
        }
    }
}
#endif
