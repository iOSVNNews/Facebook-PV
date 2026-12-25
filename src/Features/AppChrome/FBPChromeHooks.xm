// App chrome: settings entry points, tab-bar tracking, launch bootstrap.

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPHeaders.h"
#import "FBPTrace.h"
#import "FBPResources.h"
#import "FBPSettingsController.h"
#import "FBPUpdateChecker.h"
#import "FBPCacheCleaner.h"
#import "FBPSheet.h"
#import "FBPToast.h"
#import "FBPWallpaper.h"
#import "FBPExtras.h"
#import "FBPSystemUpdate.h"
#import "FBPInk.h"
#import "FBPTitle.h"
#import "FBPScreens.h"
#import "FBPFaces.h"

#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - Settings gesture

@interface FBPSettingsGesture : UILongPressGestureRecognizer
@end
@implementation FBPSettingsGesture
@end

@interface FBPSettingsTarget : NSObject
@end

@implementation FBPSettingsTarget

+ (instancetype)shared {
    static FBPSettingsTarget *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[self alloc] init]; });
    return shared;
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) return;

    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc]
        initWithStyle:UIImpactFeedbackStyleMedium];
    [feedback impactOccurred];

    [FBPSettingsController presentFromViewController:
        recognizer.view._viewControllerForAncestor];
}

@end

/// Long press on any tab opens settings — the tweak has no home screen icon, so
/// this is the only always-available entry point.
static void FBPAttachSettingsGesture(UIView *view) {
    if (!view) return;
    for (UIGestureRecognizer *recognizer in view.gestureRecognizers) {
        if ([recognizer isKindOfClass:FBPSettingsGesture.class]) return;
    }
    FBPSettingsGesture *gesture =
        [[FBPSettingsGesture alloc] initWithTarget:FBPSettingsTarget.shared
                                            action:@selector(handleLongPress:)];
    gesture.minimumPressDuration = 0.5;
    gesture.cancelsTouchesInView = NO;
    [view addGestureRecognizer:gesture];
}

#pragma mark - Tab bar

%group FBPTabBar

%hook FBTabBarContainerView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBTabBarContainerView.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
    FBPBarLayout(self);
}

%end

%hook FBTabBarItemDefaultView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBTabBarItemDefaultView.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
}

%end

%end // FBPTabBar

#pragma mark - Liquid glass tab bar

// Facebook paints the floating bar's capsule on the view it wraps the bar in:
// that view carries the fill, the hairline border and the corner radius that
// clips whatever sits inside it, so the glass goes there and the capsule shape
// costs nothing. The selection pill behind it is Facebook's own, built when a
// flag of theirs is set, so it is asked for rather than drawn here.
static const NSInteger kFBPTabBarGlassTag = 0x46424C47;
static const void *kFBPSavedBarFill   = &kFBPSavedBarFill;
static const void *kFBPSavedBarBorder = &kFBPSavedBarBorder;

