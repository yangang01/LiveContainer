//
//  MultitaskDockView.swift
//  LiveContainer
//
//  Created by boa-z on 2025/6/28.
//

import Foundation
import SwiftUI
import UIKit
import Combine
import OSLog

// MARK: - App Info Provider
class AppInfoProvider {
    
    static let shared = AppInfoProvider()
    
    private var infoCacheByUUID = [String: LCAppInfo]()
    private var infoCacheByName = [String: LCAppInfo]()
    private let cacheQueue = DispatchQueue(label: "com.livecontainer.appinfoprovider.cachequeue", attributes: .concurrent)
    
    private init() {}
    
    public func findAppInfo(appName: String, dataUUID: String) -> LCAppInfo? {
        if let appInfo = findAppInfoFromSharedModel(appName: appName, dataUUID: dataUUID) {
            return appInfo
        }
        if let appInfo = findAppInfo(byUUID: dataUUID) {
            return appInfo
        }
        return findAppInfo(byName: appName)
    }
    
    public func findAppInfo(byUUID dataUUID: String) -> LCAppInfo? {
        if let cachedInfo = cacheQueue.sync(execute: { infoCacheByUUID[dataUUID] }) {
            return cachedInfo
        }
        
        guard let appGroupPath = LCSharedUtils.appGroupPath()?.path else { return nil }
        
        let searchPaths = [
            "\(appGroupPath)/LiveContainer/Data/Application/\(dataUUID)/LCAppInfo.plist",
            "\(appGroupPath)/Containers/\(dataUUID)/LCAppInfo.plist",
            "\(FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path ?? "")/Data/Application/\(dataUUID)/LCAppInfo.plist"
        ]
        
        for path in searchPaths {
            if FileManager.default.fileExists(atPath: path),
               let appInfoDict = NSDictionary(contentsOfFile: path),
               let bundlePath = appInfoDict["bundlePath"] as? String,
               let appInfo = LCAppInfo(bundlePath: bundlePath) {
                
                cacheQueue.async(flags: .barrier) { self.infoCacheByUUID[dataUUID] = appInfo }
                return appInfo
            }
        }
        return nil
    }

    public func findAppInfo(byName appName: String) -> LCAppInfo? {
        if let cachedInfo = cacheQueue.sync(execute: { infoCacheByName[appName] }) {
            return cachedInfo
        }

        var searchPaths: [String] = []
        if let appGroupPath = LCSharedUtils.appGroupPath()?.path {
            searchPaths.append("\(appGroupPath)/LiveContainer/Applications")
        }
        if let docPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.path {
            searchPaths.append("\(docPath)/Applications")
        }

        for appsPath in searchPaths {
            guard let appDirs = try? FileManager.default.contentsOfDirectory(atPath: appsPath) else { continue }
            
            for appDir in appDirs where appDir.hasSuffix(".app") {
                if let appInfo = LCAppInfo(bundlePath: "\(appsPath)/\(appDir)"), appInfo.displayName() == appName {
                    cacheQueue.async(flags: .barrier) { self.infoCacheByName[appName] = appInfo }
                    return appInfo
                }
            }
        }
        return nil
    }

    private func findAppInfoFromSharedModel(appName: String, dataUUID: String) -> LCAppInfo? {
        let allApps = DataManager.shared.model.apps + DataManager.shared.model.hiddenApps
        
        for appModel in allApps {
            if appModel.appInfo.containers.contains(where: { $0.folderName == dataUUID }) {
                return appModel.appInfo
            }
        }
        
        for appModel in allApps {
            if appModel.appInfo.displayName() == appName {
                return appModel.appInfo
            }
        }
        return nil
    }
    
    public func clearCache() {
        cacheQueue.async(flags: .barrier) {
            self.infoCacheByUUID.removeAll()
            self.infoCacheByName.removeAll()
        }
    }
}

// MARK: - App Model for Dock
@objc class DockAppModel: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    @objc let appName: String
    @objc let appUUID: String
    let appInfo: LCAppInfo?
    let view: UIView?
    
    @objc init(appName: String, appUUID: String, appInfo: LCAppInfo? = nil, view: UIView?) {
        self.appName = appName
        self.appUUID = appUUID
        self.appInfo = appInfo
        self.view = view
        super.init()
    }
}

// MARK: - MultitaskDockView Manager
@available(iOS 16.0, *)
@objc public class MultitaskDockManager: NSObject, ObservableObject {
    @objc public static let shared = MultitaskDockManager()
    
