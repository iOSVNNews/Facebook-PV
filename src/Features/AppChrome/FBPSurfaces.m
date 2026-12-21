#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL glass, wallpaper, cards;
static NSUInteger generation;
static BOOL started;
static char ownKey, fillKey, pillKey, seenKey;
BOOL FBPSurfaceGlass(void) { return glass; }
static void scheduleSweep(void);
static void restoreSweep(void);
static void sweepNewCells(UIScrollView *list);
static BOOL glassPanel(UIView *v, int depth);

static BOOL realGlass(void) {
    return glass && !UIAccessibilityIsReduceTransparencyEnabled() && NSClassFromString(@"UIGlassEffect") != nil;
}

UIVisualEffect *FBPGlassMaterial(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    Class cls = NSClassFromString(@"UIGlassEffect");
    SEL sel = @selector(effectWithStyle:);
    if ([cls respondsToSelector:sel]) {
        id effect = ((id (*)(id,SEL,NSInteger))objc_msgSend)(cls,sel,0);
        if ([effect isKindOfClass:UIVisualEffect.class]) return effect;
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
}

// One snapshot per ownership interval. Never overwrite it on a scroll pass.
// If Facebook reconfigured a row in between, its newer style takes priority.
@interface FBPFill : NSObject
@property(nonatomic,weak) UIView *view;
@property(nonatomic,strong) UIColor *before, *after;
@property(nonatomic,strong) UIBackgroundConfiguration *original, *applied;
- (void)restore;
@end
@implementation FBPFill
- (void)restore {
    UIView *v = self.view;
    if (!v) return;
    if (self.applied) {
        if ([[(UITableViewCell *)v backgroundConfiguration] isEqual:self.applied])
            [(UITableViewCell *)v setBackgroundConfiguration:self.original];
    } else if ([v.backgroundColor isEqual:self.after ?: UIColor.clearColor]) v.backgroundColor = self.before;
}
@end

static UIView *newPane(void) {
    UIVisualEffect *material = FBPGlassMaterial();
    UIView *pane = material ? [[UIVisualEffectView alloc] initWithEffect:material] : [UIView new];
    pane.clipsToBounds = YES;
    pane.userInteractionEnabled = NO;
    pane.accessibilityElementsHidden = YES;
    pane.layer.cornerCurve = kCACornerCurveContinuous;
    objc_setAssociatedObject(pane,&ownKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!material) {
        CGFloat alpha = UIAccessibilityIsReduceTransparencyEnabled() ? 1 : (glass ? .66 : .82);
        pane.backgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:alpha];
        pane.layer.borderWidth = glass ? .6 : 0;
        pane.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:.29].CGColor;
    }
    return pane;
}

// ---- Whole-app surfaces -------------------------------------------------
// The same approach as the Zalo mod: a wallpaper under each screen, the app's
// own opaque paint removed (not covered), and system glass put where the paint
// was. Everything is recorded so switching the options off puts it all back.

static NSMutableArray<FBPFill *> *sweptFills;
static NSHashTable<UIView *> *pills, *screenWalls;
static BOOL sweepPending;
static CFTimeInterval lastSweep;

// Screens that draw their own picture, or that must stay as Facebook drew them.
static BOOL excluded(NSString *name) {
    static NSArray *parts;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        parts = @[@"Reel",@"Video",@"Player",@"Story",@"Stories",@"Snacks",@"Photo",@"Camera",@"Call",@"RTC",
                  @"Browser",@"WebView",@"Login",@"Checkpoint",@"Media",@"Theater",@"Lightbox",@"Immersive",
                  @"Inspiration",@"Composer",@"Checkout",@"Payment",@"Map",@"Picker",@"Alert",@"Keyboard"];
    });
    for (NSString *part in parts) if ([name containsString:part]) return YES;
    return NO;
}

