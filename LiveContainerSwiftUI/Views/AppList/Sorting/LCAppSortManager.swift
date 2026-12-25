//
//  LCAppSortManager.swift
//  LiveContainer
//
//  Created by boa-z on 2025/6/22.
//

import Foundation
import SwiftUI
import Combine

enum AppSortType: String, CaseIterable {
    case defaultOrder = "default"
    case alphabetical = "alphabetical"
    case reverseAlphabetical = "reverse_alphabetical"
    case lastLaunched = "last_launched"
    case installationDate = "installationDate"
    case custom = "custom"
    
    var displayName: String {
        switch self {
        case .defaultOrder:
            return "lc.common.default".loc
        case .alphabetical:
            return "lc.appList.sort.alphabetical".loc
        case .reverseAlphabetical:
            return "lc.appList.sort.reverseAlphabetical".loc
        case .lastLaunched:
            return "lc.appList.sort.lastLaunched".loc
        case .installationDate:
            return "lc.appList.sort.installationDate".loc
        case .custom:
            return "lc.appList.sort.custom".loc
        }
    }
    
    var systemImage: String {
        switch self {
        case .defaultOrder:
            return "ellipsis"
        case .alphabetical:
            return "chevron.down"
        case .reverseAlphabetical:
            return "chevron.up"
        case .lastLaunched:
            return "clock"
        case .installationDate:
            if #available(iOS 18.0, *) {
                return "square.and.arrow.down.badge.clock"
            } else {
                return "square.and.arrow.down"
            }
        case .custom:
            return "list.bullet"
        }
    }
}

/// Manages the state and logic for sorting the list of applications.
class LCAppSortManager: ObservableObject {
    
    static var shared: LCAppSortManager = LCAppSortManager()
    
    @AppStorage("LCAppSortType", store: LCUtils.appGroupUserDefault) var appSortType: AppSortType = .defaultOrder {
        didSet {
            self.sortedApps = self.getSortedApps(DataManager.shared.model.apps, sortType: self.appSortType, customSortOrder: self.customSortOrder)
            if DataManager.shared.model.isHiddenAppUnlocked {
                self.sortedHiddenApps = self.getSortedApps(DataManager.shared.model.hiddenApps, sortType: self.appSortType, customSortOrder: self.customSortOrder)
            }
        }
    }

    @Published var customSortOrder: [String] {
        didSet {
            LCUtils.appGroupUserDefault.set(customSortOrder, forKey: "LCCustomSortOrder")
        }
    }
    
    @Published var sortedApps : [LCAppModel] = []
    @Published var sortedHiddenApps : [LCAppModel] = []
    
    private var cancellables = Set<AnyCancellable>()
    // MARK: - Initialization
    
    init() {
        self.customSortOrder = LCUtils.appGroupUserDefault.array(forKey: "LCCustomSortOrder") as? [String] ?? []
        
        DataManager.shared.model.$apps
            .sink { newValue in
                self.sortedApps = self.getSortedApps(newValue, sortType: self.appSortType, customSortOrder: self.customSortOrder)
            }
            .store(in: &cancellables)
        
        DataManager.shared.model.$hiddenApps
            .sink { newValue in
                self.sortedHiddenApps = self.getSortedApps(newValue, sortType: self.appSortType, customSortOrder: self.customSortOrder)
            }
            .store(in: &cancellables)
        
        $customSortOrder
            .sink { newValue in
                if self.appSortType == .custom {
                    self.sortedApps = self.getSortedApps(DataManager.shared.model.apps, sortType: self.appSortType, customSortOrder: newValue)
                    if DataManager.shared.model.isHiddenAppUnlocked {
                        self.sortedHiddenApps = self.getSortedApps(DataManager.shared.model.hiddenApps, sortType: self.appSortType, customSortOrder: newValue)
                    }
                }
            }
            .store(in: &cancellables)
        DataManager.shared.model.$isHiddenAppUnlocked
            .sink { newValue in
                if(!newValue) {
                    return
                }
                self.sortedHiddenApps = self.getSortedApps(DataManager.shared.model.hiddenApps, sortType: self.appSortType, customSortOrder: self.customSortOrder)
            }
            .store(in: &cancellables)
    }
    
    // MARK: - Internal Logic
    
    func getUniqueIdentifier(for app: LCAppModel) -> String? {
        guard let bundleId = app.appInfo.bundleIdentifier(),
              let relativePath = app.appInfo.relativeBundlePath else {
            return nil
        }
        return "\(bundleId):\(relativePath)"
    }
    
    func matches(uniqueId: String, app: LCAppModel) -> Bool {
        guard let appUniqueId = getUniqueIdentifier(for: app) else {
            return false
        }
        return uniqueId == appUniqueId
    }
    
