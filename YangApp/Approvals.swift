import Foundation
import SwiftUI

/// Global toast surface, presented over any screen.
///
/// The notification pairing channel was retired in 5.5:
/// nothing polls for pairing requests and no pairing
/// dialog pops from a push anymore. Pairing is owner-initiated
/// from the remote page's + button (four-digit code + Face ID,
/// see RemoteView). Only the toast capability stays here.
@MainActor
final class ApprovalCenter: ObservableObject {
    @Published var toast: String?

    private var lastToastAt = Date.distantPast

    func showToast(_ text: String) {
        let now = Date()
        // Identical repeats within 4s collapse into one.
        if toast == text,
           now.timeIntervalSince(lastToastAt) < 4 { return }
        lastToastAt = now
        toast = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self?.toast == text { self?.toast = nil }
        }
    }
}

/// Toast overlay over any screen (the pairing approval card
/// that used to live here is gone with its channel).
struct ApprovalDialogs: ViewModifier {
    @ObservedObject var center: ApprovalCenter

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let toast = center.toast {
                    ToastView(text: toast)
                        .padding(.bottom, 28)
                        .transition(.move(edge: .bottom)
                            .combined(with: .opacity))
                }
            }
            .animation(YangMotion.spring, value: center.toast)
    }
}

extension View {
    func approvalDialogs(_ center: ApprovalCenter) -> some View {
        modifier(ApprovalDialogs(center: center))
    }
}