// Clear glass over a white post left the white signs unreadable. The regular kind blurs what
// is under it, and a shade of the theme's own keeps the signs apart from it.
static const void *kFBPBarEffect = &kFBPBarEffect;
static void FBPShadeBar(UIVisualEffectView *glass, BOOL on) {
    if (!glass) return;
    NSArray *mine = objc_getAssociatedObject(glass, kFBPBarEffect);     // ours, and what was there
    if (!on) {
        if (!mine) return;
        glass.effect = mine[1] == NSNull.null ? nil : mine[1];
        glass.contentView.backgroundColor = nil;
        objc_setAssociatedObject(glass, kFBPBarEffect, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIColor *(^shade)(CGFloat, CGFloat) = ^UIColor *(CGFloat dark, CGFloat light) {
        return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            BOOL night = traits.userInterfaceStyle == UIUserInterfaceStyleDark;
            return [UIColor colorWithWhite:night ? 0.04 : 1 alpha:night ? dark : light];
        }];
    };
    // Liquid LS changes what the bar is made of too.
    BOOL ls = FBPLiquidLS();
    // What the view hands back is a copy of what it was given, never the same object. Asked for
    // that object, the bar got new glass at every layout, and glass that is made anew comes up
    // from nothing: it blinked. It is given again only when Facebook really put its own there.
    UIVisualEffect *now = glass.effect;
    static char triesKey;
    int tries = [objc_getAssociatedObject(glass, &triesKey) intValue];
    BOOL theirs = mine && [mine[2] boolValue] == ls && (!now || (now != mine[0] && ![now isEqual:mine[0]])) &&
                  (!now || ![now isKindOfClass:[mine[0] class]] || (now != mine[3] && ![now isEqual:mine[3]] && tries < 3));
    if (theirs) {
        objc_setAssociatedObject(glass, &triesKey, @(tries + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static int told;
        if (told++ < 6) FBPTraceLine(@"glass: thanh tab được đặt lại kính, lần %d", tries + 1);
    }
    if (!mine || theirs || [mine[2] boolValue] != ls) {
        Class cls = NSClassFromString(@"UIGlassEffect");
        if (![cls respondsToSelector:@selector(effectWithStyle:)]) return;
        id effect = ((id (*)(id, SEL, NSInteger))objc_msgSend)(cls, @selector(effectWithStyle:), ls ? 1 : 0);
        if (![effect isKindOfClass:UIVisualEffect.class]) return;
        id before = mine ? mine[1] : (now ?: (id)NSNull.null);
        glass.effect = effect;
        objc_setAssociatedObject(glass, kFBPBarEffect, @[effect, before, @(ls), glass.effect ?: effect],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // The whole shade lies on the glass; a part of it used to be the glass's own tint.
        glass.contentView.backgroundColor = ls ? shade(.40, .40) : shade(.55, .55);
    }
    FBPLSRim(glass);
    if (ls) { glass.layer.cornerRadius = glass.bounds.size.height / 2; glass.layer.cornerCurve = kCACornerCurveContinuous; }
    // The shade is no part of the glass and would show its square corners.
    CGFloat radius = glass.bounds.size.height / 2;
    if (glass.contentView.layer.cornerRadius != radius) {
        glass.contentView.layer.cornerRadius = radius;
        glass.contentView.layer.cornerCurve = kCACornerCurveContinuous;
    }
}
static void FBPShadeCapsule(UIView *capsule, BOOL on) {
    for (UIView *child in capsule.subviews)
        if ([child isKindOfClass:UIVisualEffectView.class] && !child.hidden &&
            child.bounds.size.width >= capsule.bounds.size.width * .85 &&
            child.bounds.size.height >= capsule.bounds.size.height * .8) FBPShadeBar((UIVisualEffectView *)child, on);
}

static void FBPApplyTabBarGlass(UIView *bar) {
    UIView *capsule = bar.superview;
    if (!capsule) return;
    UIVisualEffectView *glass =
        (UIVisualEffectView *)[capsule viewWithTag:kFBPTabBarGlassTag];

    if ((!FBPEnabled(FBPKeyGlassTabBar) && !FBPSurfaceGlass()) || UIAccessibilityIsReduceTransparencyEnabled()) {
        FBPShadeCapsule(capsule, NO);
        if (!glass) return;
        [glass removeFromSuperview];
        id fill = objc_getAssociatedObject(capsule, kFBPSavedBarFill);
        NSNumber *border = objc_getAssociatedObject(capsule, kFBPSavedBarBorder);
        capsule.backgroundColor = (fill == NSNull.null) ? nil : fill;
        capsule.layer.borderWidth = border.doubleValue;
        objc_setAssociatedObject(capsule, kFBPSavedBarFill, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(capsule, kFBPSavedBarBorder, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    // iOS 26 and later only: below it there is no glass to ask for, and an
    // imitation would read worse than the bar Facebook already draws.
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (!glassClass) return;

    SEL pillOnGlass = NSSelectorFromString(@"setUsesLiquidGlassBackground:");
    if ([bar respondsToSelector:pillOnGlass]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(bar, pillOnGlass, YES);
    }

    if (!glass) {
        // Respect an existing floating background supplied by the app.
        for (UIView *child in capsule.subviews)
            if ([child isKindOfClass:UIVisualEffectView.class] && !child.hidden &&
                ((UIVisualEffectView *)child).effect &&
                child.bounds.size.width >= capsule.bounds.size.width * .85) {
                FBPShadeCapsule(capsule, YES);
                return;
            }
        UIVisualEffect *effect = FBPGlassMaterial();
        if (![effect isKindOfClass:UIVisualEffect.class]) return;
        objc_setAssociatedObject(capsule, kFBPSavedBarFill,
                                 capsule.backgroundColor ?: (id)NSNull.null,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(capsule, kFBPSavedBarBorder,
                                 @(capsule.layer.borderWidth),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        glass = [[FBPShadedGlass alloc] initWithEffect:effect];
        glass.tag = kFBPTabBarGlassTag;
        glass.userInteractionEnabled = NO;
        glass.autoresizingMask =
            UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [capsule insertSubview:glass atIndex:0];
    }
    glass.frame = capsule.bounds;
    capsule.backgroundColor = UIColor.clearColor;
    capsule.layer.borderWidth = 0.0;
    FBPShadeCapsule(capsule, YES);
}

// iOS 26+ liquid-glass tab bars. The classic FBTabBarContainerView /
// FBTabBarItemDefaultView hooks above still fire on older builds; these cover the
// new floating-pill and native-glass bars that replaced them, so long-press keeps
// working across iOS versions.
%group FBPLiquidTabBar

%hook FBFloatingTabBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBFloatingTabBar.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
    FBPApplyTabBarGlass(self);
}

%end

%hook FBNativeTabBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBNativeTabBar.layoutSubviews");
    %orig;
    FBPAttachSettingsGesture(self);
    FBPBarLayout(self);
    FBPDockedBar((UIView *)self);
}

%end

%end // FBPLiquidTabBar

// The tab bar slides away as the user scrolls; the toast stack follows it so a
// progress pill never sits over content or floats in empty space.
%group FBPTabBarOffset

%hook FBTabBarAndContentViewController

- (void)setTabBarViewOffsetFraction:(double)fraction animationKind:(NSUInteger)kind {
    FBPTraceFire("chrome.FBTabBarAndContentViewController.setTabBarViewOffsetFraction");
    %orig;
    [NSNotificationCenter.defaultCenter
        postNotificationName:FBPTabBarVisibilityDidChangeNotification
                      object:nil
                    userInfo:@{FBPTabBarFractionKey : @(fraction)}];
}

%end

%end // FBPTabBarOffset

#pragma mark - Facebook settings button

/// Facebook's own settings button also offers Facebook VN settings, so the tweak is
/// reachable from where a user would look for settings anyway.
static void FBPInterceptSettingsButton(UIView *root) {
    UIView *button = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    while (queue.count && visited < 400) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited += 1;
        if ([candidate.accessibilityIdentifier isEqualToString:FBPAXNavSettingsButton]) {
            button = candidate;
            break;
        }
        [queue addObjectsFromArray:candidate.subviews];
    }
    if (button) FBPAttachSettingsGesture(button);
}

#pragma mark - Top "facebook" wordmark

/// Breadth-first search under @c root for the first view the block accepts,
/// bounded so a layout pass never walks an unbounded tree.
static UIView *FBPFirstViewWhere(UIView *root, NSInteger limit,
                                 BOOL (^test)(UIView *candidate)) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    while (queue.count && visited < limit) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited += 1;
        if (test(candidate)) return candidate;
        [queue addObjectsFromArray:candidate.subviews];
    }
    return nil;
}

/// Is this the top "facebook" wordmark? Two tests, because the bar differs by
/// OS: an accessibility identifier containing "wordmark" (the app ships both
/// "facebook-wordmark" and "fb-nav-header-wordmark", neither translated), or
/// else an image view labelled Facebook and shaped like the wordmark. Neither
/// test alone finds it on both the iOS 18 bar and the newer one.
static BOOL FBPIsWordmarkView(UIView *candidate) {
    NSString *identifier = candidate.accessibilityIdentifier;
    if (identifier.length &&
        [identifier.lowercaseString containsString:@"wordmark"]) {
        return YES;
    }
    if (![candidate isKindOfClass:UIImageView.class]) return NO;
    if (![candidate.accessibilityLabel isEqualToString:@"Facebook"]) return NO;
    CGSize size = candidate.bounds.size;
    return size.width > size.height && size.height > 0 && size.height <= 60;
}

/// What the top bar holds when the wordmark is not in it. Diagnostic builds
/// only, once per launch, for a phone that cannot be attached to.
static void FBPReportWordmarkMiss(UIView *bar) {
#if FBP_DIAG
    static BOOL reported = NO;
    if (reported) return;
    reported = YES;

    UIView *root = bar.window ?: bar;
    FBPDiag(@"wordmark", @"not found · bar %@ frame=%@ hidden=%d · window=%d",
            NSStringFromClass(bar.class), NSStringFromCGRect(bar.frame),
            bar.hidden, bar.window != nil);

    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger visited = 0;
    NSInteger printed = 0;
    while (queue.count && visited < 1200 && printed < 40) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited += 1;
        [queue addObjectsFromArray:candidate.subviews];

        // Only what could plausibly be the wordmark: something named, or any
        // image view sitting in the top bar's band of the screen.
        BOOL named = candidate.accessibilityIdentifier.length > 0 ||
                     candidate.accessibilityLabel.length > 0;
        BOOL image = [candidate isKindOfClass:UIImageView.class];
        if (!named && !image) continue;
        CGRect inWindow = [candidate convertRect:candidate.bounds toView:nil];
        if (CGRectGetMinY(inWindow) > 160) continue;

        printed += 1;
        FBPDiag(@"wordmark", @"  %@ id=%@ label=%@ frame=%@",
                NSStringFromClass(candidate.class),
                candidate.accessibilityIdentifier ?: @"(nil)",
                candidate.accessibilityLabel ?: @"(nil)",
                NSStringFromCGRect(inWindow));
    }
#endif
}

/// Long press on the top "facebook" wordmark opens Facebook VN settings.
///
/// The wordmark is a decorative @c UIImageView: userInteractionEnabled = NO, no
/// tap action, inside a ComponentKit top bar under FBNavigationBar and wrapped
/// by a plain UIView that does carry interaction. So the gesture goes on that
/// wrapper. The "…view selector" accessibility label older versions matched on
/// does not exist on current builds at all.
///
/// A miss inside the bar widens the search to the whole window rather than
/// giving up: on iOS 26+ the bar still lays out but the wordmark is mounted
/// elsewhere, and this long press is the tweak's main entry point.
///
/// Its own result keeps it off the layout path: while the attached view is
/// still in a window nothing is walked. Only a ComponentKit re-mount costs
/// another walk, and a bar with no wordmark in it is re-examined once a second
/// rather than on every layout pass.
static __weak UIView *gFBPWordmarkTarget = nil;
static __weak UIView *gFBPWordmark = nil;
static CFAbsoluteTime gFBPWordmarkSearchedAt = 0;

static void FBPAttachWordmarkGesture(UIView *bar) {
    UIView *attached = gFBPWordmarkTarget;
    if (attached && attached.window && gFBPWordmark.window) { FBPTitleApply(gFBPWordmark); return; }

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    // Just after the start, and with a word of one's own, the old one must not be seen first.
    static CFAbsoluteTime first = 0;
    if (first == 0) first = now;
    if (now - gFBPWordmarkSearchedAt < (FBPTitleOwn() && now - first < 20 ? .1 : 1.0)) return;
    gFBPWordmarkSearchedAt = now;

    BOOL (^test)(UIView *) = ^BOOL(UIView *candidate) {
        return FBPIsWordmarkView(candidate);
    };

    BOOL inBar = YES;
    UIView *logo = FBPFirstViewWhere(bar, 600, test);
    if (!logo && bar.window) {
        inBar = NO;
        logo = FBPFirstViewWhere(bar.window, 1200, test);
    }
    if (!logo) {
        FBPReportWordmarkMiss(bar);
        return;
    }

    // The image view is non-interactive; its wrapper carries touches and is sized
    // to the wordmark. Fall back to the image view itself if it has no superview.
    UIView *target = logo.superview ?: logo;
    target.userInteractionEnabled = YES;
    FBPAttachSettingsGesture(target);
    gFBPWordmarkTarget = target;
    gFBPWordmark = logo;
    FBPTitleApply(logo);

    static BOOL logged = NO;
    if (!logged) {
        logged = YES;
        FBPTraceLine(@"wordmark attached · %@ · id=%@ · %@",
                     NSStringFromClass(target.class),
                     logo.accessibilityIdentifier ?: @"(nil)",
                     inBar ? @"in bar" : @"elsewhere in window");
    }
}

// The word is known by its name the moment Facebook makes it. Looking for it later, once a
// second, showed "facebook" for a while after each start before the chosen name came.
%group FBPWordmarkMade
%hook UIView
- (void)setAccessibilityIdentifier:(NSString *)name {
    %orig;
    if (name.length < 8 || name.length > 40 || ![name containsString:@"wordmark"] || !FBPTitleOwn() || !NSThread.isMainThread) return;
    self.alpha = 0;
    gFBPWordmark = self;
    __weak UIView *weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{ if (weak.superview) FBPTitleApply(weak); });
}
%end
%end

%group FBPNavLogo

%hook FBNavigationBar

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBNavigationBar.layoutSubviews");
    %orig;
    // FBNavigationBar is not declared as a UIView subclass in the tweak's
    // headers, so cast to reach the view-tree helpers. The hook also runs for the
    // KVO subclass (NSKVONotifying_FBNavigationBar), the live instance on device.
    FBPBarLayout((UIView *)self);
    FBPAttachWordmarkGesture((UIView *)self);
}

