#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void LCOrbitStartBuiltIn(void);
FOUNDATION_EXPORT BOOL LCOrbitUsesBuiltInSwitcher(void);
FOUNDATION_EXPORT BOOL LCOrbitIsMultitaskingEnabled(void);
FOUNDATION_EXPORT BOOL LCOrbitHasPendingSettingsRequest(void);
FOUNDATION_EXPORT BOOL LCOrbitConsumeSettingsRequest(void);
FOUNDATION_EXPORT UINavigationController *LCOrbitMakeSettingsNavigation(UIViewController *(^makeWindowSettings)(void));
FOUNDATION_EXPORT void LCOrbitEndSettingsNavigation(UINavigationController *navigation);

NS_ASSUME_NONNULL_END
