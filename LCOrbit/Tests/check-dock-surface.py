from pathlib import Path
root=Path(__file__).resolve().parents[2]
s=(root/'LCOrbit/Core/LCOrbitMultitaskUI.m').read_text()
assert 'OrbitDockShouldSuppress(' in s
assert 'WindowDidAddSubview(' in s, 'must handle native Swift addSubview after task launch'
assert 'Replace(UIWindow.class,@"didAddSubview:"' in s
assert 'ApplyDockSurfaceVisibility(NativeDockSurface,BeadMenu() || LCOrbitFloatingMenuSettingsActive())' in s
assert 'SyncNativeDockSurface();' in s[s.index('+ (void)refreshPresentation'):], 'menu switch must sync already-shown dock'
assert 'OriginalShowDock' in s and 'OriginalShowHidden' in s
assert 'removeRunningApp' not in s[s.index('static void SyncNativeDockSurface'):s.index('static void WindowDidAddSubview')], 'never remove running tasks'

dock = (root / 'LiveContainerSwiftUI/MultitaskSupport/MultitaskDockView.swift').read_text()
register = dock.split('public func addRunningAppWithInfo(', 1)[1].split('\n    }', 1)[0]
remove = dock.split('public func removeRunningApp(', 1)[1].split('\n    }', 1)[0]
assert all('isDockEnabled()' not in method for method in (register, remove))
assert 'LCFloatingMenuMultitaskingEnabled() && LCFloatingMenuSwitcherMode() == 0' in dock
assert 'showDock(animated: false)' in dock

settings = (root / 'LiveContainerSwiftUI/Views/Settings/LCFloatingMenuSettingsView.swift').read_text()
native_settings = (root / 'LiveContainerSwiftUI/Views/Settings/LCMultitaskSettingView.swift').read_text()
assert 'if switcherMode == 0 {\n                        NavigationLink("Dock 设置")' in settings
assert 'LCFloatingMenuSetMultitaskingEnabled' not in native_settings
assert 'LCFloatingMenuSetSwitcherMode(1)' not in settings
print('Native Dock surface lifecycle contract: PASS')