    func getSortedApps(_ appList: [LCAppModel], sortType: AppSortType, customSortOrder: [String]) -> [LCAppModel] {
        switch sortType {
        case .defaultOrder:
            return appList
        case .alphabetical:
            return appList.sorted { $0.appInfo.displayName().localizedStandardCompare($1.appInfo.displayName()) == .orderedAscending }
            
        case .reverseAlphabetical:
            return appList.sorted { $0.appInfo.displayName().localizedStandardCompare($1.appInfo.displayName()) == .orderedDescending }
            
        case .lastLaunched:
            let appsWithLaunchDate = appList.compactMap { app -> (LCAppModel, Date)? in
                guard let launchDate = app.appInfo.lastLaunched else { return nil }
                return (app, launchDate)
            }
            .sorted { $0.1 > $1.1 } // Sort by date, newest first
            .map { $0.0 } // Extract just the app models

            let appsWithoutLaunchDate = appList.filter { app in
                return app.appInfo.lastLaunched == nil
            }
            
            return appsWithLaunchDate + appsWithoutLaunchDate
            
        case .installationDate:
            let appsWithinstallationDate = appList.compactMap { app -> (LCAppModel, Date)? in
                guard let installationDate = app.appInfo.installationDate else { return nil }
                return (app, installationDate)
            }
            .sorted { $0.1 > $1.1 } // Sort by date, newest first
            .map { $0.0 } // Extract just the app models

            let appsWithoutInstallationDate = appList.filter { app in
                return app.appInfo.installationDate == nil
            }
            
            return appsWithinstallationDate + appsWithoutInstallationDate
        case .custom:
            return sortByCustomOrder(appList, customSortOrder: customSortOrder)
        }
    }
    
    private func sortByCustomOrder(_ appList: [LCAppModel], customSortOrder: [String]) -> [LCAppModel] {
        if customSortOrder.isEmpty {
            return appList.sorted { $0.appInfo.displayName().localizedStandardCompare($1.appInfo.displayName()) == .orderedAscending }
        }
        
        var sortedApps: [LCAppModel] = []
        var remainingApps = appList
        
        for uniqueId in customSortOrder {
            if let index = remainingApps.firstIndex(where: { matches(uniqueId: uniqueId, app: $0) }) {
                sortedApps.append(remainingApps.remove(at: index))
            }
        }
        
        remainingApps.sort { $0.appInfo.displayName().localizedStandardCompare($1.appInfo.displayName()) == .orderedAscending }
        sortedApps.append(contentsOf: remainingApps)
        
        return sortedApps
    }
    
}

extension LCAppSortManager {
    func layoutSlots(_ filteredApps: [LCAppModel]) -> [LCAppModel?] {
        var visibleById: [String: LCAppModel] = [:]
        for app in filteredApps {
            if let id = getUniqueIdentifier(for: app) {
                visibleById[id] = app
            }
        }
        var slots: [LCAppModel?] = []
        var placedIds = Set<String>()
        for entry in customSortOrder {
            if entry.isEmpty {
                slots.append(nil)
            } else if let app = visibleById[entry], !placedIds.contains(entry) {
                placedIds.insert(entry)
                slots.append(app)
            }
            // Entries for hidden or uninstalled apps take no slot.
        }
        // Apps missing from the saved layout (new installs) land in the
        // first empty slot, or at the end when there is none. This is
        // computed on every render, so it is stable, and entering edit
        // mode materializes it into the saved layout.
        var unplaced = filteredApps.filter { app in
            guard let id = getUniqueIdentifier(for: app) else {
                return true
            }
            return !placedIds.contains(id)
        }
        for index in slots.indices where slots[index] == nil && !unplaced.isEmpty {
            slots[index] = unplaced.removeFirst()
        }
        slots.append(contentsOf: unplaced.map { Optional($0) })
        while let last = slots.last, last == nil {
            slots.removeLast()
        }
        return slots
    }

    // Replace only occupied cells. Hidden apps have their own compact section.
    func saveOrder(_ visible: [LCAppModel], hidden: [LCAppModel]) {
        let model = DataManager.shared.model
        let slots = layoutSlots(model.apps)
        var apps = visible.makeIterator()
        let ids = slots.map { slot -> String in
            guard slot != nil, let app = apps.next() else { return "" }
            return getUniqueIdentifier(for: app) ?? ""
        }
        let hiddenIDs = (model.isHiddenAppUnlocked ? hidden : []).compactMap { getUniqueIdentifier(for: $0) }
        let retained = Set(ids + hiddenIDs)
        customSortOrder = ids + hiddenIDs + customSortOrder.filter { !$0.isEmpty && !retained.contains($0) }
        if appSortType != .custom { appSortType = .custom }
    }

    func moveActions(for app: LCAppModel) -> [UIAction] {
        let model = DataManager.shared.model
        let isHidden = model.hiddenApps.contains(app)
        guard !isHidden || model.isHiddenAppUnlocked else { return [] }
        let group = isHidden ? sortedHiddenApps : visibleOrder
        guard let index = group.firstIndex(of: app) else { return [] }
        var actions: [UIAction] = []
        for top in [true, false] where index != (top ? 0 : group.count - 1) {
            let title = top ? "lc.appList.sort.top".loc : "lc.appList.sort.bottom".loc
            actions.append(UIAction(title: title, image: UIImage(systemName: top ? "arrow.up.to.line" : "arrow.down.to.line")) { _ in
                guard !isHidden || model.isHiddenAppUnlocked else { return }
                var list = isHidden ? self.sortedHiddenApps : self.visibleOrder
                guard let source = list.firstIndex(of: app) else { return }
                list.remove(at: source)
                list.insert(app, at: top ? 0 : list.count)
                self.saveOrder(isHidden ? self.visibleOrder : list, hidden: isHidden ? list : self.sortedHiddenApps)
            })
        }
        return actions
    }

    private var visibleOrder: [LCAppModel] {
        appSortType == .custom ? layoutSlots(sortedApps).compactMap { $0 } : sortedApps
    }
}