%end

%end // FBPNavLogo

// The app header on newer builds. FBNavigationBar still lays out there, but the
// header the user sees — and the one the wordmark is mounted under — is this
// view, so it drives the search too rather than relying on the other bar's
// layout happening to coincide.
%group FBPNavLogoMovable

%hook FBMovableNavigationBarView

- (void)layoutSubviews {
    FBPTraceFire("chrome.FBMovableNavigationBarView.layoutSubviews");
    %orig;
    FBPBarLayout(self);
    FBPAttachWordmarkGesture(self);
}

%end

%end // FBPNavLogoMovable

// A new name is there as soon as the settings close.
static void FBPWatchTitle(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) { if (gFBPWordmark) FBPTitleRefresh(gFBPWordmark); }];
}

// Every colour of Facebook's palette is an entry made here, one value for light and one for dark.
%group FBPInkPalette
%hook DSPColorData
- (id)initWithLightColorRGBAHex:(unsigned long long)light darkColorRGBAHex:(unsigned long long)dark {
    return %orig(FBPInkHex(light,NO),FBPInkHex(dark,YES));
}
%end
%end
// The colours made outside the palette.
%group FBPInkSource
%hook UIColor
+ (UIColor *)colorWithDynamicProvider:(UIColor *(^)(UITraitCollection *))provider {
    if (!provider) return %orig;
    UIColor *(^asked)(UITraitCollection *) = [provider copy];
    // Asked anew each time a colour is used. One found to need no change is never looked at
    // again: 1.2.20 did, for every colour on the screen, and that was felt.
    __block unsigned char plain = 0;
    return %orig(^UIColor *(UITraitCollection *traits) {
        BOOL dark = traits.userInterfaceStyle == UIUserInterfaceStyleDark;
        unsigned char side = dark ? 2 : 1;
        UIColor *was = asked(traits);
        if (plain & side) return was;
        UIColor *now = FBPInkMap(was,dark);
        if (now == was) plain |= side;
        return now;
    });
}
%end
%end

