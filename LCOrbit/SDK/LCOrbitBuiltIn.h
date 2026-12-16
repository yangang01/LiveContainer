#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void LCOrbitStartBuiltIn(void);
FOUNDATION_EXPORT UIButton *LCFloatingMenuCreateReturnBead(void);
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

NS_ASSUME_NONNULL_END