static BOOL skipView(UIView *v) {
    if (v.hidden || FBPIsSettingsTable(v) || [v isKindOfClass:FBPWallpaper.class] || [v isKindOfClass:UIVisualEffectView.class] ||
        [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UISwitch.class] || [v isKindOfClass:UISlider.class] ||
        [v isKindOfClass:UISegmentedControl.class] || [v isKindOfClass:UIPickerView.class] ||
        [v isKindOfClass:UIPageControl.class] || objc_getAssociatedObject(v,&ownKey)) return YES;
    NSString *name = NSStringFromClass(v.class);
    if ([name containsString:@"Video"] || [name containsString:@"Player"] || [name containsString:@"Camera"] ||
        [name containsString:@"WebView"] || [name containsString:@"MapView"] || [name containsString:@"Keyboard"]) return YES;
    UIResponder *owner = v.nextResponder;
    return [owner isKindOfClass:UIViewController.class] && excluded(NSStringFromClass(owner.class)) &&
           v.bounds.size.height > .7 * v.window.bounds.size.height;
}

static BOOL rgba(UIColor *color, UIView *v, CGFloat *out) {
    return color && [[color resolvedColorWithTraitCollection:v.traitCollection] getRed:&out[0] green:&out[1] blue:&out[2] alpha:&out[3]];
}

// Paint that is only the page behind the content. A dark fill in light mode (or
// the reverse) is deliberate: a toast, a scrim, an overlay. Leave it alone.
static BOOL pagePaint(UIColor *color, UIView *v) {
    CGFloat c[4];
    if (!rgba(color,v,c) || c[3] < .9) return NO;
    CGFloat hi = MAX(c[0],MAX(c[1],c[2])), lo = MIN(c[0],MIN(c[1],c[2]));
    if (hi - lo >= .065) return NO;
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? hi < .24 : lo > .9;
}

static BOOL greyFill(UIColor *color, UIView *v) {
    CGFloat c[4];
    if (!rgba(color,v,c) || c[3] < .02) return NO;
    if (c[3] < .25) return YES;
    CGFloat hi = MAX(c[0],MAX(c[1],c[2])), lo = MIN(c[0],MIN(c[1],c[2]));
    if (hi - lo >= .08) return NO;
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? hi < .42 : lo > .78;
}

// A replacement is allowed to suppress ONLY the opaque page paint that
// this view previously contributed. Accent colours and unowned views pass.
UIColor *FBPSurfaceFill(UIView *view, UIColor *requested) {
    if ((!wallpaper && !glass) || !requested) return requested;
    FBPFill *entry = objc_getAssociatedObject(view,&fillKey);
    if (!entry.after || [requested isEqual:entry.after]) return requested;
    if (pagePaint(requested,view) || (objc_getAssociatedObject(view,&pillKey) && greyFill(requested,view))) {
        entry.before = requested;
        return entry.after;
    }
    return requested;
}

static void paint(UIView *v, UIColor *color) {
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    if (!entry) {
        entry = [FBPFill new];
        entry.view = v;
        objc_setAssociatedObject(v,&fillKey,entry,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sweptFills addObject:entry];
    }
    if (!entry.after || ![v.backgroundColor isEqual:entry.after]) entry.before = v.backgroundColor;
    entry.after = nil;
    v.backgroundColor = color;
    entry.after = v.backgroundColor;
}

