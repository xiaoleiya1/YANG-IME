import SafariServices
import SwiftUI

/// In-app browsing: every link inside YANG opens here
/// (SFSafariViewController sheet) or on a native page — never
/// by jumping to the external browser. The only exceptions are
/// system destinations iOS does not allow embedding (the
/// Settings app permission pages).
struct InAppBrowser: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(
        context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        // Follow the in-app day/night preference, not just
        // the system appearance.
        let mode = YangThemeMode(rawValue: UserDefaults.standard
            .string(forKey: YangThemeMode.storageKey) ?? "")
            ?? .auto
        controller.overrideUserInterfaceStyle = mode.interfaceStyle
        // Deep sky (YangTheme.accentSky), readable on the
        // Safari toolbar in both appearances.
        controller.preferredControlTintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 111 / 255, green: 194 / 255,
                          blue: 247 / 255, alpha: 1)
                : UIColor(red: 21 / 255, green: 115 / 255,
                          blue: 184 / 255, alpha: 1)
        }
        return controller
    }

    func updateUIViewController(
        _ controller: SFSafariViewController, context: Context) {}
}

/// Identifiable wrapper for `.sheet(item:)` presentation.
struct BrowserURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

extension View {
    func inAppBrowser(_ item: Binding<BrowserURL?>) -> some View {
        sheet(item: item) { browser in
            InAppBrowser(url: browser.url)
                .ignoresSafeArea()
                .yangThemeScheme()
        }
    }
}