#pragma mark - Launch bootstrap

%group FBPAppDelegate

%hook FBBaseAppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)options {
    FBPTraceFire("chrome.FBBaseAppDelegate.application");

    // Before %orig, not after: the sweep has to finish before Facebook opens
    // its feed and session stores, or it deletes what they are already reading
    // and the feed fails a page or two in. It stages rather than unlinks, so
    // the wait here is a handful of renames, and it decides for itself whether
    // the user's schedule has one owed.
    [FBPCacheCleaner clearCachesAtLaunchIfDue];

    FBPExtrasStart();
    // Ahead of Facebook's first screen, so that one is already built with its glass.
    FBPStartSurfaces();
    FBPScreensStart();
    FBPFacesReady();

    BOOL result = %orig;

    // Check GitHub for a newer release a few seconds in, once the UI has settled
    // (silent unless a newer version the user hasn't seen is available).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [FBPUpdateChecker checkOnLaunch];
    });

    // Facebook's chrome is not up yet at this point; give it a moment before
    // looking for the settings button.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIWindow *window = [FBPToastWindow appKeyWindow];
        if (window) FBPInterceptSettingsButton(window);
    });

    return result;
}

%end

%end // FBPAppDelegate

#pragma mark - Init

%group FBPListSurfaces
%hook UIButton
- (void)didMoveToWindow {
    %orig;
    FBPButtonLayout(self);
}
- (void)layoutSubviews {
    %orig;
    FBPButtonLaidOut(self);
}
- (void)setConfiguration:(UIButtonConfiguration *)configuration {
    UIButtonConfiguration *resolved = FBPButtonConfiguration(self,configuration);
    %orig(resolved);
}
- (void)setBackgroundColor:(UIColor *)color {
    UIColor *resolved = FBPButtonFill(self,color);
    %orig(resolved);
}
- (void)setBackgroundImage:(UIImage *)image forState:(UIControlState)state {
    if (FBPButtonAcceptImage(self,image,state)) { %orig; }
}
%end
%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    CGColorRef resolved = FBPButtonLayerFill(self,color);
    %orig(resolved);
}
%end

