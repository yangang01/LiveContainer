//
//  LCFloatingReturn.swift
//  Built-in floating return button: preferences, settings page and the
//  optional host-UI overlay. The guest-side button lives in
//  LiveContainer/LCFloatingReturn.m (LiveContainerShared, installed from
//  invokeAppMain — no TweakLoader injection) and reads the same keys.
//

import SwiftUI

enum LCFloatingReturnPrefs {
    static let enabledKey = "LCFloatingReturnEnabled"
    static let showInHostKey = "LCFloatingReturnShowInHost"
    static let styleKey = "LCFloatingReturnStyle"
    static let appearanceKey = "LCFloatingReturnAppearance"
    static let scaleKey = "LCFloatingReturnScale"
    static let opacityKey = "LCFloatingReturnOpacity"
    static let edgeMarginKey = "LCFloatingReturnEdgeMargin"
    static let capsuleWidthKey = "LCFloatingReturnCapsuleWidth"
    static let capsuleHeightKey = "LCFloatingReturnCapsuleHeight"
    static let idleOpacityKey = "LCFloatingReturnIdleOpacity"
    static let rightSideKey = "LCFloatingReturnRightSide"
    static let yRatioKey = "LCFloatingReturnYRatio"
    static let hiddenAppsKey = "LCFloatingReturnHiddenApps"

    static func resetToDefaults() {
        let defaults = LCUtils.appGroupUserDefault
        for key in [enabledKey, showInHostKey, styleKey, appearanceKey,
                    scaleKey, opacityKey, edgeMarginKey, capsuleWidthKey, capsuleHeightKey, idleOpacityKey,
                    rightSideKey, yRatioKey, hiddenAppsKey] {
            defaults.removeObject(forKey: key)
        }
    }
}

struct LCHandleSettings: DynamicProperty {
    @AppStorage("LCFloatingReturnMode", store: LCUtils.appGroupUserDefault) var mode: Int = 0
    @AppStorage("LCFloatingReturnRgb", store: LCUtils.appGroupUserDefault) var rgb: Int = 3709439
    @AppStorage("LCFloatingReturnIntensity", store: LCUtils.appGroupUserDefault) var intensity: Double = 0.75
    @AppStorage("LCFloatingReturnIdleLight", store: LCUtils.appGroupUserDefault) var idleLight = 0.45
    @AppStorage("LCFloatingReturnCustomTint", store: LCUtils.appGroupUserDefault) var customTint = false
    @AppStorage("LCFloatingReturnIconRGB", store: LCUtils.appGroupUserDefault) var iconRGB = 3709439
    @AppStorage("LCFloatingReturnIconScale", store: LCUtils.appGroupUserDefault) var iconScale = 1.0
    @AppStorage("LCFloatingReturnSpeed", store: LCUtils.appGroupUserDefault) var speed: Double = 1
    @AppStorage("LCFloatingReturnLength", store: LCUtils.appGroupUserDefault) var length: Double = 56

    var motionName: String {
        switch mode {
        case 1: return "lc.handle.breathe".loc
        case 2: return "lc.handle.flow".loc
        case 3: return "lc.handle.orbit".loc
        default: return "lc.handle.off".loc
        }
    }

    func resetLight() {
        mode = 0
        rgb = 3709439
        intensity = 0.75
        idleLight = 0.45
        speed = 1
        length = 56
    }
}

private func handleColor(_ rgb: Binding<Int>) -> Binding<Color> {
    Binding(get: {
        Color(.sRGB, red: Double(rgb.wrappedValue >> 16 & 255) / 255,
              green: Double(rgb.wrappedValue >> 8 & 255) / 255, blue: Double(rgb.wrappedValue & 255) / 255)
    }, set: { color in
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil) else { return }
        func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        rgb.wrappedValue = (byte(r) << 16) | (byte(g) << 8) | byte(b)
    })
}

private struct LCHandleLightView: UIViewRepresentable {
    @Environment(\.scenePhase) private var phase
    let size: CGSize
    let mode: Int
    let rgb: Int
    let speed: Double
    let length: Double

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        LCUpdateLight(view, size, mode, rgb, speed, length, phase != .active)
    }
}

enum LCFloatingReturnStyle: Int, CaseIterable, Identifiable {
    case capsule = 0
    // Retired values 1, 3 and 6–8 fall back to capsule.
    case circle = 2
    case dots = 4
    case sparkles = 5
    case heart = 9
    case bolt = 10
    case leaf = 11
    case waveform = 12
    var isRound: Bool { self == .circle }

