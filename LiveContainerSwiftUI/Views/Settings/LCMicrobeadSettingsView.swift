import SwiftUI

extension Notification.Name {
    static let lcMicrobeadSettingsRequested = Notification.Name("LCMicrobeadSettingsRequested")
}

@available(iOS 16.0, *)
struct LCMicrobeadSettingsView: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    var containerInsets: EdgeInsets

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var close: () -> Void = {}
        weak var navigation: UINavigationController?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigation else { return false }
            return navigation.viewControllers.count == 1 &&
                navigation.presentedViewController == nil &&
                navigation.transitionCoordinator == nil
        }

        @objc func finishBackSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard gesture.state == .ended, let view = gesture.view,
                  gestureRecognizerShouldBegin(gesture) else { return }

            let direction: CGFloat = gesture.edges == .right ? -1 : 1
            let distance = direction * gesture.translation(in: view).x
            let velocity = direction * gesture.velocity(in: view).x
            if distance > 70 || (distance > 20 && velocity > 450) {
                close()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let navigation = LCOrbitMakeSettingsNavigation {
            UIHostingController(rootView: LCMultitaskSettingView())
        }
        navigation.view.backgroundColor = .systemGroupedBackground
        let coordinator = context.coordinator
        coordinator.navigation = navigation
        let edgeSwipe = UIScreenEdgePanGestureRecognizer(
            target: coordinator,
            action: #selector(Coordinator.finishBackSwipe(_:))
        )
        edgeSwipe.edges = navigation.view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        edgeSwipe.delegate = coordinator
        navigation.view.addGestureRecognizer(edgeSwipe)

        let back = UIAction(title: "lc.tabView.settings".loc, image: UIImage(systemName: "chevron.backward")) { [weak coordinator] _ in
            coordinator?.close()
        }
        navigation.viewControllers.first?.navigationItem.leftBarButtonItem =
            UIBarButtonItem(primaryAction: back)
        return navigation
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {
        let current = controller.additionalSafeAreaInsets
        let inherited = controller.view.safeAreaInsets
        var insets = current
        insets.top = max(0, containerInsets.top - (inherited.top - current.top))
        insets.bottom = max(0, containerInsets.bottom - (inherited.bottom - current.bottom))
        if current != insets {
            controller.additionalSafeAreaInsets = insets
        }
        let presentation = $isPresented
        context.coordinator.close = { presentation.wrappedValue = false }
    }

    static func dismantleUIViewController(_ controller: UINavigationController, coordinator: Coordinator) {
        LCOrbitEndSettingsNavigation(controller)
    }
}