// For the log: which button was pressed and what it called. Names from the code only.
%hook UIControl
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) FBPScreensPressed((UIControl *)self,action,target);
    %orig;
}
%end

%hook UIRefreshControl
- (void)layoutSubviews {
    %orig;
    FBPRefreshLayout(self);
}
%end
%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    FBPViewerVisibility(self,YES);
    FBPComposerOpening(self);
}
- (void)viewIsAppearing:(BOOL)animated {
    %orig;
    FBPScreenComing(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    FBPViewerVisibility(self,YES);
    FBPScreenChanged(self);
    FBPScreensAppeared(self);
    FBPSystemUpdateCheck(self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    FBPViewerVisibility(self,NO);
}
%end
%hook UITableView
- (void)layoutSubviews {
    %orig;
    FBPListLayout(self);
}
- (void)didMoveToWindow {
    %orig;
    if (!self.window) FBPListDetached(self);
    else FBPListLayout(self);
}
%end
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    FBPListLayout(self);
}
- (void)didMoveToWindow {
    %orig;
    if (!self.window) FBPListDetached(self);
    else FBPListLayout(self);
}
%end
%end

// Plates drawn as a shape: chips, tiles, wide buttons, cards. Their colour does not go
// through UIView, so it is met here, or a remount flashes grey over the glass.
%group FBPShapeCustom
%hook CKCustomShapeView
- (void)setBackgroundColor:(UIColor *)color {
    UIColor *resolved = FBPSurfaceFill((UIView *)self,color);
    %orig(resolved);
}
%end
%end
%group FBPShapeBorder
%hook _FBRoundedBorderInternalView
- (void)setInnerFillColor:(UIColor *)color {
    UIColor *resolved = FBPSurfaceFill((UIView *)self,color);
    %orig(resolved);
}
%end
%end
%group FBPShapeFill
%hook FBShapeView
- (void)setFillColor:(UIColor *)color {
    UIColor *resolved = FBPSurfaceFill((UIView *)self,color);
    %orig(resolved);
}
%end
%end

// Surfaces presented without a view controller of their own. One group each,
// because not every build of Facebook ships every class.
%group FBPFloatSheet
%hook FBBottomSheetView
- (void)layoutSubviews {
    %orig;
    FBPFloatingLayout((UIView *)self);
}
%end
%end
%group FBPChoiceSheet
%hook FBLightweightBottomSheetViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *plate = ((id (*)(id,SEL))objc_msgSend)(self,@selector(containerView));
    if (![plate isKindOfClass:UIView.class]) return;
    FBPSheetLayout(plate);
    // Its rows are put in a moment later.
    __weak UIView *weak = plate;
    for (int i = 1; i < 4; i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.12 * i * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ if (weak) FBPSheetLayout(weak); });
}
%end
%end
%group FBPArrived
%hook FBSurfaceContainerView
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) FBPSurfaceArrived((UIView *)self);
}
%end
%end
// Rows and pages of components put their contents in while they are laid out.
%group FBPHosts
%hook CKComponentHostingView
- (void)layoutSubviews {
    %orig;
    FBPHostLaidOut((UIView *)self);
}
%end
%end
%group FBPRowHosts
%hook CKComponentRootView
- (void)didAddSubview:(UIView *)view {
    %orig;
    if (![view isKindOfClass:UIVisualEffectView.class]) FBPMounted((UIView *)self);        // our own glass says nothing new
}
%end
%hook FBComponentHostingCollectionViewCell
- (void)layoutSubviews {
    %orig;
    FBPHostLaidOut((UIView *)self);
}
%end
%hook CKCollectionViewCell
- (void)layoutSubviews {
    %orig;
    FBPHostLaidOut((UIView *)self);
}
%end
%end
%group FBPBloksHosts
%hook BKBloksHostingView
- (void)layoutSubviews {
    %orig;
    FBPHostLaidOut((UIView *)self);
}
%end
%end
%group FBPStoryButtons
%hook FBSnacksChromeViewController
- (void)viewDidLayoutSubviews {
    %orig;
    FBPStoryChrome(((UIViewController *)self).viewIfLoaded);
}
%end
%hook FBRichTextLayer
- (void)setAttributedString:(id)words {
    %orig;
    FBPEmojiChanged((CALayer *)self);
}
%end
%end
%group FBPFloatPopover
%hook FBPopoverView
- (void)layoutSubviews {
    %orig;
    FBPFloatingLayout((UIView *)self);
}
%end
%end
%group FBPFloatDialog
%hook FBModalDialogView
- (void)layoutSubviews {
    %orig;
    FBPFloatingLayout((UIView *)self);
}
%end
%end
%group FBPFloatToast
%hook FBToastContainerView
- (void)layoutSubviews {
    %orig;
    FBPFloatingLayout((UIView *)self);
}
%end
%end

