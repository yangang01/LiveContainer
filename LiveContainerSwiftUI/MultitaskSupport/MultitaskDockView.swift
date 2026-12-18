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
    
    private var dragStart: (frame: CGRect, onRight: Bool)?
    @Published private(set) var activeAppUUID: String?
    @Published var apps: [DockAppModel] = []
    @Published var isVisible: Bool = false
    @Published @objc var isCollapsed: Bool = false
    @Published var isDockHidden: Bool = false
    @Published private(set) var isDockOnRight = true

    var canRevealDock: Bool {
        guard !apps.isEmpty, isDockEnabled() else { return false }
        guard !isDockHidden, isVisible, let dock = hostingController?.viewIfLoaded,
              let window = keyWindow, dock.superview === window,
              !dock.isHidden, dock.alpha > 0.01, dock.frame.intersects(window.bounds) else { return true }
        return false
    }

    func revealDockFromMenu() {
        guard canRevealDock, dragStart == nil else { return }
        setDockHidden(false)
        showDock(animated: false)
    }

    private var hidesEdgeHandle: Bool {
        LCUtils.appGroupUserDefault.bool(forKey: "LCHideCollapsedDock")
    }
    @Published var settingsChanged: Bool = false

    @objc public var windowHostingView = VirtualWindowsHostView()
    private var hostingWasHidden: Bool?
    private var dockEdgeGestures: [UIScreenEdgePanGestureRecognizer] = []

    func setFloatingSettingsPresented(_ presented: Bool) {
        if presented, hostingWasHidden == nil {
            hostingWasHidden = windowHostingView.isHidden
            windowHostingView.isHidden = true
            setupEdgeGestureRecognizers()
        } else if !presented, let wasHidden = hostingWasHidden {
            hostingWasHidden = nil
            windowHostingView.isHidden = wasHidden
            if isDockEnabled(), !apps.isEmpty {
                showDock(animated: false)
            } else {
                dockEdgeGestures.forEach { $0.view?.removeGestureRecognizer($0) }
                dockEdgeGestures.removeAll()
                hostingController?.view.layer.removeAllAnimations()
                hostingController?.view.removeFromSuperview()
                isVisible = false
            }
        }
    }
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
        static let initialDockShowHeight: CGFloat = 120.0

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
        static let edgeHandleHitSize: CGFloat = 44

        static var hideGestureThreshold: CGFloat {
            get {
                let ans = LCUtils.appGroupUserDefault.double(forKey: "LCDockWidth")
                if ans != 0 {
                    return ans / 5
                } else {
                    return 16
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
        if let host = windowHostingView.window, !apps.isEmpty { return host }
        let session = DataManager.shared.model.mainWindowSession
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.session == session } ?? scenes.first { $0.activationState == .foregroundActive }
        return scene?.windows.first { $0.windowLevel == .normal && $0.isKeyWindow }
            ?? scene?.windows.first { $0.windowLevel == .normal }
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
            self, selector: #selector(taskPresentationChanged),
            name: Notification.Name("LCOrbitMultitaskMenuRequested"), object: nil
        )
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
        if activeAppUUID != foreground { activeAppUUID = foreground }
    }

    @objc private func restoreDockAfterActivation(_ notification: Notification) {
        if let scene = notification.object as? UIWindowScene, scene !== keyWindow?.windowScene { return }
        if let window = notification.object as? UIWindow, window !== keyWindow { return }
        if notification.name != UIWindow.didBecomeVisibleNotification, let start = dragStart {
            hostingController?.view.frame = start.frame
            dragStart = nil
        }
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

        let currentFrame = hostingController.view.frame
        let onRight = currentFrame.isEmpty || currentFrame.midX > keyWindow.bounds.midX
        applyDockPosition(onRight: onRight, in: keyWindow, animated: animated)
    }

    private func applyDockPosition(onRight: Bool, in window: UIWindow, animated: Bool) {
        guard let hostingController else { return }
        if isDockOnRight != onRight { isDockOnRight = onRight }

        let width = isDockHidden ? Constants.edgeHandleHitSize : dockWidth
        let height = isDockHidden ? Constants.edgeHandleHitSize : calculateTargetDockHeight(forWidth: width)
        let x = calculateTargetX(isOnRightSide: onRight, dockWidth: width, screenWidth: window.bounds.width)
        let y = calculateTargetY(for: hostingController.view.frame, dockHeight: height, screenHeight: window.bounds.height)
        hostingController.view.isUserInteractionEnabled = !(isDockHidden && hidesEdgeHandle)
        applyNewFrame(CGRect(x: x, y: y, width: width, height: height),
                      for: hostingController, animated: animated)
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

    private func calculateTargetX(isOnRightSide: Bool, dockWidth: CGFloat, screenWidth: CGFloat) -> CGFloat {

        let safeInsets = self.safeAreaInsets
        var ans : CGFloat
        if isOnRightSide {
            ans = screenWidth - dockWidth
            if self.hostingController?.view.window?.windowScene?.interfaceOrientation == UIInterfaceOrientation.landscapeLeft {
                ans -= safeInsets.right
            }

        } else {
            ans = 0
            if self.hostingController?.view.window?.windowScene?.interfaceOrientation == UIInterfaceOrientation.landscapeRight {
                ans += safeInsets.left
            }

        }
        
        return ans;

    }

    private func calculateTargetY(for currentFrame: CGRect, dockHeight: CGFloat, screenHeight: CGFloat) -> CGFloat {
        let safeAreaMinY = self.safeAreaInsets.top + Constants.dockVerticalMargin
        let safeAreaMaxY = screenHeight - self.safeAreaInsets.bottom - dockHeight - Constants.dockVerticalMargin
        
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
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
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
            self.apps.removeAll { $0.appUUID == appUUID }
            self.syncActiveApp()

            if self.apps.isEmpty {
                self.hideDock()
            } else if self.isVisible {
                self.updateDockFrame()
            }
        }
    }
    
    @objc public func showDock() {
        showDock(animated: true)
    }

    private func showDock(animated: Bool) {
        DispatchQueue.main.async {
            guard self.hostingWasHidden == nil, self.isDockEnabled(), !self.apps.isEmpty,
                  self.dragStart == nil, let hostingController = self.hostingController,
                  let keyWindow = self.keyWindow, !keyWindow.isHidden,
                  keyWindow.windowScene?.activationState == .foregroundActive else { return }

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

            let screenBounds = keyWindow.bounds
            let currentDockWidth = self.dockWidth
            let initialHeight = Constants.initialDockShowHeight
            
            // Reuse the last position when settings temporarily detached the Dock.
            if hostingController.view.superview !== keyWindow {
                hostingController.view.transform = .identity
                hostingController.view.removeFromSuperview()
                keyWindow.addSubview(hostingController.view)
                if hostingController.view.frame.isEmpty {
                    hostingController.view.frame = CGRect(
                        x: screenBounds.width - currentDockWidth,
                        y: (screenBounds.height - initialHeight) / 2,
                        width: currentDockWidth,
                        height: initialHeight
                    )
                }
            }
            
            keyWindow.bringSubviewToFront(dockView)
            self.updateDockFrame(animated: false)
            self.setupEdgeGestureRecognizers()

            guard animated else {
                hostingController.view.alpha = 1
                hostingController.view.transform = .identity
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

    func closeOtherApps(keeping app: DockAppModel, candidateIDs: Set<UUID>) {
        guard apps.contains(where: { $0 === app }),
              let view = app.view, let window = view.window,
              let controller = view._viewDelegate() as? DecoratedAppSceneViewController,
              controller.appSceneVC?.isAppRunning == true else { return }
        animateViewAppearance(view, from: nil, in: window)
        syncActiveApp()
        for candidate in apps where candidate !== app && candidateIDs.contains(candidate.id) {
            closeApp(candidate)
        }
    }

    func closeApp(_ app: DockAppModel) {
        guard apps.contains(where: { $0 === app }) else { return }
        (app.view?._viewDelegate() as? DecoratedAppSceneViewController)?.closeWindow()
    }

    func returnToContainer() {
        activeAppUUID = nil
        minimizeAllWindows()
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

    func handleDrag(_ gesture: UIPanGestureRecognizer) {
        guard isVisible, !isDockHidden, let dock = hostingController?.view, let window = dock.window else {
            dragStart = nil
            return
        }

        // The handle moves with the Dock, so measure translation in its window.
        let translation = gesture.translation(in: window)
        if gesture.state == .began {
            let frame = dock.layer.presentation()?.frame ?? dock.frame
            dragStart = (frame, dock.frame.midX >= window.bounds.midX)
            dock.layer.removeAllAnimations()
        }

        guard let start = dragStart else { return }
        let dragged = start.frame.offsetBy(dx: translation.x, dy: translation.y)
        switch gesture.state {
        case .began, .changed:
            dock.frame = dragged
        case .ended, .cancelled, .failed:
            let completed = gesture.state == .ended
            dock.frame = completed ? dragged : start.frame
            dragStart = nil

            var onRight = start.onRight
            let horizontalSwipe = completed && abs(translation.x) > abs(translation.y)
                && abs(translation.x) >= Constants.hideGestureThreshold
            if horizontalSwipe {
                let outward = onRight ? translation.x > 0 : translation.x < 0
                if outward {
                    setDockHidden(true)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                } else {
                    onRight = dragged.midX >= window.bounds.midX
                }
            }

            applyDockPosition(onRight: onRight, in: window, animated: true)
            setupEdgeGestureRecognizers()
        default:
            break
        }
    }
    
    // Find and bring corresponding multitask view to front
    func bringMultitaskViewToFront(uuid: String, from center: CGPoint? = nil) -> Bool {
        guard hostingWasHidden == nil,
              let app = apps.first(where: { $0.appUUID == uuid }) else { return false }
        if let targetView = app.view, let window = targetView.window {
            passURLSchemeToView(targetView)
            animateViewAppearance(targetView, from: center, in: window)
            syncActiveApp()
            return true
        }
        if #available(iOS 16.1, *), app.view == nil {
            return MultitaskWindowManager.openExistingAppWindow(dataUUID: uuid)
        }
        return false
    }

    private func passURLSchemeToView(_ view: UIView) {
        if let launchUrl = UserDefaults.standard.string(forKey: "launchAppUrlScheme") {
            UserDefaults.standard.removeObject(forKey: "launchAppUrlScheme")
            if let decoratedVC = view._viewDelegate() as? DecoratedAppSceneViewController {
                decoratedVC.appSceneVC.openURLScheme(launchUrl)
            }
        }
    }

    private func animateViewAppearance(_ view: UIView, from center: CGPoint?, in window: UIWindow) {
        let isHidden = view.isHidden || view.alpha < 0.1
        let decoratedVC = view._viewDelegate() as? DecoratedAppSceneViewController
        let isMaximized = decoratedVC?.isMaximized ?? false
        
        // when a fullscreen multitask app is brought to front, optionally hide other windows
        if UserDefaults.lcShared().bool(forKey: "LCMaxOneAppOnStage") && isMaximized {
            MultitaskDockManager.shared.minimizeAllWindows(except: decoratedVC)
        }
        
        if isHidden {
            view.layer.removeAllAnimations()
            view.isHidden = true
            view.transform = .identity
            let origFrame = view.frame
            let pipManager = PiPManager.shared!
            if let decoratedVC = view._viewDelegate(), pipManager.isPiP(withDecoratedVC: decoratedVC) {
                pipManager.stopPiP()
            } else {
                view.transform = CGAffineTransform(scaleX: 0.1, y: 0.1)
                view.isHidden = false
                let smaller = min(view.frame.size.width, view.frame.size.height)
                view.frame.size = CGSize(width: smaller, height: smaller)
                if let center { view.center = center }
            }
            
            self.bringViewToFront(view, in: window)
            UIView.animate(
                withDuration: Constants.standardAnimationDuration,
                delay: 0,
                usingSpringWithDamping: 1.0,
                initialSpringVelocity: 0,
                options: .curveEaseInOut,
                animations: {
                    view.alpha = 1.0
                    view.transform = .identity
                    view.frame = origFrame
                }
            )
        } else {
            bringViewToFront(view, in: window)
            
            UIView.animate(withDuration: Constants.shortAnimationDuration1, animations: {
                let scale = Constants.bringToFrontScale
                view.transform = CGAffineTransform(scaleX: scale, y: scale)
            }) { _ in
                UIView.animate(withDuration: Constants.shortAnimationDuration2) {
                    view.transform = .identity
                }
            }
        }
    }

    private func bringViewToFront(_ view: UIView, in window: UIWindow) {
        if let superview = view.superview {
            superview.bringSubviewToFront(view)
        }
        if let windowSuperview = window.superview {
            windowSuperview.bringSubviewToFront(window)
        }
    }
    
    // Get view's dataUUID property through reflection
    private func getDataUUID(from view: UIView) -> String? {
        let mirror = Mirror(reflecting: view)
        
        if let child = (mirror.children.first { $0.label == "dataUUID" })?.value as? String {
            return child
        }
        
        if view.responds(to: NSSelectorFromString("dataUUID")) {
            return view.value(forKey: "dataUUID") as? String
        }
        
        return nil
    }
    
    @objc public func addRunningAppWithInfo(_ appInfo: LCAppInfo?, appUUID: String, view: UIView?) {
        let appName = appInfo?.displayName() ?? "Unknown App"
        let appModel = DockAppModel(appName: appName, appUUID: appUUID, appInfo: appInfo, view: view)
        
        DispatchQueue.main.async {
            guard !self.apps.contains(where: { $0.appUUID == appUUID }) else { return }
            self.apps.append(appModel)
            self.syncActiveApp()
            self.showDock()
        }
    }
    
    @objc(minimizeAllWindowsExcept:) public func minimizeAllWindows(except: DecoratedAppSceneViewController? = nil) {
        DispatchQueue.main.async {
            self.apps.forEach { app in
                if let vc = app.view?._viewDelegate() as? DecoratedAppSceneViewController,
                   vc != except {
                    app.view?.layer.removeAllAnimations()
                    vc.minimizeWindow()
                }
            }
            self.syncActiveApp()
        }
    }
    
    @objc public func toggleDockCollapse() {
        DispatchQueue.main.async {
            self.isCollapsed.toggle()
            self.updateDockFrame()
            self.notifyDockCollapseChanged()
        }
    }
    
    @objc public func notifyDockCollapseChanged() {
        self.updateDockFrame()
        // find fullscreen apps and hide its UINavigationBar
        self.apps.forEach { app in
            if let vc = app.view?._viewDelegate() as? DecoratedAppSceneViewController, vc.isMaximized {
                vc.updateVerticalConstraints()
            }
        }
    }
    
    private func setDockHidden(_ hidden: Bool) {
        if hidden { isCollapsed = true }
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
            guard self.dragStart == nil, self.isDockHidden else { return }
            self.setDockHidden(false)
            self.showDock()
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
        if hostingWasHidden == nil, isDockHidden, isDockEnabled(), let keyWindow {
            let leftEdgeGesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
            leftEdgeGesture.edges = .left
            keyWindow.addGestureRecognizer(leftEdgeGesture)
            
            let rightEdgeGesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
            rightEdgeGesture.edges = .right
            keyWindow.addGestureRecognizer(rightEdgeGesture)
            dockEdgeGestures = [leftEdgeGesture, rightEdgeGesture]
        }
    }
    
    @objc private func handleEdgeSwipe(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard dragStart == nil, hostingWasHidden == nil, isDockEnabled(), isDockHidden,
              gesture.state == .began || gesture.state == .changed else {
            return
        }
        
        let translation = gesture.translation(in: gesture.view)
        let swipeDistance = abs(translation.x)
        
        if swipeDistance > Constants.edgeSwipeThreshold {
            showDockFromHidden()
        }
    }
    
    // MARK: - Multitask Mode Check
    private func isDockEnabled() -> Bool {
        LCFloatingMenuMultitaskingEnabled() && LCFloatingMenuSwitcherMode() == 0
    }
}

// MARK: - SwiftUI Dock View
@available(iOS 16.0, *)
public struct MultitaskDockSwiftView: View {
    @EnvironmentObject var dockManager: MultitaskDockManager
    @AppStorage("LCHideCollapsedDock", store: LCUtils.appGroupUserDefault) var hideCollapsedDock: Bool = false
    
    public var body: some View {
        GeometryReader { g in
            if dockManager.isDockHidden {
                if !hideCollapsedDock {
                    Button(action: dockManager.showDockFromHidden) {
                        Capsule()
                            .fill(.secondary)
                            .frame(width: 6, height: 24)
                            .padding(.horizontal, 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity,
                                   alignment: dockManager.isDockOnRight ? .trailing : .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("lc.multitask.revealDock".loc))
                }
            } else {
                VStack(spacing: 8) {
                    if dockManager.isCollapsed {
                        CollapsedDockView()
                            .modifier(DockDragHandle(label: "lc.multitask.expandDock".loc,
                                                     action: dockManager.toggleDockCollapse))
                    } else {
                        VStack(spacing: 8) {
                            CollapseButtonView()
                                .modifier(DockDragHandle(label: "lc.multitask.collapseDock".loc,
                                                         action: dockManager.toggleDockCollapse))

                            Button(action: dockManager.returnToContainer) {
                                ReturnToContainerButtonView()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("lc.multitask.returnToContainer".loc))

                            ScrollView {
                                LazyVStack(spacing: MultitaskDockManager.Constants.dockContentSpacing) {
                                    ForEach(dockManager.apps) { app in
                                        AppIconView(app: app)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .frame(maxHeight: max(0, g.size.height - 2 * (
                                dockManager.contentPadding + dockManager.adaptiveIconSize
                                + MultitaskDockManager.Constants.dockContentSpacing
                            )))
                        }
                    }
                }
                .padding(dockManager.contentPadding)
                .modifier { content in
                    if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                        content.glassEffect(.regular, in: .rect(cornerRadius: 15))
                    } else {
                        content.background(
                            RoundedRectangle(cornerRadius: 15)
                                .fill(Color.black.opacity(0.7))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15)
                                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                                )
                        )
                    }
                }
                .scaleEffect(dockManager.isVisible ? 1.0 : 0.8)
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }



        .ignoresSafeArea()
        .animation(.spring(response: MultitaskDockManager.Constants.standardAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.isCollapsed)
        .animation(.spring(response: MultitaskDockManager.Constants.standardAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.isDockHidden)
        .animation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.dockWidth)
        .animation(.spring(response: MultitaskDockManager.Constants.longAnimationDuration, dampingFraction: MultitaskDockManager.Constants.standardSpringDamping), value: dockManager.settingsChanged)
    }

    public init() {}
}

@available(iOS 16.0, *)
private struct DockDragHandle: ViewModifier {
    @EnvironmentObject private var dockManager: MultitaskDockManager
    let label: String
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .overlay(DockHandleGestures(dockManager: dockManager, tap: action))
            .accessibilityRepresentation {
                Button(action: action) { Text(label) }
            }
    }
}

@available(iOS 16.0, *)
private struct DockHandleGestures: UIViewRepresentable {
    let dockManager: MultitaskDockManager
    let tap: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.require(toFail: pan)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.handle = self
    }

    final class Coordinator: NSObject {
        var handle: DockHandleGestures

        init(_ handle: DockHandleGestures) { self.handle = handle }

        @objc func pan(_ gesture: UIPanGestureRecognizer) { handle.dockManager.handleDrag(gesture) }

        @objc func tapped() { handle.tap() }
    }
}

// MARK: - Collapsed Dock View
@available(iOS 16.0, *)
struct CollapsedDockView: View {
    @EnvironmentObject var dockManager: MultitaskDockManager
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color.blue.opacity(0.8),
                            Color.blue.opacity(0.6)
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: dockManager.adaptiveIconSize, height: dockManager.adaptiveIconSize)
            
            Image(systemName: "chevron.up")
                .foregroundColor(.white)
                .font(.system(size: dockManager.adaptiveIconSize * 0.4, weight: .bold))
                .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 1)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.3), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 3, x: 0, y: 2)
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
    @EnvironmentObject var dockManager: MultitaskDockManager
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.8))
                .frame(width: dockManager.adaptiveIconSize, height: dockManager.adaptiveIconSize)
            
            Image(systemName: "house")
                .foregroundColor(.white)
                .font(.system(size: dockManager.adaptiveIconSize * 0.4, weight: .semibold))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
        )
    }
}