    var id: Int { rawValue }
    var displayName: String {
        switch self {
        case .capsule: return "lc.floatingReturn.style.capsule".loc
        case .circle: return "lc.floatingReturn.style.circle".loc
        case .dots: return "lc.floatingReturn.style.dots".loc
        case .sparkles: return "lc.floatingReturn.style.sparkles".loc
        case .heart: return "lc.floatingReturn.style.heart".loc
        case .bolt: return "lc.floatingReturn.style.bolt".loc
        case .leaf: return "lc.floatingReturn.style.leaf".loc
        case .waveform: return "lc.floatingReturn.style.waveform".loc
        }
    }
    static func fromStoredRawValue(_ raw: Int) -> LCFloatingReturnStyle {
        Self(rawValue: raw) ?? .capsule
    }
    func size(scale: Double, capsuleWidth: Double = 22, capsuleHeight: Double = 66) -> CGSize {
        switch self {
        case .capsule, .dots, .sparkles, .heart, .bolt, .leaf, .waveform:
            return CGSize(width: min(40, max(14, capsuleWidth)).rounded(),
                          height: min(110, max(36, capsuleHeight)).rounded())
        case .circle: return CGSize(width: (46 * scale).rounded(), height: (46 * scale).rounded())
        }
    }
    var edgeMargin: CGFloat {
        switch self {
        case .capsule, .dots, .sparkles, .heart, .bolt, .leaf, .waveform: return 5
        case .circle: return 10
        }
    }
    /// User-adjusted edge margin (0...20, twice the circle's
    /// default). Unset keeps each style's default.
    func effectiveEdgeMargin(stored: Double) -> CGFloat {
        guard stored >= 0 else { return edgeMargin }
        return CGFloat(min(20, max(0, stored)))
    }
}