// Writing a post. Its strip over the keyboard, its tiles and its foot trade places as the
// keyboard comes and goes, without any list or screen changing.
%group FBPComposerParts
%hook FBComposerView
- (void)layoutSubviews {
    %orig;
    FBPComposerLaidOut((UIView *)self);
}
%end
%end

// The colour of a line between rows; see FBPLineFill.
%group FBPRowLine
%hook FBLineComponentInternalView
- (void)setLineColor:(UIColor *)color {
    UIColor *resolved = FBPLineFill((UIView *)self,color);
    %orig(resolved);
}
%end
%end

%group FBPNotes
%hook FBNotesThoughtBubbleComponentView
- (void)layoutSubviews {
    %orig;
    FBPNoteBubble((UIView *)self);
}
%end
%end
%group FBPDocked
%hook FBTabBar
- (void)layoutSubviews {
    %orig;
    FBPDockedBar((UIView *)self);
}
%end
%end

// Every button of Facebook's newer kind, wherever it is.
%group FBPPlateButtons
%hook FDSTouchStateAnnouncingControl
- (void)layoutSubviews {
    %orig;
    FBPPlateButton((UIView *)self);
    FBPFacesLikeButton((UIView *)self);
}
- (void)setHighlighted:(BOOL)highlighted {
    BOOL let = !highlighted && ((UIControl *)self).isHighlighted;
    %orig;
    if (!let) return;
    // A tap on "Thích" changes the picture alone, without laying the button out again.
    FBPFacesLikeTapped((UIView *)self);
}
%end
%end

