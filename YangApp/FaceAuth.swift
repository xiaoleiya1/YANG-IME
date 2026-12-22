import Foundation
import LocalAuthentication

/// Face ID / Touch ID gate for the admin page and for
/// approving a pairing code entered on the remote page. The biometric data itself never leaves
/// the phone's secure hardware; what the server trusts is the paired
/// device token, only exchanged after this check passes.
enum FaceAuth {
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, error: &error)
        else {
            context.invalidate()
            return false
        }
        // An empty reason makes the system prompt look broken.
        let prompt = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: prompt.isEmpty ? "验证身份" : prompt)
            context.invalidate()
            return ok
        } catch {
            context.invalidate()
            return false
        }
    }
}
