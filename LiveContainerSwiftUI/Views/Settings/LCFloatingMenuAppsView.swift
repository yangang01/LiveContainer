import SwiftUI

struct LCFloatingMenuAppsView: View {
    private struct App: Identifiable {
        let id: String
        let info: [String: Any]
        var path: String { info["path"] as? String ?? id }
        var title: String { info["title"] as? String ?? path }
    }

    @State private var apps: [App] = []
    @State private var preferences: [String: Any] = [:]
    @State private var error: String?

    private var favorites: [String] {
        preferences["LCFloatingMenu.favoritePaths"] as? [String] ?? []
    }

    private var missingFavorites: [String] {
        let keys = Set(apps.flatMap { [$0.id, $0.path] })
        return favorites.filter { !keys.contains($0) }
    }

    var body: some View {
        Form {
            Section {
                if apps.isEmpty {
                    Text("暂无可加入快捷列表的应用").foregroundStyle(.secondary)
                }
                ForEach(apps) { app in
                    appRow(app)
                }
                .onMove(perform: reorder)
            } header: {
                Text("应用列表")
            } footer: {
                Text("最多收藏四个应用。点「编辑」可以调整顺序。")
            }

            if !missingFavorites.isEmpty {
                Section("未显示的收藏") {
                    ForEach(Array(Set(missingFavorites)).sorted(), id: \.self) { key in
                        Button {
                            save("favoritePaths", favorites.filter { $0 != key })
                        } label: {
                            Label(key, systemImage: "star.slash")
                        }
                        .accessibilityLabel("取消收藏 \(key)")
                    }
                }
            }


        }
        .navigationTitle("微珠快捷列表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { EditButton() } }
        .onAppear(perform: reload)
        .alert("微珠设置", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("确定") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func appRow(_ app: App) -> some View {
        let pinned = favorites.contains(app.id) || favorites.contains(app.path)
        return HStack(spacing: 10) {
            Button {
                if pinned {
                    save("favoritePaths", favorites.filter { $0 != app.id && $0 != app.path })
                } else if favorites.count < 4 {
                    save("favoritePaths", favorites + [app.id])
                } else {
                    error = "最多收藏四个应用，请先取消一个收藏。"
                }
            } label: {
                Image(systemName: pinned ? "star.fill" : "star")
                    .frame(minWidth: 32, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(pinned ? "取消收藏 \(app.title)" : "收藏 \(app.title)")

            Group {
                if let icon = LCFloatingMenuManagedAppIcon(app.info) {
                    Image(uiImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: "app.fill").foregroundStyle(.secondary)
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .accessibilityHidden(true)

            Text(app.title).frame(maxWidth: .infinity, alignment: .leading)

        }
    }

    private func reload() {
        preferences = LCFloatingMenuPreferences()
        reloadApps()
    }

    private func reloadApps() {
        apps = LCFloatingMenuManagedApps().compactMap { info in
            guard let id = info["settingsID"] as? String else { return nil }
            return App(id: id, info: info)
        }
    }

    @discardableResult
    private func save(_ key: String, _ value: Any) -> Bool {
        if let failure = LCFloatingMenuSetPreference(key, value) {
            error = failure.localizedDescription
            return false
        }
        preferences["LCFloatingMenu." + key] = value
        return true
    }

    private func reorder(from offsets: IndexSet, to destination: Int) {
        var order = apps.map(\.id)
        order.move(fromOffsets: offsets, toOffset: destination)
        if save("menuOrder", order) {
            reloadApps()
        }
    }
}


struct LCFloatingMenuHostSettingsView: View {
    @State private var preferences: [String: Any] = [:]
    @State private var hostOpacity = 0.72
    @State private var error: String?

    var body: some View {
        Form {
            Section("LiveContainer 独立设置") {
                let id = LCFloatingMenuHostSettingsIdentifier()
                let override = boolean("override." + id, default: false)
                Toggle("启用独立设置", isOn: override)
                VStack(alignment: .leading) {
                    Text("微珠透明度")
                    Slider(value: $hostOpacity, in: 0.2...1) { Text("微珠透明度") } onEditingChanged: { editing in
                        if !editing && !save("appAlpha." + id, hostOpacity) {
                            resetHostOpacity()
                        }
                    }
                }
                .disabled(!override.wrappedValue)
                Toggle("双击展开", isOn: boolean("doubleTap." + id, default: false))
                    .disabled(!override.wrappedValue)
                Toggle("切换前确认", isOn: boolean("appEnabled." + id,
                                                   default: preferences["LCFloatingMenu.confirm"] as? Bool ?? true))
                    .disabled(!override.wrappedValue)
            }
        }
        .navigationTitle("主界面独立设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .alert("设置未保存", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("确定") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func reload() {
        preferences = LCFloatingMenuPreferences()
        resetHostOpacity()
    }

    private func resetHostOpacity() {
        let id = LCFloatingMenuHostSettingsIdentifier()
        let opacity = preferences["LCFloatingMenu.appAlpha." + id] as? Double
            ?? preferences["LCFloatingMenu.idleAlpha"] as? Double ?? 0.72
        hostOpacity = min(1, max(0.2, opacity))
    }

    @discardableResult
    private func save(_ key: String, _ value: Any) -> Bool {
        if let failure = LCFloatingMenuSetPreference(key, value) {
            error = failure.localizedDescription
            return false
        }
        preferences["LCFloatingMenu." + key] = value
        return true
    }

    private func boolean(_ key: String, default fallback: Bool) -> Binding<Bool> {
        Binding(get: { preferences["LCFloatingMenu." + key] as? Bool ?? fallback },
                set: { _ = save(key, $0) })
    }
}