    @Published private(set) var activeAppUUID: String?
    private var previousAppUUID: String?
    @Published private(set) var pendingClose = Set<UUID>()
    @Published private(set) var slowClose = Set<UUID>()
    @Published var apps: [DockAppModel] = []
    @Published var isVisible: Bool = false
    @Published @objc var isCollapsed: Bool = false
    @Published var isDockHidden: Bool = false
    @Published var isAutoHideImminent: Bool = false

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "LiveContainer", category: "MultitaskDock")

    private func logState(_ event: String) {
        let host = keyWindow
        let attached = host != nil && hostingController?.viewIfLoaded?.window === host
        logger.info("\(event, privacy: .public) tasks=\(self.apps.count) host=\(host != nil) attached=\(attached) tucked=\(self.isDockHidden)")
    }

    @Published var appListUsesDarkIcons: Bool?

    var canRevealDock: Bool {
        guard !apps.isEmpty, isDockEnabled() else { return false }
        guard !isDockHidden, isVisible, let dock = hostingController?.viewIfLoaded,
              let window = keyWindow, dock.superview === window,
              !dock.isHidden, dock.alpha > 0.01, dock.frame.intersects(window.bounds) else { return true }
        return false
    }

    func revealDockFromMenu() {
        guard canRevealDock else { return }
        showDock(animated: false, revealSource: "menu")
    }

    @Published var settingsChanged: Bool = false

    @objc public var windowHostingView = VirtualWindowsHostView()
    internal var hostingController: UIHostingController<AnyView>?

    public struct Constants {
        // MARK: - Layout & Sizing
        static let defaultDockWidth: CGFloat = 90.0
        static let minAdaptiveDockWidth: CGFloat = 50.0
        static let minAdaptiveIconSize: CGFloat = 36.0
        static let maxIconSize: CGFloat = 100.0
        static let minCollapsedHeight: CGFloat = 60.0
        static let minCollapsedButtonSize: CGFloat = 44.0
        static let maxCollapsedButtonSize: CGFloat = 80.0

        // MARK: - Margins & Padding
        static let adaptiveWidthVerticalMargin: CGFloat = 20.0
        static let dockVerticalMargin: CGFloat = 30.0
        static let dockContentSpacing: CGFloat = 8.0
        static let dockVerticalPadding: CGFloat = 30.0
        // Extra padding is derived from dockVerticalPadding to match the SwiftUI layout exactly
        
        // MARK: - Ratios & Factors
        static let iconToWidthRatio: CGFloat = 0.75
        static let collapsedButtonToWidthRatio: CGFloat = 0.7
        static let maxHeightRatioOfAvailableArea: CGFloat = 0.85
        
        // MARK: - Animation & Interaction
        static let edgeSwipeThreshold: CGFloat = 30.0
        
        static let standardAnimationDuration: TimeInterval = 0.3
        static let longAnimationDuration: TimeInterval = 0.4
        static let shortAnimationDuration1: TimeInterval = 0.15
        static let shortAnimationDuration2: TimeInterval = 0.1
        
        static let standardSpringDamping: CGFloat = 0.8
        static let showHideSpringDamping: CGFloat = 0.7
        static let standardSpringVelocity: CGFloat = 0.3
        static let showHideSpringVelocity: CGFloat = 0.5
        
        static let initialScale: CGFloat = 0.8
        static let bringToFrontScale: CGFloat = 1.02
    }
    
    // Original dock width from user settings (without auto-adjustment)
    private var originalDockWidth: CGFloat {
        let storedValue = LCUtils.appGroupUserDefault.double(forKey: "LCDockWidth")
        return storedValue > 0 ? CGFloat(storedValue) : Constants.defaultDockWidth
    }
    
    public var dockWidth: CGFloat {
        guard !apps.isEmpty else { return originalDockWidth }

        let totalVerticalMargin = Constants.adaptiveWidthVerticalMargin * 2
        let availableHeight = self.safeAreaHeight - totalVerticalMargin

        let maxSafeHeight = availableHeight * Constants.maxHeightRatioOfAvailableArea

        let userWidth = originalDockWidth
        let iconSize = calculateIconSize(for: userWidth)
        let requiredHeight = expandedDockHeight(for: userWidth, iconSize: iconSize)

        if requiredHeight > maxSafeHeight && !apps.isEmpty {
            let buttonSize = calculateButtonSize(for: userWidth)
            let baseHeight = expandedDockBaseHeight(for: userWidth, buttonSize: buttonSize)
            let availableForIcons = maxSafeHeight - baseHeight
            let maxAllowedIconSize = availableForIcons / CGFloat(apps.count)

            let targetIconSize = max(Constants.minAdaptiveIconSize, maxAllowedIconSize)

            let targetWidth = targetIconSize / Constants.iconToWidthRatio

            return max(Constants.minAdaptiveDockWidth, targetWidth)
        }

        return userWidth
    }

    // Calculate icon size based on dock width
    private func calculateIconSize(for width: CGFloat) -> CGFloat {
        let iconSize = width * Constants.iconToWidthRatio
        return max(Constants.minAdaptiveIconSize, min(Constants.maxIconSize, iconSize))
    }

    private func calculateButtonSize(for width: CGFloat) -> CGFloat {
        let targetSize = width * Constants.collapsedButtonToWidthRatio
        return max(Constants.minCollapsedButtonSize, min(Constants.maxCollapsedButtonSize, targetSize))
    }

    private func expandedDockBaseHeight(for width: CGFloat, buttonSize: CGFloat) -> CGFloat {
        let spacingCount = max(self.apps.count + 1, 0)
        let totalSpacingHeight = CGFloat(spacingCount) * Constants.dockContentSpacing
        return Constants.dockVerticalPadding + buttonSize * 2 + totalSpacingHeight
    }

    private func expandedDockHeight(for width: CGFloat, iconSize: CGFloat) -> CGFloat {
        let buttonSize = calculateButtonSize(for: width)
        let baseHeight = expandedDockBaseHeight(for: width, buttonSize: buttonSize)
        let iconHeight = CGFloat(self.apps.count) * iconSize
        return baseHeight + iconHeight
    }

    private func collapsedDockHeight(for width: CGFloat) -> CGFloat {
        let buttonSize = calculateButtonSize(for: width)
        return Constants.dockVerticalPadding + buttonSize
    }
    

    // Calculate adaptive icon size
    public var adaptiveIconSize: CGFloat {
        return calculateIconSize(for: dockWidth)
    }

    public var keyWindow: UIWindow? {
        if !apps.isEmpty, let hostWindow = windowHostingView.window {
            return hostWindow
        }
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .filter { $0.windowLevel == .normal && !$0.isHidden && $0.rootViewController != nil }
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    public var safeAreaInsets: UIEdgeInsets {
        if #available(iOS 11.0, *) {
            return keyWindow?.safeAreaInsets ?? .zero
        }
        return .zero
    }

    private var safeAreaHeight: CGFloat {
        (keyWindow?.bounds.height ?? 0) - safeAreaInsets.top - safeAreaInsets.bottom
    }
    
    override init() {
        super.init()
        setupDockView()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(userDefaultsDidChange),
            name: UserDefaults.didChangeNotification,
            object: LCUtils.appGroupUserDefault
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(deviceOrientationDidChange),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(endSession),
                                               name: .endMultitaskSession, object: nil)
        for notification in [UIApplication.didBecomeActiveNotification,
                             UIScene.didActivateNotification, UIWindow.didBecomeVisibleNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(restoreDockAfterActivation(_:)), name: notification, object: nil
            )
        }
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.removeObserver(self, name: UIDevice.orientationDidChangeNotification, object: nil)
    }

    @objc public func prepareVirtualWindowHost() -> UIViewController? {
        guard let root = keyWindow?.rootViewController else { return nil }
        let host = root.view.subviews.first(where: { $0 !== windowHostingView }) ?? root.view!
        if windowHostingView.superview !== host {
            windowHostingView.frame = host.bounds
            host.addSubview(windowHostingView)
        }
        return root
    }

    @objc public func taskPresentationChanged() {
        // The window hook can notify while UIKit is still applying visibility.
        DispatchQueue.main.async { self.syncActiveApp() }
    }

    private func syncActiveApp() {
        let foreground = windowHostingView.isHidden || windowHostingView.window == nil ? nil :
            windowHostingView.subviews.reversed().lazy.compactMap { view -> String? in
                guard !view.isHidden, view.alpha > 0.01,
                      let controller = view._viewDelegate() as? DecoratedAppSceneViewController,
                      controller.appSceneVC?.isAppRunning == true else { return nil }
                return self.apps.first { $0.view === view }?.appUUID
            }.first
        if activeAppUUID != foreground {
            if let current = activeAppUUID, let next = foreground, current != next {
                previousAppUUID = current
            }
            activeAppUUID = foreground
        }
        updateGuestDockReveal()
    }

    @objc private func restoreDockAfterActivation(_ notification: Notification) {
        if let scene = notification.object as? UIWindowScene, scene !== keyWindow?.windowScene { return }
        if let window = notification.object as? UIWindow, window !== keyWindow { return }
        if !apps.isEmpty { logState("Restoring Dock after activation") }
        showDock(animated: false)
    }

    private var keyboardOverlapHeight: CGFloat = 0
    private var didAutoTuckForLandscape: Bool = false

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let window = keyWindow,
              let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let localFrame = window.convert(endFrame, from: nil)
        let overlap = max(0, window.bounds.maxY - localFrame.minY)
        guard abs(overlap - keyboardOverlapHeight) > 1 else { return }
        keyboardOverlapHeight = overlap
        DispatchQueue.main.async {
            if self.isVisible {
                self.updateDockFrame(animated: true)
            }
        }
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        guard keyboardOverlapHeight > 0 else { return }
        keyboardOverlapHeight = 0
        DispatchQueue.main.async {
            if self.isVisible {
                self.updateDockFrame(animated: true)
            }
        }
    }

    @objc private func deviceOrientationDidChange() {
        DispatchQueue.main.async {
            guard self.isVisible else { return }
            let autoTuck = LCUtils.appGroupUserDefault.bool(forKey: "LCAutoTuckInLandscape")
            let isLandscape = self.keyWindow?.windowScene?.interfaceOrientation.isLandscape
                ?? UIDevice.current.orientation.isLandscape
            if autoTuck && !self.apps.isEmpty && self.activeAppUUID != nil && !self.windowHostingView.isHidden {
                if isLandscape && !self.isDockHidden {
                    self.didAutoTuckForLandscape = true
                    self.hideDockToSide()
                    return
                } else if !isLandscape && self.didAutoTuckForLandscape {
                    self.didAutoTuckForLandscape = false
                    self.showDockFromHidden()
                    return
                }
            } else if !isLandscape {
                self.didAutoTuckForLandscape = false
            }
            self.updateDockFrame()
        }
    }
    
    @objc private func userDefaultsDidChange() {
        DispatchQueue.main.async {
            self.settingsChanged.toggle()
            if self.isVisible {
                self.updateDockFrame()
            }
        }
    }
    
    private func setupDockView() {
        DispatchQueue.main.async {
            let dockView = AnyView(MultitaskDockSwiftView()
                .environmentObject(self))

            self.hostingController = UIHostingController(rootView: dockView)
            self.hostingController?.view.autoresizingMask = [.flexibleTopMargin, .flexibleLeftMargin, .flexibleRightMargin, .flexibleBottomMargin]
            self.hostingController?.view.backgroundColor = .clear
            if !self.apps.isEmpty { self.showDock(animated: false) }
        }
    }

    private func updateDockFrame(animated: Bool = true) {
        guard let hostingController = hostingController, let keyWindow else { return }

        let screenBounds = keyWindow.bounds
        let currentDockWidth = self.dockWidth

        let dockHeight = calculateTargetDockHeight(forWidth: currentDockWidth)

        let currentFrame = hostingController.view.frame
        let isOnRightSide = (currentFrame.midX > screenBounds.width / 2) || (currentFrame.isEmpty)
        let targetX = calculateTargetX(isDockHidden: self.isDockHidden,
                                    isOnRightSide: isOnRightSide,
                                    dockWidth: currentDockWidth,
                                    screenWidth: screenBounds.width)

        let targetY = calculateTargetY(for: currentFrame,
                                    dockHeight: dockHeight,
                                    screenHeight: screenBounds.height)

        let newFrame = CGRect(x: targetX, y: targetY, width: currentDockWidth, height: dockHeight)

        applyNewFrame(newFrame, for: hostingController, animated: animated)
        updateGuestDockReveal(dockFrame: newFrame)
    }

    // MARK: - Frame Calculation Helpers

    var maxExpandedDockHeight: CGFloat {
        let totalVerticalMargin = Constants.adaptiveWidthVerticalMargin * 2
        let availableHeight = self.safeAreaHeight - totalVerticalMargin
        return max(Constants.minCollapsedHeight, availableHeight * Constants.maxHeightRatioOfAvailableArea)
    }

    var shouldScrollIcons: Bool {
        guard !apps.isEmpty, safeAreaHeight > 0 else { return false }
        let width = dockWidth
        let iconSize = calculateIconSize(for: width)
        return expandedDockHeight(for: width, iconSize: iconSize) > maxExpandedDockHeight
    }

    var maxIconsScrollHeight: CGFloat {
        let width = dockWidth
        let buttonSize = calculateButtonSize(for: width)
        let chromeHeight = Constants.dockVerticalPadding + buttonSize * 2 + Constants.dockContentSpacing * 2
        return max(adaptiveIconSize, maxExpandedDockHeight - chromeHeight)
    }

    private func calculateTargetDockHeight(forWidth width: CGFloat) -> CGFloat {
        if isCollapsed {
            let collapsedHeight = collapsedDockHeight(for: width)
            return max(Constants.minCollapsedHeight, collapsedHeight)
        } else {
            let currentIconSize = calculateIconSize(for: width)
            let desired = expandedDockHeight(for: width, iconSize: currentIconSize)
            if safeAreaHeight > 0 {
                return min(desired, maxExpandedDockHeight)
            }
            return desired
        }
    }

    private var dockHiddenOffset: CGFloat {
        dockWidth * 2 / 3
    }

    func calculateTargetX(isDockHidden: Bool, isOnRightSide: Bool, dockWidth: CGFloat, screenWidth: CGFloat) -> CGFloat {

        let safeInsets = self.safeAreaInsets
        var ans : CGFloat
        if isOnRightSide {
            ans = screenWidth - dockWidth
            if self.hostingController?.view.window?.windowScene?.interfaceOrientation == UIInterfaceOrientation.landscapeLeft {
                ans -= safeInsets.right
            }

            if isDockHidden {
                ans += dockHiddenOffset
            }
        } else {
            ans = 0
            if self.hostingController?.view.window?.windowScene?.interfaceOrientation == UIInterfaceOrientation.landscapeRight {
                ans += safeInsets.left
            }
            if isDockHidden {
                ans -= dockHiddenOffset
            }
        }
        
        return ans;

    }

    private func calculateTargetY(for currentFrame: CGRect, dockHeight: CGFloat, screenHeight: CGFloat) -> CGFloat {
        let bottomInset = max(self.safeAreaInsets.bottom, keyboardOverlapHeight)
        let safeAreaMinY = self.safeAreaInsets.top + Constants.dockVerticalMargin
        let safeAreaMaxY = max(safeAreaMinY, screenHeight - bottomInset - dockHeight - Constants.dockVerticalMargin)

        if currentFrame.height > 0 {
            let desiredY = currentFrame.midY - dockHeight / 2
            return max(safeAreaMinY, min(safeAreaMaxY, desiredY))
        } else {
            let safeAreaCenterY = safeAreaMinY + (safeAreaMaxY - safeAreaMinY) / 2
            return max(safeAreaMinY, min(safeAreaMaxY, safeAreaCenterY - dockHeight / 2))
        }
    }

    private func applyNewFrame(_ newFrame: CGRect, for hostingController: UIHostingController<AnyView>, animated: Bool) {
        if animated {
            UIView.animate(
                withDuration: Constants.standardAnimationDuration,
                delay: 0,
                usingSpringWithDamping: Constants.standardSpringDamping,
                initialSpringVelocity: Constants.standardSpringVelocity,
                options: .curveEaseOut
            ) {
                hostingController.view.frame = newFrame
            }
        } else {
            hostingController.view.frame = newFrame
        }
    }
    
    @objc public func addRunningApp(_ appName: String, appUUID: String, view: UIView?) {
        let appInfo = AppInfoProvider.shared.findAppInfo(appName: appName, dataUUID: appUUID)
        addRunningAppWithInfo(appInfo, appUUID: appUUID, view: view)
    }
    
    @objc public func removeRunningApp(_ appUUID: String) {
        DispatchQueue.main.async {
            for task in self.apps where task.appUUID == appUUID {
                self.pendingClose.remove(task.id)
                self.slowClose.remove(task.id)
            }
            self.apps.removeAll { $0.appUUID == appUUID }
            self.syncActiveApp()

            if self.apps.isEmpty {
                self.returnToContainer()
                self.hideDock()
            } else if self.isVisible {
                self.updateDockFrame()
            }
        }
    }

    @objc public func showDock() {
        showDock(animated: true)
    }

    private func showDock(animated: Bool, revealSource: String? = nil) {
        DispatchQueue.main.async {
            let revealing = revealSource != nil
            if let revealSource {
                self.logState("Reveal requested via " + revealSource)
                if revealSource != "menu", !self.isDockHidden { return }
            }
            guard self.isDockEnabled(), !self.apps.isEmpty,
                  let hostingController = self.hostingController,
                  let keyWindow = self.keyWindow, !keyWindow.isHidden,
                  let scene = keyWindow.windowScene,
                  scene.activationState == .foregroundActive || scene.activationState == .foregroundInactive else {
                if revealing || !self.apps.isEmpty { self.logState("Dock presentation unavailable") }
                return
            }

            if revealing {
                self.setDockHidden(false)
                if revealSource != "edge swipe" { self.isCollapsed = false }
            }
            self.syncActiveApp()
            let dockView = hostingController.view!
            let wasVisible = self.isVisible && dockView.superview === keyWindow
                && !dockView.isHidden && dockView.alpha > 0.01
            if animated && wasVisible {
                self.updateDockFrame()
                self.setupEdgeGestureRecognizers()
                return
            }
            self.isVisible = true
            dockView.layer.removeAllAnimations()
            dockView.transform = .identity
            dockView.isHidden = false

            if dockView.superview !== keyWindow {
                dockView.removeFromSuperview()
                keyWindow.addSubview(dockView)
            }

            keyWindow.bringSubviewToFront(dockView)
            self.updateDockFrame(animated: false)
            self.setupEdgeGestureRecognizers()

            guard animated else {
                hostingController.view.alpha = 1
                hostingController.view.transform = .identity
                if revealing {
                    if dockView.window === keyWindow && dockView.frame.intersects(keyWindow.bounds) {
                        self.logState("Dock expanded")
                        self.playHaptic()
                    } else {
                        self.logState("Dock outside host")
                    }
                }
                return
            }

            hostingController.view.alpha = 0
            let initialScale = Constants.initialScale
            hostingController.view.transform = CGAffineTransform(scaleX: initialScale, y: initialScale)

            UIView.animate(
                withDuration: Constants.standardAnimationDuration,
                delay: 0,
                usingSpringWithDamping: Constants.showHideSpringDamping,
                initialSpringVelocity: Constants.showHideSpringVelocity,
                options: .curveEaseOut
            ) {
                hostingController.view.alpha = 1
                hostingController.view.transform = .identity
            }
        }
    }

    @objc public func hideDock() {
        guard isVisible, let hostingController = hostingController else { return }

        DispatchQueue.main.async {
            guard self.isVisible, self.apps.isEmpty else { return }
            UIView.animate(
                withDuration: Constants.standardAnimationDuration,
                delay: 0,
                usingSpringWithDamping: Constants.showHideSpringDamping,
                initialSpringVelocity: Constants.showHideSpringVelocity,
                options: .curveEaseOut
            ) {
                hostingController.view.alpha = 0
                let finalScale = Constants.initialScale
                hostingController.view.transform = CGAffineTransform(scaleX: finalScale, y: finalScale)
            } completion: { finished in
                guard finished else { return }
                self.isVisible = false
                self.updateGuestDockReveal()
                hostingController.view.transform = .identity
                self.showDock()
            }
        }
    }

    private func runningView(for app: DockAppModel) -> UIView? {
        guard apps.contains(where: { $0 === app }),
              let view = app.view, view.superview === windowHostingView,
              let controller = view._viewDelegate() as? DecoratedAppSceneViewController,
              controller.appSceneVC?.isAppRunning == true else { return nil }
        return view
    }

    func closeOtherApps(_ candidates: [DockAppModel], keeping app: DockAppModel) {
        guard let view = runningView(for: app) else { return }
        showAppView(view)
        guard activeAppUUID == app.appUUID else { return }
        for candidate in candidates where candidate !== app {
            closeApp(candidate)
        }
    }

    func closeAllTasks(_ tasks: [DockAppModel]) {
        guard tasks.contains(where: { task in apps.contains { $0 === task } }) else { return }
        DataManager.shared.model.selectedTab = .apps
        returnToContainer()
        for app in tasks {
            closeApp(app)
        }
    }

    func closeApp(_ app: DockAppModel) {
        guard apps.contains(where: { $0 === app }),
              let controller = app.view?._viewDelegate() as? DecoratedAppSceneViewController,
              pendingClose.insert(app.id).inserted else { return }
        let id = app.id
        controller.closeWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if self.pendingClose.contains(id) { self.slowClose.insert(id) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak controller] in
            guard self.pendingClose.contains(id) else { return }
            controller?.reconcilePendingClose()
            self.slowClose.remove(id)
            self.pendingClose.remove(id)
        }
    }

    @objc private func endSession() {
        cancelScheduledAutoHide()
        returnToContainer()
        isVisible = false
        updateGuestDockReveal()
        hostingController?.view.isHidden = true
        setupEdgeGestureRecognizers()
        for app in apps {
            closeApp(app)
        }
    }

    @objc func returnToAppList() {
        DataManager.shared.model.selectedTab = .apps
        returnToContainer()
    }

    func returnToContainer() {
        windowHostingView.isHidden = true
        syncActiveApp()
    }

    @objc public func animateFrame(to finalFrame: CGRect) {
        guard let hostingController = self.hostingController else { return }
        
        UIView.animate(
            withDuration: Constants.standardAnimationDuration,
            delay: 0,
            usingSpringWithDamping: Constants.standardSpringDamping,
            initialSpringVelocity: Constants.standardSpringVelocity,
            options: .curveEaseOut
        ) {
            hostingController.view.frame = finalFrame
        }
    }

    @objc public func updateFrameAfterAnimation(finalOffset: CGSize) {
        guard let hostingController = self.hostingController else { return }

        let newFrame = hostingController.view.frame.offsetBy(dx: finalOffset.width, dy: finalOffset.height)

        hostingController.view.frame = newFrame
    }

    func playHaptic(strong: Bool = false) {
        let level = LCUtils.appGroupUserDefault.string(forKey: "LCDockHapticLevel") ?? "light"
        guard level != "off" else { return }
        let style: UIImpactFeedbackGenerator.FeedbackStyle = (level == "medium" && strong) ? .medium : .light
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    func handleSwipeToHideOrShowGesture(for originalFrame: CGRect, translation: CGSize) -> Bool {
        guard let screenWidth = keyWindow?.bounds.width else { return false }
        let isOnRightSide = originalFrame.origin.x > screenWidth / 2
        let isSwipingAway = (isOnRightSide && translation.width > 0) || (!isOnRightSide && translation.width < 0)

        if isSwipingAway {
            guard !self.isDockHidden else { return false }
            hideDockToSide(revealCenterY: originalFrame.midY + translation.height)
            playHaptic(strong: true)
            return true
        } else {
            guard self.isDockHidden else { return false }
            self.showDockFromHidden()
            playHaptic()
            return true
        }
    }

    // Check if gesture is for cross-screen movement (left to right or vice versa)
    func isPositionChangeGesture(for originalFrame: CGRect, translation: CGSize) -> Bool {
        let horizontalDistance = abs(translation.width)
        let verticalDistance = abs(translation.height)

        guard !self.isDockHidden, horizontalDistance > verticalDistance,
              let screenWidth = keyWindow?.bounds.width else {
            return false
        }

        let isOnRightSide = originalFrame.origin.x > screenWidth / 2

        let isMovingToOtherSide = (isOnRightSide && translation.width < 0) || (!isOnRightSide && translation.width > 0)
        guard isMovingToOtherSide else { return false }

        let draggedX = originalFrame.origin.x + translation.width
        let screenCenter = screenWidth / 2

        if isOnRightSide {
            return draggedX < screenCenter
        } else {
            return (draggedX + originalFrame.width) > screenCenter
        }
    }

    private var autoHideWorkItem: DispatchWorkItem?
    private var autoHideHintWorkItem: DispatchWorkItem?

    func cancelScheduledAutoHide() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
        autoHideHintWorkItem?.cancel()
        autoHideHintWorkItem = nil
        if isAutoHideImminent {
            isAutoHideImminent = false
        }
    }

    func scheduleAutoHideAfterSwitchIfNeeded() {
        cancelScheduledAutoHide()
        let defaults = LCUtils.appGroupUserDefault
        guard defaults.bool(forKey: "LCAutoHideDockAfterSwitch") else { return }
        let mode = defaults.string(forKey: "LCAutoHideDockMode") ?? "tuck"
        let delay = max(0, defaults.double(forKey: "LCAutoHideDockDelay"))

        if delay >= 2.0 {
            let hintItem = DispatchWorkItem { [weak self] in
                guard let self, !self.apps.isEmpty, self.activeAppUUID != nil,
                      !self.windowHostingView.isHidden, !self.isDockHidden else { return }
                if mode == "collapse" && self.isCollapsed { return }
                self.isAutoHideImminent = true
            }
            autoHideHintWorkItem = hintItem
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.1, delay - 1.2), execute: hintItem)
        }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, !self.apps.isEmpty, self.activeAppUUID != nil, !self.windowHostingView.isHidden else { return }
            self.isAutoHideImminent = false
            if mode == "collapse" {
                if !self.isCollapsed {
                    self.isCollapsed = true
                    self.updateDockFrame()
                }
            } else {
                if !self.isDockHidden {
                    self.hideDockToSide()
                }
            }
        }
        autoHideWorkItem = workItem
        if delay <= 0.05 {
            DispatchQueue.main.async(execute: workItem)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }
    }

    @discardableResult
    func switchToPreviousApp() -> Bool {
        if let prev = previousAppUUID, prev != activeAppUUID,
           apps.contains(where: { $0.appUUID == prev }) {
            return bringMultitaskViewToFront(uuid: prev)
        }
        if let fallback = apps.first(where: { $0.appUUID != activeAppUUID }) {
            return bringMultitaskViewToFront(uuid: fallback.appUUID)
        }
        return false
    }

    @discardableResult
    func bringMultitaskViewToFront(uuid: String) -> Bool {
        guard let app = apps.first(where: { $0.appUUID == uuid }), let view = runningView(for: app) else {
            syncActiveApp()
            return false
        }

        passURLSchemeToView(view)
        showAppView(view)
        let didActivate = activeAppUUID == uuid
        if didActivate {
            let sortOrder = LCUtils.appGroupUserDefault.string(forKey: "LCDockSortOrder") ?? "launch"
            if sortOrder == "mru", let idx = apps.firstIndex(where: { $0.appUUID == uuid }), idx != 0 {
                let item = apps.remove(at: idx)
                apps.insert(item, at: 0)
            }
            scheduleAutoHideAfterSwitchIfNeeded()
        }
        return didActivate
    }

    private func showAppView(_ view: UIView) {
        windowHostingView.bringSubviewToFront(view)
        windowHostingView.isHidden = false
        syncActiveApp()
    }

    private func passURLSchemeToView(_ view: UIView) {
        if let launchUrl = UserDefaults.standard.string(forKey: "launchAppUrlScheme") {
            UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
            if let decoratedVC = view._viewDelegate() as? DecoratedAppSceneViewController {
                decoratedVC.appSceneVC.openURLScheme(launchUrl)
            }
        }
    }

    @objc public func addRunningAppWithInfo(_ appInfo: LCAppInfo?, appUUID: String, view: UIView?) {
        let appName = appInfo?.displayName() ?? "Unknown App"
        let appModel = DockAppModel(appName: appName, appUUID: appUUID, appInfo: appInfo, view: view)
        
        DispatchQueue.main.async {
            guard self.isDockEnabled(), view != nil,
                  !self.apps.contains(where: { $0.appUUID == appUUID }) else { return }
            self.apps.append(appModel)
            self.syncActiveApp()
            self.showDock()
            if self.activeAppUUID != nil {
                self.scheduleAutoHideAfterSwitchIfNeeded()
            }
        }
    }

    @objc public func toggleDockCollapse() {
        DispatchQueue.main.async {
            self.isCollapsed.toggle()
            self.updateDockFrame()
        }
    }

    // Toggle dock hide/show state
    private func setDockHidden(_ hidden: Bool) {
        isDockHidden = hidden
        if !hidden { guestDockRevealCenterY = nil }
    }

    // Toggle dock hide/show state
    @objc public func toggleDockVisibility() {
        DispatchQueue.main.async {
            self.setDockHidden(!self.isDockHidden)
            self.updateDockFrame()
            self.setupEdgeGestureRecognizers()
        }
    }
    
    @objc public func showDockFromHidden() {
        DispatchQueue.main.async {
            self.cancelScheduledAutoHide()
            self.setDockHidden(false)
            self.updateDockFrame()
            self.setupEdgeGestureRecognizers()
            if self.activeAppUUID != nil && !self.windowHostingView.isHidden {
                self.scheduleAutoHideAfterSwitchIfNeeded()
            }
        }
    }
    
    @objc public func hideDockToSide() {
        hideDockToSide(revealCenterY: nil)
    }

    private func hideDockToSide(revealCenterY: CGFloat?) {
        DispatchQueue.main.async {
            self.cancelScheduledAutoHide()
            self.guestDockRevealCenterY = revealCenterY
            self.setDockHidden(true)
            self.updateDockFrame()
            self.setupEdgeGestureRecognizers()
            let defaults = LCUtils.appGroupUserDefault
            if !defaults.bool(forKey: "LCDockHideHintShown") {
                defaults.set(true, forKey: "LCDockHideHintShown")
                self.guestDockReveal?.pulseIndicator()
            }
        }
    }
    
    private var guestDockReveal: GuestDockRevealWindow?
    private var guestDockRevealCenterY: CGFloat?
    private var leftEdgeGesture: UIScreenEdgePanGestureRecognizer?
    private var rightEdgeGesture: UIScreenEdgePanGestureRecognizer?
    private enum EdgeTabPanMode { case undecided, pull, vertical }
    private var edgeTabPanMode: EdgeTabPanMode = .undecided
    private var edgeTabStartCenterY: CGFloat = 0

    private func updateGuestDockReveal(dockFrame: CGRect? = nil) {
        guard isVisible, isDockHidden, activeAppUUID != nil, !windowHostingView.isHidden,
              let host = windowHostingView.window, let scene = host.windowScene,
              let frame = dockFrame ?? hostingController?.viewIfLoaded?.frame else {
            guestDockReveal?.isHidden = true
            return
        }
        let onRight = frame.midX >= host.bounds.midX
        if guestDockReveal?.windowScene !== scene {
            guestDockReveal?.isHidden = true
            let overlay = GuestDockRevealWindow(windowScene: scene)
            overlay.windowLevel = UIWindow.Level(rawValue: host.windowLevel.rawValue + 1)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleEdgeTabPan(_:)))
            overlay.target.addGestureRecognizer(pan)
            let tap = UITapGestureRecognizer(target: self, action: #selector(revealDockWithEdgeTap(_:)))
            overlay.tapTarget.addGestureRecognizer(tap)
            overlay.target.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: "lc.multitask.expandDock".loc) { [weak self] _ in
                    guard let self else { return false }
                    self.showDockFromHidden()
                    return true
                }
            ]
            guestDockReveal = overlay
        }
        guard let overlay = guestDockReveal else { return }
        let wasHidden = overlay.isHidden
        overlay.frame = scene.coordinateSpace.bounds
        let savedRatio = LCUtils.appGroupUserDefault.double(forKey: "LCGuestDockRevealYRatio")
        let fallbackY: CGFloat
        if let guestDockRevealCenterY {
            fallbackY = host.convert(CGPoint(x: host.bounds.midX, y: guestDockRevealCenterY), to: overlay).y
        } else if savedRatio >= 0.05 && savedRatio <= 0.95 {
            fallbackY = overlay.bounds.height * CGFloat(savedRatio)
        } else {
            fallbackY = host.convert(CGPoint(x: host.bounds.midX, y: frame.midY), to: overlay).y
        }
        let maxBottom = overlay.bounds.height - max(overlay.safeAreaInsets.bottom, keyboardOverlapHeight) - 36
        let minTop = overlay.safeAreaInsets.top + 36
        let centerY = max(minTop, min(max(minTop, maxBottom), fallbackY))
        overlay.placeTarget(centerY: centerY, onRight: onRight)
        overlay.isHidden = false
        if wasHidden {
            overlay.scheduleIdleFade()
        }
    }

    @objc private func revealDockWithEdgeTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .recognized else { return }
        revealDockFromGuestEdge(event: "Guest edge tap reveal")
    }

    @objc private func handleEdgeTabPan(_ gesture: UIPanGestureRecognizer) {
        guard isDockHidden, let overlay = guestDockReveal else { return }
        let translation = gesture.translation(in: overlay)
        switch gesture.state {
        case .began:
            edgeTabPanMode = .undecided
            edgeTabStartCenterY = overlay.currentCenterY
            overlay.setIdle(false)
        case .changed:
            if edgeTabPanMode == .undecided {
                let pulledInward = overlay.isOnRight ? -translation.x : translation.x
                if pulledInward > 12 && abs(translation.x) >= abs(translation.y) {
                    edgeTabPanMode = .pull
                    gesture.isEnabled = false
                    gesture.isEnabled = true
                    revealDockFromGuestEdge(event: "Guest edge tab pull reveal")
                    return
                } else if abs(translation.y) > 8 && abs(translation.y) > abs(translation.x) {
                    edgeTabPanMode = .vertical
                }
            }
            if edgeTabPanMode == .vertical {
                let minY = overlay.safeAreaInsets.top + 36
                let maxY = max(minY, overlay.bounds.height - overlay.safeAreaInsets.bottom - 36)
                let newY = max(minY, min(maxY, edgeTabStartCenterY + translation.y))
                overlay.placeTarget(centerY: newY, onRight: overlay.isOnRight)
                if let host = windowHostingView.window {
                    guestDockRevealCenterY = overlay.convert(CGPoint(x: overlay.bounds.midX, y: newY), to: host).y
                } else {
                    guestDockRevealCenterY = newY
                }
            }
        case .ended, .cancelled, .failed:
            if edgeTabPanMode == .vertical {
                if overlay.bounds.height > 0 {
                    let ratio = max(0.05, min(0.95, Double(overlay.currentCenterY / overlay.bounds.height)))
                    LCUtils.appGroupUserDefault.set(ratio, forKey: "LCGuestDockRevealYRatio")
                }
                playHaptic()
            }
            edgeTabPanMode = .undecided
            overlay.scheduleIdleFade()
        default:
            break
        }
    }

    private func revealDockFromGuestEdge(event: String) {
        guard isDockHidden, isVisible, !windowHostingView.isHidden, activeAppUUID != nil else { return }
        logState(event)
        showDockFromHidden()
        playHaptic()
    }

    // Add edge gesture recognition areas when dock is hidden
    private func setupEdgeGestureRecognizers() {
        if let leftEdgeGesture {
            leftEdgeGesture.view?.removeGestureRecognizer(leftEdgeGesture)
            self.leftEdgeGesture = nil
        }
        if let rightEdgeGesture {
            rightEdgeGesture.view?.removeGestureRecognizer(rightEdgeGesture)
            self.rightEdgeGesture = nil
        }

        guard isDockHidden, let window = self.keyWindow else { return }

        let left = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
        left.edges = .left
        window.addGestureRecognizer(left)
        self.leftEdgeGesture = left

        let right = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
        right.edges = .right
        window.addGestureRecognizer(right)
        self.rightEdgeGesture = right
    }

    @objc private func handleEdgeSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard isDockHidden, gesture.state == .began || gesture.state == .changed else {
            return
        }

        let translation = gesture.translation(in: gesture.view)
        let swipeDistance = abs(translation.x)

        if swipeDistance > Constants.edgeSwipeThreshold {
            showDockFromHidden()
        }
    }

    // MARK: - Multitask Mode Check
    var canReturnUsingDock: Bool {
        isDockEnabled() && isVisible && !apps.isEmpty && hostingController?.viewIfLoaded?.window != nil
    }

    private func isDockEnabled() -> Bool {
        let multitaskMode = MultitaskMode(rawValue: LCUtils.appGroupUserDefault.integer(forKey: "LCMultitaskMode")) ?? .virtualWindow
        return !UIApplication.shared.supportsMultipleScenes || multitaskMode == .virtualWindow
    }
}

