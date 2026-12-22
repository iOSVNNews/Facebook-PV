#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL glass, wallpaper, cards, readable;
static NSUInteger generation;
static BOOL started;
static char ownKey, fillKey, pillKey, seenKey, stampKey, bandKey, headKey;
static const NSInteger kCard = 3;
// Every view of every row passes through here while a feed scrolls. Comparing its
// class name with dozens of words each time is what made the feed stutter: the
// answer belongs to the class, so it is worked out once.
typedef NS_OPTIONS(NSUInteger, FBPKind) {
    FBPKindKnown = 1, FBPKindSkip = 2, FBPKindButton = 4, FBPKindBar = 8, FBPKindPanel = 16, FBPKindPicture = 32,
    FBPKindMenu = 64, FBPKindExcluded = 128, FBPKindCell = 256, FBPKindComposer = 512, FBPKindHead = 1024,
};
static BOOL excluded(NSString *name);
static BOOL panelName(NSString *name);
static BOOL pictureName(NSString *name);
static FBPKind kindOf(id object) {
    static CFMutableDictionaryRef kinds;
    if (!kinds) kinds = CFDictionaryCreateMutable(NULL,0,NULL,NULL);
    const void *type = (__bridge const void *)object_getClass(object);
    if (!type) return FBPKindKnown;
    FBPKind kind = (FBPKind)CFDictionaryGetValue(kinds,type);
    if (kind) return kind;
    kind = FBPKindKnown;
    NSString *name = NSStringFromClass([object class]);
    if ([object isKindOfClass:UIView.class]) {
        for (Class c in @[UITextField.class,UITextView.class,UISearchBar.class,FBPWallpaper.class,UIVisualEffectView.class,
                          UIImageView.class,UISwitch.class,UISlider.class,UISegmentedControl.class,UIPickerView.class,UIPageControl.class])
            if ([object isKindOfClass:c]) kind |= FBPKindSkip;
        for (NSString *part in @[@"SearchField",@"SearchBar",@"CommentInput",@"SearchBox",@"Video",@"Player",
                                 @"Camera",@"WebView",@"MapView",@"Keyboard"])
            if ([name containsString:part]) kind |= FBPKindSkip;
        if ([object isKindOfClass:UITableViewCell.class] || [object isKindOfClass:UICollectionViewCell.class]) kind |= FBPKindCell;
        if (pictureName(name)) kind |= FBPKindPicture;
        if ([name containsString:@"NavigationBar"] || [name containsString:@"TabBar"]) kind |= FBPKindBar;
        if ([name containsString:@"Button"]) kind |= FBPKindButton;
        if ([object isKindOfClass:UINavigationBar.class] || [name hasSuffix:@"FBNavigationBar"] ||
            [name hasSuffix:@"FBMovableNavigationBarView"]) kind |= FBPKindHead;
    } else {
        if ([name containsString:@"Bookmarks"]) kind |= FBPKindMenu;
        if (excluded(name)) kind |= FBPKindExcluded;
        else if ([name containsString:@"Composer"]) kind |= FBPKindComposer;
    }
    if (panelName(name)) kind |= FBPKindPanel;
    CFDictionarySetValue(kinds,type,(const void *)kind);
    return kind;
}
BOOL FBPSurfaceGlass(void) { return glass; }
BOOL FBPHasPane(UIView *v) { UIView *pane = objc_getAssociatedObject(v,&pillKey); return pane && pane.superview == v && !pane.hidden; }
static void scheduleSweep(void);
static void restoreSweep(void);
static void sweepNewCells(UIScrollView *list);
static void markLate(UIView *view);
static void dropCard(UIView *v);
static BOOL glassPanel(UIView *v, int depth);

static BOOL realGlass(void) {
    return glass && !UIAccessibilityIsReduceTransparencyEnabled() && NSClassFromString(@"UIGlassEffect") != nil;
}

UIVisualEffect *FBPGlassMaterial(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    Class cls = NSClassFromString(@"UIGlassEffect");
    SEL sel = @selector(effectWithStyle:);
    if ([cls respondsToSelector:sel]) {
        // Clear system glass, lightly tinted to suit the foreground. Keep
        // the control's own highlighting instead of animating it twice.
        id effect = ((id (*)(id,SEL,NSInteger))objc_msgSend)(cls,sel,1);
        if ([effect isKindOfClass:UIVisualEffect.class]) {
            SEL interactive = NSSelectorFromString(@"setInteractive:");
            if ([effect respondsToSelector:interactive])
                ((void (*)(id,SEL,BOOL))objc_msgSend)(effect,interactive,NO);
            UIColor *tint = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
                BOOL dark = traits.userInterfaceStyle == UIUserInterfaceStyleDark;
                return [UIColor colorWithWhite:dark ? 0 : 1 alpha:dark ? .08 : .14];
            }];
            if ([effect respondsToSelector:@selector(setTintColor:)])
                ((void (*)(id,SEL,id))objc_msgSend)(effect,@selector(setTintColor:),tint);
            return effect;
        }
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
}

