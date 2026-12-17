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
    @State private var switcherMode = 0
    @AppStorage("LCPreferredBeadSwitcherMode") private var preferredBeadSwitcherMode = 1
    @State private var switcherPresentation = 0
    @State private var hapticStrength = 0.5
    @State private var dockBottomGap = 4.0
    @State private var error: String?
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("显示与外观") {
                Picker("外观模式", selection: preference("appearanceMode", default: 0)) {
                    Text("跟随系统").tag(0)
                    Text("日间模式").tag(1)
                    Text("夜间模式").tag(2)
                }
                ColorPicker("日间主题色", selection: accent("accentLight", fallbackRGB: 0x245DAB), supportsOpacity: false)
                ColorPicker("夜间主题色", selection: accent("accentDark", fallbackRGB: 0x8AC9FF), supportsOpacity: false)
                Picker("停靠位置", selection: preference("onLeft", default: false)) {
                    Text("左侧").tag(true)
                    Text("右侧").tag(false)
                }
                detail("侧边栏", section: "dock")
                NavigationLink("主界面独立设置") {
                    LCFloatingMenuHostSettingsView()
                }
            }

            Section("多任务") {
                Toggle("开启多任务", isOn: Binding(get: { multitasking }, set: {
                    apply(LCFloatingMenuSetMultitaskingEnabled($0))
                }))
                if multitasking {
                    Picker("任务切换界面", selection: Binding(get: { switcherMode == 0 }, set: { dock in
                        if dock {
                            preferredBeadSwitcherMode = switcherMode
                        }
                        apply(LCFloatingMenuSetSwitcherMode(dock ? 0 : (preferredBeadSwitcherMode == 2 ? 2 : 1)))
                    })) {
                        Text("微珠").tag(false)
                        Text("LiveContainer Dock").tag(true)
                    }
                    if switcherMode == 0 {
                        NavigationLink("Dock 设置") {
                            LCMultitaskSettingView()
                        }
                    } else {
                        Picker("微珠布局", selection: Binding(get: { switcherMode }, set: {
                            apply(LCFloatingMenuSetSwitcherMode($0))
                        })) {
                            Text("侧边栏").tag(1)
                            Text("自适应").tag(2)
                        }
                    }
                }

                if multitasking && switcherMode == 2 {
                    Picker("自适应布局", selection: Binding(get: { switcherPresentation }, set: {
                        apply(LCFloatingMenuSetSwitcherPresentation($0))
                    })) {
                        Text("iPhone").tag(0)
                        Text("iPad").tag(1)
                    }
                    Toggle("仅当前任务显示实时画面", isOn: preference("adaptiveActivePreviewOnly", default: false))
                    slider("Dock 距底部距离", value: $dockBottomGap, range: 0...80, step: 1) {
                        apply(LCFloatingMenuSetPreference("adaptiveDockBottomGap", dockBottomGap))
                    } label: {
                        Text("\(Int(dockBottomGap)) pt")
                    }
                }
            }

            Section("触感") {
                slider("触感强度", value: $hapticStrength, range: 0...1, step: 0.05) {
                    apply(LCFloatingMenuSetPreference("hapticStrength", hapticStrength))
                } label: {
                    Text(hapticStrength, format: .percent.precision(.fractionLength(0)))
                }
            }

            Section("屏幕与旋转") {
                Toggle("左横屏自适应", isOn: preference("unlockOrientation", default: true))
                Toggle("锁定禁右横屏", isOn: preference("lockBanRightLandscape", default: true))
                Toggle("保持屏幕常亮", isOn: preference("keepScreenAwake", default: false))
            }

            Section("应用切换") {
                Toggle("最近打开的 App 置顶", isOn: preference("recentAppsFirst", default: false))
                Toggle("启动上次选择的页面", isOn: preference("autoLaunchLastApp", default: false))
                Toggle("切换前二次确认", isOn: preference("confirm", default: true))
                Toggle("显示重启按钮", isOn: preference("showRestart", default: true))
            }

            Section {
                NavigationLink("微珠快捷列表") {
                    LCFloatingMenuAppsView()
                }
            }

            Section {
                Button("恢复默认设置", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("微珠设置")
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
        .confirmationDialog("恢复微珠默认设置？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) {
                LCFloatingMenuResetAppearance()
                reload()
            }
        }
    }

    private func reload() {
        preferences = LCFloatingMenuPreferences()
        multitasking = LCFloatingMenuMultitaskingEnabled()
        switcherMode = LCFloatingMenuSwitcherMode()
        switcherPresentation = LCFloatingMenuSwitcherPresentation()
        hapticStrength = preferences["LCFloatingMenu.hapticStrength"] as? Double ?? 0.5
        let savedGap = preferences["LCFloatingMenu.adaptiveDockBottomGap"] as? Double ?? 4
        dockBottomGap = min(80, max(0, savedGap))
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

    private func accent(_ key: String, fallbackRGB: UInt32) -> Binding<Color> {
        Binding {
            let hex = preferences["LCFloatingMenu." + key] as? String ?? ""
            let rgb = UInt32(hex.dropFirst(), radix: 16) ?? fallbackRGB
            return Color(red: Double((rgb >> 16) & 255) / 255,
                         green: Double((rgb >> 8) & 255) / 255,
                         blue: Double(rgb & 255) / 255)
        } set: { color in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
            let hex = String(format: "#%02X%02X%02X", Int((red * 255).rounded()),
                             Int((green * 255).rounded()), Int((blue * 255).rounded()))
            apply(LCFloatingMenuSetPreference(key, hex))
        }
    }

    private func slider<Label: View>(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                                    step: Double, commit: @escaping () -> Void,
                                    @ViewBuilder label: () -> Label) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                label().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step) { Text(title) } onEditingChanged: { editing in
                if !editing { commit() }
            }
        }
    }

    private func detail(_ title: String, section: String) -> some View {
        NavigationLink {
            LCFloatingMenuSettingsDetail(title: title, section: section)
        } label: {
            Text(title)
        }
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
