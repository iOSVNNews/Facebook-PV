#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL glass, wallpaper, cards;
static NSUInteger generation;
static NSHashTable<UIView *> *mounted;
static char stateKey;
BOOL FBPSurfaceGlass(void) { return glass; }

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
@property(nonatomic,strong) UIColor *before;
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
    } else if ([v.backgroundColor isEqual:UIColor.clearColor]) v.backgroundColor = self.before;
}
@end

@interface FBPSurface : NSObject
@property(nonatomic,strong) NSMutableArray<FBPFill *> *fills;
@property(nonatomic,strong) UIView *pane;
@property(nonatomic,strong) FBPWallpaper *wall;
@property(nonatomic,strong) NSMapTable<UIView *,FBPSurface *> *rows;
@property(nonatomic) NSUInteger version;
@property(nonatomic) BOOL pending, eligible, hidden;
@property(nonatomic) CGSize size;
@property(nonatomic,weak) UIView *parent;
@property(nonatomic,weak) UIView *externalBackground;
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
    if (!material) {
        CGFloat alpha = UIAccessibilityIsReduceTransparencyEnabled() ? 1 : (glass ? .66 : .82);
        pane.backgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:alpha];
        pane.layer.borderWidth = glass ? .6 : 0;
        pane.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:.29].CGColor;
    }
    return pane;
}

// Cells keep the original hit area and masks. No blur renderer per post.
static FBPSurface *decorate(UIView *cell) {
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
    UIView *pane = newPane(NO);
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
        [s.rows setObject:decorate(cell) forKey:cell];
    }
}

static void resetList(UIScrollView *list, FBPSurface *s) {
    if (s.wall && [(UITableView *)list backgroundView] == s.wall)
        [(UITableView *)list setBackgroundView:nil];
    s.wall = nil;
    [s restore];
}

void FBPListDetached(UIScrollView *list) {
    FBPSurface *s = objc_getAssociatedObject(list,&stateKey);
    if (!s) return;
    resetList(list,s);
    [mounted removeObject:list];
    objc_setAssociatedObject(list,&stateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL backgroundChanged(UIScrollView *list, FBPSurface *s) {
    if (!wallpaper || !s.eligible) return NO;
    UIView *actual = [(UITableView *)list backgroundView];
    return s.wall ? actual != s.wall : !actual || actual != s.externalBackground;
}

static void syncList(UIScrollView *list, FBPSurface *s) {
    if (!list.window || objc_getAssociatedObject(list,&stateKey) != s) return;
    if (s.version != generation || s.hidden != list.hidden || s.parent != list.superview || !CGSizeEqualToSize(s.size,list.bounds.size) ||
        backgroundChanged(list,s)) {
        resetList(list,s);
        s.version = generation;
        s.size = list.bounds.size;
        s.parent = list.superview;
        s.hidden = list.hidden;
        s.eligible = eligibleList(list);
        if (!s.eligible) return;
        s.externalBackground = [(UITableView *)list backgroundView];
        if (wallpaper && !s.externalBackground) {
            // UIKit pins this slot to the viewport, even during rubber banding.
            // No contentOffset math, second video, or per-frame snapshot.
            s.wall = [[FBPWallpaper alloc] initWithFrame:(CGRect){CGPointZero,s.size}];
            [(UITableView *)list setBackgroundView:s.wall];
        }
        if (cards && (s.wall || glass)) s.rows = NSMapTable.weakToStrongObjectsMapTable;
    }
    if (s.rows) syncRows(list,s);
    s.last = CACurrentMediaTime();
}

void FBPListLayout(UIScrollView *list) {
    if ((!wallpaper && !(glass && cards)) || !list.window) return;
    FBPSurface *s = state(list);
    if (s.pending) return;
    if (s.version == generation && s.hidden == list.hidden && s.parent == list.superview && CGSizeEqualToSize(s.size,list.bounds.size) &&
        !s.rows && !backgroundChanged(list,s)) return;
    s.pending = YES;
    __weak UIScrollView *weakList = list;
    NSTimeInterval wait = MAX(0, .06 - (CACurrentMediaTime() - s.last));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait * NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        s.pending = NO;
        UIScrollView *live = weakList;
        if (live && (wallpaper || (glass && cards))) syncList(live,s);
    });
}

void FBPBarLayout(UIView *bar) {
    if (!glass || !bar.window) return;
    FBPSurface *s = state(bar);
    CGFloat w = bar.bounds.size.width, h = bar.bounds.size.height;
    BOOL nested = NO;
    for (UIView *v = bar.superview; v; v = v.superview)
        if ([v isKindOfClass:NSClassFromString(@"FBMovableNavigationBarView")] ||
            [v isKindOfClass:NSClassFromString(@"FBTabBarContainerView")] ||
            [v isKindOfClass:NSClassFromString(@"FBFloatingTabBar")]) { nested = YES; break; }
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
}

void FBPStartSurfaces(void) {
    mounted = NSHashTable.weakObjectsHashTable;
    for (NSString *event in @[FBPSettingsDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                                   usingBlock:^(__unused NSNotification *note) { refresh(); }];
    }
    refresh();
}
