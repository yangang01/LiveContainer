import SwiftUI

extension Notification.Name {
    static let lcMicrobeadSettingsRequested = Notification.Name("LCMicrobeadSettingsRequested")
}

@available(iOS 16.0, *)
struct LCMicrobeadSettingsView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        LCOrbitMakeSettingsNavigation()
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    static func dismantleUIViewController(_ controller: UINavigationController, coordinator: ()) {
        LCOrbitEndSettingsNavigation(controller)
    }
}