enum LCFloatingReturnAppearance: Int, CaseIterable, Identifiable {
    case system = 0
    case light = 1
    case dark = 2
    var id: Int { rawValue }
    var displayName: String {
        switch self {
        case .system: return "lc.floatingReturn.appearance.system".loc
        case .light: return "lc.floatingReturn.appearance.light".loc
        case .dark: return "lc.floatingReturn.appearance.dark".loc
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// The button's visual, shared by the settings preview and the host overlay
/// and matched by the guest-side UIKit implementation: chrome material,
/// continuous corners, hairline border, soft shadow.
struct LCFloatingReturnButtonView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var design = LCHandleSettings()
    let style: LCFloatingReturnStyle
    let scale: Double
    let rightSide: Bool
    var capsuleWidth: Double = 22
    var capsuleHeight: Double = 66
    /// Optional SF Symbol override (e.g. the multitask restore button).
    /// Nil keeps the floating return button's original icon.
    var iconSystemName: String? = nil
    var baseOpacity = 1.0
    var idle = false

    var body: some View {
        let size = style.size(scale: scale, capsuleWidth: capsuleWidth,
                              capsuleHeight: capsuleHeight)
        let cornerRadius = size.width * 0.5
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let iconName = iconSystemName ?? LCReturnSymbol(style.rawValue, rightSide)
        let glyph = style == .dots
            ? Image(uiImage: LCDotsGlyph(size, design.iconScale)).renderingMode(.template)
            : Image(systemName: iconName)
        let icon = glyph
            .font(.system(size: LCIconPoints(size, style.isRound, scale, design.iconScale), weight: .semibold))
            .foregroundStyle(design.customTint ? Color(uiColor: LCIconTint(design.iconRGB)) : Color.primary)
            .frame(width: size.width, height: size.height)
        Group {
            if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                Color.clear.frame(width: size.width, height: size.height)
                    .glassEffect(.regular.interactive(), in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.stroke(Color(uiColor: .separator).opacity(0.6), lineWidth: 0.5))
                    .frame(width: size.width, height: size.height)
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .opacity(baseOpacity)
        .overlay {
            if design.mode != 0 && !reduceMotion {
                LCHandleLightView(size: size, mode: design.mode, rgb: design.rgb,
                                  speed: design.speed, length: design.length)
                    .frame(width: size.width, height: size.height)
                    .opacity(idle ? design.idleLight : design.intensity)
                    .allowsHitTesting(false)
            }
        }
        .overlay(icon.opacity(baseOpacity).allowsHitTesting(false))
        .contentShape(shape)
    }
}

// MARK: - Host UI overlay

/// Optional button over LiveContainer's own UI (off by default). Tap goes
/// to the apps tab; drag repositions and snaps to an edge, sharing the
/// position with the guest-side button.
struct LCFloatingReturnHostOverlay: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage(LCFloatingReturnPrefs.enabledKey, store: LCUtils.appGroupUserDefault)
    private var enabled = true
    @AppStorage(LCFloatingReturnPrefs.showInHostKey, store: LCUtils.appGroupUserDefault)
    private var showInHost = false
    @AppStorage(LCFloatingReturnPrefs.styleKey, store: LCUtils.appGroupUserDefault)
    private var styleRaw = 0
    @AppStorage(LCFloatingReturnPrefs.appearanceKey, store: LCUtils.appGroupUserDefault)
    private var appearanceRaw = 0
    @AppStorage(LCFloatingReturnPrefs.scaleKey, store: LCUtils.appGroupUserDefault)
    private var scale = 1.0
    @AppStorage(LCFloatingReturnPrefs.opacityKey, store: LCUtils.appGroupUserDefault)
    private var opacity = 0.78
    @AppStorage(LCFloatingReturnPrefs.rightSideKey, store: LCUtils.appGroupUserDefault)
    private var rightSide = true
    @AppStorage(LCFloatingReturnPrefs.yRatioKey, store: LCUtils.appGroupUserDefault)
    private var yRatio = 0.48
    @AppStorage(LCFloatingReturnPrefs.edgeMarginKey, store: LCUtils.appGroupUserDefault)
    private var edgeMargin = -1.0
    @AppStorage(LCFloatingReturnPrefs.capsuleWidthKey, store: LCUtils.appGroupUserDefault)
    private var capsuleWidth = 22.0
    @AppStorage(LCFloatingReturnPrefs.capsuleHeightKey, store: LCUtils.appGroupUserDefault)
    private var capsuleHeight = 66.0
    @AppStorage(LCFloatingReturnPrefs.idleOpacityKey, store: LCUtils.appGroupUserDefault)
    private var idleOpacity = 0.35
    @State private var isIdle = false
    @State private var idleTask: Task<Void, Never>?

    @State private var dragOffset: CGSize = .zero
    @State private var dragging = false

    var body: some View {
        if enabled && showInHost {
            GeometryReader { geometry in
                let style = LCFloatingReturnStyle.fromStoredRawValue(styleRaw)
                let size = style.size(scale: scale, capsuleWidth: capsuleWidth,
                                      capsuleHeight: capsuleHeight)
                let margin = style.effectiveEdgeMargin(stored: edgeMargin)
                let x = rightSide
                    ? geometry.size.width - size.width / 2 - margin
                    : size.width / 2 + margin
                let minY = geometry.safeAreaInsets.top + size.height / 2 + 12
                let maxY = max(minY, geometry.size.height
                               - geometry.safeAreaInsets.bottom - size.height / 2 - 12)
                let y = min(max(geometry.size.height * yRatio, minY), maxY)
                LCFloatingReturnButtonView(style: style, scale: scale, rightSide: rightSide,
                                           capsuleWidth: capsuleWidth,
                                           capsuleHeight: capsuleHeight,
                                           baseOpacity: isIdle ? min(opacity, idleOpacity) : opacity, idle: isIdle)
                    .environment(\.colorScheme,
                                 (LCFloatingReturnAppearance(rawValue: appearanceRaw) ?? .system)
                                    .colorScheme ?? colorScheme)
                    .position(x: x + dragOffset.width, y: y + dragOffset.height)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                wakeFromIdle()
                                if hypot(value.translation.width, value.translation.height) > 8 {
                                    dragging = true
                                }
                                if dragging {
                                    dragOffset = value.translation
                                }
                            }
                            .onEnded { value in
                                if dragging {
                                    let centerX = x + value.translation.width
                                    rightSide = centerX >= geometry.size.width / 2
                                    yRatio = min(0.92, max(0.08,
                                        (y + value.translation.height) / geometry.size.height))
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                        dragOffset = .zero
                                    }
                                } else {
                                    sharedModel.selectedTab = .apps
                                }
                                dragging = false
                                scheduleIdle()
                            }
                    )
                    .onAppear { scheduleIdle() }
                    .onDisappear { idleTask?.cancel() }
            }
            .ignoresSafeArea()
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    private func wakeFromIdle() {
        idleTask?.cancel()
        if isIdle {
            withAnimation(.easeOut(duration: 0.2)) { isIdle = false }
        }
    }

    private func scheduleIdle() {
        idleTask?.cancel()
        idleTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.4)) { isIdle = true }
            }
        }
    }
}