@available(iOS 16.0, *)
private final class GuestDockRevealWindow: UIWindow {
    let target = UIView()
    let tapTarget = UIView()
    var isOnRight: Bool = true
    private(set) var currentCenterY: CGFloat = 0
    private let indicator = UIView()
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let chevron = UIImageView()
    private var idleFadeWorkItem: DispatchWorkItem?

    override var canBecomeKey: Bool { false }

    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
        let controller = UIViewController()
        rootViewController = controller
        controller.view.backgroundColor = .clear
        controller.view.addSubview(target)
        target.addSubview(tapTarget)
        target.addSubview(indicator)
        indicator.addSubview(blurView)
        indicator.addSubview(chevron)
        target.isAccessibilityElement = true
        target.accessibilityLabel = "lc.multitask.expandDock".loc
        indicator.isUserInteractionEnabled = false
        indicator.clipsToBounds = true
        indicator.layer.borderColor = UIColor.separator.withAlphaComponent(0.6).cgColor
        indicator.layer.borderWidth = 0.75
        indicator.layer.cornerRadius = 6
        blurView.isUserInteractionEnabled = false
        chevron.tintColor = UIColor.label.withAlphaComponent(0.85)
        chevron.contentMode = .scaleAspectFit
    }

    required init?(coder: NSCoder) { nil }

    func placeTarget(centerY: CGFloat, onRight: Bool) {
        self.isOnRight = onRight
        let hitWidth: CGFloat = 40
        let hitHeight: CGFloat = 68
        let tabWidth: CGFloat = 12
        let tabHeight: CGFloat = 48

        let y = max(0, min(centerY - hitHeight / 2, bounds.height - hitHeight))
        self.currentCenterY = y + hitHeight / 2
        target.frame = CGRect(x: onRight ? bounds.width - hitWidth : 0, y: y, width: hitWidth, height: hitHeight)
        tapTarget.frame = target.bounds

        let tabX = onRight ? hitWidth - tabWidth : 0
        let tabY = (hitHeight - tabHeight) / 2
        indicator.frame = CGRect(x: tabX, y: tabY, width: tabWidth, height: tabHeight)
        indicator.layer.maskedCorners = onRight
            ? [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            : [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        blurView.frame = indicator.bounds

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 8, weight: .bold)
        chevron.image = UIImage(systemName: onRight ? "chevron.left" : "chevron.right", withConfiguration: symbolConfig)
        chevron.frame = indicator.bounds.insetBy(dx: 1, dy: 12)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === target || hit === tapTarget ? hit : nil
    }

    func setIdle(_ idle: Bool) {
        idleFadeWorkItem?.cancel()
        idleFadeWorkItem = nil
        UIView.animate(withDuration: idle ? 0.4 : 0.15) {
            self.indicator.alpha = idle ? 0.38 : 1.0
        }
    }

    func scheduleIdleFade(delay: TimeInterval = 3.0) {
        idleFadeWorkItem?.cancel()
        UIView.animate(withDuration: 0.15) {
            self.indicator.alpha = 1.0
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isHidden else { return }
            UIView.animate(withDuration: 0.4) {
                self.indicator.alpha = 0.38
            }
        }
        idleFadeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func pulseIndicator() {
        idleFadeWorkItem?.cancel()
        indicator.layer.removeAllAnimations()
        indicator.alpha = 1.0
        UIView.animate(withDuration: 0.25, delay: 0, options: [.autoreverse, .repeat, .allowUserInteraction]) {
            self.indicator.transform = CGAffineTransform(scaleX: 1.35, y: 1.1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.indicator.layer.removeAllAnimations()
            UIView.animate(withDuration: 0.2) {
                self.indicator.transform = .identity
            }
            self.scheduleIdleFade()
        }
    }
}

// MARK: - SwiftUI Dock View
private struct DockBackgroundModifier: ViewModifier {
    let isHidden: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
            content.glassEffect(.regular, in: .rect(cornerRadius: 15))
        } else {
            content.background(
                RoundedRectangle(cornerRadius: 15)
                    .fill(Color.black.opacity(isHidden ? 0.3 : 0.7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15)
                            .stroke(Color.white.opacity(isHidden ? 0.1 : 0.3), lineWidth: 1)
                    )
            )
        }
    }
}

