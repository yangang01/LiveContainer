import SwiftUI

private struct LCFloatingMenuSettingsDestination: ViewModifier {
    let tab: LCTabIdentifier
    @EnvironmentObject private var sharedModel: SharedModel

    func body(content: Content) -> some View {
        content.background {
            if #available(iOS 16.0, *) {
                NavigationLink(isActive: sharedModel.floatingMenuSettingsLink(in: tab)) {
                    LCFloatingMenuSettingsView()
                } label: {
                    EmptyView()
                }
                .hidden()
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func floatingMenuSettingsDestination(in tab: LCTabIdentifier) -> some View {
        modifier(LCFloatingMenuSettingsDestination(tab: tab))
    }
}

struct LCFloatingMenuSettingsView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @State private var preferences: [String: Any] = [:]
    @State private var multitasking = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("多任务") {
                Toggle("开启多任务", isOn: Binding(get: { multitasking }, set: {
                    apply(LCFloatingMenuSetMultitaskingEnabled($0))
                }))
                NavigationLink("Dock 设置") {
                    LCMultitaskSettingView()
                }
            }

            Section("屏幕与旋转") {
                Toggle("左横屏自适应", isOn: preference("unlockOrientation", default: true))
                Toggle("锁定禁右横屏", isOn: preference("lockBanRightLandscape", default: true))
                Toggle("保持屏幕常亮", isOn: preference("keepScreenAwake", default: false))
            }

            Section {
                NavigationLink("主界面独立设置") {
                    LCFloatingMenuHostSettingsView()
                }
            }
        }
        .navigationTitle("多任务设置")
        .navigationBarTitleDisplayMode(.inline)
        .background(LCFloatingSettingsLifecycle { visible in
            sharedModel.floatingMenuSettingsPageVisible(visible)
        })
        .onAppear(perform: reload)
        .alert("设置未保存", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("确定") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func reload() {
        preferences = LCFloatingMenuPreferences()
        multitasking = LCFloatingMenuMultitaskingEnabled()
    }

    private func apply(_ failure: (any Error)?) {
        error = failure?.localizedDescription
        reload()
    }

    private func preference<Value>(_ key: String, default fallback: Value) -> Binding<Value> {
        Binding(get: { preferences["LCFloatingMenu." + key] as? Value ?? fallback }, set: {
            apply(LCFloatingMenuSetPreference(key, $0))
        })
    }

}

private struct LCFloatingSettingsLifecycle: UIViewControllerRepresentable {
    let onVisibilityChanged: (Bool) -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onVisibilityChanged = onVisibilityChanged
    }

    final class Controller: UIViewController {
        var onVisibilityChanged: ((Bool) -> Void)?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            onVisibilityChanged?(true)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            onVisibilityChanged?(false)
        }
    }
}

struct LCFloatingMenuSettingsDetail: View {
    let title: String
    let section: String
    @State private var controller: UIViewController?
    @State private var actions: [UIBarButtonItem] = []

    var body: some View {
        Group {
            if let controller {
                LCSettingsControllerContent(controller: controller)
            } else {
                Color(UIColor.systemGroupedBackground)
            }
        }
        .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                ForEach(actions, id: \.self) { item in
                    if let menu = item.menu {
                        LCSettingsToolbarMenu(title: item.title ?? "操作", menu: menu, enabled: item.isEnabled)
                            .fixedSize()
                    } else {
                        Button(item.title ?? item.accessibilityLabel ?? "操作") {
                            if let action = item.action {
                                UIApplication.shared.sendAction(action, to: item.target, from: item, for: nil)
                            }
                        }
                        .disabled(!item.isEnabled)
                    }
                }
            }
        }
        .onAppear {
            guard controller == nil else { return }
            let detail = LCFloatingMenuMakeSettingsDetail(section)
            detail.loadViewIfNeeded()
            controller = detail
            refreshToolbar(for: detail)
        }
        .onReceive(NotificationCenter.default.publisher(for: .LCOrbitSettingsToolbarDidChange)
            .receive(on: DispatchQueue.main)) { notification in
            guard let controller, notification.object as? UIViewController === controller else { return }
            refreshToolbar(for: controller)
        }
    }

    private func refreshToolbar(for controller: UIViewController) {
        let item = controller.navigationItem
        actions = ((item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? []))
            .filter { $0.menu != nil || $0.action != nil }
    }
}

private struct LCSettingsControllerContent: UIViewControllerRepresentable {
    let controller: UIViewController

    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

private struct LCSettingsToolbarMenu: UIViewRepresentable {
    let title: String
    let menu: UIMenu
    let enabled: Bool

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        button.setTitle(title, for: .normal)
        button.menu = menu
        button.isEnabled = enabled
    }
}