// MARK: - Settings page

struct LCFloatingReturnSettingsView: View {
    var design = LCHandleSettings()
    @EnvironmentObject private var sharedModel: SharedModel
    @AppStorage(LCFloatingReturnPrefs.enabledKey, store: LCUtils.appGroupUserDefault)
    private var enabled = true
    @AppStorage(LCFloatingReturnPrefs.showInHostKey, store: LCUtils.appGroupUserDefault)
    private var showInHost = false
    @AppStorage(LCFloatingReturnPrefs.styleKey, store: LCUtils.appGroupUserDefault)
    private var styleRaw = 0
    @AppStorage(LCFloatingReturnPrefs.appearanceKey, store: LCUtils.appGroupUserDefault)
    private var appearanceRaw = 0
    @AppStorage(LCFloatingReturnPrefs.scaleKey, store: LCUtils.appGroupUserDefault)
    private var scale = 1.0
    @AppStorage(LCFloatingReturnPrefs.opacityKey, store: LCUtils.appGroupUserDefault)
    private var opacity = 0.78
    @AppStorage(LCFloatingReturnPrefs.rightSideKey, store: LCUtils.appGroupUserDefault)
    private var rightSide = true
    @AppStorage(LCFloatingReturnPrefs.edgeMarginKey, store: LCUtils.appGroupUserDefault)
    private var edgeMargin = -1.0
    @AppStorage(LCFloatingReturnPrefs.capsuleWidthKey, store: LCUtils.appGroupUserDefault)
    private var capsuleWidth = 22.0
    @AppStorage(LCFloatingReturnPrefs.capsuleHeightKey, store: LCUtils.appGroupUserDefault)
    private var capsuleHeight = 66.0
    @AppStorage(LCFloatingReturnPrefs.idleOpacityKey, store: LCUtils.appGroupUserDefault)
    private var idleOpacity = 0.35
    @State private var hiddenApps: Set<String> = []
    @State private var showResetConfirmation = false

