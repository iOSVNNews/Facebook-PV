#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL glass, wallpaper, cards;
static NSUInteger generation;
static NSHashTable<UIView *> *mounted;
static char stateKey, ownKey, fillKey, pillKey;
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

static BOOL plain(UIColor *color, UIView *v) {
    if (!color) return YES;
    CGFloat r,g,b,a;
    if (![[color resolvedColorWithTraitCollection:v.traitCollection] getRed:&r green:&g blue:&b alpha:&a]) return NO;
    return a < .01 || (MAX(r,MAX(g,b))-MIN(r,MIN(g,b)) < .065 && (r < .24 || r > .86));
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

@interface FBPSurface : NSObject
@property(nonatomic,strong) NSMutableArray<FBPFill *> *fills;
@property(nonatomic,strong) UIView *pane;
@property(nonatomic,strong) NSMapTable<UIView *,FBPSurface *> *rows;
@property(nonatomic) NSUInteger version;
@property(nonatomic) BOOL pending, eligible, hidden, itemRows;
@property(nonatomic) CGSize size;
@property(nonatomic,weak) UIView *parent;
@property(nonatomic) CFTimeInterval last;
@end

@implementation FBPSurface
- (void)clear:(UIView *)view {
    if (!view || !plain(view.backgroundColor,view)) return;
    FBPFill *entry = [FBPFill new];
    entry.view = view;
    if ([view isKindOfClass:UITableViewCell.class] || [view isKindOfClass:UICollectionViewCell.class]) {
        UITableViewCell *cell = (UITableViewCell *)view;
        if (cell.backgroundView || cell.selectedBackgroundView) return;
        UIBackgroundConfiguration *config = cell.backgroundConfiguration;
        if (config) {
            if (config.customView || !plain(config.backgroundColor,view)) return;
            entry.original = [config copy];
            UIBackgroundConfiguration *clear = [config copy];
            clear.backgroundColor = UIColor.clearColor;
            clear.backgroundColorTransformer = nil;
            clear.visualEffect = nil;
            cell.backgroundConfiguration = clear;
            entry.applied = cell.backgroundConfiguration;
        }
    }
    if (!entry.original) {
        if (!view.backgroundColor || CGColorGetAlpha(view.backgroundColor.CGColor) < .01) return;
        entry.before = view.backgroundColor;
        view.backgroundColor = UIColor.clearColor;
    }
    if (!self.fills) self.fills = [NSMutableArray array];
    [self.fills addObject:entry];
}
- (void)restore {
    for (FBPSurface *row in self.rows.objectEnumerator) [row restore];
    self.rows = nil;
    [self.pane removeFromSuperview];
    self.pane = nil;
    for (FBPFill *entry in self.fills.reverseObjectEnumerator) [entry restore];
    self.fills = nil;
}
@end

static FBPSurface *state(UIView *view) {
    FBPSurface *s = objc_getAssociatedObject(view,&stateKey);
    if (!s) {
        s = [FBPSurface new];
        objc_setAssociatedObject(view,&stateKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [mounted addObject:view];
    }
    return s;
}

// Lists where a cell is a whole item. A feed post is several cells, so glass on
// each of them would draw a rim through the middle of the post.
static BOOL itemList(UIScrollView *list) {
    for (UIResponder *r = list.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *name = NSStringFromClass(r.class);
        for (NSString *part in @[@"Notification",@"Bookmarks",@"Menu",@"Friends",@"Groups",@"Settings"])
            if ([name containsString:part]) return YES;
        return NO;
    }
    return NO;
}

static BOOL eligibleList(UIScrollView *list) {
    if (!list.window || list.pagingEnabled || list.hidden ||
        list.bounds.size.width < list.window.bounds.size.width * .76 ||
        list.bounds.size.height < list.window.bounds.size.height * .36) return NO;
    BOOL feed = [list isKindOfClass:NSClassFromString(@"FBNewsFeedCollectionView")];
    for (UIResponder *r = list.nextResponder; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIScrollView.class]) return NO;
        if (![r isKindOfClass:UIViewController.class]) continue;
        NSString *name = NSStringFromClass(r.class);
        if ([name containsString:@"Reel"] || [name containsString:@"Player"] ||
            [name containsString:@"Story"] || [name containsString:@"Snacks"] ||
            [name containsString:@"Login"] || [name containsString:@"Camera"] ||
            [name containsString:@"Call"] || [name containsString:@"Browser"] ||
            [name containsString:@"Composer"] || [name containsString:@"Photo"] ||
            [name containsString:@"Video"] || [name hasPrefix:@"FBPWallpaper"]) return NO;
        if ([name isEqual:@"FBNewsFeedViewController"] || [name isEqual:@"FBBookmarksViewController"] ||
            [name isEqual:@"FBNotificationsViewController"] || [name isEqual:@"FBProfileViewController"] ||
            [name isEqual:@"FBCommentStreamViewController"] || [name isEqual:@"FBSettingsViewController"] ||
            [name isEqual:@"FBFriendsViewController"] || [name isEqual:@"FBGroupsTabViewController"]) return YES;
        if ([r isKindOfClass:UINavigationController.class]) break;
    }
    return feed;
}