// Two see-through paints are the same paint, whatever their colour channels say.
static BOOL sameFill(UIColor *a, UIColor *b) {
    if (!a || !b) return NO;
    return [a isEqual:b] || (CGColorGetAlpha(a.CGColor) < .01 && CGColorGetAlpha(b.CGColor) < .01);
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
    } else if (sameFill(v.backgroundColor,self.after ?: UIColor.clearColor)) v.backgroundColor = self.before;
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
                  @"Inspiration",@"Checkout",@"Payment",@"Map",@"Picker",@"Alert",@"Keyboard"];
    });
    for (NSString *part in parts) if ([name containsString:part]) return YES;
    return NO;
}

static BOOL skipView(UIView *v) {
    if (v.hidden || (kindOf(v) & FBPKindSkip) || FBPIsSettingsTable(v) || objc_getAssociatedObject(v,&ownKey)) return YES;
    UIResponder *owner = v.nextResponder;
    return owner != v.superview && [owner isKindOfClass:UIViewController.class] && (kindOf(owner) & FBPKindExcluded) &&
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
    if (!wallpaper && !glass) return requested;
    UIView *pane = objc_getAssociatedObject(view,&pillKey);
    FBPFill *entry = objc_getAssociatedObject(view,&fillKey);
    // A nil (a row going back from its pressed look, for one) never takes the
    // glass away here. The next look at the cell decides.
    if (!requested) return requested;
    if (entry.after && [requested isEqual:entry.after]) return requested;
    if (entry.after && (pagePaint(requested,view) || (pane && greyFill(requested,view)))) {
        entry.before = requested;
        return entry.after;
    }
    if (wallpaper && view.window && (pagePaint(requested,view) || greyFill(requested,view))) markLate(view);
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
    clear.backgroundColor = (grouped || cards || readable) ? [config.backgroundColor colorWithAlphaComponent:readable ? .72 : .62] : UIColor.clearColor;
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

// Drops a card and forgets its paint, so whatever the view gets next passes
// through and is judged afresh.
static void dropCard(UIView *v) {
    removePill(v);
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    BOOL ours = sameFill(v.backgroundColor,entry.after);
    entry.after = nil;
    // A bubble that grew past card size must get its own fill back.
    if (ours) v.backgroundColor = entry.before;
}

// One system glass per card, behind everything the view holds. It follows the
// view by itself, so nothing has to chase it while the list scrolls.
static void giveCard(UIView *v, CGRect frame, CGFloat radius) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (pane && pane.tag != kCard) return;
    [UIView performWithoutAnimation:^{
        UIView *glassPane = pane;
        if (!glassPane) {
            glassPane = newPane();
            glassPane.tag = kCard;
            glassPane.layer.zPosition = -1;
            objc_setAssociatedObject(v,&pillKey,glassPane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [pills addObject:v];
        }
        if (glassPane.superview != v) [v insertSubview:glassPane atIndex:0];
        if (!CGRectEqualToRect(glassPane.frame,frame)) glassPane.frame = frame;
        glassPane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        glassPane.layer.cornerRadius = radius;
        if ([glassPane isKindOfClass:UIVisualEffectView.class])
            ((UIVisualEffectView *)glassPane).contentView.backgroundColor =
                readable ? [UIColor.systemBackgroundColor colorWithAlphaComponent:.22] : UIColor.clearColor;
    }];
}

static BOOL buttonView(UIView *v) {
    if ([v isKindOfClass:UIButton.class]) {
        FBPButtonLayout((UIButton *)v);
        return YES;
    }
    // ComponentKit wrappers can own a real button inside them. The UIButton
    // hook handles that child without adding another backing to its parent.
    return (kindOf(v) & FBPKindButton) != 0;
}

static void givePill(UIView *v, CGFloat radius, NSInteger kind) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (!pane) {
        pane = newPane();
        objc_setAssociatedObject(v,&pillKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pills addObject:v];
    }
    pane.tag = kind;
    // A sheet that is dragged taller lays out its parts later than itself.
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // Clear glass over a feed leaves the text on a sheet hard to read.
    if (kind == 2 && [pane isKindOfClass:UIVisualEffectView.class])
        ((UIVisualEffectView *)pane).contentView.backgroundColor =
            [UIColor.systemBackgroundColor colorWithAlphaComponent:.55];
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
    return (kindOf(v) & FBPKindBar) != 0;
}

// Presented over the screen it came from: its own fill is all that separates its
// text from what is behind.
// Writing a post is a whole screen, however it is presented.
static BOOL composerScreen(UIViewController *vc, int depth) {
    if (kindOf(vc) & FBPKindComposer) return YES;
    if (depth < 3) for (UIViewController *child in vc.childViewControllers) if (composerScreen(child,depth+1)) return YES;
    return NO;
}
static BOOL presentedOver(UIViewController *vc) {
    if (!vc.presentingViewController || vc.parentViewController) return NO;
    UIView *root = vc.viewIfLoaded;
    if (root.window && root.bounds.size.height >= .88 * root.window.bounds.size.height && composerScreen(vc,0)) return NO;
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
    if (kindOf(v) & FBPKindPanel) return YES;
    UIResponder *owner = v.nextResponder;
    return owner != v.superview && [owner isKindOfClass:UIViewController.class] &&
           (presentedOver((UIViewController *)owner) || (kindOf(owner) & FBPKindPanel));
}