static void clearCellConfiguration(UIView *v) {
    if (![v isKindOfClass:UITableViewCell.class] && ![v isKindOfClass:UICollectionViewCell.class]) return;
    UITableViewCell *cell = (UITableViewCell *)v;
    UIBackgroundConfiguration *config = cell.backgroundConfiguration;
    if (!config || config.customView || !pagePaint(config.backgroundColor,v)) return;
    FBPFill *entry = [FBPFill new];
    entry.view = v;
    entry.original = [config copy];
    UIBackgroundConfiguration *clear = [config copy];
    UIView *table = v.superview;
    while (table && ![table isKindOfClass:UITableView.class]) table = table.superview;
    BOOL grouped = table && ((UITableView *)table).style != UITableViewStylePlain;
    // A menu row, comment or profile header is not a button. Retain the
    // original flat surface and section geometry. Never add an outline.
    clear.backgroundColor = (grouped || cards) ? [config.backgroundColor colorWithAlphaComponent:.62] : UIColor.clearColor;
    clear.backgroundColorTransformer = nil;
    clear.visualEffect = nil;
    cell.backgroundConfiguration = clear;
    entry.applied = cell.backgroundConfiguration;
    [sweptFills addObject:entry];
}

static void removePill(UIView *v) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    [pane removeFromSuperview];
    objc_setAssociatedObject(v,&pillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Never infer a button from a corner radius. A search field may have a
// material backing, but controls and their foregrounds are not containers.
static BOOL textField(UIView *v) {
    if ([v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class] ||
        [v isKindOfClass:UISearchBar.class]) return YES;
    NSString *name = NSStringFromClass(v.class);
    return [name containsString:@"SearchField"] || [name containsString:@"CommentInput"];
}

static BOOL buttonView(UIView *v) {
    if ([v isKindOfClass:UIButton.class]) {
        FBPButtonLayout((UIButton *)v);
        return YES;
    }
    // ComponentKit wrappers can own a real button inside them. The UIButton
    // hook handles that child without adding another backing to its parent.
    return [NSStringFromClass(v.class) containsString:@"Button"];
}

static BOOL pictureInside(UIView *v) {
    for (UIView *child in v.subviews)
        if ([child isKindOfClass:UIImageView.class] && ((UIImageView *)child).image &&
            child.bounds.size.width > .7 * v.bounds.size.width && child.bounds.size.height > .7 * v.bounds.size.height) return YES;
    return NO;
}

static void givePill(UIView *v, CGFloat radius, NSInteger kind) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (!pane) {
        pane = newPane();
        objc_setAssociatedObject(v,&pillKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pills addObject:v];
    }
    pane.tag = kind;
    if (pane.superview != v || v.subviews.firstObject != pane) [v insertSubview:pane atIndex:0];
    if (!CGRectEqualToRect(pane.frame,v.bounds)) pane.frame = v.bounds;
    pane.layer.cornerRadius = radius;
}

// A header that floats over a list must not turn transparent: rows scrolling
// under it would run through its text. Preserve its original fill.
static BOOL floatsOverList(UIView *v) {
    NSArray<UIView *> *siblings = v.superview.subviews;
    NSUInteger at = [siblings indexOfObjectIdenticalTo:v];
    if (at == NSNotFound || v.bounds.size.height > 130) return NO;
    for (NSUInteger i = 0; i < at; i++)
        if ([siblings[i] isKindOfClass:UIScrollView.class] && !siblings[i].hidden &&
            CGRectIntersectsRect(CGRectInset(siblings[i].frame,0,1),v.frame)) return YES;
    return NO;
}

// FBTabBarContainerView and friends hold the whole app, so height decides.
static BOOL isBar(UIView *v) {
    if (v.bounds.size.height > 160) return NO;
    NSString *name = NSStringFromClass(v.class);
    return [name containsString:@"NavigationBar"] || [name containsString:@"TabBar"];
}

// Presented over the screen it came from: its own fill is all that separates its
// text from what is behind.
static BOOL presentedOver(UIViewController *vc) {
    if (!vc.presentingViewController || vc.parentViewController) return NO;
    UIModalPresentationStyle style = vc.modalPresentationStyle;
    return style == UIModalPresentationOverFullScreen || style == UIModalPresentationOverCurrentContext ||
           style == UIModalPresentationCustom || style == UIModalPresentationPopover;
}

