from pathlib import Path

root = Path(__file__).resolve().parents[2]
settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
native = (root / "LiveContainerSwiftUI/Views/Settings/LCFloatingMenuSettingsView.swift").read_text()
tabs = (root / "LiveContainerSwiftUI/Views/LCTabView.swift").read_text()
bead = (root / "LCFloatingMenu/LCFloatingMenu.m").read_text()
tweaks = (root / "LCOrbit/Core/LCOrbitSharedTweaksViewController.m").read_text()
guest = (root / "LiveContainerSwiftUI/MultitaskSupport/AppSceneViewController.m").read_text()
guest_window = (root / "LiveContainerSwiftUI/MultitaskSupport/MultitaskAppWindow.swift").read_text()
shared = (root / "LiveContainerSwiftUI/Utilities/Shared.swift").read_text()
apps = (root / "LiveContainerSwiftUI/Views/Settings/LCFloatingMenuAppsView.swift").read_text()
modules = (root / "LiveContainerSwiftUI/Views/LCTweaksView.swift").read_text()
diagnostics = (root / "LiveContainerSwiftUI/Views/Settings/LCOrbitDiagnosticsView.swift").read_text()

assert "NavigationLink(isActive: sharedModel.floatingMenuSettingsLink(in: .settings))" in settings
assert "LCFloatingMenuSettingsView()" in settings
assert 'name: Notification.Name("LCOrbitOpenHostSettings")' not in settings
assert "Form {" in native and '.navigationTitle("微珠设置")' in native
assert "LCFloatingMenuSetPreference" in native
assert "LCOpenFloatingMenuSettings" in bead and "LCOpenFloatingMenuSettings" in tabs
assert "sharedModel.openFloatingMenuSettings(in: sharedModel.selectedTab)" in tabs
assert "LCOrbitConsumeFloatingMenuSettingsRequest()" in tabs
assert 'launchGuestPath:@"ui" uuid:nil' in bead
assert "FMSettingsRootController" not in bead
assert "LCFloatingSettingsLifecycle" in native
assert native.count(".navigationBarTitleDisplayMode(.inline)") >= 2
assert ".navigationBarHidden(true)" not in native and "UINavigationController(rootViewController:" not in native
assert "postNotificationName:LCOrbitSettingsToolbarDidChangeNotification object:self" in tweaks
assert "publisher(for: .LCOrbitSettingsToolbarDidChange)" in native
assert 'preference("onLeft", default: false)' in native
assert "LCFloatingMenuPrefersLeftEdge()" in guest
assert "name:LCFloatingMenuPlacementDidChangeNotification" in guest
assert 'NavigationLink("微珠快捷列表")' in native and "autoPiP" not in apps
assert 'NavigationLink("共享模块")' in modules and 'detail("共享 Tweaks"' not in native
assert 'NavigationLink("诊断")' in settings and "LCOrbitSetUIKitDiagnosticsEnabled" in diagnostics
assert "LCOrbitReadDiagnosticLog(log.isAudit)" in diagnostics
assert "ToolbarItemGroup(placement: .navigationBarTrailing)" in native
assert "加载共享微珠 dylib" not in bead
assert all(text not in bead for text in ("配置与更新", "FMFetchUpdateRelease", "autoCheckUpdate"))
print("Built-in settings navigation and update removal: PASS")

footer = bead.split("- (void)buildAppFooter:(UIView *)glass {", 1)[1].split("\n}", 1)[0]
route = bead.split("- (void)openSettingsInScene:(UIWindowScene *)scene {", 1)[1].split("\n}", 1)[0]
assert footer.count('NSStringFromSelector(@selector(openSettings))') == 1
assert footer.index('@"微珠设置"') > footer.index('@"收起菜单"')
assert "[tap requireGestureRecognizerToFail:hold]" in bead
assert "hold.cancelsTouchesInView=YES;" in guest
assert route.index("self.isOpen=NO;") < route.index('postNotificationName:@"LCOpenFloatingMenuSettings"')
assert route.index("FMHasPendingHostSettingsRequest(defaults)") < route.index("launchGuestPath:")
assert "floatingMenuSettingsTab == nil, !LCOrbitFloatingMenuSettingsActive()" in shared
assert "model.floatingSettingsNativeGuest == nil" in guest_window
print("Settings shortcuts share the native route and reject duplicate requests: PASS")

decorated = (root / "LiveContainerSwiftUI/MultitaskSupport/DecoratedAppSceneViewController.m").read_text()
close = decorated.split("- (void)closeWindow {", 1)[1].split("\n}", 1)[0]
exit_handler = decorated.split("- (void)appSceneVCAppDidExit:", 1)[1].split("\n}", 1)[0]
assert "self.skipTerminationAnimation |= LCOrbitFloatingMenuSettingsActive()" in close
assert "if(self.skipTerminationAnimation || LCOrbitFloatingMenuSettingsActive()" in exit_handler
assert exit_handler.index("[self.view removeFromSuperview];") < exit_handler.index("UIViewAnimationOptionTransitionCurlUp")
print("Guest exit skips the curl animation while settings is open: PASS")