// Pull to refresh: no solid slab over the wallpaper, a glass disc behind the
// spinner. The spinner's own parts are left alone.
void FBPRefreshLayout(UIView *control) {
    if (!sweptFills || !control.window || FBPViewerActive() || (!wallpaper && !glass)) return;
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

typedef struct {
    BOOL walled, inBar, inGlass, menu, composer;
    __unsafe_unretained UIView *cell;
} FBPPlace;

static BOOL isCell(UIView *v) {
    return (kindOf(v) & FBPKindCell) != 0;
}

// The side menu: the only place where full-width rows become cards of their own.
static BOOL inMenu(UIView *v) {
    for (UIResponder *r = v; r; r = r.nextResponder)
        if (kindOf(r) & FBPKindMenu) return YES;
    return NO;
}

static BOOL pictureName(NSString *name) {
    return [name containsString:@"Avatar"] || [name containsString:@"ProfilePicture"] ||
           [name containsString:@"Thumbnail"] || [name containsString:@"Facepile"];
}

// A view that draws its own text or picture would have the glass laid over it.
static BOOL drawsItself(UIView *v) {
    if ([v isKindOfClass:UILabel.class] || [v isKindOfClass:UIScrollView.class]) return YES;
    if (![v.layer isMemberOfClass:CALayer.class]) return YES;
    static IMP plain;
    if (!plain) plain = [UIView instanceMethodForSelector:@selector(drawRect:)];
    return [v.class instanceMethodForSelector:@selector(drawRect:)] != plain;
}

// The narrower row inside an edge-to-edge one, which is where the glass belongs.
static BOOL innerRow(UIView *v, CGFloat width, CGFloat height, int depth) {
    if (depth > 4) return NO;
    for (UIView *sub in v.subviews) {
        if (sub.hidden || objc_getAssociatedObject(sub,&ownKey)) continue;
        CGSize size = sub.bounds.size;
        if (size.width < width - 6 && size.width >= .8 * width && size.height >= 36 && fabs(size.height - height) <= 14 &&
            (pagePaint(sub.backgroundColor,sub) || greyFill(sub.backgroundColor,sub) || FBPHasPane(sub))) return YES;
        if (innerRow(sub,width,height,depth+1)) return YES;
    }
    return NO;
}

// The four pixels in a picture's corner: 1 solid page colour, 0 anything else.
static BOOL pageCorner(CGImageRef image, UIView *v) {
    if (!image || CGImageGetWidth(image) < 6 || CGImageGetHeight(image) < 6) return NO;
    CGImageRef bit = CGImageCreateWithImageInRect(image,CGRectMake(0,0,2,2));
    if (!bit) return NO;
    uint8_t px[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,1,1,8,4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (c) CGContextDrawImage(c,CGRectMake(0,0,1,1),bit);
    CGContextRelease(c); CGColorSpaceRelease(space); CGImageRelease(bit);
    if (px[3] < 240) return NO;
    return pagePaint([UIColor colorWithRed:px[0]/255. green:px[1]/255. blue:px[2]/255. alpha:1],v);
}

// "Lối tắt của bạn": each picture lies with a plate drawn in the page's colour, for
// its shadow and round corners. Over a wallpaper that plate is a grey square.
static NSHashTable<UIView *> *plates;
static void roundUnder(UIView *root, UIView *plate, int depth) {
    if (depth > 7) return;
    CGPoint centre = [plate convertPoint:CGPointMake(CGRectGetMidX(plate.bounds),CGRectGetMidY(plate.bounds)) toView:root.window];
    for (UIView *sub in root.subviews) {
        if (sub == plate) continue;
        CGSize a = sub.bounds.size, b = plate.bounds.size;
        CGPoint at = [sub convertPoint:CGPointMake(CGRectGetMidX(sub.bounds),CGRectGetMidY(sub.bounds)) toView:root.window];
        BOOL picture = [sub isKindOfClass:UIImageView.class] ? ((UIImageView *)sub).image != nil : sub.layer.contents != nil;
        if (picture && a.width >= b.width * .7 && a.width <= b.width + 1 && fabs(at.x - centre.x) < 4 && fabs(at.y - centre.y) < 4) {
            sub.layer.cornerRadius = 12;
            sub.layer.cornerCurve = kCACornerCurveContinuous;
            sub.layer.masksToBounds = YES;
        }
        roundUnder(sub,plate,depth+1);
    }
}
static BOOL hidePlate(UIView *v, UIView *cell) {
    CGSize size = v.bounds.size;
    if (!cell || v.subviews.count || size.width < 40 || size.width > 120 || fabs(size.width - size.height) > 14) return NO;
    if ([plates containsObject:v]) { if (v.alpha > 0) v.alpha = 0; return YES; }
    CGImageRef image = NULL;
    BOOL drawn = NO;
    if ([v isKindOfClass:UIImageView.class]) image = ((UIImageView *)v).image.CGImage;
    else {
        CFTypeRef contents = (__bridge CFTypeRef)v.layer.contents;
        if (contents && CFGetTypeID(contents) == CGImageGetTypeID()) image = (CGImageRef)contents;
        else drawn = contents != NULL;
    }
    // Looked at once per picture, not on every pass.
    static char lookedKey;
    if (image) {
        NSValue *mark = [NSValue valueWithPointer:image];
        if ([objc_getAssociatedObject(v,&lookedKey) isEqual:mark]) return NO;
        objc_setAssociatedObject(v,&lookedKey,mark,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!(image && pageCorner(image,v)) && !(drawn && [NSStringFromClass(v.class) containsString:@"Shadow"])) return NO;
    if (!plates) plates = NSHashTable.weakObjectsHashTable;
    [plates addObject:v];
    v.alpha = 0;
    roundUnder(cell,v,0);
    return YES;
}

// A grey rounded box of the size of a menu entry, a chip or a wide button, or a
// full-width menu row. Returns YES once the view carries glass.
static BOOL card(UIView *v, CGFloat width, FBPPlace at) {
    if (!at.walled || at.inBar || !realGlass()) return NO;
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (at.inGlass) {
        // Whatever holds this row got the glass: never two rims, one in the other.
        if (pane && pane.tag == kCard) dropCard(v);
        return NO;
    }
    CGSize size = v.bounds.size;
    CGFloat radius = v.layer.cornerRadius;
    BOOL shaped = radius >= 3 && size.height >= 28 && size.height <= 220 &&
                  size.width >= .4 * width && size.width <= width + 1;
    // The chips and tiles for a new post are small ones.
    if (at.composer && radius >= 6 && size.height >= 26 && size.height <= 110 && size.width >= 40 &&
        size.width <= width) shaped = YES;
    BOOL row = at.menu && radius < 3 && at.cell && size.height >= 36 && size.height <= 96 &&
               size.width >= .8 * width && fabs(at.cell.bounds.size.height - size.height) <= 8;
    if (pane && pane.tag != kCard) return NO;
    // A row that already stands in from the edges is the card, icon and all. Only one
    // that runs from edge to edge is drawn in, by less than its icon is.
    BOOL edges = size.width >= width - 6;
    if (row && edges && innerRow(v,width,size.height,0)) {
        if (pane) dropCard(v);
        if (pagePaint(v.backgroundColor,v)) paint(v,UIColor.clearColor);
        return NO;
    }
    CGRect frame = row ? CGRectInset(v.bounds,edges ? 4 : 0,2.5) : v.bounds;
    CGFloat corner = row ? 14 : (v.clipsToBounds ? radius : MAX(radius,12));
    BOOL fits = (shaped || row) && !v.layer.contents && !drawsItself(v);
    CGFloat c[4];
    if (pane) {
        if (fits && (!v.backgroundColor || (rgba(v.backgroundColor,v,c) && c[3] < .05))) { giveCard(v,frame,corner); return YES; }
        // Another job or another colour from Facebook: judge it afresh.
        dropCard(v);
    }
    if (!fits || (kindOf(v) & FBPKindPicture)) return NO;
    UIColor *color = v.backgroundColor;
    if (!pagePaint(color,v) && !(shaped && greyFill(color,v) && rgba(color,v,c) && c[3] >= .05)) return NO;
    paint(v,UIColor.clearColor);
    giveCard(v,frame,corner);
    return YES;
}

static void glassHead(UIView *bar);
static void sweepView(UIView *v, CGFloat width, FBPPlace at, int depth) {
    if (depth > 26) return;
    if (at.walled && !v.hidden && !objc_getAssociatedObject(v,&ownKey)) {
        if (at.menu && hidePlate(v,at.cell)) return;
        // Pictures and text fields are left alone but for the page colour behind them.
        BOOL picture = [v isKindOfClass:UIImageView.class];
        if ((picture || (at.composer && ([v isKindOfClass:UITextView.class] || [v isKindOfClass:UITextField.class]))) &&
            v.layer.cornerRadius < 3 && pagePaint(v.backgroundColor,v)) paint(v,UIColor.clearColor);
    }
    if (skipView(v)) return;
    // Wide rows are sometimes buttons; a short one is left to the button pass.
    if (buttonView(v) && v.bounds.size.width < .6 * width) return;
    if ([v isKindOfClass:UIRefreshControl.class]) { FBPRefreshLayout(v); return; }
    BOOL bar = isBar(v);
    if (bar && !realGlass()) return;
    // A sheet or dialog keeps its paint unless glass can take its place.
    if (isPanel(v) && !(realGlass() && glassPanel(v,0))) return;
    at.inBar = at.inBar || bar;
    at.walled = at.walled || holdsWall(v);
    if (isCell(v) || [v isKindOfClass:UICollectionReusableView.class] ||
        [v isKindOfClass:UITableViewHeaderFooterView.class]) at.cell = v;
    if ([v.nextResponder isKindOfClass:UIViewController.class]) {
        if (!at.menu) at.menu = inMenu(v);
        if (kindOf(v.nextResponder) & FBPKindComposer) at.composer = YES;
    }
    if (at.walled && (kindOf(v) & FBPKindHead)) glassHead(v);
    CGSize size = v.bounds.size;
    CGFloat radius = v.layer.cornerRadius;
    UIColor *color = v.backgroundColor;
    if (at.menu && at.walled && size.height > 0 && size.height <= 1.6 && size.width >= .8 * width && color &&
        CGColorGetAlpha(color.CGColor) > .01) {
        paint(v,UIColor.clearColor);   // the rules between rows, now that each row has its own edge
    } else if (card(v,width,at)) {
        at.inGlass = YES;   // never a second sheet of glass inside the first
    } else if (at.walled && radius >= 6 && size.height > 56 && size.width >= .4 * width && pagePaint(color,v)) {
        paint(v,[color colorWithAlphaComponent:readable ? .74 : .55]);
    } else if (at.walled && radius < 3 && size.height >= 2 && size.width >= 24 && pagePaint(color,v)) {
        BOOL row = isCell(v) || [v isKindOfClass:UITableViewHeaderFooterView.class];
        if (!at.inBar && !(size.width >= .9 * width && floatsOverList(v))) {
            UIColor *replacement = (readable && row && !at.menu) ? [color colorWithAlphaComponent:.60] : UIColor.clearColor;
            paint(v,replacement);
        }
    }
    if (at.walled) clearCellConfiguration(v);
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    for (UIView *child in v.subviews.copy)
        if (child != own) sweepView(child,width,at,depth+1);
}

// ---- The header --------------------------------------------------------------
// One strip of system glass from the top of the screen to the header's lower edge, in
// place of the solid colour. Posts scrolling under it stay readable, so it is the
// regular glass, not the clear one.
static __weak UIView *headPane;
static NSHashTable<UIView *> *hushed;
static NSHashTable<CALayer *> *hushedLayers;
static BOOL pageLayer(CALayer *layer, UIView *v) {
    if ([layer isKindOfClass:CAGradientLayer.class]) {
        NSArray *colors = ((CAGradientLayer *)layer).colors;
        for (id c in colors) if (!pagePaint([UIColor colorWithCGColor:(__bridge CGColorRef)c],v)) return NO;
        return colors.count > 0;
    }
    return layer.backgroundColor && pagePaint([UIColor colorWithCGColor:layer.backgroundColor],v);
}
static BOOL clearHead(UIView *v, CGFloat width, int depth) {
    if (depth > 9 || objc_getAssociatedObject(v,&ownKey)) return NO;
    BOOL solid = NO;
    if (v.bounds.size.width >= .9 * width) {
        if (pagePaint(v.backgroundColor,v)) { paint(v,UIColor.clearColor); solid = YES; }
        else if (depth > 0 && [v isKindOfClass:UIVisualEffectView.class] && v.alpha > .01) {
            [hushed addObject:v]; v.alpha = 0; return YES;
        }
        for (CALayer *layer in v.layer.sublayers)
            if (!layer.delegate && !layer.hidden && layer.bounds.size.width >= .9 * width && layer.bounds.size.height > 20 && pageLayer(layer,v)) {
                [hushedLayers addObject:layer]; layer.hidden = YES; solid = YES;
            }
    }
    if ([v isKindOfClass:UIVisualEffectView.class]) return solid;
    for (UIView *sub in v.subviews.copy) if (clearHead(sub,width,depth+1)) solid = YES;
    return solid;
}
static void glassHead(UIView *bar) {
    UIWindow *w = bar.window;
    if (!w || !wallpaper || !realGlass() || FBPViewerActive() || bar.hidden) return;
    CGFloat width = w.bounds.size.width;
    CGRect seen = [bar convertRect:bar.bounds toView:w];
    if (seen.size.width < .9 * width || seen.size.height < 30 || seen.size.height > 190 || CGRectGetMinY(seen) > 80) return;
    for (UIResponder *r = bar; r; r = r.nextResponder) if (kindOf(r) & FBPKindExcluded) return;
    // A bar inside a bar shares the outer one's strip.
    BOOL inner = NO;
    for (UIView *up = bar.superview; up && up != w; up = up.superview) {
        if (objc_getAssociatedObject(up,&headKey)) inner = YES;
        if (up.bounds.size.height <= 200 && up.bounds.size.width >= .9 * width && pagePaint(up.backgroundColor,up)) paint(up,UIColor.clearColor);
    }
    if (!hushed) { hushed = NSHashTable.weakObjectsHashTable; hushedLayers = NSHashTable.weakObjectsHashTable; }
    BOOL solid = clearHead(bar,width,0);
    UIView *pane = objc_getAssociatedObject(bar,&headKey);
    if (inner) { [pane removeFromSuperview]; objc_setAssociatedObject(bar,&headKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    if (!pane) {
        if (!solid) return;   // a header that was clear by design stays so
        pane = newPane();
        Class glassClass = NSClassFromString(@"UIGlassEffect");
        if ([pane isKindOfClass:UIVisualEffectView.class] && [glassClass respondsToSelector:@selector(effectWithStyle:)]) {
            id regular = ((id (*)(id,SEL,NSInteger))objc_msgSend)(glassClass,@selector(effectWithStyle:),0);
            if ([regular isKindOfClass:UIVisualEffect.class]) ((UIVisualEffectView *)pane).effect = regular;
            ((UIVisualEffectView *)pane).contentView.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:.28];
        }
        pane.layer.zPosition = -1;
        objc_setAssociatedObject(bar,&headKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [screenWalls addObject:pane];
    }
    [UIView performWithoutAnimation:^{
        if (pane.superview != bar || bar.subviews.firstObject != pane) [bar insertSubview:pane atIndex:0];
        CGRect strip = [bar convertRect:CGRectMake(seen.origin.x,MIN(0,CGRectGetMinY(seen)),seen.size.width,
                                                   CGRectGetMaxY(seen)-MIN(0,CGRectGetMinY(seen))) fromView:w];
        if (!CGRectEqualToRect(pane.frame,strip)) pane.frame = strip;
    }];
    headPane = pane;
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
    if (!wallpaper || FBPViewerActive()) return;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || window.windowLevel != UIWindowLevelNormal || !window.rootViewController) continue;
            UIViewController *vc = window.rootViewController;
            walkControllers(vc,YES);
            for (UIViewController *over = vc.presentedViewController; over; over = over.presentedViewController)
                walkControllers(over,NO);
            sweepView(window,window.bounds.size.width,(FBPPlace){0},0);
        }
    }
    for (NSInteger i = (NSInteger)sweptFills.count-1; i >= 0; i--)
        if (!sweptFills[i].view) [sweptFills removeObjectAtIndex:i];
}

static void scheduleSweep(void) {
    if (sweepPending || !wallpaper || !sweptFills || FBPViewerActive()) return;
    sweepPending = YES;
    NSTimeInterval wait = MAX(.02, .2 - (CACurrentMediaTime() - lastSweep));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait * NSEC_PER_SEC)),dispatch_get_main_queue(), ^{ sweep(); });
}

