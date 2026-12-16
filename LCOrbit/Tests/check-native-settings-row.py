from pathlib import Path

root = Path(__file__).resolve().parents[2]
settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
native = (root / "LiveContainerSwiftUI/Views/Settings/LCFloatingMenuSettingsView.swift").read_text()
tabs = (root / "LiveContainerSwiftUI/Views/LCTabView.swift").read_text()
bead = (root / "LCFloatingMenu/LCFloatingMenu.m").read_text()
tweaks = (root / "LCOrbit/Core/LCOrbitSharedTweaksViewController.m").read_text()
guest = (root / "LiveContainerSwiftUI/MultitaskSupport/AppSceneViewController.m").read_text()
apps = (root / "LiveContainerSwiftUI/Views/Settings/LCFloatingMenuAppsView.swift").read_text()

assert "NavigationLink(isActive: sharedModel.floatingMenuSettingsLink(in: .settings))" in settings
assert "LCFloatingMenuSettingsView()" in settings
assert 'name: Notification.Name("LCOrbitOpenHostSettings")' not in settings
assert "Form {" in native and '.navigationTitle("微珠设置")' in native
assert "LCFloatingMenuSetPreference" in native
assert "LCOpenFloatingMenuSettings" in bead and "LCOpenFloatingMenuSettings" in tabs
assert "sharedModel.floatingMenuSettingsTab = sharedModel.selectedTab" in tabs
assert native.count(".navigationBarTitleDisplayMode(.inline)") >= 2
assert ".navigationBarHidden(true)" not in native and "UINavigationController(rootViewController:" not in native
assert "postNotificationName:LCOrbitSettingsToolbarDidChangeNotification object:self" in tweaks
assert "publisher(for: .LCOrbitSettingsToolbarDidChange)" in native
assert 'preference("onLeft", default: false)' in native
assert "LCFloatingMenuPrefersLeftEdge()" in guest
assert "name:LCFloatingMenuPlacementDidChangeNotification" in guest
pip_write = apps.split("private func setAutoPiP", 1)[1].split("private func boolean", 1)[0]
assert "apps[index].autoPiP = enabled" in pip_write and "reload" not in pip_write
assert all(text not in bead for text in ("配置与更新", "FMFetchUpdateRelease", "autoCheckUpdate"))
print("Built-in settings navigation and update removal: PASS")