static NSInteger FBPReactionKey(id reaction) { return ((NSInteger (*)(id,SEL))objc_msgSend)(reaction,NSSelectorFromString(@"key")); }
static NSString *FBPReactionName(id reaction) { return [reaction respondsToSelector:NSSelectorFromString(@"apiName")] ? ((id (*)(id,SEL))objc_msgSend)(reaction,NSSelectorFromString(@"apiName")) : nil; }
// Where every count under a post and a comment takes its faces from, one picture for each size.
%group FBPFacePictures
%hook FBLocalFeedbackReaction
- (id)faceImage16 { return FBPFacesWrapped(FBPReactionKey(self),FBPReactionName(self),16) ?: %orig; }
- (id)stackedFaceImage16 { return FBPFacesWrapped(FBPReactionKey(self),FBPReactionName(self),16) ?: %orig; }
- (id)faceImage20 { return FBPFacesWrapped(FBPReactionKey(self),FBPReactionName(self),20) ?: %orig; }
- (id)stackedFaceImage20 { return FBPFacesWrapped(FBPReactionKey(self),FBPReactionName(self),20) ?: %orig; }
- (id)faceImage24 { return FBPFacesWrapped(FBPReactionKey(self),FBPReactionName(self),24) ?: %orig; }
- (id)faceImage28 { return FBPFacesWrapped(FBPReactionKey(self),FBPReactionName(self),28) ?: %orig; }
%end
%end

// The bar a comment is written in, of both kinds.
%group FBPReplyParts
%hook FBPReplyView
- (void)didMoveToWindow {
    %orig;
    UIView *bar = (UIView *)self;
    if (!bar.window) return;
    __weak UIView *kept = bar;
    dispatch_async(dispatch_get_main_queue(),^{ UIView *v = kept; if (v) FBPReplyBar(v); });
}
- (void)layoutSubviews {
    %orig;
    FBPReplyBar((UIView *)self);
}
%end
%end
%group FBPReplyOlder
%hook FBCommentComposerView
- (void)layoutSubviews {
    %orig;
    FBPReplyBar((UIView *)self);
}
%end
%end

// The tray of reactions, of both kinds.
%group FBPTrayByKey
%hook FBFeedbackReactionsInputPresenter
- (void)presentReactionsWithAnimationDistance:(double)distance completion:(id)completion {
    %orig;
    FBPFacesShow(self);
}
- (void)presentSimplifiedReactionsWithAnimationDistance:(double)distance completion:(id)completion {
    %orig;
    FBPFacesShow(self);
}
%end
%end
%group FBPTrayByIdent
%hook FBDynamicReactionsInputPresenter
- (void)presentReactionsWithAnimationDistance:(double)distance completion:(id)completion {
    %orig;
    FBPFacesShow(self);
}
%end
%end

%group FBPHomeSwipe
%hook FBSwipeToHomeTabTransitionView
- (id)initWithToTabView:(UIView *)to fromTabView:(UIView *)from andSession:(id)session {
    return %orig(FBPWalledPage(to),FBPWalledPage(from),session);
}
%end
%end