void FBPScreenChanged(void) { scheduleSweep(); }
void FBPComposerOpening(UIViewController *vc) { if (wallpaper && (kindOf(vc) & FBPKindComposer)) scheduleSweep(); }

// With glass but no wallpaper there is nothing to sweep, yet buttons laid out
// while a photo was open were skipped. Give them one more look.
static void relayoutButtons(void) {
    if (!glass || FBPViewerActive()) return;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.isKeyWindow || window.hidden) continue;
            NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:window];
            for (NSUInteger seen = 0; pending.count && seen < 4000; seen++) {
                UIView *v = pending.lastObject;
                [pending removeLastObject];
                if (v.hidden || FBPIsSettingsTable(v)) continue;
                if ([v isKindOfClass:UIButton.class]) { FBPButtonLayout((UIButton *)v); continue; }
                [pending addObjectsFromArray:v.subviews];
            }
        }
    }
}
void FBPViewerClosed(void) {
    if (wallpaper) scheduleSweep();
    else dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ relayoutButtons(); });
}

static BOOL walledList(UIView *list) {
    for (UIResponder *r = list; r; r = r.nextResponder) {
        if (kindOf(r) & FBPKindExcluded) return NO;
        if ([r isKindOfClass:UIView.class])
            for (UIView *child in ((UIView *)r).subviews)
                if ([child isKindOfClass:FBPWallpaper.class]) return YES;
    }
    return NO;
}