    private var style: LCFloatingReturnStyle {
        LCFloatingReturnStyle.fromStoredRawValue(styleRaw)
    }
    private var appearance: LCFloatingReturnAppearance {
        LCFloatingReturnAppearance(rawValue: appearanceRaw) ?? .system
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    Text("lc.floatingReturn.enabled".loc)
                }
                Toggle(isOn: $showInHost) {
                    Text("lc.floatingReturn.showInHost".loc)
                }
                .disabled(!enabled)
            } footer: {
                Text("lc.floatingReturn.desc".loc)
            }

            Section {
                HStack {
                    Spacer()
                    LCFloatingReturnButtonView(style: style, scale: scale, rightSide: rightSide,
                                               capsuleWidth: capsuleWidth,
                                               capsuleHeight: capsuleHeight, baseOpacity: opacity)
                        .environment(\.colorScheme, appearance.colorScheme ?? colorScheme)
                    Spacer()
                }
                .listRowBackground(Color.clear)
                LCIconGrid(selection: $styleRaw, rightSide: rightSide)
                Toggle("lc.handle.tint".loc, isOn: design.$customTint)
                if design.customTint {
                    ColorPicker("lc.handle.iconColor".loc, selection: handleColor(design.$iconRGB), supportsOpacity: false)
                }
                HStack {
                    Text("lc.handle.iconSize".loc)
                    Slider(value: design.$iconScale, in: 0.6...1.5, step: 0.05)
                        .accessibilityLabel(Text("lc.handle.iconSize".loc))
                    Text("\(Int((design.iconScale * 100).rounded()))%").font(.caption.monospacedDigit())
                }
                Picker(selection: $appearanceRaw) {
                    ForEach(LCFloatingReturnAppearance.allCases) { appearance in
                        Text(appearance.displayName).tag(appearance.rawValue)
                    }
                } label: {
                    Text("lc.floatingReturn.appearance".loc)
                }
                .pickerStyle(.segmented)
                NavigationLink {
                    LCHandleEditor(style: style, scale: scale, rightSide: rightSide,
                                   capsuleWidth: capsuleWidth, capsuleHeight: capsuleHeight,
                                   appearance: appearance, opacity: opacity, idleOpacity: idleOpacity)
                } label: {
                    HStack {
                        Label("lc.handle.effects".loc, systemImage: "slider.horizontal.3")
                        Spacer()
                        Text(design.motionName).foregroundStyle(.secondary)
                    }
                }
                if !style.isRound {
                    HStack {
                        Text("lc.floatingReturn.capsuleWidth".loc)
                        Slider(value: $capsuleWidth, in: 14...40, step: 1)
                        Text("\(Int(capsuleWidth))")
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                    HStack {
                        Text("lc.floatingReturn.capsuleHeight".loc)
                        Slider(value: $capsuleHeight, in: 36...110, step: 1)
                        Text("\(Int(capsuleHeight))")
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                } else {
                    HStack {
                        Text("lc.floatingReturn.size".loc)
                        Slider(value: $scale, in: 0.6...1.8)
                        Text(String(format: "%.2fx", scale))
                            .font(.system(size: 13, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                HStack {
                    Text("lc.floatingReturn.edgeMargin".loc)
                    Slider(value: Binding(
                        get: { Double(style.effectiveEdgeMargin(stored: edgeMargin)) },
                        set: { edgeMargin = $0 }
                    ), in: 0...20, step: 1)
                    Text("\(Int(style.effectiveEdgeMargin(stored: edgeMargin)))")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                HStack {
                    Text("lc.floatingReturn.opacity".loc)
                    Slider(value: $opacity, in: 0.25...1.0)
                    Text("\(Int((opacity * 100).rounded()))%")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                HStack {
                    Text("lc.floatingReturn.idleOpacity".loc)
                    Slider(value: $idleOpacity, in: 0.1...1.0)
                    Text("\(Int((idleOpacity * 100).rounded()))%")
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            } header: {
                Text("lc.floatingReturn.appearanceSection".loc)
            }
            .disabled(!enabled)

            Section {
                ForEach(visibleApps, id: \.appInfo.relativeBundlePath) { model in
                    Toggle(isOn: visibilityBinding(for: model)) {
                        Text(model.displayName)
                    }
                }
            } header: {
                Text("lc.floatingReturn.perApp".loc)
            } footer: {
                Text("lc.floatingReturn.perAppDesc".loc)
            }
            .disabled(!enabled)

            Section {
                Button(role: .destructive) {
                    showResetConfirmation = true
                } label: {
                    Text("lc.floatingReturn.reset".loc)
                }
            }
        }
        .navigationTitle("lc.floatingReturn.title".loc)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadHiddenApps()
            // Droplet (raw 1) was removed; persist the migration.
            if styleRaw != style.rawValue { styleRaw = style.rawValue }
        }
        .confirmationDialog("lc.floatingReturn.resetConfirm".loc,
                            isPresented: $showResetConfirmation,
                            titleVisibility: .visible) {
            Button("lc.floatingReturn.reset".loc, role: .destructive) {
                LCFloatingReturnPrefs.resetToDefaults()
                design.resetLight()
                design.customTint = false
                design.iconRGB = 3709439
                design.iconScale = 1
                // Removing keys does not refresh @AppStorage in place, so
                // mirror the defaults into the bound values as well.
                enabled = true
                showInHost = false
                styleRaw = 0
                appearanceRaw = 0
                scale = 1.0
                opacity = 0.78
                edgeMargin = -1.0
                capsuleWidth = 22.0
                capsuleHeight = 66.0
                idleOpacity = 0.35
                rightSide = true
                hiddenApps = []
            }
            Button("lc.common.cancel".loc, role: .cancel) {}
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    private var visibleApps: [LCAppModel] {
        (sharedModel.apps + sharedModel.hiddenApps + sharedModel.arm32EmuApps)
            .filter { $0.appInfo.relativeBundlePath != nil }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private func loadHiddenApps() {
        let stored = LCUtils.appGroupUserDefault
            .array(forKey: LCFloatingReturnPrefs.hiddenAppsKey) as? [String] ?? []
        hiddenApps = Set(stored)
    }

    private func visibilityBinding(for model: LCAppModel) -> Binding<Bool> {
        Binding(
            get: {
                guard let folder = model.appInfo.relativeBundlePath else { return true }
                return !hiddenApps.contains(folder)
            },
            set: { isVisible in
                guard let folder = model.appInfo.relativeBundlePath else { return }
                if isVisible {
                    hiddenApps.remove(folder)
                } else {
                    hiddenApps.insert(folder)
                }
                LCUtils.appGroupUserDefault.set(
                    hiddenApps.sorted(), forKey: LCFloatingReturnPrefs.hiddenAppsKey)
            }
        )
    }
}

// Keep the preview above the scrolling controls, including on small screens.
private struct LCHandleEditor: View {
    let style: LCFloatingReturnStyle
    let scale: Double
    let rightSide: Bool
    let capsuleWidth: Double
    let capsuleHeight: Double
    let appearance: LCFloatingReturnAppearance
    let opacity: Double
    let idleOpacity: Double
    @State private var previewIdle = false
    var design = LCHandleSettings()
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        HStack {
            Text(title.loc)
            Slider(value: value, in: range, step: step).accessibilityLabel(Text(title.loc))
            Text(step >= 1 ? "\(Int(value.wrappedValue.rounded())) pt" : "\(Int((value.wrappedValue * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .frame(width: 54, alignment: .trailing)
        }
    }

    var body: some View {
        let height = style.size(scale: scale, capsuleWidth: capsuleWidth, capsuleHeight: capsuleHeight).height
        let limit: CGFloat = verticalSizeClass == .compact ? 86 : 160
        VStack(spacing: 0) {
            LCFloatingReturnButtonView(style: style, scale: scale, rightSide: rightSide,
                                       capsuleWidth: capsuleWidth, capsuleHeight: capsuleHeight,
                                       baseOpacity: previewIdle ? min(opacity, idleOpacity) : opacity, idle: previewIdle)
                .environment(\.colorScheme, appearance.colorScheme ?? scheme)
                .scaleEffect(min(1, limit / height), anchor: rightSide ? .trailing : .leading)
                .frame(height: min(limit, max(86, height)))
                .frame(maxWidth: .infinity, alignment: rightSide ? .trailing : .leading)
                .padding(.vertical, 8)
                .background(LinearGradient(colors: [.indigo.opacity(0.65), .cyan.opacity(0.5)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
            Form {
                Section {
                    Picker("lc.handle.mode".loc, selection: design.$mode) {
                        Text("lc.handle.off".loc).tag(0)
                        Text("lc.handle.breathe".loc).tag(1)
                        Text("lc.handle.flow".loc).tag(2)
                        Text("lc.handle.orbit".loc).tag(3)
                    }
                    .pickerStyle(.segmented)
                    if design.mode != 0 {
                        ColorPicker("lc.handle.rgb".loc, selection: handleColor(design.$rgb), supportsOpacity: false)
                        Toggle("lc.handle.previewIdle".loc, isOn: $previewIdle)
                        slider("lc.handle.intensity", design.$intensity, 0.1...1, 0.05)
                        slider("lc.handle.idleLight", design.$idleLight, 0...1, 0.05)
                        slider("lc.handle.speed", design.$speed, 0.5...2, 0.1)
                        if design.mode != 3 {
                            slider("lc.handle.length", design.$length, 10...100, 1)
                        }
                    }
                } header: {
                    Text("lc.handle.effects".loc)
                } footer: {
                    if reduceMotion && design.mode != 0 { Text("lc.handle.reduced".loc) }
                }
                Button("lc.handle.resetLight".loc) { design.resetLight() }
            }
        }
        .onChange(of: design.mode) { if $0 == 0 { previewIdle = false } }
        .navigationTitle("lc.handle.effects".loc)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LCIconGrid: View {
    @Binding var selection: Int
    let rightSide: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 8)], spacing: 8) {
            ForEach(LCFloatingReturnStyle.allCases) { item in
                let selected = item == LCFloatingReturnStyle.fromStoredRawValue(selection)
                Button {
                    selection = item.rawValue
                } label: {
                    VStack(spacing: 5) {
                        Group {
                            if item == .dots {
                                Image(uiImage: LCDotsGlyph(CGSize(width: 18, height: 56), 1))
                            } else {
                                Image(systemName: LCReturnSymbol(item.rawValue, rightSide))
                            }
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: item.isRound ? 34 : 22, height: 34)
                        .background(.thinMaterial, in: Capsule())
                        Text(item.displayName).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 70)
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    .background(Color.accentColor.opacity(selected ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.accentColor : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(item.displayName))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