void FBPInitChromeHooks(void) {
    if ([objc_getClass("FBSwipeToHomeTabTransitionView") instancesRespondToSelector:@selector(initWithToTabView:fromTabView:andSession:)]) { FBP_ONCE(gHomeSwipe) { %init(FBPHomeSwipe); } }
    if (objc_getClass("FBNotesThoughtBubbleComponentView")) { FBP_ONCE(gNotes) { %init(FBPNotes); } }
    Class reply = objc_getClass("_TtC22FBCommentComposerSwift41FBCommentComposerWithDrawersComponentView");
    if (reply) { FBP_ONCE(gReply) { %init(FBPReplyParts, FBPReplyView = reply); } }
    if (objc_getClass("FDSTouchStateAnnouncingControl")) { FBP_ONCE(gPlateButtons) { %init(FBPPlateButtons); } }
    if ([objc_getClass("FBLocalFeedbackReaction") instancesRespondToSelector:@selector(stackedFaceImage20)]) { FBP_ONCE(gFacePictures) { %init(FBPFacePictures); } }
    if (objc_getClass("FBCommentComposerView")) { FBP_ONCE(gReplyOlder) { %init(FBPReplyOlder); } }
    if (objc_getClass("FBTabBar")) { FBP_ONCE(gDocked) { %init(FBPDocked); } }
    if (objc_getClass("FBLineComponentInternalView")) { FBP_ONCE(gRowLine) { %init(FBPRowLine); } }
    if (objc_getClass("FBFeedbackReactionsInputPresenter")) { FBP_ONCE(gTrayByKey) { %init(FBPTrayByKey); } }
    if (objc_getClass("FBDynamicReactionsInputPresenter")) { FBP_ONCE(gTrayByIdent) { %init(FBPTrayByIdent); } }
    FBP_ONCE(gInkSource) { FBPInkStart(); %init(FBPInkSource); %init(FBPWordmarkMade); FBPWatchTitle(); }
    if (objc_getClass("DSPColorData")) { FBP_ONCE(gInkPalette) { %init(FBPInkPalette); } }
    if (objc_getClass("FBComposerView")) { FBP_ONCE(gComposerParts) { %init(FBPComposerParts); } }
    if (objc_getClass("CKCustomShapeView")) { FBP_ONCE(gShapeCustom) { %init(FBPShapeCustom); } }
    if (objc_getClass("_FBRoundedBorderInternalView")) { FBP_ONCE(gShapeBorder) { %init(FBPShapeBorder); } }
    if (objc_getClass("FBShapeView")) { FBP_ONCE(gShapeFill) { %init(FBPShapeFill); } }
    Class choices = objc_getClass("FBLightweightBottomSheetViewController");
    Method held = choices ? class_getInstanceMethod(choices,@selector(containerView)) : NULL;
    if (held && method_getTypeEncoding(held)[0] == '@') { FBP_ONCE(gChoices) { %init(FBPChoiceSheet); } }
    if ([objc_getClass("CKComponentHostingView") instancesRespondToSelector:@selector(layoutSubviews)]) { FBP_ONCE(gHosts) { %init(FBPHosts); } }
    if (objc_getClass("CKComponentRootView") && objc_getClass("FBComponentHostingCollectionViewCell") && objc_getClass("CKCollectionViewCell")) { FBP_ONCE(gRowHosts) { %init(FBPRowHosts); } }
    if (objc_getClass("BKBloksHostingView")) { FBP_ONCE(gBloksHosts) { %init(FBPBloksHosts); } }
    if (objc_getClass("FBSurfaceContainerView")) { FBP_ONCE(gArrived) { %init(FBPArrived); } }
    if (objc_getClass("FBSnacksChromeViewController") && objc_getClass("FBRichTextLayer")) { FBP_ONCE(gStoryButtons) { %init(FBPStoryButtons); } }
    if (objc_getClass("FBBottomSheetView")) { FBP_ONCE(gSheet) { %init(FBPFloatSheet); } }
    if (objc_getClass("FBPopoverView")) { FBP_ONCE(gPopover) { %init(FBPFloatPopover); } }
    if (objc_getClass("FBModalDialogView")) { FBP_ONCE(gDialog) { %init(FBPFloatDialog); } }
    if (objc_getClass("FBToastContainerView")) { FBP_ONCE(gToast) { %init(FBPFloatToast); } }
    FBP_ONCE(gListSurfaces) {
        %init(FBPListSurfaces);
        dispatch_async(dispatch_get_main_queue(), ^{ FBPStartSurfaces(); });
    }
    if (objc_getClass("FBTabBarContainerView") ||
        objc_getClass("FBTabBarItemDefaultView")) {
        FBP_ONCE(gTabBar) { %init(FBPTabBar); }
    }

    // iOS 26+ liquid-glass tab bars (present alongside or instead of the classic
    // ones depending on the OS version).
    if (objc_getClass("FBFloatingTabBar") || objc_getClass("FBNativeTabBar")) {
        FBP_ONCE(gLiquidTabBar) { %init(FBPLiquidTabBar); }
    }


    // The offset selector lives on the container controller, not FBTabBar.
    if (objc_getClass("FBTabBarAndContentViewController")) {
        FBP_ONCE(gTabBarOffset) { %init(FBPTabBarOffset); }
    }

    if (objc_getClass("FBBaseAppDelegate")) {
        FBP_ONCE(gAppDelegate) { %init(FBPAppDelegate); }
    }

    // Long-press the top "facebook" wordmark to open Facebook VN settings. The
    // wordmark is a ComponentKit image view inside FBNavigationBar, so re-scan on
    // that bar's layout (it also fires for the NSKVONotifying_ KVO subclass).
    if (objc_getClass("FBNavigationBar")) {
        FBP_ONCE(gNavLogo) { %init(FBPNavLogo); }
    }

    if (objc_getClass("FBMovableNavigationBarView")) {
        FBP_ONCE(gNavLogoMovable) { %init(FBPNavLogoMovable); }
    }
}