// A menu heading that is open ("Cũng từ Meta") has no paint of its own to go by. It
// is a row when it has a sign at its left edge.
static BOOL leadingSign(UIView *v, UIView *cell, int depth) {
    if (depth > 9 || v.hidden || v.alpha < .05) return NO;
    CGSize size = v.bounds.size;
    if (size.width >= 14 && size.width <= 36 && size.height >= 14 && size.height <= 36) {
        BOOL drawn = [v isKindOfClass:UIImageView.class] ? ((UIImageView *)v).image != nil : v.layer.contents != nil;
        if (drawn && [v convertPoint:CGPointZero toView:cell].x < 40) return YES;
    }
    for (UIView *sub in v.subviews) if (leadingSign(sub,cell,depth+1)) return YES;
    return NO;
}
static BOOL holdsPane(UIView *v, int depth) {
    if (FBPHasPane(v)) return YES;
    if (depth < 9) for (UIView *sub in v.subviews) if (holdsPane(sub,depth+1)) return YES;
    return NO;
}
static void bareRow(UIView *cell, CGFloat width) {
    CGSize size = cell.bounds.size;
    if (!realGlass() || !isCell(cell) || size.height < 36 || size.height > 96 || size.width < .95 * width || holdsPane(cell,0) ||
        !leadingSign(cell,cell,0)) return;
    if (pagePaint(cell.backgroundColor,cell)) paint(cell,UIColor.clearColor);
    giveCard(cell,CGRectInset(cell.bounds,4,2.5),14);
}
/// The mod's own row in the menu, dressed like its neighbours.
void FBPCardGlass(UIView *view) {
    if (!sweptFills || !view.window) return;
    if (!wallpaper || !realGlass()) { removePill(view); return; }
    giveCard(view,view.bounds,14);
}