@available(iOS 16.0, *)
public struct MultitaskDockSwiftView: View {
    @EnvironmentObject var dockManager: MultitaskDockManager
    @State private var dragOffset = CGSize.zero
    @State private var dragEndWorkItem: DispatchWorkItem?
    @AppStorage("LCHideCollapsedDock", store: LCUtils.appGroupUserDefault) var hideCollapsedDock: Bool = false

    // Calculate dynamic padding based on user settings
    private var dynamicPadding: CGFloat {
        let basePadding: CGFloat = 4
        let extraPadding = (dockManager.dockWidth - MultitaskDockManager.Constants.defaultDockWidth) * 0.2
        return max(basePadding, basePadding + extraPadding)
    }

    public var body: some View {
        GeometryReader { g in
            VStack(spacing: 8) {
                if dockManager.isCollapsed {
                    CollapsedDockView(isHidden: dockManager.isDockHidden)
                        .onTapGesture(count: 2) {
                            guard dockManager.apps.count >= 2 else { return }
                            dockManager.cancelScheduledAutoHide()
                            dockManager.playHaptic(strong: true)
                            let _ = dockManager.switchToPreviousApp()
                        }
                        .onTapGesture {
                            dockManager.cancelScheduledAutoHide()
                            dockManager.playHaptic()
                            dockManager.toggleDockCollapse()
                        }
                } else {
                    VStack(spacing: 8) {
                        CollapseButtonView()
                            .onTapGesture {
                                dockManager.cancelScheduledAutoHide()
                                dockManager.playHaptic()
                                dockManager.toggleDockCollapse()
                            }

                        DockReturnButton()

                        if dockManager.shouldScrollIcons {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(spacing: 8) {
                                    ForEach(dockManager.apps) { app in
                                        AppIconView(app: app)
                                    }
                                }
                            }
                            .frame(maxHeight: dockManager.maxIconsScrollHeight)
                        } else {
                            ForEach(dockManager.apps) { app in
                                AppIconView(app: app)
                            }
                        }
                    }
                }
            }
            .allowsHitTesting(!dockManager.isDockHidden)
            .overlay {
                if dockManager.isDockHidden {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            dockManager.showDockFromHidden()
                            dockManager.playHaptic()
                        }
                }
            }
            .padding(dynamicPadding)
            .modifier(DockBackgroundModifier(isHidden: dockManager.isDockHidden))
            .overlay(alignment: .bottom) {
                if dockManager.isAutoHideImminent && !dockManager.isDockHidden {
                    Capsule()
                        .fill(Color.white.opacity(0.8))
                        .frame(width: max(20, dockManager.adaptiveIconSize * 0.6), height: 2.5)
                        .padding(.bottom, 3)
                        .transition(.opacity)
                }
            }
            .scaleEffect(dockManager.isVisible ? 1.0 : 0.8)
            .opacity(dockManager.isDockHidden ? (hideCollapsedDock && dockManager.isCollapsed ? 0.01 : 0.4) : (dockManager.isAutoHideImminent ? 0.72 : 1.0))
            .animation(.easeInOut(duration: 0.35), value: dockManager.isAutoHideImminent)
            .offset(dragOffset)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }



        .ignoresSafeArea()
        .gesture(
            DragGesture(minimumDistance: 5)
            .onChanged { value in
                dragEndWorkItem?.cancel()
                dragEndWorkItem = nil
                dockManager.cancelScheduledAutoHide()
                self.dragOffset = value.translation
            }
            .onEnded { value in
                dragEndWorkItem?.cancel()
                dragEndWorkItem = nil

                let hcFrame = dockManager.hostingController?.view.frame ?? .zero
                let currentPhysicalFrame = hcFrame.offsetBy(dx: self.dragOffset.width, dy: self.dragOffset.height)

                guard let screenBounds = dockManager.keyWindow?.bounds else {
                    self.dragOffset = .zero
                    return
                }

                if dockManager.isPositionChangeGesture(for: hcFrame, translation: value.translation) {
                    let targetX = dockManager.calculateTargetX(isDockHidden: false, isOnRightSide: currentPhysicalFrame.midX > screenBounds.width / 2, dockWidth: dockManager.dockWidth, screenWidth: screenBounds.width)

                    let safeAreaInsets = dockManager.safeAreaInsets
                    let dockVerticalMargin = MultitaskDockManager.Constants.dockVerticalMargin
                    let minY = safeAreaInsets.top + dockVerticalMargin
                    let maxY = screenBounds.height - safeAreaInsets.bottom - currentPhysicalFrame.height - dockVerticalMargin
                    let targetY = max(minY, min(maxY, currentPhysicalFrame.origin.y))

                    let finalPhysicalPosition = CGPoint(x: targetX, y: targetY)

                    let newOffset = CGSize(
                        width: finalPhysicalPosition.x - hcFrame.origin.x,
                        height: finalPhysicalPosition.y - hcFrame.origin.y
                    )

                    let animationDuration = MultitaskDockManager.Constants.longAnimationDuration

                    withAnimation(.spring(response: animationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping)) {
                        self.dragOffset = newOffset
                    }

                    let workItem = DispatchWorkItem {
                        dockManager.updateFrameAfterAnimation(finalOffset: newOffset)
                        self.dragOffset = .zero
                        dockManager.scheduleAutoHideAfterSwitchIfNeeded()
                    }
                    dragEndWorkItem = workItem
                    DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration, execute: workItem)
                    return
                }

                if dockManager.handleSwipeToHideOrShowGesture(for: hcFrame, translation: value.translation) {
                    withAnimation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping)) {
                        self.dragOffset = .zero
                    }
                    return
                }

                let safeAreaInsets = dockManager.safeAreaInsets
                let dockVerticalMargin = MultitaskDockManager.Constants.dockVerticalMargin
                let minY = safeAreaInsets.top + dockVerticalMargin
                let maxY = screenBounds.height - safeAreaInsets.bottom - currentPhysicalFrame.height - dockVerticalMargin
                let targetY = max(minY, min(maxY, currentPhysicalFrame.origin.y))

                let isOnRightSide = hcFrame.origin.x > screenBounds.width / 2
                let targetX = dockManager.calculateTargetX(isDockHidden: dockManager.isDockHidden, isOnRightSide: isOnRightSide, dockWidth: currentPhysicalFrame.width, screenWidth: screenBounds.width)

                let finalPhysicalPosition = CGPoint(x: targetX, y: targetY)

                let newOffset = CGSize(
                    width: finalPhysicalPosition.x - hcFrame.origin.x,
                    height: finalPhysicalPosition.y - hcFrame.origin.y
                )

                let animationDuration = MultitaskDockManager.Constants.longAnimationDuration

                withAnimation(.spring(response: animationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping)) {
                    self.dragOffset = newOffset
                }

                let workItem = DispatchWorkItem {
                    dockManager.updateFrameAfterAnimation(finalOffset: newOffset)
                    self.dragOffset = .zero
                    dockManager.scheduleAutoHideAfterSwitchIfNeeded()
                }
                dragEndWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration, execute: workItem)
            }
        )
        .animation(.spring(response: MultitaskDockManager.Constants.standardAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.isCollapsed)
        .animation(.spring(response: MultitaskDockManager.Constants.standardAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.isDockHidden)
        .animation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.dockWidth)
        .animation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.settingsChanged)
    }

    public init() {}
}

