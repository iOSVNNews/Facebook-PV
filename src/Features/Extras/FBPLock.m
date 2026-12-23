// Facebook behind Face ID. The cover is a window of its own over everything, there before iOS takes
// its picture for the app switcher. The phone's passcode works where the face does not.
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <mach/mach_time.h>

static UIWindow *cover;
static BOOL shut, asking;
static double leftAt, answered;
BOOL FBPLocked(void) { return shut; }

static double clockNow(void) {                    // goes on while the phone sleeps, and nobody can set it back
    static mach_timebase_info_data_t base;
    if (!base.denom) mach_timebase_info(&base);
    return (double)mach_continuous_time() * base.numer / base.denom / 1e9;
}
static NSInteger delay(void) {                    // below zero: no lock
    NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLock];
    return mode.length && ![mode isEqual:@"off"] ? mode.integerValue : -1;
}
static void prove(NSString *why, void (^done)(BOOL yes, BOOL able)) {
    if (asking) return;
    LAContext *lock = [LAContext new];
    if (![lock canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]) { FBPHealthNote(FBPKeyLock,NO,@"máy chưa đặt mật mã"); done(NO,NO); return; }
    asking = YES;
    [lock evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:why reply:^(BOOL yes, NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{ asking = NO; answered = clockNow(); FBPHealthNote(FBPKeyLock,YES,yes ? @"đã mở đúng" : [NSString stringWithFormat:@"chưa mở, mã %ld",(long)error.code]); done(yes,YES); });
    }];
}
static void unlock(void) {
    shut = NO;
    UIWindow *old = cover;
    cover = nil;
    [UIView animateWithDuration:.2 animations:^{ old.alpha = 0; } completion:^(__unused BOOL done) { old.hidden = YES; }];
}
static void ask(void) {
    if (!shut || asking || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    prove(FBPL(@"lock.reason"),^(BOOL yes, BOOL able) {
        if (yes) { unlock(); return; }
        if (able) return;                          // the button asks again
        unlock();                                    // the phone has no passcode any more: there is nothing to ask for
        [FBPToastManager.shared showMessage:FBPL(@"lock.nopasscode") success:NO];
    });
}

@interface FBPLockPage : UIViewController
@end
@implementation FBPLockPage
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:.05 green:.055 blue:.075 alpha:1];
    UIImageView *sign = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:52 weight:UIImageSymbolWeightSemibold]]];
    sign.tintColor = FBPTintColor();
    UILabel *title = [UILabel new];
    title.text = FBPL(@"lock.shut"); title.font = FBPFont(26,UIFontWeightBold); title.textColor = UIColor.whiteColor; title.textAlignment = NSTextAlignmentCenter;
    UIButtonConfiguration *c = UIButtonConfiguration.filledButtonConfiguration;
    c.attributedTitle = [[NSAttributedString alloc] initWithString:FBPL(@"lock.open") attributes:@{ NSFontAttributeName:FBPFont(20,UIFontWeightSemibold) }];
    c.image = [UIImage systemImageNamed:@"faceid"]; c.imagePadding = 10; c.buttonSize = UIButtonConfigurationSizeLarge;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule; c.baseBackgroundColor = FBPTintColor(); c.baseForegroundColor = UIColor.whiteColor;
    UIButton *button = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(__unused UIAction *x) { ask(); }]];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[sign,title,button]];
    stack.axis = UILayoutConstraintAxisVertical; stack.alignment = UIStackViewAlignmentCenter; stack.spacing = 24;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-20]]];
}
@end

static void hide(void) {                          // everything behind the cover
    if (cover) return;
    UIWindowScene *scene = nil;
    for (UIScene *one in UIApplication.sharedApplication.connectedScenes) if ([one isKindOfClass:UIWindowScene.class] && (!scene || one.activationState == UISceneActivationStateForegroundActive)) scene = (UIWindowScene *)one;
    if (!scene) { FBPHealthNote(FBPKeyLock,NO,@"chưa có cửa sổ để che"); return; }
    for (UIWindow *w in scene.windows) [w endEditing:YES];
    cover = [[UIWindow alloc] initWithWindowScene:scene];
    cover.windowLevel = UIWindowLevelAlert + 500;
    cover.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    cover.rootViewController = [FBPLockPage new];
    cover.accessibilityViewIsModal = YES;
    cover.hidden = NO;                             // seen, but not the key window: Facebook keeps that
}
static void arrive(void) {
    if (delay() < 0) { if (cover) unlock(); return; }
    if (!shut && leftAt > 0 && clockNow() - leftAt < delay()) { unlock(); return; }
    if (!shut && leftAt <= 0) return;              // only a call or the control centre came over it
    shut = YES;
    hide();
    // Closing the question makes the app active again: asking at once would never end. The button is there.
    if (clockNow() - answered > 1.5) ask();
}
void FBPLockTry(void) { shut = YES; hide(); ask(); }
void FBPLockStart(void) {
    shut = delay() >= 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
        if (delay() < 0) return;
        if (!shut) leftAt = clockNow();
        hide();
    }];
    for (NSString *name in @[UISceneWillEnterForegroundNotification,UISceneDidActivateNotification])
        [center addObserverForName:name object:nil queue:nil usingBlock:^(__unused NSNotification *note) { if (shut) hide(); }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { if (!asking) arrive(); leftAt = 0; }];
}
void FBPLockChoose(NSString *value, dispatch_block_t done) {
    if ([value isEqual:[FBPPrefs.shared stringForKey:FBPKeyLock]]) return;
    prove(FBPL(@"lock.change"),^(BOOL yes, BOOL able) {
        if (!able) { [FBPToastManager.shared showMessage:FBPL(@"lock.nopasscode") success:NO]; return; }
        if (!yes) return;
        [FBPPrefs.shared setString:value forKey:FBPKeyLock];
        [FBPPrefs.shared commit];
        FBPTraceLine(@"khoá: %@",value);
        done();
    });
}