static void sweepCell(UIView *cell, CGFloat width, BOOL menu) {
    objc_setAssociatedObject(cell,&seenKey,@(generation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell,&stampKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL covered = NO, composer = NO;
    for (UIView *up = cell.superview; up && ![up isKindOfClass:UIWindow.class]; up = up.superview) {
        UIView *pane = objc_getAssociatedObject(up,&pillKey);
        if (pane && pane.tag == kCard) covered = YES;
        UIResponder *owner = up.nextResponder;
        if (owner != up.superview && (kindOf(owner) & FBPKindComposer)) composer = YES;
    }
    sweepView(cell,width,(FBPPlace){ .walled = YES, .menu = menu, .inGlass = covered, .composer = composer },8);
    if (menu && !covered) bareRow(cell,width);
}

// Which screen a list is on does not change between two frames: has a wallpaper, is the menu.
static NSArray<NSNumber *> *placeOf(UIScrollView *list) {
    static char placeKey;
    CFTimeInterval now = CACurrentMediaTime();
    NSArray<NSNumber *> *place = objc_getAssociatedObject(list,&placeKey);
    if (!place || place[2].unsignedIntegerValue != generation || now - place[3].doubleValue > .5) {
        place = @[@(walledList(list)),@(inMenu(list)),@(generation),@(now)];
        objc_setAssociatedObject(list,&placeKey,place,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return place;
}

// A cell entering the screen is restyled at once, or it flashes its grey first.
static void sweepNewCells(UIScrollView *list) {
    if (!wallpaper || !list.window || ![list respondsToSelector:@selector(visibleCells)]) return;
    if (FBPIsSettingsTable(list)) return;
    CFTimeInterval now = CACurrentMediaTime();
    NSArray<NSNumber *> *place = placeOf(list);
    if (!place[0].boolValue) return;
    BOOL menu = place[1].boolValue;
    int again = 2;   // rows already styled get a second look a few at a time
    NSArray *cells = [(UITableView *)list visibleCells];
    // In the menu, section headers and the mod's own row are not cells.
    if (menu) cells = list.subviews;
    for (UIView *cell in cells) {
        if ([cell isKindOfClass:FBPWallpaper.class] || objc_getAssociatedObject(cell,&ownKey)) continue;
        if ([objc_getAssociatedObject(cell,&seenKey) unsignedIntegerValue] == generation) {
            NSTimeInterval age = now - [objc_getAssociatedObject(cell,&stampKey) doubleValue];
            if (age < .3 || again == 0) continue;
            again--;
        }
        sweepCell(cell,list.bounds.size.width,menu);
    }
}

// A view painted after its cell was already styled: restyle that one cell.
static NSHashTable<UIView *> *lateCells;
static void markLate(UIView *view) {
    if (!NSThread.isMainThread) return;
    UIView *up = view;
    for (int i = 0; up && i < 14; i++, up = up.superview) {
        if (!isCell(up)) continue;
        if (!objc_getAssociatedObject(up,&seenKey)) return;
        if (!lateCells) lateCells = NSHashTable.weakObjectsHashTable;
        BOOL idle = !lateCells.allObjects.count;
        [lateCells addObject:up];
        if (idle) dispatch_async(dispatch_get_main_queue(),^{
            NSArray<UIView *> *cells = lateCells.allObjects;
            [lateCells removeAllObjects];
            if (!wallpaper || FBPViewerActive()) return;
            for (UIView *cell in cells) {
                UIView *list = cell.superview;
                while (list && ![list isKindOfClass:UIScrollView.class]) list = list.superview;
                if (list.window && !FBPIsSettingsTable(list) && walledList(list))
                    sweepCell(cell,list.bounds.size.width,inMenu(list));
            }
        });
        return;
    }
}

// The side menu scrolls up under the clock and battery. A glass strip there
// keeps them readable.
static void statusBand(UIScrollView *list) {
    UIWindow *w = list.window;
    UIView *host = list.superview;
    if (!w || !host || !placeOf(list)[0].boolValue) return;
    UIView *band = objc_getAssociatedObject(host,&bandKey);
    if (!band && list.contentOffset.y < 4) return;
    CGRect seen = [list convertRect:list.bounds toView:w];
    CGFloat top = w.safeAreaInsets.top;
    BOOL want = realGlass() && wallpaper && top > 20 && CGRectGetMinY(seen) < top - 8 &&
                seen.size.height > w.bounds.size.height * .6 && seen.size.width > w.bounds.size.width * .6 &&
                list.contentOffset.y > -list.adjustedContentInset.top + 4;
    UIView *head = headPane;
    if (want && head.window == w && !head.hidden) {
        CGRect over = [head convertRect:head.bounds toView:w];
        if (CGRectGetMaxY(over) >= top - 2 && CGRectGetMinY(over) < top) want = NO;   // the header has it
    }
    if (!want) { band.hidden = YES; return; }
    if (!band) {
        band = newPane();
        band.layer.zPosition = 20;
        objc_setAssociatedObject(host,&bandKey,band,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([band isKindOfClass:UIVisualEffectView.class])
            ((UIVisualEffectView *)band).contentView.backgroundColor =
                [UIColor.systemBackgroundColor colorWithAlphaComponent:.45];
        [screenWalls addObject:band];
    }
    if (band.superview != host) [host addSubview:band];
    CGRect frame = [host convertRect:CGRectMake(seen.origin.x,0,seen.size.width,top) fromView:w];
    if (!CGRectEqualToRect(band.frame,frame)) band.frame = frame;
    band.hidden = NO;
}

static void restoreSweep(void) {
    for (UIView *v in pills.allObjects) removePill(v);
    [pills removeAllObjects];
    for (FBPFill *entry in sweptFills.reverseObjectEnumerator) {
        if (entry.view) objc_setAssociatedObject(entry.view,&fillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [entry restore];
    }
    [sweptFills removeAllObjects];
    for (UIView *v in hushed.allObjects) v.alpha = 1;
    for (UIView *v in plates.allObjects) v.alpha = 1;
    for (CALayer *layer in hushedLayers.allObjects) layer.hidden = NO;
    [hushed removeAllObjects]; [plates removeAllObjects]; [hushedLayers removeAllObjects];
    for (UIView *wall in screenWalls.allObjects) {
        if (wall.superview && objc_getAssociatedObject(wall.superview,&headKey) == wall)
            objc_setAssociatedObject(wall.superview,&headKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *host = wall.superview;
        if ([host isKindOfClass:UITableView.class] && ((UITableView *)host).backgroundView == wall)
            ((UITableView *)host).backgroundView = nil;
        else if ([host isKindOfClass:UICollectionView.class] && ((UICollectionView *)host).backgroundView == wall)
            ((UICollectionView *)host).backgroundView = nil;
        else [wall removeFromSuperview];
    }
    [screenWalls removeAllObjects];
}

// The rows and headers of a sheet bring their own opaque page colour, which
// covers the glass just put behind them.
static void clearInside(UIView *v, CGFloat width, int depth) {
    if (depth > 9) return;
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    for (UIView *child in v.subviews.copy) {
        if (child == own || skipView(child) || isBar(child) || [child isKindOfClass:UIControl.class]) continue;
        if (child.layer.cornerRadius < 3 && child.bounds.size.width >= .8 * width &&
            child.bounds.size.height >= 2 && pagePaint(child.backgroundColor,child)) paint(child,UIColor.clearColor);
        clearCellConfiguration(child);
        clearInside(child,width,depth+1);
    }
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
        clearInside(v,v.bounds.size.width,0);
        return YES;
    }
    for (UIView *child in v.subviews.copy) if (glassPanel(child,depth+1)) return YES;
    return NO;
}

void FBPFloatingLayout(UIView *view) {
    if (!realGlass() || !view.window || !sweptFills || FBPViewerActive()) return;
    glassPanel(view,0);
}

void FBPListDetached(UIScrollView *list) {
    objc_setAssociatedObject(list,&seenKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void FBPListLayout(UIScrollView *list) {
    if (!wallpaper || !list.window || FBPViewerActive() || FBPIsSettingsTable(list)) return;
    if ([objc_getAssociatedObject(list,&seenKey) unsignedIntegerValue] != generation) {
        objc_setAssociatedObject(list,&seenKey,@(generation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        scheduleSweep();
    }
    sweepNewCells(list);
    statusBand(list);
}

// Header controls and the floating tab bar own their own materials.
// A second full-width capsule behind them makes adjacent controls merge.
void FBPBarLayout(UIView *bar) {
    if (!glass || !bar.window || FBPViewerActive()) return;
    if (sweptFills && (kindOf(bar) & FBPKindHead)) glassHead(bar);
    for (UIView *child in bar.subviews)
        if ([child isKindOfClass:UIButton.class]) FBPButtonLayout((UIButton *)child);
}

static void refresh(void) {
    static NSArray *lastOptions;
    NSArray *options = @[@(FBPVideoContrast()), @(FBPEnabled(FBPWallGlass)), @(FBPEnabled(FBPWallCards)),
                         @(FBPEnabled(FBPWallEnabled)), [FBPPrefs.shared stringForKey:FBPWallFile] ?: @"",
                         @(UIAccessibilityIsReduceTransparencyEnabled()), @(FBPEnabled(FBPKeyGlassTabBar))];
    if ([lastOptions isEqual:options]) { [FBPWallpaper refresh]; return; }
    lastOptions = options;
    ++generation;
    glass = FBPEnabled(FBPWallGlass);
    cards = FBPEnabled(FBPWallCards);
    readable = FBPVideoContrast();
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