@available(iOS 16.0, *)
private struct DockReturnButton: View {
    @EnvironmentObject private var dockManager: MultitaskDockManager
    @State private var showCloseAllConfirm = false

    var body: some View {
        Button {
            dockManager.cancelScheduledAutoHide()
            dockManager.playHaptic()
            dockManager.returnToContainer()
        } label: {
            ReturnToContainerButtonView()
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, ReturnToContainerButtonView.shape)
        .accessibilityLabel(Text("lc.multitask.returnToContainer".loc))
        .contextMenu {
            let tasks = dockManager.apps.filter { !dockManager.pendingClose.contains($0.id) }
            if !tasks.isEmpty {
                Section(String.localizedStringWithFormat("lc.multitask.taskCount".loc, tasks.count)) {
                    if let activeUUID = dockManager.activeAppUUID,
                       let activeApp = tasks.first(where: { $0.appUUID == activeUUID }) {
                        let others = tasks.filter { $0 !== activeApp && $0.view != nil }
                        if !others.isEmpty {
                            Button(String.localizedStringWithFormat("lc.multitask.keepAndCloseOthers".loc, others.count), role: .destructive) {
                                dockManager.closeOtherApps(others, keeping: activeApp)
                            }
                        }
                    }
                    Button("lc.multitask.closeAllTasks".loc, role: .destructive) {
                        if tasks.count >= 2 {
                            showCloseAllConfirm = true
                        } else {
                            dockManager.closeAllTasks(tasks)
                        }
                    }
                }
            }
        }
        .confirmationDialog("lc.multitask.closeAllTasks".loc, isPresented: $showCloseAllConfirm, titleVisibility: .visible) {
            let tasks = dockManager.apps.filter { !dockManager.pendingClose.contains($0.id) }
            Button("lc.multitask.closeAllTasks".loc, role: .destructive) {
                dockManager.closeAllTasks(tasks)
            }
        }
    }
}

