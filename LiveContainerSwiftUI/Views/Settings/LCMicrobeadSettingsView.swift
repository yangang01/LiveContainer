import SwiftUI

extension Notification.Name {
    static let lcMicrobeadSettingsRequested = Notification.Name("LCMicrobeadSettingsRequested")
}

@available(iOS 16.0, *)
struct LCMicrobeadSettingsView: UIViewControllerRepresentable {
    @Binding var isPresented: Bool

    final class Coordinator {
        var close: () -> Void = {}
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let navigation = LCOrbitMakeSettingsNavigation()
        navigation.view.backgroundColor = .systemGroupedBackground
        let coordinator = context.coordinator
        let back = UIAction(title: "lc.tabView.settings".loc, image: UIImage(systemName: "chevron.backward")) { [weak coordinator] _ in
            coordinator?.close()
        }
        navigation.viewControllers.first?.navigationItem.leftBarButtonItem =
            UIBarButtonItem(primaryAction: back)
        return navigation
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {
        let presentation = $isPresented
        context.coordinator.close = { presentation.wrappedValue = false }
    }

    static func dismantleUIViewController(_ controller: UINavigationController, coordinator: Coordinator) {
        LCOrbitEndSettingsNavigation(controller)
    }
}