static BOOL panelName(NSString *name) {
    return [name containsString:@"BottomSheet"] || [name containsString:@"ActionSheet"] ||
           [name containsString:@"Popover"] || [name containsString:@"Dialog"] ||
           [name containsString:@"Toast"] || [name containsString:@"Tooltip"] || [name containsString:@"ContextMenu"];
}

static BOOL isPanel(UIView *v) {
    if (panelName(NSStringFromClass(v.class))) return YES;
    UIResponder *owner = v.nextResponder;
    return [owner isKindOfClass:UIViewController.class] &&
           (presentedOver((UIViewController *)owner) || panelName(NSStringFromClass(owner.class)));
}

// Pull to refresh: no solid slab over the wallpaper, a glass disc behind the
// spinner. The spinner's own parts are left alone.
void FBPRefreshLayout(UIView *control) {
    if (!sweptFills || !control.window || (!wallpaper && !glass)) return;
    if (wallpaper && pagePaint(control.backgroundColor,control)) paint(control,UIColor.clearColor);
    if (!realGlass() || control.bounds.size.height < 44) { removePill(control); return; }
    UIView *pane = objc_getAssociatedObject(control,&pillKey);
    if (!pane) {
        pane = newPane();
        objc_setAssociatedObject(control,&pillKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pills addObject:control];
    }
    if (pane.superview != control || control.subviews.firstObject != pane) [control insertSubview:pane atIndex:0];
    CGRect disc = CGRectMake(CGRectGetMidX(control.bounds)-20,CGRectGetMidY(control.bounds)-20,40,40);
    if (!CGRectEqualToRect(pane.frame,disc)) pane.frame = disc;
    pane.layer.cornerRadius = 20;
}

// Paint may only go where a wallpaper is underneath. Anywhere else it would
// leave black text on a black window.
static BOOL holdsWall(UIView *v) {
    if (([v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class]) &&
        [[(UITableView *)v backgroundView] isKindOfClass:FBPWallpaper.class]) return YES;
    for (UIView *child in v.subviews) if ([child isKindOfClass:FBPWallpaper.class]) return YES;
    return NO;
}

static void sweepView(UIView *v, CGFloat width, BOOL walled, BOOL inBar, BOOL inPill, int depth) {
    if (depth > 26 || skipView(v) || buttonView(v)) return;
    if ([v isKindOfClass:UIRefreshControl.class]) { FBPRefreshLayout(v); return; }
    BOOL bar = isBar(v);
    if (bar && !realGlass()) return;
    // A sheet or dialog keeps its paint unless glass can take its place.
    if (isPanel(v) && !(realGlass() && glassPanel(v,0))) return;
    BOOL nowBar = inBar || bar;
    walled = walled || holdsWall(v);
    CGSize size = v.bounds.size;
    CGFloat radius = v.layer.cornerRadius;
    UIColor *color = v.backgroundColor;
    BOOL made = objc_getAssociatedObject(v,&pillKey) != nil;
    CGFloat c[4];
    BOOL roundSize = size.height >= 28 && size.height <= 56 && size.width >= 28 && size.width <= width - 8;
    BOOL button = [(UIView *)objc_getAssociatedObject(v,&pillKey) tag] == 1;
    if (made && ((rgba(color,v,c) && c[3] > .02 && !greyFill(color,v)) || (button && (!roundSize || radius < 6)))) {
        removePill(v); made = NO;
    }
    if (realGlass() && textField(v) && !nowBar && !inPill && radius >= 6 && roundSize && (made || greyFill(color,v)) &&
        !v.layer.contents && !pictureInside(v)) {
        // Only text entry controls. Buttons own their glass configuration.
        if (greyFill(color,v)) paint(v,UIColor.clearColor);
        givePill(v,MIN(radius,size.height/2),1);
        made = YES;
    } else if (walled && radius >= 6 && size.height > 56 && size.width >= .4 * width && pagePaint(color,v)) {
        // Large cards keep a light tint so their text stays readable.
        paint(v,[color colorWithAlphaComponent:.55]);
    } else if (walled && radius < 2 && size.height >= 2 && size.width >= 24 && pagePaint(color,v)) {
        if (!nowBar && !(size.width >= .9 * width && floatsOverList(v))) paint(v,UIColor.clearColor);
    }
    if (walled) clearCellConfiguration(v);
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    for (UIView *child in v.subviews.copy)
        if (child != own) sweepView(child,width,walled,nowBar,inPill || made,depth+1);
}