// MARK: - Collapsed Dock View
@available(iOS 16.0, *)
struct CollapsedDockView: View {
    let isHidden: Bool
    @EnvironmentObject var dockManager: MultitaskDockManager

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color.blue.opacity(isHidden ? 0.4 : 0.8),
                            Color.blue.opacity(isHidden ? 0.3 : 0.6)
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: dockManager.adaptiveIconSize, height: dockManager.adaptiveIconSize)
            
            Group {
                if isHidden {
                    Image(systemName: "eye.slash")
                        .foregroundColor(.white.opacity(0.8))
                        .font(.system(size: dockManager.adaptiveIconSize * 0.35, weight: .bold))
                } else {
                    Image(systemName: "chevron.up")
                        .foregroundColor(.white)
                        .font(.system(size: dockManager.adaptiveIconSize * 0.4, weight: .bold))
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 1)
        }
        .overlay(alignment: .topTrailing) {
            if !dockManager.apps.isEmpty {
                Text("\(dockManager.apps.count)")
                    .font(.system(size: max(9, dockManager.adaptiveIconSize * 0.22), weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.red))
                    .offset(x: 4, y: -4)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(isHidden ? 0.2 : 0.3), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 3, x: 0, y: 2)
        .scaleEffect(isHidden ? 0.9 : 1.0)
        .animation(.easeInOut(duration: 0.2), value: isHidden)
        .animation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.adaptiveIconSize)
    }
}