// MARK: - Icon Cache Manager
class IconCacheManager {
    static let shared = IconCacheManager()
    private var cache: [String: UIImage] = [:]
    private let cacheQueue = DispatchQueue(label: "icon.cache.queue", attributes: .concurrent)
    
    private init() {}
    
    func getIcon(for key: String) -> UIImage? {
        return cacheQueue.sync {
            return cache[key]
        }
    }
    
    func setIcon(_ icon: UIImage, for key: String) {
        cacheQueue.async(flags: .barrier) {
            self.cache[key] = icon
        }
    }
    
    func clearCache() {
        cacheQueue.async(flags: .barrier) {
            self.cache.removeAll()
        }
    }
}
// MARK: - App Icon View
@available(iOS 16.0, *)
struct AppIconView: View {
    let app: DockAppModel
    @State private var appIcon: UIImage?
    @State private var isLoading = true
    @EnvironmentObject var dockManager: MultitaskDockManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var iconRequest = UUID()
    @State private var showCloseOthers = false
    @State private var closeCandidateIDs: Set<UUID> = []

    private var darkModeIcon: Bool { colorScheme == .dark }
    
    private var iconSize: CGFloat {
        return dockManager.adaptiveIconSize
    }
    
    private var isActive: Bool {
        dockManager.activeAppUUID == app.appUUID
    }