// Glass without wallpaper: leave page paint in place.
static void glassOnly(UIView *v, CGFloat width, int depth) {
    if (depth > 26 || skipView(v) || buttonView(v)) return;
    if ([v isKindOfClass:UIRefreshControl.class]) { FBPRefreshLayout(v); return; }
    if (isBar(v)) return;
    CGSize size = v.bounds.size;
    BOOL made = objc_getAssociatedObject(v,&pillKey) != nil;
    CGFloat c[4];
    if (made && rgba(v.backgroundColor,v,c) && c[3] > .02 && !greyFill(v.backgroundColor,v)) { removePill(v); made = NO; }
    if (textField(v) && v.layer.cornerRadius >= 6 && size.height >= 28 && size.height <= 56 && size.width >= 28 &&
        size.width <= width - 8 && (made || greyFill(v.backgroundColor,v)) && !v.layer.contents && !pictureInside(v)) {
        if (greyFill(v.backgroundColor,v)) paint(v,UIColor.clearColor);
        givePill(v,MIN(v.layer.cornerRadius,size.height/2),1);
        return;
    }
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    for (UIView *child in v.subviews.copy) if (child != own) glassOnly(child,width,depth+1);
}

static void installWall(UIViewController *vc) {
    UIView *root = vc.viewIfLoaded;
    if (!root.window || FBPIsSettingsTable(root)) return;
    CGSize screen = root.window.bounds.size;
    if (root.bounds.size.width < .92 * screen.width || root.bounds.size.height < .6 * screen.height) return;
    if (presentedOver(vc) || panelName(NSStringFromClass(vc.class))) return;
    BOOL pushed = [vc.parentViewController isKindOfClass:UINavigationController.class] ||
                  [NSStringFromClass(vc.parentViewController.class) containsString:@"Navigation"];
    if (!pushed)
        for (UIView *above = root.superview; above; above = above.superview)
            for (UIView *child in above.subviews)
                if (child != root && [child isKindOfClass:FBPWallpaper.class]) return;
    BOOL table = [root isKindOfClass:UITableView.class] || [root isKindOfClass:UICollectionView.class];
    if (table) {
        if ([(UITableView *)root backgroundView]) return;
        FBPWallpaper *wall = [[FBPWallpaper alloc] initWithFrame:root.bounds];
        [(UITableView *)root setBackgroundView:wall];
        [screenWalls addObject:wall];
        return;
    }
    if ([root isKindOfClass:UIScrollView.class] || [root isKindOfClass:UIVisualEffectView.class]) return;
    UIView *first = root.subviews.firstObject;
    if ([first isKindOfClass:FBPWallpaper.class]) return;
    for (UIView *child in root.subviews)
        if ([child isKindOfClass:FBPWallpaper.class]) { [root sendSubviewToBack:child]; return; }
    FBPWallpaper *wall = [[FBPWallpaper alloc] initWithFrame:root.bounds];
    wall.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root insertSubview:wall atIndex:0];
    [screenWalls addObject:wall];
}

// Every full-size controller gets its own wallpaper, so two screens never show
// through each other during a push.
static void walkControllers(UIViewController *vc, BOOL root) {
    if (!vc || excluded(NSStringFromClass(vc.class))) return;
    NSString *name = NSStringFromClass(vc.class);
    BOOL system = [name hasPrefix:@"_UI"] || [name hasPrefix:@"PH"];
    BOOL container = [vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class];
    if (wallpaper && !system && (root || !container)) installWall(vc);
    for (UIViewController *child in vc.childViewControllers) walkControllers(child,NO);
}

