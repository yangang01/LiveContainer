from pathlib import Path

root = Path(__file__).resolve().parents[2]
settings = (root / "LiveContainerSwiftUI/Views/Settings/LCSettingsView.swift").read_text()
native = (root / "LiveContainerSwiftUI/Views/Settings/LCFloatingMenuSettingsView.swift").read_text()
tabs = (root / "LiveContainerSwiftUI/Views/LCTabView.swift").read_text()
bead = (root / "LCFloatingMenu/LCFloatingMenu.m").read_text()

assert "NavigationLink(isActive: $sharedModel.showFloatingMenuSettings)" in settings
assert "LCFloatingMenuSettingsView()" in settings
assert 'name: Notification.Name("LCOrbitOpenHostSettings")' not in settings
assert "Form {" in native and '.navigationTitle("微珠设置")' in native
assert "LCFloatingMenuSetPreference" in native
assert "LCOpenFloatingMenuSettings" in bead and "LCOpenFloatingMenuSettings" in tabs
assert all(text not in bead for text in ("配置与更新", "FMFetchUpdateRelease", "autoCheckUpdate"))
print("Built-in settings navigation and update removal: PASS")