static UIView *newPane(BOOL bar) {
    UIVisualEffect *material = bar ? FBPGlassMaterial() : nil;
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

// Cells keep the original hit area and masks. No blur renderer per post.
static FBPSurface *decorate(UIView *cell, BOOL itemRows) {
    FBPSurface *s = [FBPSurface new];
    if (!plain(cell.backgroundColor,cell) || [(UITableViewCell *)cell backgroundView]) return s;
    UIView *content = [(UITableViewCell *)cell contentView];
    [s clear:cell];
    [s clear:content];
    // Restrict clearing to the direct ComponentKit canvas, never media,
    // avatars, controls or other descendants.
    for (UIView *child in content.subviews) {
        NSString *name = NSStringFromClass(child.class);
        if (([name isEqual:@"CKComponentRootView"] || [name isEqual:@"CKSurfaceRootView"]) &&
            child.bounds.size.width > .9 * content.bounds.size.width) [s clear:child];
    }
    UIView *pane = newPane(itemRows && realGlass());
    pane.frame = CGRectInset(content.bounds,glass ? 6 : 0,glass ? 2 : 0);
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    pane.layer.cornerRadius = glass ? MIN(18,pane.bounds.size.height/2) : 0;
    [content insertSubview:pane atIndex:0];
    s.pane = pane;
    return s;
}

static void syncRows(UIScrollView *list, FBPSurface *s) {
    NSArray<UIView *> *visible = [(UITableView *)list visibleCells];
    for (UIView *cell in s.rows.keyEnumerator.allObjects) {
        if (![visible containsObject:cell]) {
            [[s.rows objectForKey:cell] restore];
            [s.rows removeObjectForKey:cell];
        }
    }
    for (UIView *cell in visible) {
        if ([s.rows objectForKey:cell] || cell.bounds.size.width < .76 * list.bounds.size.width ||
            cell.bounds.size.height < 26) continue;
        [s.rows setObject:decorate(cell,s.itemRows) forKey:cell];
    }
}

// ---- Whole-app surfaces -------------------------------------------------
// The same approach as the Zalo mod: a wallpaper under each screen, the app's
// own opaque paint removed (not covered), and system glass put where the paint
// was. Everything is recorded so switching the options off puts it all back.

static NSMutableArray<FBPFill *> *sweptFills;
static NSHashTable<UIView *> *pills, *screenWalls;
static NSMutableSet<NSString *> *dumped;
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
    if (v.hidden || [v isKindOfClass:FBPWallpaper.class] || [v isKindOfClass:UIVisualEffectView.class] ||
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

static void paint(UIView *v, UIColor *color) {
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    if (!entry) {
        entry = [FBPFill new];
        entry.view = v;
        objc_setAssociatedObject(v,&fillKey,entry,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sweptFills addObject:entry];
    }
    entry.before = v.backgroundColor;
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
    clear.backgroundColor = grouped ? [config.backgroundColor colorWithAlphaComponent:.62] : UIColor.clearColor;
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

static BOOL pictureInside(UIView *v) {
    for (UIView *child in v.subviews)
        if ([child isKindOfClass:UIImageView.class] && ((UIImageView *)child).image &&
            child.bounds.size.width > .7 * v.bounds.size.width && child.bounds.size.height > .7 * v.bounds.size.height) return YES;
    return NO;
}

static void givePill(UIView *v, CGFloat radius, NSInteger kind) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (!pane) {
        pane = newPane(YES);
        objc_setAssociatedObject(v,&pillKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pills addObject:v];
    }
    pane.tag = kind;
    if (pane.superview != v || v.subviews.firstObject != pane) [v insertSubview:pane atIndex:0];
    if (!CGRectEqualToRect(pane.frame,v.bounds)) pane.frame = v.bounds;
    pane.layer.cornerRadius = radius;
}

// A header that floats over a list must not turn transparent: rows scrolling
// under it would run through its text. It gets glass instead.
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
        pane = newPane(YES);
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
    if (depth > 26 || skipView(v)) return;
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
    if (realGlass() && !nowBar && !inPill && radius >= 6 && roundSize && (made || greyFill(color,v)) &&
        !v.layer.contents && !pictureInside(v)) {
        // Buttons, chips, search and comment fields, round icon buttons.
        if (greyFill(color,v)) paint(v,UIColor.clearColor);
        givePill(v,MIN(radius,size.height/2),1);
        made = YES;
    } else if (walled && radius >= 6 && size.height > 56 && size.width >= .4 * width && pagePaint(color,v)) {
        // Large cards keep a light tint so their text stays readable.
        paint(v,[color colorWithAlphaComponent:.55]);
    } else if (walled && radius < 2 && size.height >= 2 && size.width >= 24 && pagePaint(color,v)) {
        if (!nowBar && size.width >= .9 * width && floatsOverList(v)) {
            if (realGlass()) { paint(v,UIColor.clearColor); givePill(v,0,2); }
        } else paint(v,UIColor.clearColor);
    }
    if (walled) clearCellConfiguration(v);
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    for (UIView *child in v.subviews.copy)
        if (child != own) sweepView(child,width,walled,nowBar,inPill || made,depth+1);
}

// Glass on, wallpaper off: only rounded grey controls change.
static void glassOnly(UIView *v, CGFloat width, int depth) {
    if (depth > 26 || skipView(v)) return;
    if ([v isKindOfClass:UIRefreshControl.class]) { FBPRefreshLayout(v); return; }
    if (isBar(v)) return;
    CGSize size = v.bounds.size;
    BOOL made = objc_getAssociatedObject(v,&pillKey) != nil;
    CGFloat c[4];
    if (made && rgba(v.backgroundColor,v,c) && c[3] > .02 && !greyFill(v.backgroundColor,v)) { removePill(v); made = NO; }
    if (v.layer.cornerRadius >= 6 && size.height >= 28 && size.height <= 56 && size.width >= 28 &&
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
    if (!root.window) return;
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

// Class names, sizes and colours only, never text: this is what lets the next
// build target the right views.
static void dumpView(UIView *v, int depth, NSMutableString *out, int *left) {
    if (*left <= 0 || depth > 32 || v.hidden) return;
    --*left;
    CGFloat c[4] = {0,0,0,0};
    BOOL has = rgba(v.backgroundColor,v,c) && c[3] > .01;
    CGRect f = v.frame;
    [out appendFormat:@"%*s%@ %d,%d %dx%d%@%@\n",MIN(depth,24),"",NSStringFromClass(v.class),
        (int)f.origin.x,(int)f.origin.y,(int)f.size.width,(int)f.size.height,
        has ? [NSString stringWithFormat:@" bg=%.2f/%.2f/%.2f/%.2f",c[0],c[1],c[2],c[3]] : @"",
        v.layer.cornerRadius > 0 ? [NSString stringWithFormat:@" r=%d",(int)v.layer.cornerRadius] : @""];
    for (UIView *child in v.subviews) dumpView(child,depth+1,out,left);
}

static void dumpOnce(UIWindow *window) {
    UIViewController *top = window.rootViewController;
    for (int i = 0; i < 12 && top; i++) {
        if (top.presentedViewController) top = top.presentedViewController;
        else if ([top isKindOfClass:UINavigationController.class]) top = ((UINavigationController *)top).topViewController;
        else if ([top isKindOfClass:UITabBarController.class]) top = ((UITabBarController *)top).selectedViewController;
        else if (top.childViewControllers.count == 1) top = top.childViewControllers.firstObject;
        else break;
    }
    NSString *name = NSStringFromClass(top.class);
    if (!name || [dumped containsObject:name] || dumped.count >= 16) return;
    [dumped addObject:name];
    NSMutableString *out = [NSMutableString string];
    int left = 450;
    dumpView(window,0,out,&left);
    FBPTraceEvent("surface.tree", @"%@\n%@", name, out);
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
            dumpOnce(window);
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
    static char seenKey;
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
        [entry restore];
        if (entry.view) objc_setAssociatedObject(entry.view,&fillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    if (depth > 4 || v.hidden || objc_getAssociatedObject(v,&ownKey) || !v.window) return NO;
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

static void resetList(UIScrollView *list, FBPSurface *s) {
    [s restore];
}

void FBPListDetached(UIScrollView *list) {
    FBPSurface *s = objc_getAssociatedObject(list,&stateKey);
    if (!s) return;
    resetList(list,s);
    [mounted removeObject:list];
    objc_setAssociatedObject(list,&stateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void syncList(UIScrollView *list, FBPSurface *s) {
    if (!list.window || objc_getAssociatedObject(list,&stateKey) != s) return;
    if (s.version != generation || s.hidden != list.hidden || s.parent != list.superview ||
        !CGSizeEqualToSize(s.size,list.bounds.size)) {
        resetList(list,s);
        s.version = generation;
        s.size = list.bounds.size;
        s.parent = list.superview;
        s.hidden = list.hidden;
        s.eligible = eligibleList(list);
        if (!s.eligible) return;
        s.itemRows = itemList(list);
        if (cards && (wallpaper || glass)) s.rows = NSMapTable.weakToStrongObjectsMapTable;
    }
    if (s.rows) syncRows(list,s);
    s.last = CACurrentMediaTime();
}

void FBPListLayout(UIScrollView *list) {
    if ((!wallpaper && !glass) || !list.window) return;
    sweepNewCells(list);
    scheduleSweep();
    FBPSurface *s = state(list);
    if (s.pending) return;
    if (s.version == generation && s.hidden == list.hidden && s.parent == list.superview &&
        CGSizeEqualToSize(s.size,list.bounds.size) && !s.rows) return;
    s.pending = YES;
    __weak UIScrollView *weakList = list;
    NSTimeInterval wait = MAX(0, .06 - (CACurrentMediaTime() - s.last));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait * NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        s.pending = NO;
        UIScrollView *live = weakList;
        if (live && (wallpaper || glass)) syncList(live,s);
    });
}

void FBPBarLayout(UIView *bar) {
    if (!glass || !bar.window) return;
    // These two get their glass on the capsule around them; a second pane inside
    // would stack glass on glass.
    if ([bar isKindOfClass:NSClassFromString(@"FBFloatingTabBar")] ||
        [bar isKindOfClass:NSClassFromString(@"FBNativeTabBar")]) return;
    FBPSurface *s = state(bar);
    CGFloat w = bar.bounds.size.width, h = bar.bounds.size.height;
    BOOL nested = NO;
    for (UIView *v = bar.superview; v; v = v.superview)
        if (v.bounds.size.height <= 160 &&
            ([v isKindOfClass:NSClassFromString(@"FBMovableNavigationBarView")] ||
             [v isKindOfClass:NSClassFromString(@"FBTabBarContainerView")] ||
             [v isKindOfClass:NSClassFromString(@"FBFloatingTabBar")])) { nested = YES; break; }
    if (nested || w < 245 || h < 35 || h > 155) { [s restore]; return; }
    if (s.pane && s.pane.superview != bar) [s restore];
    if (!s.pane) {
        [s clear:bar];
        s.pane = newPane(YES);
        [bar insertSubview:s.pane atIndex:0];
    }
    BOOL bottom = [NSStringFromClass(bar.class) containsString:@"TabBar"];
    CGFloat height = MIN(h-4,bottom ? 58 : 51);
    CGRect rect = CGRectMake(7,bottom ? 2 : h-height-2,w-14,height);
    if (!CGRectEqualToRect(s.pane.frame,rect)) {
        s.pane.frame = rect;
        s.pane.layer.cornerRadius = height*.5;
    }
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
    restoreSweep();
    for (UIView *v in mounted.allObjects) {
        FBPSurface *s = objc_getAssociatedObject(v,&stateKey);
        if ([v isKindOfClass:UIScrollView.class]) FBPListDetached((UIScrollView *)v);
        else [s restore];
        [v setNeedsLayout];
    }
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
    if (mounted) return;
    mounted = NSHashTable.weakObjectsHashTable;
    sweptFills = [NSMutableArray array];
    pills = NSHashTable.weakObjectsHashTable;
    screenWalls = NSHashTable.weakObjectsHashTable;
    dumped = [NSMutableSet set];
    for (NSString *event in @[FBPSettingsDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                                   usingBlock:^(__unused NSNotification *note) { refresh(); }];
    }
    refresh();
}