static void sweep(void) {
    sweepPending = NO;
    lastSweep = CACurrentMediaTime();
    if (!wallpaper && !glass) return;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || window.windowLevel != UIWindowLevelNormal || !window.rootViewController) continue;
            UIViewController *vc = window.rootViewController;
            walkControllers(vc,YES);
            for (UIViewController *over = vc.presentedViewController; over; over = over.presentedViewController)
                walkControllers(over,NO);
            // Without a wallpaper the page paint has to stay: there would be
            // nothing but black behind it. Glass pills still apply.
            if (wallpaper) sweepView(window,window.bounds.size.width,NO,NO,NO,0);
            else if (realGlass()) glassOnly(window,window.bounds.size.width,0);
        }
    }
    for (NSInteger i = (NSInteger)sweptFills.count-1; i >= 0; i--)
        if (!sweptFills[i].view) [sweptFills removeObjectAtIndex:i];
}

static void scheduleSweep(void) {
    if (sweepPending || (!wallpaper && !glass) || !sweptFills) return;
    sweepPending = YES;
    NSTimeInterval wait = MAX(.02, .2 - (CACurrentMediaTime() - lastSweep));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait * NSEC_PER_SEC)),dispatch_get_main_queue(), ^{ sweep(); });
}

void FBPScreenChanged(void) { scheduleSweep(); }

