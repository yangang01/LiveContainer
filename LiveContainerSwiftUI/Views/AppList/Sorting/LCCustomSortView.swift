//
//  LCCustomSortView.swift
//  LiveContainerSwiftUI
//
//  Created by boa-z on 2025/6/21.
//
import SwiftUI
import Combine

struct LCCustomSortView: View {
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.presentationMode) var presentationMode
    @LCDarkModeIcon var darkModeIcon: Bool = false
    
    // Local state for editing without modifying shared model
    @State private var localApps: [LCAppModel] = []
    @State private var localHiddenApps: [LCAppModel] = []
    
    var body: some View {
        NavigationView {
            Form {
                rows($localApps)
                if sharedModel.isHiddenAppUnlocked && !localHiddenApps.isEmpty {
                    Section("lc.appList.hiddenApps".loc) {
                        rows($localHiddenApps)
                    }
                }

                Section {
                    Button("lc.common.reset".loc) {
                        // Reset only affects local state
                        resetToAlphabetical()
                    }
                    .foregroundColor(.orange)
                } footer: {
                    Text("lc.appList.sort.customSortResetTip".loc)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("lc.appList.sort.custom".loc)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Cancel button
                ToolbarItem(placement: .cancellationAction) {
                    Button("lc.common.cancel".loc) {
                        cancelChanges()
                    }
                }
                // Done button
                ToolbarItem(placement: .confirmationAction) {
                    Button("lc.common.done".loc) {
                        saveChanges()
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
        }
        .onAppear {
            // Initialize local state when view appears
            initializeLocalState()
        }
    }
    
    // MARK: - Private Methods

    @State private var query = ""

    private func rows(_ apps: Binding<[LCAppModel]>) -> some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = apps.wrappedValue.filter { app in
            term.isEmpty || app.appInfo.displayName().localizedCaseInsensitiveContains(term)
                || (app.appInfo.bundleIdentifier() ?? "").localizedCaseInsensitiveContains(term)
                || (app.uiSelectedContainer?.name ?? "").localizedCaseInsensitiveContains(term)
        }
        return ForEach(matches, id: \.self) { app in
            HStack {
                IconImageView(icon: app.appInfo.iconIsDarkIcon(darkModeIcon))
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 2) {
                    Text(app.appInfo.displayName())
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(1)
                    Text("\(app.appInfo.version() ?? "?") - \(app.appInfo.bundleIdentifier() ?? "?")")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Text(app.uiSelectedContainer?.name ?? "lc.appBanner.noDataFolder".loc)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if apps.wrappedValue.first != app {
                    Button {
                        guard let index = apps.wrappedValue.firstIndex(of: app) else { return }
                        withAnimation { apps.wrappedValue.move(fromOffsets: IndexSet(integer: index), toOffset: 0) }
                    } label: {
                        Image(systemName: "arrow.up.to.line").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("lc.appList.sort.top".loc))
                }
            }
            .padding(.vertical, 4)
            .moveDisabled(!term.isEmpty)
        }
        .onMove { source, destination in
            guard term.isEmpty else { return }
            apps.wrappedValue.move(fromOffsets: source, toOffset: destination)
        }
    }

    private func initializeLocalState() {
        let manager = LCAppSortManager.shared
        self.localApps = manager.layoutSlots(sharedModel.apps).compactMap { $0 }
        self.localHiddenApps = manager.getSortedApps(sharedModel.hiddenApps, sortType: .custom, customSortOrder: manager.customSortOrder)
    }
    
    private func resetToAlphabetical() {
        self.localApps.sort { $0.appInfo.displayName().localizedStandardCompare($1.appInfo.displayName()) == .orderedAscending }
        self.localHiddenApps.sort { $0.appInfo.displayName().localizedStandardCompare($1.appInfo.displayName()) == .orderedAscending }
    }
    
    private func cancelChanges() {
        presentationMode.wrappedValue.dismiss()
    }
    
    private func saveChanges() {
        LCAppSortManager.shared.saveOrder(localApps, hidden: localHiddenApps)
        presentationMode.wrappedValue.dismiss()
    }
}
