#import "DecoratedAppSceneViewController.h"
#import "LiveContainerSwiftUI-Swift.h"
#import "AppSceneViewController.h"
#import "UIKitPrivate+MultitaskSupport.h"
#import "VirtualWindowsHostView.h"
#import "../../LiveContainer/Localization.h"
#import "utils.h"

@interface DecoratedAppSceneViewController()
@property(nonatomic) NSString* dataUUID;
@property(nonatomic) BOOL didFinishLaunching;
@property(nonatomic) BOOL didExit;
@property(nonatomic) bool isAppTerminationRequested;
@end

@implementation DecoratedAppSceneViewController
- (instancetype)initWindowName:(NSString*)windowName bundleId:(NSString*)bundleId dataUUID:(NSString*)dataUUID rootVC:(UIViewController*)rootVC {
    self = [super initWithNibName:nil bundle:nil];
    MultitaskDockManager *dock = MultitaskDockManager.shared;
    VirtualWindowsHostView *hostView = dock.windowHostingView;
    self.view = [[UIView alloc] initWithFrame:hostView.bounds];
    self.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.clipsToBounds = YES;
    self.title = windowName;
    _dataUUID = dataUUID;

    [rootVC addChildViewController:self];
    [hostView addSubview:self.view];
    hostView.hidden = NO;
    [self didMoveToParentViewController:rootVC];

    _appSceneVC = [[AppSceneViewController alloc] initWithBundleId:bundleId dataUUID:dataUUID delegate:self];
    if (_appSceneVC) {
        [self addChildViewController:_appSceneVC];
        UIView *guestView = _appSceneVC.view;
        guestView.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:guestView];
        [NSLayoutConstraint activateConstraints:@[
            [guestView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
            [guestView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
            [guestView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
            [guestView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
        ]];
        [_appSceneVC didMoveToParentViewController:self];
    }
    [dock addRunningApp:windowName appUUID:dataUUID view:self.view];
    return self;
}

- (void)closeWindow {
    if (_isAppTerminationRequested) return;
    if (_didExit) {
        [MultitaskDockManager.shared removeRunningApp:self.dataUUID];
        [self removeGuestView];
        return;
    }
    _isAppTerminationRequested = true;
    if (!_didFinishLaunching) return;
    [self terminateGuest];
}

- (void)reconcilePendingClose {
    if (!_isAppTerminationRequested || _didExit) return;
    if (_didFinishLaunching && _appSceneVC && !_appSceneVC.isAppRunning) {
        [_appSceneVC appTerminationCleanUp];
    } else {
        _isAppTerminationRequested = NO;
    }
}

- (void)terminateGuest {
    if ([_appSceneVC isAppRunning]) {
        [_appSceneVC terminate];
    } else {
        [_appSceneVC appTerminationCleanUp];
    }
}

- (void)minimizeWindowPiP {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.view.alpha = 0;
    } completion:^(BOOL finished) {
        self.view.hidden = YES;
    }];
}

- (void)unminimizeWindowPiP {
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        self.view.hidden = NO;
        self.view.alpha = 1;
    } completion:nil];
}

- (void)appSceneVCAppDidExit:(AppSceneViewController*)vc {
    if (_didExit) return;
    _didExit = YES;
    BOOL skipTerminationScreen = [NSUserDefaults.lcSharedDefaults boolForKey:@"LCSkipTerminatedScreen"];
    BOOL isManual = _isAppTerminationRequested;
    if(isManual || skipTerminationScreen) {
        
        MultitaskDockManager *dock = [MultitaskDockManager shared];
        [dock removeRunningApp:self.dataUUID];
        
        [self removeGuestView];

        if(skipTerminationScreen) {
            [MultitaskRelaunchManager scheduleRelaunchIfNeededWithBundleId:self.appSceneVC.bundleId dataUUID:self.dataUUID isManualTermination:isManual];
        }
    } else {
        UILabel *label = [UILabel new];
        label.numberOfLines = 0;
        label.text = [NSString stringWithFormat:@"%@\n%@", self.title, @"lc.multitaskAppWindow.appTerminated".loc];
        label.textAlignment = NSTextAlignmentCenter;
        UIButton *reopen = [UIButton buttonWithType:UIButtonTypeSystem];
        [reopen setTitle:@"lc.multitask.reopen".loc forState:UIControlStateNormal];
        [reopen addTarget:self action:@selector(reopenGuest) forControlEvents:UIControlEventTouchUpInside];
        UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
        [back setTitle:@"lc.multitask.returnToContainer".loc forState:UIControlStateNormal];
        [back addTarget:self action:@selector(leaveEndedGuest) forControlEvents:UIControlEventTouchUpInside];
        UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[label, reopen, back]];
        actions.axis = UILayoutConstraintAxisVertical;
        actions.spacing = 12;
        actions.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:actions];
        [NSLayoutConstraint activateConstraints:@[
            [actions.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
            [actions.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
            [actions.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor]
        ]];
    }
}