// MARK: - Collapse Button View
@available(iOS 16.0, *)
struct CollapseButtonView: View {
    @EnvironmentObject var dockManager: MultitaskDockManager
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)  
                .fill(Color.gray.opacity(0.8))
                .frame(width: dockManager.adaptiveIconSize, height: dockManager.adaptiveIconSize)
            
            Image(systemName: "chevron.down")
                .foregroundColor(.white)
                .font(.system(size: dockManager.adaptiveIconSize * 0.4, weight: .semibold))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)  
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
        )
        .animation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.adaptiveIconSize)
    }
}

// MARK: - Minimize All Button View
@available(iOS 16.0, *)
struct ReturnToContainerButtonView: View {
    static let shape = RoundedRectangle(cornerRadius: 8)
    @EnvironmentObject var dockManager: MultitaskDockManager
    
    var body: some View {
        ZStack {
            Self.shape
                .fill(Color.gray.opacity(0.8))
                .frame(width: dockManager.adaptiveIconSize, height: dockManager.adaptiveIconSize)
            
            Image(systemName: "house")
                .foregroundColor(.white)
                .font(.system(size: dockManager.adaptiveIconSize * 0.4, weight: .semibold))
        }
        .overlay(
            Self.shape
                .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
        )
    }
}

// MARK: - App Icon View
@available(iOS 16.0, *)
private struct DockIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.15 : 1.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