// A cell entering the screen is restyled at once, or it flashes white first.
static void sweepNewCells(UIScrollView *list) {
    if (!wallpaper || !list.window || ![list respondsToSelector:@selector(visibleCells)]) return;
    if (FBPIsSettingsTable(list)) return;
    BOOL walled = NO;
    for (UIResponder *r = list; r && !walled; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class] && excluded(NSStringFromClass(r.class))) return;
        if ([r isKindOfClass:UIView.class])
            for (UIView *child in ((UIView *)r).subviews)
                if ([child isKindOfClass:FBPWallpaper.class]) { walled = YES; break; }
    }
    if (!walled) return;
    for (UIView *cell in [(UITableView *)list visibleCells]) {
        if ([objc_getAssociatedObject(cell,&seenKey) unsignedIntegerValue] == generation) continue;
        objc_setAssociatedObject(cell,&seenKey,@(generation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sweepView(cell,list.bounds.size.width,YES,NO,NO,8);
    }
}

static void restoreSweep(void) {
    for (UIView *v in pills.allObjects) removePill(v);
    [pills removeAllObjects];
    for (FBPFill *entry in sweptFills.reverseObjectEnumerator) {
        if (entry.view) objc_setAssociatedObject(entry.view,&fillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [entry restore];
    }
    [sweptFills removeAllObjects];
    for (UIView *wall in screenWalls.allObjects) {
        UIView *host = wall.superview;
        if ([host isKindOfClass:UITableView.class] && ((UITableView *)host).backgroundView == wall)
            ((UITableView *)host).backgroundView = nil;
        else if ([host isKindOfClass:UICollectionView.class] && ((UICollectionView *)host).backgroundView == wall)
            ((UICollectionView *)host).backgroundView = nil;
        else [wall removeFromSuperview];
    }
    [screenWalls removeAllObjects];
}

// Sheets, popovers, dialogs and toasts: swap the panel's own fill for glass.
// Only a fill that is already visible is replaced, so an empty full-screen
// container never turns into a sheet of glass.
static BOOL glassPanel(UIView *v, int depth) {
    if (depth > 4 || v.hidden || FBPIsSettingsTable(v) || objc_getAssociatedObject(v,&ownKey) ||
        !v.window || buttonView(v) || [v isKindOfClass:UIScrollView.class] ||
        [v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class] ||
        [v isKindOfClass:UILabel.class] || [v isKindOfClass:UIImageView.class]) return NO;
    CGSize screen = v.window.bounds.size, size = v.bounds.size;
    BOOL made = objc_getAssociatedObject(v,&pillKey) != nil;
    if (size.width >= .4 * screen.width && size.height >= 36 && size.height <= .96 * screen.height &&
        (made || pagePaint(v.backgroundColor,v))) {
        if (pagePaint(v.backgroundColor,v)) paint(v,UIColor.clearColor);
        givePill(v,v.layer.cornerRadius > 0 ? v.layer.cornerRadius : 24,2);
        return YES;
    }
    for (UIView *child in v.subviews.copy) if (glassPanel(child,depth+1)) return YES;
    return NO;
}

void FBPFloatingLayout(UIView *view) {
    if (!realGlass() || !view.window || !sweptFills) return;
    glassPanel(view,0);
}

void FBPListDetached(UIScrollView *list) {
    objc_setAssociatedObject(list,&seenKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void FBPListLayout(UIScrollView *list) {
    if (!wallpaper || !list.window || FBPIsSettingsTable(list)) return;
    if ([objc_getAssociatedObject(list,&seenKey) unsignedIntegerValue] != generation) {
        objc_setAssociatedObject(list,&seenKey,@(generation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        scheduleSweep();
    }
    sweepNewCells(list);
}

// Header controls and the floating tab bar own their own materials.
// A second full-width capsule behind them makes adjacent controls merge.
void FBPBarLayout(UIView *bar) {
    if (!glass || !bar.window) return;
    for (UIView *child in bar.subviews)
        if ([child isKindOfClass:UIButton.class]) FBPButtonLayout((UIButton *)child);
}

static void refresh(void) {
    static NSArray *lastOptions;
    NSArray *options = @[@(FBPEnabled(FBPWallGlass)), @(FBPEnabled(FBPWallCards)),
                         @(FBPEnabled(FBPWallEnabled)), [FBPPrefs.shared stringForKey:FBPWallFile] ?: @"",
                         @(UIAccessibilityIsReduceTransparencyEnabled()), @(FBPEnabled(FBPKeyGlassTabBar))];
    if ([lastOptions isEqual:options]) { [FBPWallpaper refresh]; return; }
    lastOptions = options;
    ++generation;
    glass = FBPEnabled(FBPWallGlass);
    cards = FBPEnabled(FBPWallCards);
    wallpaper = FBPEnabled(FBPWallEnabled) && [FBPPrefs.shared stringForKey:FBPWallFile].length &&
                !UIAccessibilityIsReduceTransparencyEnabled();
    [FBPWallpaper refresh];
    FBPResetButtons();
    restoreSweep();
    // Refresh currently visible lists even if both options were off at launch.
    if (generation == 1 && !glass && !wallpaper) return;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.isKeyWindow) continue;
            NSMutableArray *pending = [NSMutableArray arrayWithObject:window];
            while (pending.count) {
                UIView *v = pending.lastObject;
                [pending removeLastObject];
                if (FBPIsSettingsTable(v)) continue;
                if ([v isKindOfClass:UIButton.class]) { FBPButtonLayout((UIButton *)v); continue; }
                if ([v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class] ||
                    [NSStringFromClass(v.class) containsString:@"TabBar"] ||
                    [NSStringFromClass(v.class) containsString:@"NavigationBar"]) [v setNeedsLayout];
                [pending addObjectsFromArray:v.subviews];
            }
        }
    }
    scheduleSweep();
}

void FBPStartSurfaces(void) {
    if (started) return;
    started = YES;
    sweptFills = [NSMutableArray array];
    pills = NSHashTable.weakObjectsHashTable;
    screenWalls = NSHashTable.weakObjectsHashTable;
    for (NSString *event in @[FBPSettingsDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                                   usingBlock:^(__unused NSNotification *note) { refresh(); }];
    }
    refresh();
}
