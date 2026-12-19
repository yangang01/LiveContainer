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
@objc public class MultitaskDockManager: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    @objc public static let shared = MultitaskDockManager()
    
    private var dragStart: (frame: CGRect, onRight: Bool)?
    @Published private(set) var activeAppUUID: String?
    @Published private(set) var pendingClose = Set<UUID>()
    @Published private(set) var slowClose = Set<UUID>()
    @Published var apps: [DockAppModel] = []
    @Published var isVisible: Bool = false
    @Published @objc var isCollapsed: Bool = false
    @Published var isDockHidden: Bool = false
    @Published private(set) var isDockOnRight = true

    private var verticalFraction: CGFloat = 0.5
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
        guard canRevealDock, dragStart == nil else { return }
        showDock(animated: false, revealSource: "menu")
    }

    @Published var settingsChanged: Bool = false

    @objc public var windowHostingView = VirtualWindowsHostView()
    private var dockEdgeGestures: [UIScreenEdgePanGestureRecognizer] = []
    internal var hostingController: UIHostingController<AnyView>?

    public struct Constants {
        // MARK: - Layout & Sizing
        static let defaultDockWidth: CGFloat = 90.0
        static let minAdaptiveDockWidth: CGFloat = 50.0
        static let minAdaptiveIconSize: CGFloat = 10.0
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
        static var dockHiddenOffset: CGFloat {
            get {
                let ans = LCUtils.appGroupUserDefault.double(forKey: "LCDockWidth")
                if ans != 0 {
                    return ans * 2 / 3
                } else {
                    return 50
                }
            }
        }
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
    
    public var dockWidth: CGFloat { originalDockWidth }

    var contentPadding: CGFloat {
        max(4, 4 + (dockWidth - Constants.defaultDockWidth) * 0.2)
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

    private func expandedDockHeight(for width: CGFloat, iconSize: CGFloat) -> CGFloat {
        let spacing = CGFloat(apps.count + 1) * Constants.dockContentSpacing
        return contentPadding * 2 + CGFloat(apps.count + 2) * iconSize + spacing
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
        if let saved = LCUtils.appGroupUserDefault.dictionary(forKey: "LCDockPlacement"),
           let right = saved["right"] as? Bool, let fraction = saved["vertical"] as? Double,
           (0...1).contains(fraction) {
            isDockOnRight = right
            verticalFraction = CGFloat(fraction)
        }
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
            activeAppUUID = foreground
        }
    }

    @objc private func restoreDockAfterActivation(_ notification: Notification) {
        if let scene = notification.object as? UIWindowScene, scene !== keyWindow?.windowScene { return }
        if let window = notification.object as? UIWindow, window !== keyWindow { return }
        if notification.name != UIWindow.didBecomeVisibleNotification, let start = dragStart {
            hostingController?.view.frame = start.frame
            dragStart = nil
        }
        if !apps.isEmpty { logState("Restoring Dock after activation") }
        showDock(animated: false)
    }

    @objc private func deviceOrientationDidChange() {
        DispatchQueue.main.async {
            if self.isVisible {
                self.updateDockFrame()
            }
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
        guard dragStart == nil, let hostingController,
              let keyWindow = hostingController.view.window ?? keyWindow else { return }

        applyDockPosition(onRight: isDockOnRight, in: keyWindow, animated: animated)
    }

    private func applyDockPosition(onRight: Bool, in window: UIWindow, animated: Bool) {
        guard let hostingController else { return }
        if isDockOnRight != onRight { isDockOnRight = onRight }

        let width = dockWidth
        let height = calculateTargetDockHeight(forWidth: width)
        let x = calculateTargetX(isDockHidden: isDockHidden, isOnRightSide: onRight, dockWidth: width, screenWidth: window.bounds.width)
        let limits = verticalLimits(in: window)
        let center = limits.lowerBound + verticalFraction * (limits.upperBound - limits.lowerBound)
        let y = max(limits.lowerBound, min(center - height / 2, limits.upperBound - height))
        let frame = CGRect(x: x, y: y, width: width, height: height)
        applyNewFrame(frame, for: hostingController, animated: animated)
    }

    func tapFeedback() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    // MARK: - Frame Calculation Helpers

    private func calculateTargetDockHeight(forWidth width: CGFloat) -> CGFloat {
        if isCollapsed {
            let collapsedHeight = collapsedDockHeight(for: width)
            return max(Constants.minCollapsedHeight, collapsedHeight)
        } else {
            let currentIconSize = calculateIconSize(for: width)
            return min(max(1, safeAreaHeight - 2 * Constants.dockVerticalMargin), expandedDockHeight(for: width, iconSize: currentIconSize))
        }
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
                ans += Constants.dockHiddenOffset
            }
        } else {
            ans = 0
            if self.hostingController?.view.window?.windowScene?.interfaceOrientation == UIInterfaceOrientation.landscapeRight {
                ans += safeInsets.left
            }
            if isDockHidden {
                ans -= Constants.dockHiddenOffset
            }
        }
        
        return ans;

    }

    private func savePlacement(onRight: Bool) {
        LCUtils.appGroupUserDefault.set(["right": onRight, "vertical": Double(verticalFraction)] as [String: Any], forKey: "LCDockPlacement")
    }

    private func verticalLimits(in window: UIWindow) -> ClosedRange<CGFloat> {
        let top = window.safeAreaInsets.top + Constants.dockVerticalMargin
        return top...max(top, window.bounds.height - window.safeAreaInsets.bottom - Constants.dockVerticalMargin)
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
                  revealing || self.dragStart == nil, let hostingController = self.hostingController,
                  let keyWindow = self.keyWindow, !keyWindow.isHidden,
                  let scene = keyWindow.windowScene,
                  scene.activationState == .foregroundActive || scene.activationState == .foregroundInactive else {
                if revealing || !self.apps.isEmpty { self.logState("Dock presentation unavailable") }
                return
            }

            if revealing {
                self.dragStart = nil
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
                        self.tapFeedback()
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
            self.dragStart = nil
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
        returnToContainer()
        dragStart = nil
        isVisible = false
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
        if let window = hostingController.view.window {
            isDockOnRight = newFrame.midX > window.bounds.midX
            let limits = verticalLimits(in: window)
            if limits.upperBound > limits.lowerBound {
                verticalFraction = min(1, max(0, (newFrame.midY - limits.lowerBound) / (limits.upperBound - limits.lowerBound)))
            }
        }
    }

    func handleSwipeToHideOrShowGesture(for originalFrame: CGRect, translation: CGSize) -> Bool {
        let screenWidth = keyWindow!.bounds.width
        let isOnRightSide = originalFrame.origin.x > screenWidth / 2
        let isSwipingAway = (isOnRightSide && translation.width > 0) || (!isOnRightSide && translation.width < 0)

        if isSwipingAway {
            guard !self.isDockHidden else { return false }
            self.hideDockToSide()
            let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
            impactFeedback.impactOccurred()
            return true
        } else {
            guard self.isDockHidden else { return false }
            self.showDockFromHidden()
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
            return true
        }
    }

    // Check if gesture is for cross-screen movement (left to right or vice versa)
    func isPositionChangeGesture(for originalFrame: CGRect, translation: CGSize) -> Bool {
        let horizontalDistance = abs(translation.width)
        let verticalDistance = abs(translation.height)

        guard !self.isDockHidden, horizontalDistance > verticalDistance else {
            return false
        }

        let screenWidth = keyWindow!.bounds.width
        let isOnRightSide = originalFrame.origin.x > screenWidth / 2

        guard !self.isDockHidden else { return false }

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

    @discardableResult
    func bringMultitaskViewToFront(uuid: String) -> Bool {
        guard let app = apps.first(where: { $0.appUUID == uuid }), let view = runningView(for: app) else {
            syncActiveApp()
            return false
        }

        passURLSchemeToView(view)
        showAppView(view)
        return activeAppUUID == uuid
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
        }
    }

    @objc public func toggleDockCollapse() {
        isCollapsed.toggle()
        updateDockFrame()
    }

    // Toggle dock hide/show state
    private func setDockHidden(_ hidden: Bool) {
        isDockHidden = hidden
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
            self.isDockHidden = false
            self.updateDockFrame()
            self.setupEdgeGestureRecognizers()
        }
    }
    
    @objc public func hideDockToSide() {
        DispatchQueue.main.async {
            self.setDockHidden(true)
            self.updateDockFrame()
            self.setupEdgeGestureRecognizers()
        }
    }
    
    // Add edge gesture recognition areas when dock is hidden
    private func setupEdgeGestureRecognizers() {
        dockEdgeGestures.forEach { $0.view?.removeGestureRecognizer($0) }
        dockEdgeGestures.removeAll()
        if isVisible, isDockHidden, isDockEnabled(), let keyWindow {
            for edge: UIRectEdge in [.left, .right] {
                let gesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
                gesture.edges = edge
                keyWindow.addGestureRecognizer(gesture)
                dockEdgeGestures.append(gesture)
            }
        }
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

// MARK: - SwiftUI Dock View
@available(iOS 16.0, *)
public struct MultitaskDockSwiftView: View {
    @EnvironmentObject var dockManager: MultitaskDockManager
    @State private var dragOffset = CGSize.zero
    @State private var isMoving: Bool = false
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
                        .onTapGesture {
                            dockManager.toggleDockCollapse()
                        }
                } else {
                    VStack(spacing: 8) {
                        CollapseButtonView()
                            .onTapGesture {
                                dockManager.toggleDockCollapse()
                            }

                        DockReturnButton()

                        ForEach(dockManager.apps) { app in
                            AppIconView(app: app)
                        }
                    }
                }
            }
            .padding(dynamicPadding)
            .modifier { content in
                if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                    content.glassEffect(.regular, in: .rect(cornerRadius: 15))
                } else {
                    content.background(
                        RoundedRectangle(cornerRadius: 15)
                            .fill(Color.black.opacity(dockManager.isDockHidden ? 0.3 : 0.7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 15)
                                    .stroke(Color.white.opacity(dockManager.isDockHidden ? 0.1 : 0.3), lineWidth: 1)
                            )
                    )
                }
            }
            .scaleEffect(dockManager.isVisible ? 1.0 : 0.8)
            .opacity(dockManager.isDockHidden ? (hideCollapsedDock && dockManager.isCollapsed ? 0.01 : 0.4) : 1.0)
            .offset(dragOffset)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }



        .ignoresSafeArea()
        .gesture(
            DragGesture(minimumDistance: 5)
            .onChanged { value in
                self.isMoving = true
                self.dragOffset = value.translation
            }
            .onEnded { value in
                self.isMoving = true

                let hcFrame = dockManager.hostingController?.view.frame ?? .zero

                let currentPhysicalFrame = hcFrame.offsetBy(dx: self.dragOffset.width, dy: self.dragOffset.height)

                if dockManager.isPositionChangeGesture(for: hcFrame, translation: value.translation) {
                    let screenBounds = dockManager.keyWindow!.bounds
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

                    DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration) {
                        dockManager.updateFrameAfterAnimation(finalOffset: newOffset)

                        self.dragOffset = .zero

                        self.isMoving = false
                    }
                    return
                }

                if dockManager.handleSwipeToHideOrShowGesture(for: hcFrame, translation: value.translation) {
                    withAnimation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping)) {
                        self.dragOffset = .zero
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + MultitaskDockManager.Constants.longAnimationDuration) {
                        self.isMoving = false
                    }
                    return
                }

                let screenBounds = dockManager.keyWindow!.bounds
                let safeAreaInsets = dockManager.safeAreaInsets
                let dockVerticalMargin = MultitaskDockManager.Constants.dockVerticalMargin
                let minY = safeAreaInsets.top + dockVerticalMargin
                let maxY = screenBounds.height - safeAreaInsets.bottom - currentPhysicalFrame.height - dockVerticalMargin
                let targetY = max(minY, min(maxY, currentPhysicalFrame.origin.y))

                let targetX: CGFloat

                let isOnRightSide = hcFrame.origin.x > screenBounds.width / 2
                targetX = dockManager.calculateTargetX(isDockHidden: dockManager.isDockHidden, isOnRightSide: isOnRightSide, dockWidth: currentPhysicalFrame.width, screenWidth: screenBounds.width)

                let finalPhysicalPosition = CGPoint(x: targetX, y: targetY)

                let newOffset = CGSize(
                    width: finalPhysicalPosition.x - hcFrame.origin.x,
                    height: finalPhysicalPosition.y - hcFrame.origin.y
                )

                let animationDuration = MultitaskDockManager.Constants.longAnimationDuration

                withAnimation(.spring(response: animationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping)) {
                    self.dragOffset = newOffset
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + animationDuration) {
                    dockManager.updateFrameAfterAnimation(finalOffset: newOffset)

                    self.dragOffset = .zero

                    self.isMoving = false
                }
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

    var body: some View {
        Button {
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
                    Button("lc.multitask.closeAllTasks".loc, role: .destructive) {
                        dockManager.closeAllTasks(tasks)
                    }
                }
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
struct AppIconView: View {
    let app: DockAppModel
    @State private var appIcon: UIImage?
    @State private var isLoading = true
    @EnvironmentObject var dockManager: MultitaskDockManager
    @LCDarkModeIcon private var fallbackDarkIcon: Bool = false
    private var darkModeIcon: Bool { dockManager.appListUsesDarkIcons ?? fallbackDarkIcon }
    @State private var iconRequest = UUID()

    
    private var iconSize: CGFloat {
        return dockManager.adaptiveIconSize
    }
    
    private var iconShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: iconSize * IconImageView.cornerRadiusRatio, style: .continuous)
    }

    private var isActive: Bool {
        dockManager.activeAppUUID == app.appUUID
    }

    private var taskName: String {
        guard dockManager.apps.contains(where: { $0 !== app && $0.appName == app.appName }),
              let container = app.appInfo?.containers.first(where: { $0.folderName == app.appUUID }),
              !container.name.isEmpty else { return app.appName }
        return "\(app.appName) · \(container.name)"
    }

    private var closeTitle: String {
        String.localizedStringWithFormat("lc.multitask.closeApp".loc, taskName)
    }

    var body: some View {
        Button {
            if dockManager.bringMultitaskViewToFront(uuid: app.appUUID) {
                dockManager.tapFeedback()
            }
        } label: {
            Group {
                if isLoading && appIcon == nil {
                    LoadingIconView()
                } else if let icon = appIcon {
                    IconImageView(icon: icon)
                } else {
                    iconShape.fill(Color.gray.opacity(0.3))
                }
            }
            .frame(width: iconSize, height: iconSize, alignment: .center)
            .overlay(alignment: .bottomLeading) {
                if isActive {
                    ActiveAppDot()
                        .padding(4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if dockManager.slowClose.contains(app.id) {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView().tint(.white)
                    }
                }
            }
            .clipShape(iconShape)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Anchor the system lift to the icon square, without the outer shadow.
        .frame(width: iconSize, height: iconSize, alignment: .center)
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
        .disabled(dockManager.pendingClose.contains(app.id))
        .accessibilityValue(Text(dockManager.slowClose.contains(app.id) ? "lc.multitask.closing".loc : ""))
        .accessibilityLabel(Text(taskName))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityAction(named: Text(closeTitle)) {
            dockManager.closeApp(app)
        }
        .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 3)
        .onAppear { loadAppIcon() }
        .onChange(of: darkModeIcon) { _ in loadAppIcon() }
    }

    private func loadAppIcon() {
        let request = UUID()
        iconRequest = request
        let darkModeIcon = self.darkModeIcon
        isLoading = true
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
                guard self.iconRequest == request else { return }
                if let finalIcon { self.appIcon = finalIcon }
                self.isLoading = false
            }
        }
    }
}

private struct ActiveAppDot: View {
    var body: some View {
        Circle()
            .fill(Color(red: 0.16, green: 0.84, blue: 0.38))
            .overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1) }
            .frame(width: 7, height: 7)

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