@available(iOS 16.0, *)
struct AppIconView: View {
    let app: DockAppModel
    @State private var appIcon: UIImage?
    @State private var isLoading = true
    @EnvironmentObject var dockManager: MultitaskDockManager
    @LCDarkModeIcon private var fallbackDarkIcon: Bool = false
    private var darkModeIcon: Bool { dockManager.appListUsesDarkIcons ?? fallbackDarkIcon }
    
    private var iconSize: CGFloat {
        return dockManager.adaptiveIconSize
    }

    private var isActive: Bool {
        dockManager.activeAppUUID == app.appUUID
    }

    private var isPendingClose: Bool {
        dockManager.pendingClose.contains(app.id)
    }

    private var isSlowClose: Bool {
        dockManager.slowClose.contains(app.id)
    }

    private var containerBadgeText: String? {
        let sameNameApps = dockManager.apps.filter { $0.appName == app.appName }
        guard sameNameApps.count > 1 else { return nil }
        if let container = app.appInfo?.containers.first(where: { $0.folderName == app.appUUID }),
           !container.name.isEmpty {
            return container.name
        }
        if let idx = sameNameApps.firstIndex(where: { $0 === app }) {
            return "\(idx + 1)"
        }
        return nil
    }
    
    private var taskName: String {
        guard dockManager.apps.contains(where: { $0 !== app && $0.appName == app.appName }),
              let container = app.appInfo?.containers.first(where: { $0.folderName == app.appUUID }),
              !container.name.isEmpty else { return app.appName }
        return "\(app.appName) · \(container.name)"
    }

    var body: some View {
        let iconShape = RoundedRectangle(cornerRadius: iconSize * IconImageView.cornerRadiusRatio)
        Button {
            guard !isPendingClose else { return }
            dockManager.playHaptic(strong: true)
            let _ = dockManager.bringMultitaskViewToFront(uuid: app.appUUID)
        } label: {
            ZStack(alignment: .bottom) {
                Group {
                    if isLoading && appIcon == nil {
                        LoadingIconView()
                    } else if let icon = appIcon {
                        IconImageView(icon: icon)
                    } else {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color.gray.opacity(0.3))
                    }
                }
                .frame(width: iconSize, height: iconSize)
                .overlay {
                    if isActive {
                        iconShape
                            .strokeBorder(Color.white.opacity(0.95), lineWidth: 2)
                    }
                }
                .overlay {
                    if isSlowClose {
                        ZStack {
                            iconShape.fill(Color.black.opacity(0.45))
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.8)
                        }
                    }
                }

                if let badge = containerBadgeText {
                    Text(badge)
                        .font(.system(size: max(8, iconSize * 0.18), weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .frame(maxWidth: iconSize - 4)
                        .padding(.bottom, 2)
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 3)
            .opacity(isPendingClose ? 0.5 : 1.0)
        }
        .buttonStyle(DockIconButtonStyle())
        .disabled(isPendingClose)
        .animation(.easeInOut(duration: MultitaskDockManager.Constants.standardAnimationDuration), value: dockManager.settingsChanged)
        .onAppear {
            loadAppIcon()
        }
        .onChange(of: darkModeIcon) { _ in
            loadAppIcon()
        }
        .contentShape(Rectangle())
        .contentShape(.contextMenuPreview, iconShape)
        .contextMenu {
            let others = dockManager.apps.filter { $0 !== app && $0.view != nil && !dockManager.pendingClose.contains($0.id) }
            Section {
                Button("lc.multitask.closeThisApp".loc, role: .destructive) {
                    dockManager.closeApp(app)
                }
                if app.view != nil, !others.isEmpty {
                    Button(String.localizedStringWithFormat("lc.multitask.keepAndCloseOthers".loc, others.count), role: .destructive) {
                        dockManager.closeOtherApps(others, keeping: app)
                    }
                }
            } header: {
                Text(verbatim: taskName)
            }
        }
    }

    private func loadAppIcon() {
        DispatchQueue.global(qos: .userInitiated).async {
            var finalIcon: UIImage?
            
            if let appInfo = self.app.appInfo {
                finalIcon = appInfo.iconIsDarkIcon(darkModeIcon)
            } else {
                if let foundAppInfo = AppInfoProvider.shared.findAppInfo(appName: self.app.appName, dataUUID: self.app.appUUID) {
                    finalIcon = foundAppInfo.iconIsDarkIcon(darkModeIcon)
                }
            }
            
            DispatchQueue.main.async {
                self.appIcon = finalIcon
                self.isLoading = false
            }
        }
    }
}

// MARK: - Loading Icon View
struct LoadingIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.3))
            
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                .scaleEffect(1.2)
        }
    }
}