    private var closeTitle: String {
        String.localizedStringWithFormat("lc.multitask.closeApp".loc, app.appName)
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            dockManager.bringMultitaskViewToFront(uuid: app.appUUID)
        } label: {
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
            .overlay(alignment: .bottomLeading) {
                if isActive {
                    ActiveAppDot()
                        .padding(4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: iconSize * 0.22, style: .continuous))
        .contextMenu {
            Button(role: .destructive) {
                dockManager.closeApp(app)
            } label: {
                Label("lc.multitask.closeThisApp".loc, systemImage: "xmark")
            }
            if app.view != nil, dockManager.apps.contains(where: { $0 !== app && $0.view != nil }) {
                Button(role: .destructive, action: requestCloseOthers) {
                    Label("lc.multitask.closeOtherApps".loc, systemImage: "xmark.circle")
                }
            }
        }
        .confirmationDialog("lc.multitask.confirmCloseOtherApps".loc, isPresented: $showCloseOthers,
                            titleVisibility: .visible) {
            Button("lc.multitask.closeOtherApps".loc, role: .destructive) {
                dockManager.closeOtherApps(keeping: app, candidateIDs: closeCandidateIDs)
            }
        } message: {
            Text(String.localizedStringWithFormat("lc.multitask.keepApp".loc, app.appName))
        }
        .accessibilityLabel(Text(app.appName))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityAction(named: Text(closeTitle)) {
            dockManager.closeApp(app)
        }
        .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 3)
        .onAppear { loadAppIcon() }
        .onChange(of: darkModeIcon) { _ in loadAppIcon() }
    }

    private func requestCloseOthers() {
        closeCandidateIDs = Set(dockManager.apps.filter { $0 !== app }.map(\.id))
        showCloseOthers = !closeCandidateIDs.isEmpty
    }

    private func loadAppIcon() {
        let request = UUID()
        iconRequest = request
        let darkModeIcon = self.darkModeIcon
        let cacheKey = "\(app.appName)_\(app.appUUID)_\(darkModeIcon ? "dark" : "light")"
        
        if let cachedIcon = IconCacheManager.shared.getIcon(for: cacheKey) {
            self.appIcon = cachedIcon
            self.isLoading = false
            return
        }
        
        appIcon = nil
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
                if let icon = finalIcon {
                    IconCacheManager.shared.setIcon(icon, for: cacheKey)
                }
                guard self.iconRequest == request else { return }
                self.appIcon = finalIcon
                self.isLoading = false
            }
        }
    }
}

private struct ActiveAppDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(Color(red: 0.16, green: 0.84, blue: 0.38))
            .overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1) }
            .frame(width: 7, height: 7)
            .opacity(reduceMotion || !pulse ? 1 : 0.25)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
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
