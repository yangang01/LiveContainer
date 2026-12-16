#import <UIKit/UIKit.h>

@class UIButton, UIImage, UIViewController, UIWindowScene;

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void LCOrbitStartBuiltIn(void);
FOUNDATION_EXPORT UIButton *LCFloatingMenuCreateReturnBead(void);
FOUNDATION_EXPORT BOOL LCFloatingMenuPrefersLeftEdge(void);
FOUNDATION_EXPORT BOOL LCOrbitConsumeFloatingMenuSettingsRequest(void);
FOUNDATION_EXPORT void LCOrbitBeginFloatingMenuSettings(BOOL resumeVirtualTask);
FOUNDATION_EXPORT void LCOrbitEndFloatingMenuSettings(void);
FOUNDATION_EXPORT BOOL LCOrbitFloatingMenuSettingsActive(void);
FOUNDATION_EXPORT void LCOrbitMarkNativeGuestScene(UIWindowScene *scene);
FOUNDATION_EXPORT NSNotificationName const LCFloatingMenuPlacementDidChangeNotification;
FOUNDATION_EXPORT NSNotificationName const LCOrbitSettingsToolbarDidChangeNotification;
FOUNDATION_EXPORT NSDictionary<NSString *, id> *LCFloatingMenuPreferences(void);
FOUNDATION_EXPORT NSError * _Nullable LCFloatingMenuSetPreference(NSString *key, id value);
FOUNDATION_EXPORT BOOL LCFloatingMenuMultitaskingEnabled(void);
FOUNDATION_EXPORT NSError * _Nullable LCFloatingMenuSetMultitaskingEnabled(BOOL enabled);
FOUNDATION_EXPORT NSInteger LCFloatingMenuSwitcherMode(void);
FOUNDATION_EXPORT NSError * _Nullable LCFloatingMenuSetSwitcherMode(NSInteger mode);
FOUNDATION_EXPORT NSInteger LCFloatingMenuSwitcherPresentation(void);
FOUNDATION_EXPORT NSError * _Nullable LCFloatingMenuSetSwitcherPresentation(NSInteger presentation);
FOUNDATION_EXPORT void LCFloatingMenuResetAppearance(void);
FOUNDATION_EXPORT UIViewController *LCFloatingMenuMakeSettingsDetail(NSString *section);
FOUNDATION_EXPORT NSArray<NSDictionary<NSString *, id> *> *LCFloatingMenuManagedApps(void);
FOUNDATION_EXPORT UIImage * _Nullable LCFloatingMenuManagedAppIcon(NSDictionary<NSString *, id> *app);
FOUNDATION_EXPORT NSInteger LCOrbitAppTopInsetMode(NSString *bundlePath);
FOUNDATION_EXPORT NSError * _Nullable LCOrbitSetAppTopInsetMode(NSString *bundlePath, NSInteger mode);
FOUNDATION_EXPORT BOOL LCOrbitAppAutoPiPEnabled(NSString *bundlePath, BOOL shared);
FOUNDATION_EXPORT NSError * _Nullable LCOrbitSetAppAutoPiP(NSString *bundlePath, BOOL shared, BOOL enabled);
FOUNDATION_EXPORT NSString *LCFloatingMenuHostSettingsIdentifier(void);
FOUNDATION_EXPORT BOOL LCOrbitUIKitDiagnosticsEnabled(void);
FOUNDATION_EXPORT void LCOrbitSetUIKitDiagnosticsEnabled(BOOL enabled);
FOUNDATION_EXPORT NSData *LCOrbitReadDiagnosticLog(BOOL tweakAudit);
FOUNDATION_EXPORT void LCOrbitRefreshTweakAudit(void);
FOUNDATION_EXPORT void LCOrbitClearDiagnosticLog(BOOL tweakAudit);

NS_ASSUME_NONNULL_END
