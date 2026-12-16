from pathlib import Path

root = Path(__file__).resolve().parents[2]
settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
native = (root / "LiveContainerSwiftUI/Views/Settings/LCFloatingMenuSettingsView.swift").read_text()
tabs = (root / "LiveContainerSwiftUI/Views/LCTabView.swift").read_text()
bead = (root / "LCFloatingMenu/LCFloatingMenu.m").read_text()
tweaks = (root / "LCOrbit/Core/LCOrbitSharedTweaksViewController.m").read_text()
guest = (root / "LiveContainerSwiftUI/MultitaskSupport/AppSceneViewController.m").read_text()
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