- (void)leaveEndedGuest {
    [MultitaskDockManager.shared returnToAppList];
    [self closeWindow];
}

- (void)reopenGuest {
    NSString *bundle = self.appSceneVC.bundleId;
    NSString *container = self.dataUUID;
    UIViewController *presenter = self.parentViewController;
    [self leaveEndedGuest];
    dispatch_async(dispatch_get_main_queue(), ^{
        [MultitaskRelaunchManager reopenBundle:bundle container:container presenter:presenter];
    });
}

- (void)removeGuestView {
    self.appSceneVC.delegate = nil;
    [self willMoveToParentViewController:nil];
    [self.view removeFromSuperview];
    [self removeFromParentViewController];
}

- (void)appSceneVC:(AppSceneViewController*)vc didInitializeWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.didFinishLaunching = YES;
        if(error) {
            UIViewController *rootVC = self.parentViewController;
            if (self.appSceneVC) {
                [vc appTerminationCleanUp];
            } else {
                [MultitaskDockManager.shared removeRunningApp:self.dataUUID];
                [self removeGuestView];
            }
            if (self.isAppTerminationRequested) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"lc.common.error".loc message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.ok".loc style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"lc.common.copy".loc style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                UIPasteboard.generalPasteboard.string = error.localizedDescription;
            }]];
            [rootVC presentViewController:alert animated:YES completion:nil];
        } else {
            [MultitaskDockManager.shared taskPresentationChanged];
            if (self.isAppTerminationRequested) {
                [self terminateGuest];
            } else if (self.pidAvailableHandler) {
                self.pidAvailableHandler(@(vc.pid), nil);
            }
        }
    });
}

- (void)appSceneVCWillActivateScene:(AppSceneViewController *)vc {
    // Set up initial settings such as frame, safe area, etc
    [self appSceneVC:vc didUpdateFromSettings:vc.presenter.scene.settings.mutableCopy transitionContext:nil lifecycleActionType:0];
}

- (void)appSceneVC:(AppSceneViewController*)vc didUpdateFromSettings:(UIMutableApplicationSceneSettings *)baseSettings transitionContext:(id)newContext lifecycleActionType:(uint32_t)actionType {
    [self.appSceneVC updateSettingsWithBlock:^(UIMutableApplicationSceneSettings *settings) {
        settings.userInterfaceStyle = baseSettings.userInterfaceStyle;
        settings.interfaceOrientation = baseSettings.interfaceOrientation;
        settings.deviceOrientation = baseSettings.deviceOrientation;
        settings.foreground = YES;
        
        [self applySafeAreaToSettings:settings];
        CGSize size = self.view.bounds.size;

        if(UIInterfaceOrientationIsLandscape(baseSettings.interfaceOrientation)) {
            settings.frame = CGRectMake(0, 0, size.height, size.width);
        } else {
            settings.frame = CGRectMake(0, 0, size.width, size.height);
        }
    }];
}

- (void)applySafeAreaToSettings:(UIMutableApplicationSceneSettings *)settings {
    settings.peripheryInsets = self.view.window.safeAreaInsets;
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPad) {
        settings.safeAreaInsetsPortrait = LCUIEdgeInsetsRotateToOrientation(settings.peripheryInsets, UIApp.statusBarOrientation);
    } else {
        settings.safeAreaInsetsPortrait = settings.peripheryInsets;
    }
}

- (void)refreshGuestSafeArea {
    if (!self.appSceneVC.contentView) return;
    self.appSceneVC.shouldSkipDebounceOnce = YES;
    [self.appSceneVC updateFrameWithSettingsBlock:^(UIMutableApplicationSceneSettings *settings) {
        [self applySafeAreaToSettings:settings];
    }];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self refreshGuestSafeArea];
}
@end
