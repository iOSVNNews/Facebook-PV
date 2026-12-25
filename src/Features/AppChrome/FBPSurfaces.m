#import "FBPWallpaper.h"
#import "FBPFaces.h"
#import "FBPPrefs.h"
#import "FBPInk.h"
#import "FBPScreens.h"
#import "FBPTitle.h"
#import "FBPExtras.h"
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL glass, wallpaper, cards, readable;
static NSUInteger generation;
static BOOL started;
static char forcedKey, borderKey;
static char ownKey, fillKey, pillKey, seenKey, markKey, bandKey, headKey, coverKey, underKey, bareKey, metalKey, pinKey;
static const NSInteger kCard = 3, kStrip = 4;
// Every view of every row passes through here while a feed scrolls. Comparing its
// class name with dozens of words each time is what made the feed stutter: the
// answer belongs to the class, so it is worked out once.
typedef NS_OPTIONS(NSUInteger, FBPKind) {
    FBPKindKnown = 1, FBPKindSkip = 2, FBPKindButton = 4, FBPKindBar = 8, FBPKindPanel = 16, FBPKindPicture = 32,
    FBPKindMenu = 64, FBPKindExcluded = 128, FBPKindCell = 256, FBPKindComposer = 512, FBPKindHead = 1024,
    FBPKindField = 2048,                       // a search field, or what holds one
    // Views that draw their plate as a shape. Their colour is not backgroundColor.
    FBPKindShape = 4096, FBPKindInner = 8192, FBPKindCustom = 16384, FBPKindFill = 32768,
    FBPKindRound = 65536,                      // rounded by Facebook's own mask, not by its layer
    FBPKindTray = 131072,                      // the strip of buttons on top of the keyboard, writing a post
    FBPKindDraws = 262144,                     // puts something on the screen by itself
    FBPKindProfile = 1048576,                  // the controller of a profile
    FBPKindLine = 2097152,                     // a line between two rows
    FBPKindReply = 4194304,                    // the bar a comment is written in
    FBPKindMetal = 524288,                     // a button's plate painted by the graphics chip, for HDR screens
};
static BOOL excluded(NSString *name);
static BOOL panelName(NSString *name);
static BOOL pictureName(NSString *name);
static BOOL drawsClass(UIView *v);
static BOOL accentFill(UIColor *color, UIView *v);
static BOOL profileScreen(UIView *v);
static void hush(UIView *v);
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
        // "Keyboard" is in its name, yet it is a bar of the composer and not a keyboard.
        if ([name containsString:@"ComposerInlineKeyboardToolbar"]) kind = (kind & ~FBPKindSkip) | FBPKindTray;
        if ([name containsString:@"RoundedCorner"] && [object respondsToSelector:@selector(cornerRadius)]) kind |= FBPKindRound;
        if (drawsClass(object)) kind |= FBPKindDraws;
        if ([name containsString:@"BackgroundEDR"]) kind |= FBPKindMetal;
        if ([name hasSuffix:@"LineComponentInternalView"]) kind |= FBPKindLine;
        if ([name hasSuffix:@"FBComposerView"] || [name containsString:@"ComposerViewFooterView"]) kind |= FBPKindComposer;
        if ([name hasSuffix:@"FBCommentComposerWithDrawersComponentView"] || [name isEqualToString:@"FBCommentComposerView"]) kind |= FBPKindReply;
        if ([object isKindOfClass:UITableViewCell.class] || [object isKindOfClass:UICollectionViewCell.class]) kind |= FBPKindCell;
        if (pictureName(name)) kind |= FBPKindPicture;
        if ([name containsString:@"NavigationBar"] || [name containsString:@"TabBar"]) kind |= FBPKindBar;
        if ([name containsString:@"Button"]) kind |= FBPKindButton;
        for (NSString *part in @[@"SearchField",@"SearchBar",@"SearchBox",@"SearchTextField",@"SearchInput"])
            if ([name containsString:part]) kind |= FBPKindField;
        if ([object isKindOfClass:UITextField.class] && [name containsString:@"Search"]) kind |= FBPKindField;
        if ([[[object class] layerClass] isSubclassOfClass:CAShapeLayer.class]) {
            kind |= FBPKindShape;
            if ([object respondsToSelector:NSSelectorFromString(@"setInnerFillColor:")] &&
                [object respondsToSelector:NSSelectorFromString(@"innerFillColor")]) kind |= FBPKindInner;
            else if (class_getInstanceVariable([object class],"_shapeBackgroundColor")) kind |= FBPKindCustom;
            else if ([object respondsToSelector:@selector(setFillColor:)] &&
                     [object respondsToSelector:NSSelectorFromString(@"fillColor")]) kind |= FBPKindFill;
        }
        if ([object isKindOfClass:UINavigationBar.class] || [name hasSuffix:@"FBNavigationBar"] ||
            [name hasSuffix:@"FBMovableNavigationBarView"] || [name hasSuffix:@"EmbeddedNavigationBar"]) kind |= FBPKindHead;
    } else {
        if ([name containsString:@"Bookmarks"]) kind |= FBPKindMenu;
        if ([name containsString:@"Profile"] || [name containsString:@"Timeline"]) kind |= FBPKindProfile;
        if (excluded(name)) kind |= FBPKindExcluded;
        else if ([name containsString:@"Composer"]) kind |= FBPKindComposer;
    }
    // The box round a button's parts ("Bảng điều khiển", "Bạn bè") is a picture view that never has
    // a picture. Taken for one, nothing inside it was ever looked at.
    if ([name hasPrefix:@"FDSTouchState"]) kind &= ~(FBPKindSkip | FBPKindPicture);
    if (panelName(name)) kind |= FBPKindPanel;
    CFDictionarySetValue(kinds,type,(const void *)kind);
    return kind;
}
BOOL FBPSurfaceGlass(void) { return glass; }
// A picture, and not a picture view that only holds other views.
static BOOL pictureView(UIView *v) {
    return [v isKindOfClass:UIImageView.class] && (((UIImageView *)v).image || !v.subviews.count);
}
BOOL FBPHasPane(UIView *v) { UIView *pane = objc_getAssociatedObject(v,&pillKey); return pane && pane.superview == v && !pane.hidden; }
static void scheduleSweep(void);
static void restoreSweep(void);
void FBPTellComposer(UIView *composer);
static void sweepNewCells(UIScrollView *list);
static BOOL markLate(UIView *view);
static void removePill(UIView *v);
static UIView *wideControl(UIView *v, CGFloat width, int depth);
static BOOL holdsWall(UIView *v);
static BOOL skipView(UIView *v);
static BOOL floatsOverList(UIView *v);
static void dropCard(UIView *v);
static BOOL glassPanel(UIView *v, int depth);
static BOOL holdsPane(UIView *v, int depth);
static BOOL platePicture(UIView *v);

static BOOL realGlass(void) {
    static BOOL has; static dispatch_once_t once;
    dispatch_once(&once,^{ has = NSClassFromString(@"UIGlassEffect") != nil; });
    return glass && has && !UIAccessibilityIsReduceTransparencyEnabled();
}

// "Liquid LS": the glass of LSNguyen's ZaloLiquidGlass. Clear glass with a thin dark shade, and
// whatever is as low as a button rounded into a capsule of up to 22 points.
static int lsState = -1;
BOOL FBPLiquidLS(void) {
    if (lsState < 0) lsState = FBPEnabled(FBPWallLS);
    return lsState == 1;
}
CGFloat FBPLSRadius(CGFloat radius, CGFloat height) {
    return FBPLiquidLS() && radius >= 4 && height <= 60 ? MIN(22,height / 2) : radius;
}
// The thin bright edge is what its glass is known by. A bar from side to side has none.
void FBPLSRim(UIView *pane) {
    CGSize size = pane.bounds.size;
    CGFloat screen = (pane.window ?: UIApplication.sharedApplication.keyWindow).bounds.size.width;
    BOOL on = FBPLiquidLS() && size.width >= 16 && size.height >= 14 && size.width < screen - 3 && size.height < 420;
    CGFloat width = on ? .8 : 0;
    if (pane.layer.borderWidth != width) pane.layer.borderWidth = width;
    if (on) pane.layer.borderColor = [UIColor colorWithWhite:1 alpha:pane.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? .38 : .6].CGColor;
}
// Less shade under its glass, so that more of the picture is seen.
static UIColor *lsVeil(UIColor *veil) {
    return veil && FBPLiquidLS() ? [veil colorWithAlphaComponent:CGColorGetAlpha(veil.CGColor) * .6] : veil;
}
UIVisualEffect *FBPGlassMaterial(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    Class cls = NSClassFromString(@"UIGlassEffect");
    SEL sel = @selector(effectWithStyle:);
    if ([cls respondsToSelector:sel]) {
        // Clear system glass. Keep
        // the control's own highlighting instead of animating it twice.
        id effect = ((id (*)(id,SEL,NSInteger))objc_msgSend)(cls,sel,1);
        if ([effect isKindOfClass:UIVisualEffect.class]) {
            SEL interactive = NSSelectorFromString(@"setInteractive:");
            if ([effect respondsToSelector:interactive])
                ((void (*)(id,SEL,BOOL))objc_msgSend)(effect,interactive,NO);
            return effect;                       // its shade: FBPShadedGlass
        }
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
}

// The light shade that suits the foreground. As the glass's own tint it came and went while the
// glass came up or the page under it slid (seen frame by frame in the same glass in Zalo), so it
// is a plain layer that stands still. Glass that is given another material has no such shade.
@implementation FBPShadedGlass {
    CALayer *_shade;
    BOOL _made;
}
- (instancetype)initWithEffect:(UIVisualEffect *)effect {
    if ((self = [super initWithEffect:effect])) {
        _made = YES;
        if ([effect isKindOfClass:NSClassFromString(@"UIGlassEffect")]) {
            _shade = [CALayer layer];
            [self.contentView.layer insertSublayer:_shade atIndex:0];
            [self shade];
        }
    }
    return self;
}
- (void)setEffect:(UIVisualEffect *)effect {
    [super setEffect:effect];
    if (_made && _shade) { [_shade removeFromSuperlayer]; _shade = nil; }
}
- (void)shade {
    if (!_shade) return;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *color = FBPLiquidLS() ? [UIColor colorWithWhite:0 alpha:dark ? .18 : .06] : [UIColor colorWithWhite:dark ? 0 : 1 alpha:dark ? .08 : .14];
    CGRect all = self.contentView.bounds;
    if (CGRectEqualToRect(_shade.frame,all) && _shade.backgroundColor && CGColorEqualToColor(_shade.backgroundColor,color.CGColor)) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _shade.frame = all;
    _shade.backgroundColor = color.CGColor;
    [CATransaction commit];
}
- (void)layoutSubviews { [super layoutSubviews]; [self shade]; }
- (void)traitCollectionDidChange:(UITraitCollection *)before { [super traitCollectionDidChange:before]; [self shade]; }
@end

// The colour a view fills itself with, wherever its class keeps it.
static UIColor *fillOf(UIView *v) {
    FBPKind kind = kindOf(v);
    if (!(kind & FBPKindShape)) return v.backgroundColor;
    id color = nil;
    if (kind & FBPKindInner) color = ((id (*)(id,SEL))objc_msgSend)(v,NSSelectorFromString(@"innerFillColor"));
    else if (kind & FBPKindCustom) color = object_getIvar(v,class_getInstanceVariable(v.class,"_shapeBackgroundColor"));
    else if (kind & FBPKindFill) color = ((id (*)(id,SEL))objc_msgSend)(v,NSSelectorFromString(@"fillColor"));
    else {
        // A shape layer is black until told otherwise, so one without a path says nothing.
        CAShapeLayer *layer = (CAShapeLayer *)v.layer;
        CGColorRef fill = layer.path ? layer.fillColor : NULL;
        color = fill ? [UIColor colorWithCGColor:fill] : nil;
    }
    return [color isKindOfClass:UIColor.class] ? color : nil;
}
static void setFill(UIView *v, UIColor *color) {
    FBPKind kind = kindOf(v);
    // Its setBackgroundColor: is empty; the line's colour goes in by another door.
    if (kind & FBPKindLine) v.layer.backgroundColor = color.CGColor;
    else if (!(kind & FBPKindShape) || (kind & FBPKindCustom)) v.backgroundColor = color;
    else if (kind & FBPKindInner) ((void (*)(id,SEL,id))objc_msgSend)(v,NSSelectorFromString(@"setInnerFillColor:"),color);
    else if (kind & FBPKindFill) ((void (*)(id,SEL,id))objc_msgSend)(v,@selector(setFillColor:),color);
    else ((CAShapeLayer *)v.layer).fillColor = color.CGColor;
    // These classes hand the colour to their layer when they lay out.
    if (kind & (FBPKindInner|FBPKindCustom)) [v setNeedsLayout];
}

// How round a plate is. A shape is asked at its four corners; one that is not a plain
// rounded box (a ring, a tail, a cut-out) answers -1.
// Since iOS 26 Facebook rounds its buttons, chips and cards through the view's corner
// configuration. The layer's own radius stays 0 then, which is why they all passed for
// square and were left grey.
static CGFloat outerRadius(UIView *v);
static CGFloat viewRadius(UIView *v) {
    CGFloat radius = v.layer.cornerRadius;
    if (radius <= 0 && (kindOf(v) & FBPKindRound)) radius = ((CGFloat (*)(id,SEL))objc_msgSend)(v,@selector(cornerRadius));
    static SEL ask; static BOOL can; static dispatch_once_t once;
    dispatch_once(&once,^{
        ask = NSSelectorFromString(@"effectiveRadiusForCorner:");
        can = [UIView instancesRespondToSelector:ask];
    });
    if (radius > 0 || !can) return radius;
    CGFloat (*of)(id,SEL,NSUInteger) = (CGFloat (*)(id,SEL,NSUInteger))objc_msgSend;
    radius = MAX(of(v,ask,UIRectCornerTopLeft),of(v,ask,UIRectCornerBottomRight));
    return isfinite(radius) && radius > 0 ? MIN(radius,MIN(v.bounds.size.width,v.bounds.size.height)/2) : 0;
}
static CGFloat plateRadius(UIView *v) {
    if (!(kindOf(v) & FBPKindShape)) return viewRadius(v);
    CGPathRef path = ((CAShapeLayer *)v.layer).path;
    CGSize size = v.bounds.size;
    if (!path) for (CALayer *layer in v.layer.sublayers)
        if ([layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).path) { path = ((CAShapeLayer *)layer).path; break; }
    if (!path || size.width < 4 || size.height < 4) return v.layer.cornerRadius;
    CGRect box = CGPathGetBoundingBox(path);
    if (fabs(box.size.width - size.width) > 3 || fabs(box.size.height - size.height) > 3 ||
        !CGPathContainsPoint(path,NULL,CGPointMake(CGRectGetMidX(box),CGRectGetMidY(box)),true)) return -1;
    CGFloat most = 0, half = MIN(box.size.width,box.size.height) / 2;
    for (int corner = 0; corner < 4; corner++) {
        CGFloat lo = 0, hi = half;
        for (int step = 0; step < 11; step++) {
            CGFloat d = (lo + hi) / 2;
            CGPoint at = CGPointMake(corner & 1 ? CGRectGetMaxX(box) - d : CGRectGetMinX(box) + d,
                                     corner & 2 ? CGRectGetMaxY(box) - d : CGRectGetMinY(box) + d);
            if (CGPathContainsPoint(path,NULL,at,true)) hi = d; else lo = d;
        }
        most = MAX(most,hi / .293);
    }
    return MIN(most,half);
}

// Two see-through paints are the same paint, whatever their colour channels say.
static BOOL sameFill(UIColor *a, UIColor *b) {
    if (!a || !b) return NO;
    return [a isEqual:b] || (CGColorGetAlpha(a.CGColor) < .01 && CGColorGetAlpha(b.CGColor) < .01);
}

// When a row was last looked at, and where it stood then.
@interface FBPCellMark : NSObject
@property(nonatomic) NSUInteger generation;
@property(nonatomic) CFTimeInterval at;
@property(nonatomic) CGRect frame;
@property(nonatomic) int looks;
@end
@implementation FBPCellMark
@end

// One snapshot per ownership interval. Never overwrite it on a scroll pass.
// If Facebook reconfigured a row in between, its newer style takes priority.
@interface FBPFill : NSObject
@property(nonatomic,weak) UIView *view;
@property(nonatomic,strong) UIColor *before, *after;
@property(nonatomic,strong) UIColor *veil;      // laid thinly on the glass: a blue button stays blue
@property(nonatomic) BOOL bar, wantsClear;      // part of a header, and Facebook wants it see-through just now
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
    } else if (sameFill(fillOf(v),self.after ?: UIColor.clearColor)) setFill(v,self.before);
}
@end

// A piece of glass or a wallpaper that comes and goes, or jumps between two sizes, several times
// within a moment: what the eye sees as flicker. For the log: class names and sizes only.
@interface FBPFlips : NSObject
@property(nonatomic) int stood;                  // 0 never looked at, 1 glass is there, 2 it is not
@property(nonatomic) BOOL asked;
@property(nonatomic) CFTimeInterval began, latest;
@property(nonatomic) int count;
@property(nonatomic) CGSize last, before;
@end
@implementation FBPFlips
@end
static FBPFlips *flipsOf(UIView *v) {
    static char flipKey;
    FBPFlips *f = objc_getAssociatedObject(v,&flipKey);
    if (!f) { f = [FBPFlips new]; objc_setAssociatedObject(v,&flipKey,f,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return f;
}
void FBPFlipped(UIView *counted, UIView *v, UIView *host, NSString *what) {
    static int told;
    if (!counted || told >= 40 || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    FBPFlips *f = flipsOf(counted);
    CFTimeInterval now = CACurrentMediaTime();
    if (now - f.latest < .008) return;               // several panes put in one go
    f.latest = now;
    if (now - f.began > 1.5) { f.began = now; f.count = 0; }
    if (++f.count != 3) return;
    told++;
    UIResponder *vc = host;
    while (vc && ![vc isKindOfClass:UIViewController.class]) vc = vc.nextResponder;
    FBPTraceLine(@"nháy: %@ %@ %.0fx%.0f trong %@ < %@ ở %@, 3 lần trong %.1f giây",[v isKindOfClass:FBPWallpaper.class] ? @"nền" : @"kính",what,v.bounds.size.width,v.bounds.size.height,
                 NSStringFromClass(host.class),NSStringFromClass(host.superview.class),vc ? NSStringFromClass(vc.class) : @"-",now - f.began);
}
@interface FBPPane : FBPShadedGlass
@end
static BOOL showsPane(UIView *host) {
    for (UIView *sub in host.subviews) if ([sub isKindOfClass:FBPPane.class] && !sub.hidden) return YES;
    return NO;
}
// Taken away and put back in one go is never drawn: what is left at the end of the turn counts.
// Made anew it is another pane each time, so the view that holds it is the one that is watched.
static void maybeFlipped(UIView *pane, UIView *host, NSString *what) {
    if (!host.window) return;
    FBPFlips *f = flipsOf(host);
    if (!f.stood) f.stood = showsPane(host) ? 1 : 2;
    if (f.asked) return;
    f.asked = YES;
    __weak UIView *weakHost = host, *weakPane = pane;
    dispatch_async(dispatch_get_main_queue(),^{
        UIView *under = weakHost;
        if (!under) return;
        FBPFlips *mark = flipsOf(under);
        mark.asked = NO;
        if (!under.window) { mark.stood = 0; return; }        // the row itself went away
        int now = showsPane(under) ? 1 : 2;
        if (now == mark.stood) return;
        mark.stood = now;
        FBPFlipped(under,weakPane ?: under,under,what);
    });
}
@implementation FBPPane
- (void)willMoveToSuperview:(UIView *)next {
    if (self.window && self.superview != next) maybeFlipped(self,self.superview,@"gỡ ra gắn lại");
    [super willMoveToSuperview:next];
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.superview.window) maybeFlipped(self,self.superview,@"gỡ ra gắn lại");
}
- (void)setHidden:(BOOL)hidden {
    if (hidden != self.hidden && self.window) maybeFlipped(self,self.superview,@"ẩn rồi hiện");
    [super setHidden:hidden];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    FBPFlips *f = flipsOf(self);
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size,f.last)) return;
    if (self.window && f.last.width > 0 && CGSizeEqualToSize(size,f.before)) FBPFlipped(self,self,self.superview,@"nhảy giữa hai cỡ");
    f.before = f.last; f.last = size;
}
@end

static NSUInteger wallSerial;                    // how many wallpapers were hung so far
static BOOL insideSheet(UIView *v);
static UIView *newPane(void) {
    UIVisualEffect *material = FBPGlassMaterial();
    UIView *pane = material ? [[FBPPane alloc] initWithEffect:material] : [UIView new];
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
static void sweep(void);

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

// "Tìm kiếm nhạc", the gallery of "Tạo tin": named after pickers and cameras, and plain pages all
// the same, one solid colour with a list on it. Those get the wallpaper and the glass like any other.
static NSHashTable<UIViewController *> *openPages;
static BOOL pagePaint(UIColor *color, UIView *v);
static BOOL hardName(NSString *name) {
    for (NSString *part in @[@"Reel",@"Video",@"Player",@"Call",@"RTC",@"WebView",@"Login",@"Checkpoint",@"Theater",@"Lightbox",@"Immersive",
                             @"Checkout",@"Payment",@"Map",@"Alert",@"Keyboard",@"Viewer",@"PhotoView",@"Slideshow",@"Capture"])
        if ([name containsString:part]) return YES;
    return [name containsString:@"Browser"] && ![name containsString:@"Music"] && ![name containsString:@"Audio"];
}
static BOOL liveLayer(CALayer *layer, CGSize screen, int depth, int *left) {
    if (--*left < 0 || layer.hidden || layer.bounds.size.width < .5 * screen.width || layer.bounds.size.height < .3 * screen.height) return NO;
    NSString *name = NSStringFromClass(layer.class);
    if ([name hasPrefix:@"AV"] || [name containsString:@"Metal"] || [name containsString:@"EAGL"] || [name containsString:@"SampleBuffer"]) return YES;
    if (depth < 12) for (CALayer *sub in layer.sublayers) if (liveLayer(sub,screen,depth + 1,left)) return YES;
    return NO;
}
static UIScrollView *pageList(UIView *v, CGSize screen, int depth, BOOL *solid) {
    if (v.hidden || v.alpha < .5 || v.bounds.size.width < .9 * screen.width || v.bounds.size.height < .35 * screen.height || objc_getAssociatedObject(v,&ownKey)) return nil;
    if (pagePaint(v.backgroundColor,v)) *solid = YES;
    if ([v isKindOfClass:UITableView.class]) return (UIScrollView *)v;
    if ([v isKindOfClass:UICollectionView.class]) {
        UICollectionView *list = (UICollectionView *)v;
        if (!list.isPagingEnabled && (list.contentSize.height > list.bounds.size.height + 40 || list.visibleCells.count > 3) && list.contentSize.width <= list.bounds.size.width + 40) return list;
    }
    if (depth < 14) for (UIView *sub in v.subviews) { UIScrollView *found = pageList(sub,screen,depth + 1,solid); if (found) return found; }
    return nil;
}
static BOOL openPage(UIViewController *vc) {
    if ([openPages containsObject:vc]) return YES;
    UIView *root = vc.viewIfLoaded;
    if (!wallpaper || !root.window || FBPViewerActive()) return NO;
    NSString *name = NSStringFromClass(vc.class);
    if (hardName(name)) return NO;
    if (insideSheet(root)) {                       // the sheet has its wallpaper: a page left out in it was a solid slab on that
        if (!openPages) openPages = NSHashTable.weakObjectsHashTable;
        [openPages addObject:vc];
        return YES;
    }
    static char askedKey;
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *asked = objc_getAssociatedObject(vc,&askedKey);
    if (asked && now - asked.doubleValue < .15) return NO;
    objc_setAssociatedObject(vc,&askedKey,@(now),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL open = NO;
    for (UIViewController *up = vc.parentViewController; up && !open; up = up.parentViewController) open = [openPages containsObject:up];
    if (!open) {
        CGSize screen = root.window.bounds.size;
        if (root.bounds.size.width < .92 * screen.width || root.bounds.size.height < .6 * screen.height) return NO;
        BOOL solid = NO;
        int left = 400;
        UIScrollView *list = pageList(root,screen,0,&solid);
        if (!list || !solid || liveLayer(root.layer,screen,0,&left)) return NO;
        FBPTraceLine(@"glass: mở nền cho %@",name);
    }
    if (!openPages) openPages = NSHashTable.weakObjectsHashTable;
    [openPages addObject:vc];
    return YES;
}
static BOOL opened_(UIResponder *r) { return openPages.count && [openPages containsObject:(UIViewController *)r]; }
static BOOL leftOut(UIResponder *r) {
    return (kindOf(r) & FBPKindExcluded) && !([r isKindOfClass:UIViewController.class] && openPage((UIViewController *)r));
}
static BOOL skipView(UIView *v) {
    if (v.hidden || (kindOf(v) & FBPKindSkip) || FBPIsSettingsTable(v) || objc_getAssociatedObject(v,&ownKey)) return YES;
    UIResponder *owner = v.nextResponder;
    return owner != v.superview && [owner isKindOfClass:UIViewController.class] && (kindOf(owner) & FBPKindExcluded) &&
           v.bounds.size.height > .7 * v.window.bounds.size.height && leftOut(owner);
}

// Asked several times for every view of every pass, and working out a colour that has a light
// and a dark side is slow. Facebook keeps its colours, so the answers can be kept too.
static BOOL rgba(UIColor *color, UIView *v, CGFloat *out) {
    if (!color) return NO;
    if (!NSThread.isMainThread) return [[color resolvedColorWithTraitCollection:v.traitCollection] getRed:&out[0] green:&out[1] blue:&out[2] alpha:&out[3]];
    enum { slots = 512 };
    static UIColor *keys[slots];
    static CGFloat known[slots][4];
    static unsigned char sides[slots];
    BOOL dark = v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    NSUInteger at = ((((uintptr_t)(__bridge void *)color) >> 4) * 2654435761u >> 7) % slots;
    if (keys[at] != color || sides[at] != 1 + dark) {
        CGFloat c[4];
        if (![[color resolvedColorWithTraitCollection:v.traitCollection] getRed:&c[0] green:&c[1] blue:&c[2] alpha:&c[3]]) return NO;
        keys[at] = color; sides[at] = 1 + dark;
        memcpy(known[at],c,sizeof c);
    }
    memcpy(out,known[at],sizeof known[at]);
    return YES;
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

// The grey of a stripe that runs from edge to edge, after the palette made it a thin white.
static BOOL paleStripe(UIColor *color, UIView *v) {
    CGFloat c[4];
    return rgba(color,v,c) && c[3] >= .05 && c[3] < .2 && MIN(c[0],MIN(c[1],c[2])) > .95;
}
static BOOL greyFill(UIColor *color, UIView *v) {
    CGFloat c[4];
    if (!rgba(color,v,c) || c[3] < .02) return NO;
    if (c[3] < .25) return YES;
    CGFloat hi = MAX(c[0],MAX(c[1],c[2])), lo = MIN(c[0],MIN(c[1],c[2]));
    if (hi - lo >= .08) return NO;
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? hi < .42 : lo > .78;
}

// Facebook's blue plates ("Bảng điều khiển", "Theo dõi").
static const CGFloat kAccentVeil = .58;
static BOOL accentFill(UIColor *color, UIView *v) {
    CGFloat c[4], h = 0, s = 0, b = 0, a = 0;
    if (!rgba(color,v,c) || c[3] < .85) return NO;
    if (![[UIColor colorWithRed:c[0] green:c[1] blue:c[2] alpha:1] getHue:&h saturation:&s brightness:&b alpha:&a]) return NO;
    return s > .55 && b > .55 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) > .4 && FBPInkIsAccent(h * 360);
}

// A replacement is allowed to suppress ONLY the opaque page paint that
// this view previously contributed. Accent colours and unowned views pass.
static char thinKey;                                                   // thin fills of a sheet or a story that glass took the place of
UIColor *FBPSurfaceFill(UIView *view, UIColor *requested) {
    if (!wallpaper && !glass) return requested;
    UIView *pane = objc_getAssociatedObject(view,&pillKey);
    FBPFill *entry = objc_getAssociatedObject(view,&fillKey);
    // A nil (a row going back from its pressed look, for one) never takes the
    // glass away here. The next look at the cell decides.
    if (!requested) return requested;
    if (entry.after && [requested isEqual:entry.after]) return requested;
    // A row of a sheet let go of: the thin fill that was taken from it is asked for again.
    if (entry.after && entry.before && objc_getAssociatedObject(view,&thinKey) && [requested isEqual:entry.before]) return entry.after;
    // A header that is clear over a cover photo and solid once the page is scrolled.
    if (entry.bar || pane.tag == kStrip) {
        entry.wantsClear = CGColorGetAlpha(requested.CGColor) < .5;
        if (pane.tag == kStrip) pane.hidden = entry.wantsClear;
    }
    if (entry.veil && entry.after && accentFill(requested,view)) {
        entry.before = requested;
        entry.veil = [requested colorWithAlphaComponent:kAccentVeil];
        return entry.after;
    }
    if (entry.after && (pagePaint(requested,view) || (pane && greyFill(requested,view)))) {
        entry.before = requested;
        entry.veil = nil;
        return entry.after;
    }
    // Another colour is a meaning of its own (a button that turned blue): no glass on it.
    if (pane && pane.tag == kCard && !pagePaint(requested,view) && !greyFill(requested,view) &&
        CGColorGetAlpha(requested.CGColor) > .05) {
        removePill(view);
        entry.after = entry.veil = nil;
        return requested;
    }
    if (wallpaper && view.window && (pagePaint(requested,view) || greyFill(requested,view)) &&
        !markLate(view) && (entry || (kindOf(view) & FBPKindShape) ||
        // a solid stripe right across the page, painted after the last look at it
        // or a whole page
        (view.bounds.size.height >= 30 && (view.bounds.size.height <= 140 || view.bounds.size.height >= .5 * view.window.bounds.size.height) &&
         view.bounds.size.width >= .9 * view.window.bounds.size.width))) scheduleSweep();
    return requested;
}

// The dark lines between the parts of a page are the page's own colour, showing between two
// cards. Over a wallpaper there is nothing for them to show.
UIColor *FBPLineFill(UIView *view, UIColor *requested) {
    if (!wallpaper || !requested) return requested;
    CGFloat c[4];
    if (!pagePaint(requested,view) || !rgba(requested,view,c)) return requested;
    BOOL dark = view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    return !dark || MAX(c[0],MAX(c[1],c[2])) < .13 ? UIColor.clearColor : requested;
}

// For the log: why a plate was, or was not, given its glass.
NSString *FBPSurfaceWhy(UIView *v) {
    BOOL walled = NO, inGlass = NO, over = NO;
    for (UIView *up = v.superview; up; up = up.superview) {
        if (holdsWall(up)) walled = YES;
        if (FBPHasPane(up)) inGlass = YES;
        if (kindOf(up) & (FBPKindBar | FBPKindHead)) over = YES;
    }
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    return [NSString stringWithFormat:@"[bo%.0f loại%lx%@%@%@%@%@%@]",plateRadius(v),(unsigned long)kindOf(v),walled ? @"" : @" ngoài-nền",inGlass ? @" trong-kính" : @"",
        over ? @" trong-thanh" : @"",entry ? (entry.after ? @" đã-sơn" : @" từng-sơn") : @"",skipView(v) ? @" bỏ-qua" : @"",floatsOverList(v) ? @" nổi-trên-danh-sách" : @""];
}

static void paint(UIView *v, UIColor *color) {
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    if (!entry) {
        entry = [FBPFill new];
        entry.view = v;
        objc_setAssociatedObject(v,&fillKey,entry,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sweptFills addObject:entry];
    }
    UIColor *now = fillOf(v);
    if (!entry.after || ![now isEqual:entry.after]) entry.before = now;
    entry.after = nil;
    setFill(v,color);
    entry.after = fillOf(v) ?: color;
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
    BOOL ours = sameFill(fillOf(v),entry.after);
    entry.after = entry.veil = nil;
    // A bubble that grew past card size must get its own fill back.
    if (ours) setFill(v,entry.before);
}

// Facebook lays some plates OVER the words they belong to: what lights up under a finger, the
// chosen one of a row of chips. Glass there bends the words beneath it, so it keeps its paint.
static BOOL smallPart(UIView *v, CGRect mine, BOOL inside, int depth) {
    if (v.hidden || v.alpha < .02 || objc_getAssociatedObject(v,&ownKey) || [v isKindOfClass:FBPWallpaper.class] || [v isKindOfClass:UIVisualEffectView.class]) return NO;
    BOOL words = ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) || ((kindOf(v) & FBPKindDraws) && v.layer.contents);
    BOOL sign = [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image;
    if (words || sign) {
        CGRect at = [v convertRect:v.bounds toView:nil];
        if (at.size.height < .85 * mine.size.height && (words || at.size.width < .85 * mine.size.width) &&
            (inside || CGRectContainsPoint(mine,CGPointMake(CGRectGetMidX(at),CGRectGetMidY(at))))) return YES;
    }
    if (depth < 9) for (UIView *sub in v.subviews) if (smallPart(sub,mine,inside,depth + 1)) return YES;
    return NO;
}
static BOOL coversWords(UIView *v) {
    if (!v.window || [v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class] || [v isKindOfClass:UISearchBar.class]) return NO;
    if ((kindOf(v) & FBPKindDraws) && v.layer.contents) return YES;       // its own words are drawn in it
    CGRect mine = [v convertRect:v.bounds toView:nil];
    for (UIView *sub in v.subviews) if (smallPart(sub,mine,YES,0)) return NO;
    UIView *child = v;
    for (int level = 0; level < 6; level++) {
        UIView *up = child.superview;
        if (!up || [up isKindOfClass:UIScrollView.class] || up.bounds.size.width > mine.size.width + 40 || up.bounds.size.height > mine.size.height + 40) return NO;
        for (UIView *other in up.subviews) {
            if (other == child) break;
            if (smallPart(other,mine,NO,0)) return YES;
        }
        child = up;
    }
    return NO;
}
static BOOL bareAgain(UIView *v) {
    if (!coversWords(v)) return NO;
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (pane && pane.tag != kCard) return NO;
    removePill(v);
    objc_setAssociatedObject(v,&forcedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    if (entry.after) { UIColor *was = entry.before; entry.after = entry.veil = nil; setFill(v,was); }
    return YES;
}

// A button that hangs over a feed and does not move with it ("Xem bài viết mới"): whatever comes
// by beneath may be white, and its words are white too.
static BOOL holdsTallList(UIView *v, CGPoint at, int depth) {
    if (v.hidden || v.alpha < .02 || v.bounds.size.height < 300) return NO;
    if ([v isKindOfClass:UIScrollView.class]) return CGRectContainsPoint([v convertRect:v.bounds toView:nil],at);
    if (depth < 7) for (UIView *sub in v.subviews) if (holdsTallList(sub,at,depth + 1)) return YES;
    return NO;
}
BOOL FBPFloatsFree(UIView *v) {
    if (!v.window || v.bounds.size.height > 64 || v.bounds.size.height < 24) return NO;
    CGPoint at = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds),CGRectGetMidY(v.bounds)) toView:nil];
    UIView *child = v;
    for (int level = 0; level < 18; level++) {
        UIView *up = child.superview;
        if (!up || [up isKindOfClass:UIWindow.class] || [up isKindOfClass:UIScrollView.class] || FBPHasPane(up)) return NO;
        if (kindOf(up) & (FBPKindBar | FBPKindHead | FBPKindReply | FBPKindMenu | FBPKindPanel | FBPKindTray)) return NO;
        for (UIView *other in up.subviews) {
            if (other == child) break;
            if (holdsTallList(other,at,0)) return YES;
        }
        child = up;
    }
    return NO;
}
static UIColor *readableVeil(UIView *v, UIColor *veil) {
    if (!FBPFloatsFree(v)) return veil;
    CGFloat c[4];
    if (veil && rgba(veil,v,c) && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) > .3) return [veil colorWithAlphaComponent:.86];
    return [UIColor colorWithWhite:.04 alpha:.6];
}

// One system glass per card, behind everything the view holds. It follows the
// view by itself, so nothing has to chase it while the list scrolls.
static void giveCard(UIView *v, CGRect frame, CGFloat radius) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (pane && pane.tag != kCard) return;
    if (bareAgain(v)) return;
    radius = FBPLSRadius(radius,frame.size.height);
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
        if ([glassPane isKindOfClass:UIVisualEffectView.class]) FBPLSRim(glassPane);
        if ([glassPane isKindOfClass:UIVisualEffectView.class])
            ((UIVisualEffectView *)glassPane).contentView.backgroundColor = readableVeil(v,lsVeil(((FBPFill *)objc_getAssociatedObject(v,&fillKey)).veil)) ?:
                (readable && !FBPLiquidLS() ? [UIColor.systemBackgroundColor colorWithAlphaComponent:.22] : UIColor.clearColor);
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

static UIView *readablePane(void);
static char liftKey;                                                   // by how much the glass of a sheet begins above it
static void givePill(UIView *v, CGFloat radius, NSInteger kind) {
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (!pane) {
        pane = kind == 2 ? readablePane() : newPane();                 // a sheet blurs the page, its words ran through the sheet's own
        objc_setAssociatedObject(v,&pillKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pills addObject:v];
    }
    pane.tag = kind;
    // A sheet that is dragged taller lays out its parts later than itself.
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // Clear glass over a feed leaves the text on a sheet hard to read.
    if (kind == 2 && [pane isKindOfClass:UIVisualEffectView.class])
        ((UIVisualEffectView *)pane).contentView.backgroundColor =
            [UIColor.systemBackgroundColor colorWithAlphaComponent:FBPLiquidLS() ? .4 : .55];
    if (pane.superview != v || v.subviews.firstObject != pane) [v insertSubview:pane atIndex:0];
    CGFloat lift = [objc_getAssociatedObject(v,&liftKey) doubleValue];
    CGRect frame = CGRectMake(0,-lift,v.bounds.size.width,v.bounds.size.height + lift);
    if (!CGRectEqualToRect(pane.frame,frame)) pane.frame = frame;
    pane.layer.cornerRadius = radius;
    if ([pane isKindOfClass:UIVisualEffectView.class]) FBPLSRim(pane);
}

// A header that floats over a list must not turn transparent: rows scrolling
// under it would run through its text. Preserve its original fill.
static BOOL holdsList(UIView *v, CGFloat least, int depth) {
    if (v.hidden || v.bounds.size.height < least) return NO;
    if ([v isKindOfClass:UIScrollView.class]) return YES;
    if (depth < 3) for (UIView *sub in v.subviews) if (holdsList(sub,least,depth+1)) return YES;
    return NO;
}
static BOOL floatsOverList(UIView *v) {
    CGSize size = v.bounds.size;
    if (size.height > 140) return NO;
    // The stripe can fill a view or two of its own size before it meets the list.
    for (int level = 0; level < 4 && v.superview; level++) {
        NSArray<UIView *> *siblings = v.superview.subviews;
        NSUInteger at = [siblings indexOfObjectIdenticalTo:v];
        if (at == NSNotFound) return NO;
        for (NSUInteger i = 0; i < at; i++)
            if (CGRectIntersectsRect(CGRectInset(siblings[i].frame,0,1),v.frame) && holdsList(siblings[i],size.height * 2,0)) return YES;
        if (fabs(v.superview.bounds.size.height - size.height) > 3) return NO;
        v = v.superview;
    }
    return NO;
}
static UIView *readablePane(void);
// Glass in place of its solid paint: the rows under it show through, blurred.
static void glassStrip(UIView *v) {
    static UIColor *open; static dispatch_once_t once;
    dispatch_once(&once,^{ open = [UIColor colorWithWhite:.5 alpha:.0012]; });   // told apart from Facebook's own "clear"
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (pane && pane.tag != kStrip) { removePill(v); pane = nil; }
    paint(v,open);
    if (!pane) {
        pane = readablePane();
        pane.tag = kStrip;
        pane.layer.zPosition = -1;
        pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(v,&pillKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [pills addObject:v];
    }
    [UIView performWithoutAnimation:^{
        if (pane.superview != v) [v insertSubview:pane atIndex:0];
        pane.frame = v.bounds;
        pane.hidden = NO;
    }];
}
// A profile, one's own or another person's.
static BOOL profileScreen(UIView *v) {
    for (UIResponder *r = v; r; r = r.nextResponder)
        if ([r isKindOfClass:UINavigationController.class]) {
            NSString *name = NSStringFromClass(((UINavigationController *)r).topViewController.class);
            return [name containsString:@"Profile"] || [name containsString:@"Timeline"];
        } else if ([r isKindOfClass:UIViewController.class]) {
            NSString *name = NSStringFromClass(r.class);
            if ([name containsString:@"Profile"] || [name containsString:@"Timeline"]) return YES;
        }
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
// One that covers the screen from edge to edge with a ground of its own is a page as well ("Cho phép
// truy cập vị trí"): as a sheet of glass it lay on its own solid ground.
static BOOL wholePage(UIViewController *vc) {
    static char wholeKey;
    if (objc_getAssociatedObject(vc,&wholeKey)) return YES;
    UIView *root = vc.viewIfLoaded;
    CGSize screen = root.window.bounds.size, size = root.bounds.size;
    CGFloat c[4];
    if (!wallpaper || !root.window || size.width < .98 * screen.width || size.height < .98 * screen.height || (kindOf(vc) & FBPKindExcluded) ||
        !pagePaint(root.backgroundColor,root) || !rgba(root.backgroundColor,root,c) || MAX(c[0],MAX(c[1],c[2])) < .07) return NO;
    objc_setAssociatedObject(vc,&wholeKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}
static BOOL presentedOver(UIViewController *vc) {
    if (!vc.presentingViewController || vc.parentViewController || opened_(vc)) return NO;
    UIView *root = vc.viewIfLoaded;
    if (wholePage(vc)) return NO;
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
    BOOL profile;
    BOOL head, field, button, bare;           // under a glass header, in a search field, in a button
    __unsafe_unretained UIView *cell, *owner;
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

// A view that draws its own text or picture would have the glass laid over it. The answer
// belongs to the class: worked out once, not for every view of every pass.
static BOOL drawsClass(UIView *v) {
    if ([v isKindOfClass:UILabel.class] || [v isKindOfClass:UIScrollView.class]) return YES;
    // Only layers that put something on the screen by themselves. One of Facebook's own that
    // merely rounds or outlines a plate (the tiles under a new post) is a plate.
    if (![[v.class layerClass] isSubclassOfClass:CAShapeLayer.class] && ![v.layer isMemberOfClass:CALayer.class]) {
        NSString *layer = NSStringFromClass(v.layer.class);
        if ([layer hasPrefix:@"AV"] || [layer hasPrefix:@"CA"] || [v.layer isKindOfClass:CATextLayer.class] || [v.layer isKindOfClass:CAGradientLayer.class] ||
            [v.layer isKindOfClass:CATiledLayer.class] || [layer containsString:@"Metal"] || [layer containsString:@"Video"] ||
            [layer containsString:@"Text"] || [layer containsString:@"Player"]) return YES;
    }
    return [v.class instanceMethodForSelector:@selector(drawRect:)] != [UIView instanceMethodForSelector:@selector(drawRect:)];
}
static BOOL drawsItself(UIView *v) { return (kindOf(v) & FBPKindDraws) != 0; }

// A button's plate can be a small picture stretched to size.
static BOOL stretchedPlate(UIView *v) {
    if (![v isKindOfClass:UIImageView.class]) return NO;
    UIImage *image = ((UIImageView *)v).image;
    CGSize size = v.bounds.size;
    if (!image || UIEdgeInsetsEqualToEdgeInsets(image.capInsets,UIEdgeInsetsZero) || image.size.width > 90 ||
        size.width < 40 || size.height < 26 || size.height > 60 || size.width < image.size.width + 6) return NO;
    UIColor *tone = image.renderingMode == UIImageRenderingModeAlwaysTemplate ? v.tintColor : FBPImageTone(image);
    CGFloat c[4];
    return (pagePaint(tone,v) || greyFill(tone,v)) && rgba(tone,v,c) && c[3] >= .05;
}

// The narrower plate inside an edge-to-edge row ("Meta AI", "Đăng xuất"): that is where
// the glass belongs, and the row around it stays bare. ComponentKit nests it deep.
static BOOL innerRow(UIView *v, CGFloat width, CGFloat height, int depth) {
    if (depth > 34) return NO;
    for (UIView *sub in v.subviews) {
        if (sub.hidden || objc_getAssociatedObject(sub,&ownKey)) continue;
        CGSize size = sub.bounds.size;
        if (size.width < width - 6 && size.width >= .6 * width && size.height >= 28 && size.height <= height + 14) {
            if (FBPHasPane(sub) || stretchedPlate(sub) ||
                ([sub isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)sub))) return YES;
            UIColor *color = fillOf(sub);
            if ((pagePaint(color,sub) || greyFill(color,sub)) &&
                (plateRadius(sub) >= 3 || (size.width >= .8 * width && fabs(size.height - height) <= 14))) return YES;
        }
        if (innerRow(sub,width,height,depth+1)) return YES;
    }
    return NO;
}

// The four pixels in a picture's corner: 1 solid page colour, 0 anything else.
// Facebook's plates are pictures with two sides, one for light and one for dark. Asked for its
// pixels such a picture gives the LIGHT ones, whatever is on the screen: every grey plate in the
// dark was taken for a white one, and left as it was.
static CGImageRef shownCG(UIImageView *v) {
    UIImage *image = v.image;
    if (!image) return NULL;
    static char shownKey;
    NSArray *seen = objc_getAssociatedObject(v,&shownKey);
    NSInteger style = v.traitCollection.userInterfaceStyle;
    if (seen && [seen[0] pointerValue] == (__bridge void *)image && [seen[1] integerValue] == style) return seen[2] == NSNull.null ? image.CGImage : (__bridge CGImageRef)seen[2];
    CGImageRef now = [image.imageAsset imageWithTraitCollection:v.traitCollection].CGImage;
    id kept = now && now != image.CGImage ? (__bridge id)now : (id)NSNull.null;
    objc_setAssociatedObject(v,&shownKey,@[[NSValue valueWithPointer:(__bridge void *)image],@(style),kept],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return now ?: image.CGImage;
}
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
static NSHashTable<UIView *> *plates, *rules, *hushed, *rims;
static NSMapTable<UIView *,NSArray *> *rings;
static BOOL walledList(UIView *list);
static NSHashTable<CALayer *> *hushedLayers;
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
// A smaller picture lies in the middle of it: then it is that picture's plate.
static BOOL pictureOver(UIView *root, UIView *plate, int depth) {
    if (depth > 9) return NO;
    CGSize b = plate.bounds.size;
    for (UIView *sub in root.subviews) {
        if (sub == plate || sub.hidden) continue;
        CGSize a = sub.bounds.size;
        BOOL picture = [sub isKindOfClass:UIImageView.class] ? ((UIImageView *)sub).image != nil : sub.layer.contents != nil;
        if (picture && a.width >= b.width * .7 && a.width <= b.width - 3 && fabs(a.width - a.height) < 8) {
            CGPoint one = [sub convertPoint:CGPointMake(a.width / 2,a.height / 2) toView:root.window], two = [plate convertPoint:CGPointMake(b.width / 2,b.height / 2) toView:root.window];
            if (fabs(one.x - two.x) < 4 && fabs(one.y - two.y) < 4) return YES;
        }
        if (pictureOver(sub,plate,depth + 1)) return YES;
    }
    return NO;
}
static BOOL hidePlate(UIView *v, UIView *cell) {
    CGSize size = v.bounds.size;
    if (!cell || v.subviews.count || size.width < 40 || size.width > 120 || fabs(size.width - size.height) > 14) return NO;
    if ([plates containsObject:v]) { if (v.alpha > 0) v.alpha = 0; return YES; }
    CGImageRef image = NULL;
    BOOL drawn = NO;
    if ([v isKindOfClass:UIImageView.class]) image = shownCG((UIImageView *)v);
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
    if (!(image && pageCorner(image,v)) && !(drawn && ([NSStringFromClass(v.class) containsString:@"Shadow"] || pictureOver(cell,v,0)))) return NO;
    if (!plates) plates = NSHashTable.weakObjectsHashTable;
    [plates addObject:v];
    v.alpha = 0;
    roundUnder(cell,v,0);
    return YES;
}

// The picture that was a button's plate, and the picture it showed when it was hidden.
@interface FBPCover : NSObject
@property(nonatomic,weak) UIImageView *view;
@property(nonatomic,strong) UIImage *image;
@end
@implementation FBPCover
@end
static BOOL coverPlate(UIImageView *v) {
    UIView *host = v.superview;
    if (!stretchedPlate(v) || !host || fabs(host.bounds.size.width - v.bounds.size.width) > 3 ||
        fabs(host.bounds.size.height - v.bounds.size.height) > 3 || objc_getAssociatedObject(host,&pillKey) ||
        ([host isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)host))) return NO;
    FBPCover *cover = [FBPCover new];
    cover.view = v;
    cover.image = v.image;
    objc_setAssociatedObject(host,&coverKey,cover,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!plates) plates = NSHashTable.weakObjectsHashTable;
    [plates addObject:v];
    v.alpha = 0;
    UIEdgeInsets caps = v.image.capInsets;
    giveCard(host,v.frame,MIN(v.bounds.size.height/2,MAX(6,MAX(caps.left,caps.top))));
    return YES;
}

// The fade at the end of a row of chips is painted in the page's colour: over a
// wallpaper it is a grey block. It comes as a gradient, or as a picture of one.
static BOOL fadeStops(NSArray *colors, UIView *v) {
    BOOL solid = NO, clear = NO;
    for (id c in colors) {
        CGFloat alpha = CGColorGetAlpha((__bridge CGColorRef)c);
        if (alpha < .06) { clear = YES; continue; }   // of what colour it is not there says nothing
        if (!pagePaint([[UIColor colorWithCGColor:(__bridge CGColorRef)c] colorWithAlphaComponent:1],v)) return NO;
        solid = YES;
    }
    return solid && clear;
}
static BOOL fadePicture(CGImageRef image, UIView *v) {
    size_t wide = CGImageGetWidth(image), high = CGImageGetHeight(image);
    if (wide < 3 || high < 1) return NO;
    static char lookedKey;   // once per picture
    NSArray *seen = objc_getAssociatedObject(v,&lookedKey);
    if (seen && [seen[0] pointerValue] == image) return [seen[1] boolValue];
    CGFloat ends[2] = {0,0};
    BOOL page = NO;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    for (int end = 0; end < 2; end++) {
        CGImageRef bit = CGImageCreateWithImageInRect(image,CGRectMake(end ? wide - 1 : 0,high / 2,1,1));
        uint8_t px[4] = {0};
        CGContextRef c = CGBitmapContextCreate(px,1,1,8,4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (c && bit) CGContextDrawImage(c,CGRectMake(0,0,1,1),bit);
        CGContextRelease(c); CGImageRelease(bit);
        ends[end] = px[3] / 255.;
        if (px[3] > 200) page = pagePaint([UIColor colorWithRed:px[0]/255. green:px[1]/255. blue:px[2]/255. alpha:1],v);
    }
    CGColorSpaceRelease(space);
    BOOL fade = page && MIN(ends[0],ends[1]) < .15 && MAX(ends[0],ends[1]) > .8;
    objc_setAssociatedObject(v,&lookedKey,@[[NSValue valueWithPointer:image],@(fade)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return fade;
}
static BOOL pageFade(UIView *v) {
    CGSize size = v.bounds.size;
    if (v.subviews.count || size.width < 12 || size.height < 20 || size.height > 90 || [v isKindOfClass:UIControl.class]) return NO;
    if ([v.layer isKindOfClass:CAGradientLayer.class]) return fadeStops(((CAGradientLayer *)v.layer).colors,v);
    for (CALayer *layer in v.layer.sublayers)
        if ([layer isKindOfClass:CAGradientLayer.class]) return fadeStops(((CAGradientLayer *)layer).colors,v);
    CFTypeRef contents = [v isKindOfClass:UIImageView.class] ? shownCG((UIImageView *)v) : (__bridge CFTypeRef)v.layer.contents;
    return contents && CFGetTypeID(contents) == CGImageGetTypeID() && fadePicture((CGImageRef)contents,v);
}

// A tappable plate whose paint cannot be read (drawn, in a sublayer, of a class not met
// before). It is known by its shape: something inside a control that is as large as the
// control and rounded. The glass goes under it and the paint stays.
static CGFloat drawnPlate(UIView *v, CGSize whole, int depth) {
    if (depth > 16) return 0;
    for (UIView *sub in v.subviews) {
        if (sub.hidden || sub.alpha < .02 || objc_getAssociatedObject(sub,&ownKey) || [sub isKindOfClass:UILabel.class]) continue;
        CGSize size = sub.bounds.size;
        if (fabs(size.width - whole.width) > 3 || fabs(size.height - whole.height) > 3) {
            if (size.width > whole.width + 3 || size.width < 1) { CGFloat in = drawnPlate(sub,whole,depth+1); if (in) return in; }
            continue;
        }
        CGFloat radius = plateRadius(sub), c[4];
        if (radius >= 4 && radius <= whole.height/2 + 1) {
            UIColor *color = fillOf(sub);
            if (color && rgba(color,sub,c) && c[3] > .3 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) > .1) return -1;   // a coloured button
            if ((color && rgba(color,sub,c) && c[3] > .02) || sub.layer.contents || sub.layer.sublayers.count > sub.subviews.count) return radius;
        }
        CGFloat in = drawnPlate(sub,whole,depth+1);
        if (in) return in;
    }
    return 0;
}
static BOOL shortWord(UIView *v, int depth);
static BOOL leadingPicture(UIView *v, int depth) {
    if (depth > 26 || v.hidden) return NO;
    CGSize size = v.bounds.size;
    if (size.width >= 14 && size.width <= 34 && size.height >= 14 && size.height <= 34 &&
        ([v isKindOfClass:UIImageView.class] ? ((UIImageView *)v).image != nil : v.layer.contents != nil)) return YES;
    for (UIView *sub in v.subviews) if (leadingPicture(sub,depth+1)) return YES;
    return NO;
}
static void hush(UIView *v) {
    if (v.alpha < .01) return;
    if (!plates) plates = NSHashTable.weakObjectsHashTable;
    [plates addObject:v];
    v.alpha = 0;
}
// A grey plate that is one small picture stretched over the button, or drawn at full size.
// What an evenly coloured picture is seen as. Every button of Facebook's newer kind lies on one:
// a tiny white shape, dyed with the tint of its view. Its own pixels say white, which is why it
// was taken for a picture and left alone.
static UIColor *plateTone(UIImageView *v) {
    UIImage *image = v.image;
    if (!image || v.subviews.count) return nil;
    // A photograph is no plate, and drawing one down to a few points to find that out took longest.
    if (image.size.width > 130 && image.size.height > 130) return nil;
    BOOL dyed = image.renderingMode == UIImageRenderingModeAlwaysTemplate;
    UIColor *tint = v.tintColor;
    CGFloat t[4] = {0};
    if (dyed && !rgba(tint,v,t)) return nil;
    static char toneKey;
    NSString *mark = [NSString stringWithFormat:@"%p %d %.3f %.3f %.3f %.3f %ld",image,dyed,t[0],t[1],t[2],t[3],(long)v.traitCollection.userInterfaceStyle];
    NSArray *seen = objc_getAssociatedObject(v,&toneKey);
    if ([seen[0] isEqual:mark]) return seen[1] == NSNull.null ? nil : seen[1];
    uint8_t px[8 * 8 * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,8,8,8,32,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (c) {
        // Straight from its pixels: drawn as a UIImage, one with stretchable edges keeps those at
        // full size and nothing of its middle is left in so small a square.
        CGImageRef shown = shownCG(v);
        if (shown) CGContextDrawImage(c,CGRectMake(0,0,8,8),shown);
        else {
            UIGraphicsPushContext(c);
            [(dyed ? [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] : image) drawInRect:CGRectMake(0,0,8,8)];
            UIGraphicsPopContext();
        }
    }
    CGContextRelease(c); CGColorSpaceRelease(space);
    int lo[4] = {255,255,255,255}, hi[4] = {0};
    for (int y = 2; y < 6; y++) for (int x = 2; x < 6; x++) for (int k = 0; k < 4; k++) {
        int value = px[4 * (y * 8 + x) + k];
        lo[k] = MIN(lo[k],value); hi[k] = MAX(hi[k],value);
    }
    BOOL even = lo[3] >= 10 && hi[3] - lo[3] < 10;
    if (!dyed) for (int k = 0; k < 3; k++) even = even && hi[k] - lo[k] < 10;
    UIColor *tone = nil;
    if (even) {
        uint8_t *mid = px + 4 * (4 * 8 + 4);
        CGFloat a = mid[3] / 255.;
        tone = dyed ? [UIColor colorWithRed:t[0] green:t[1] blue:t[2] alpha:t[3] * a]
                    : [UIColor colorWithRed:MIN(1,mid[0] / 255. / a) green:MIN(1,mid[1] / 255. / a) blue:MIN(1,mid[2] / 255. / a) alpha:a];
    }
    objc_setAssociatedObject(v,&toneKey,@[mark,tone ?: (id)NSNull.null],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return tone;
}
static BOOL greyTone(UIColor *tone, UIView *v) {
    CGFloat c[4];
    return tone && rgba(tone,v,c) && c[3] >= .04 && (pagePaint(tone,v) || greyFill(tone,v));
}
static BOOL platePicture(UIView *v) {
    if ([v isKindOfClass:UIImageView.class]) return greyTone(plateTone((UIImageView *)v),v);
    CFTypeRef raw = [v isKindOfClass:UIImageView.class] ? shownCG((UIImageView *)v) : (__bridge CFTypeRef)v.layer.contents;
    if (!raw || v.subviews.count || CFGetTypeID(raw) != CGImageGetTypeID()) return NO;
    static char lookedKey;
    NSArray *seen = objc_getAssociatedObject(v,&lookedKey);
    if (seen && [seen[0] pointerValue] == raw) return [seen[1] boolValue];
    // Sixteen spots of it, all grey or empty: a picture or a sign is never that even.
    uint8_t px[8 * 8 * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,8,8,8,32,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (c) CGContextDrawImage(c,CGRectMake(0,0,8,8),(CGImageRef)raw);
    CGContextRelease(c); CGColorSpaceRelease(space);
    int even = 0, lo = 255, hi = 0;
    for (int y = 2; y < 6; y++) for (int x = 2; x < 6; x++) {
        uint8_t *p = px + 4 * (y * 8 + x);
        if (p[3] < 30 || MAX(p[0],MAX(p[1],p[2])) - MIN(p[0],MIN(p[1],p[2])) > 12) continue;
        even++; lo = MIN(lo,p[1]); hi = MAX(hi,p[1]);
    }
    uint8_t *mid = px + 4 * (4 * 8 + 4);
    CGFloat k = MAX(1,mid[3]);
    UIColor *tone = [UIColor colorWithRed:mid[0]/k green:mid[1]/k blue:mid[2]/k alpha:mid[3]/255.];
    BOOL plate = even == 16 && hi - lo < 8 && (pagePaint(tone,v) || greyFill(tone,v));
    objc_setAssociatedObject(v,&lookedKey,@[[NSValue valueWithPointer:raw],@(plate)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return plate;
}
// The glass goes where the grey was. Left on top of it, the grey hid all of the glass:
// that is why the tiles under a new post stayed as they were.
static void clearFace(UIView *v, CGSize whole, int depth) {
    if (depth > 16) return;
    for (UIView *sub in v.subviews) {
        CGSize size = sub.bounds.size;
        if (objc_getAssociatedObject(sub,&ownKey) || [sub isKindOfClass:UILabel.class]) continue;
        if (size.width < whole.width - 5 || size.height < whole.height - 5) continue;
        if ((kindOf(sub) & FBPKindMetal) || platePicture(sub)) { hush(sub); continue; }
        if (pictureView(sub)) continue;
        UIColor *color = fillOf(sub);
        CGFloat c[4];
        if (pagePaint(color,sub) || (greyFill(color,sub) && rgba(color,sub,c) && c[3] > .02)) paint(sub,UIColor.clearColor);
        for (CALayer *layer in sub.layer.sublayers) {
            if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < whole.width - 5 || layer.bounds.size.height < whole.height - 5) continue;
            UIColor *fill = layer.backgroundColor ? [UIColor colorWithCGColor:layer.backgroundColor] : nil;
            if (!(kindOf(sub) & FBPKindRound) && !(fill && (pagePaint(fill,sub) || (greyFill(fill,sub) && CGColorGetAlpha(layer.backgroundColor) > .02)))) continue;
            if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
            [hushedLayers addObject:layer];
            layer.hidden = YES;   // its shadow and outline belong to the grey plate
        }
        clearFace(sub,whole,depth+1);
    }
}
static BOOL underPlate(UIView *v, CGFloat width, FBPPlace at) {
    CGSize size = v.bounds.size;
    if (!(at.walled || at.head) || (at.inBar && !at.head) || at.inGlass || ![v isKindOfClass:UIControl.class] ||
        size.height < 26 || size.height > 110 || size.width < 40 || size.width > width || !realGlass()) return NO;
    // Taking every control of a feed apart cost more than all the rest of a pass.
    if (!(at.menu || at.composer || at.head || at.profile)) return NO;
    // On an ordinary page only a control with words in it: a face or a picture is one too.
    if (!(at.menu || at.composer || at.head) && !objc_getAssociatedObject(v,&underKey) && !shortWord(v,0)) return NO;
    CGFloat radius = drawnPlate(v,size,0);
    // Its paint is gone once the glass is in place, so the shape is remembered.
    UIView *held = objc_getAssociatedObject(v,&underKey) ? objc_getAssociatedObject(v,&pillKey) : nil;
    if (radius >= 0 && radius < 4 && held.superview == v && CGSizeEqualToSize(held.bounds.size,size)) radius = held.layer.cornerRadius;
    // "Thư viện", "Trực tiếp", "Ảnh GIF": a tile of this shape in the composer is one,
    // however its plate is painted.
    if (radius >= 0 && radius < 4 && at.composer && !at.inBar && size.height >= 48 && size.height <= 84 && size.width >= 70 && size.width <= .4 * width &&
        shortWord(v,0) && leadingPicture(v,0)) radius = 14;
    if (radius < 4) return NO;
    objc_setAssociatedObject(v,&underKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    giveCard(v,v.bounds,radius);
    clearFace(v,size,0);
    return YES;
}
// The plate under a button on an HDR screen is a view of its own that the graphics chip fills.
// Its colour cannot be read or changed: it is switched off and glass put in its place.
static BOOL metalPlate(UIView *v, CGFloat width) {
    UIView *host = v.superview;
    CGSize size = v.bounds.size;
    if (!host || !realGlass() || size.height < 26 || size.height > 110 || size.width < 26 || size.width > width) return NO;
    if (objc_getAssociatedObject(host,&pillKey) && !objc_getAssociatedObject(host,&metalKey)) { hush(v); return YES; }
    CGFloat radius = viewRadius(v);
    for (UIView *up = host; up && radius < 4 && fabs(up.bounds.size.width - size.width) < 3 && fabs(up.bounds.size.height - size.height) < 3; up = up.superview)
        radius = viewRadius(up);
    if (radius < 4) radius = size.height <= 60 ? 9 : 14;
    NSHashTable *held = [NSHashTable weakObjectsHashTable];
    [held addObject:v];
    objc_setAssociatedObject(host,&metalKey,held,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    hush(v);
    giveCard(host,v.frame,MIN(radius,size.height / 2));
    return YES;
}

// A grey rounded box of the size of a menu entry, a chip or a wide button, or a
// full-width menu row. Returns YES once the view carries glass.
// ---- A button on such a picture ----
static char plateKey, dyedKey;
@interface FBPPlate : NSObject
@property(nonatomic,weak) UIImageView *view;
@end
@implementation FBPPlate
@end
// The button's own words and sign are laid over it: then it is the plate, whatever it is made of.
static BOOL partsAbove(UIView *plate) {
    BOOL past = NO;
    for (UIView *other in plate.superview.subviews) {
        if (other == plate) { past = YES; continue; }
        if (past && !other.hidden && other.bounds.size.width < plate.bounds.size.width - 6 && smallPart(other,[plate convertRect:plate.bounds toView:nil],NO,0)) return YES;
    }
    return NO;
}
// 0 leave it, 1 grey, 2 in the accent colour.
static int plateSort(UIImageView *plate, UIColor *__autoreleasing *seen) {
    UIColor *tone = plateTone(plate);
    if (seen) *seen = tone;
    if (greyTone(tone,plate)) return 1;
    if (tone && accentFill(tone,plate)) return 2;
    CGSize size = plate.bounds.size;
    CGFloat c[4];
    if (rgba(tone,plate,c) && plate.image.capInsets.left >= 3 && size.width >= 40 && partsAbove(plate)) {
        if (c[3] < .3) return 1;
        if (c[3] > .6 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) > .3) return 2;
    }
    if (tone || size.width < 40 || !plate.image || !partsAbove(plate)) return 0;
    // Its pixels cannot be told. What it is dyed with can.
    UIColor *tint = plate.image.renderingMode == UIImageRenderingModeAlwaysTemplate ? plate.tintColor : nil;
    if (tint && accentFill(tint,plate)) { if (seen) *seen = tint; return 2; }
    return tint && greyFill(tint,plate) ? 1 : 0;
}
static BOOL cardAround(UIView *host, UIImageView *plate) {
    CGSize size = plate.bounds.size;
    int level = 0;
    for (UIView *up = host; up && level < 40 && up.bounds.size.width <= size.width + 60 && up.bounds.size.height <= size.height + 26; up = up.superview, level++) {
        if (up != host && FBPHasPane(up)) return YES;
        if ([up isKindOfClass:UIVisualEffectView.class] || ([up isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)up))) return YES;
    }
    return NO;
}
// The glass lies where the picture lay, in the view that holds it, and shrinks with it under a
// finger. Asked again at each look: a view can be given to another button at any time.
static void hideDyed(UIImageView *plate) { hush(plate); objc_setAssociatedObject(plate,&dyedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
static void showDyed(UIImageView *plate) {
    if (!plate || !objc_getAssociatedObject(plate,&dyedKey)) return;
    objc_setAssociatedObject(plate,&dyedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [plates removeObject:plate];
    plate.alpha = 1;
}
static BOOL plateStands(UIView *host) {
    UIImageView *plate = ((FBPPlate *)objc_getAssociatedObject(host,&plateKey)).view;
    UIColor *tone = nil;
    int sort = plate.superview == host && !plate.hidden ? plateSort(plate,&tone) : 0;
    BOOL grey = sort == 1, accent = sort == 2;
    if (!grey && !accent) {
        objc_setAssociatedObject(host,&plateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        showDyed(plate);
        ((FBPFill *)objc_getAssociatedObject(host,&fillKey)).veil = nil;
        removePill(host);
        return NO;
    }
    if (cardAround(host,plate)) {
        if (grey) hideDyed(plate); else showDyed(plate);      // a coloured one is what tells the button apart
        removePill(host);
        return NO;
    }
    CGSize size = plate.bounds.size;
    UIEdgeInsets caps = plate.image.capInsets;
    CGFloat radius = MAX(caps.left,caps.top), c[4];
    if (radius < 3 || radius > size.height / 2) radius = fabs(size.width - size.height) < 3 ? size.height / 2 : 8;
    if (!objc_getAssociatedObject(host,&fillKey)) paint(host,UIColor.clearColor);
    FBPFill *entry = objc_getAssociatedObject(host,&fillKey);
    BOOL scrim = grey && rgba(tone,host,c) && c[3] > .25 && c[3] < .9 && MAX(c[0],MAX(c[1],c[2])) < .45;
    entry.veil = accent ? [tone colorWithAlphaComponent:kAccentVeil] : scrim ? [UIColor colorWithWhite:0 alpha:.26] : nil;
    hideDyed(plate);
    giveCard(host,plate.frame,radius);
    return YES;
}
static BOOL seekPlate(UIView *v, CGSize whole, int depth, int *left) {
    for (UIView *sub in v.subviews) {
        if (--*left < 0) return NO;
        if (sub.hidden || objc_getAssociatedObject(sub,&ownKey)) continue;
        if (pictureView(sub) && ([sub isMemberOfClass:UIImageView.class] || !(kindOf(sub) & FBPKindPicture))) {
            CGSize size = sub.bounds.size;
            if (fabs(size.width - whole.width) > 9 || size.height < 24 || size.height > 50 || size.height < .55 * whole.height || size.width < 26) continue;
            // A small shape stretched, or dyed. A picture still on its way is grey as well.
            UIImage *image = ((UIImageView *)sub).image;
            if (!image || (!partsAbove(sub) && image.renderingMode != UIImageRenderingModeAlwaysTemplate && UIEdgeInsetsEqualToEdgeInsets(image.capInsets,UIEdgeInsetsZero) &&
                image.size.width > .7 * size.width)) continue;
            if (!plateSort((UIImageView *)sub,NULL)) continue;
            FBPPlate *plate = objc_getAssociatedObject(v,&plateKey);
            if (plate.view != sub) {
                plate = [FBPPlate new];
                plate.view = (UIImageView *)sub;
                objc_setAssociatedObject(v,&plateKey,plate,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return YES;
        }
        if (depth < 3 && sub.subviews.count && seekPlate(sub,whole,depth + 1,left)) return YES;
    }
    return NO;
}
static UIView *plateHost(UIView *v, int depth) {
    if (objc_getAssociatedObject(v,&plateKey)) return v;
    if (depth < 3) for (UIView *sub in v.subviews) { UIView *found = plateHost(sub,depth + 1); if (found) return found; }
    return nil;
}
// Why a button of this kind was left as it is: what it is made of, no words and no names.
static void missedParts(UIView *v, int depth, NSMutableString *out) {
    for (UIView *sub in v.subviews) {
        UIImage *image = [sub isKindOfClass:UIImageView.class] ? ((UIImageView *)sub).image : nil;
        CGFloat c[4] = {0};
        UIColor *tone = image ? plateTone((UIImageView *)sub) : fillOf(sub);
        [out appendFormat:@" | %d %@ %.0fx%.0f%@",depth,NSStringFromClass(sub.class),sub.bounds.size.width,sub.bounds.size.height,
            rgba(tone,sub,c) ? [NSString stringWithFormat:@" %02X%02X%02X/%.0f",(int)(c[0] * 255),(int)(c[1] * 255),(int)(c[2] * 255),c[3] * 100] : @""];
        if (image) [out appendFormat:@" ảnh %.0fx%.0f viền%.0f %@%@",image.size.width,image.size.height,image.capInsets.left,
                    image.renderingMode == UIImageRenderingModeAlwaysTemplate ? @"nhuộm" : @"thường",image.CGImage ? @"" : @" không-điểm-ảnh"];
        if (depth < 4 && out.length < 700) missedParts(sub,depth + 1,out);
    }
}
NSString *FBPPlateWhy(UIView *control) {
    NSMutableString *parts = [NSMutableString string];
    missedParts(control,1,parts);
    return parts.length > 330 ? [parts substringToIndex:330] : parts;
}
static void plateMissed(UIView *control, NSString *why) {
    static int told;
    CGSize size = control.bounds.size;
    if (told > 14 || size.width < 44 || size.width > 430 || size.height > 48) return;
    static NSMutableSet *known;
    if (!known) known = [NSMutableSet set];
    NSString *key = [NSString stringWithFormat:@"%.0fx%.0f %@",size.width,size.height,why];
    if ([known containsObject:key]) return;
    NSMutableString *parts = [NSMutableString string];
    missedParts(control,1,parts);
    if (!parts.length) return;                       // not filled in yet
    [known addObject:key];
    told++;
    FBPTraceLine(@"glass: nút %@%@",key,parts);
}
// What a view was painted with before we made it clear, or is painted with now.
static UIColor *paintOf(UIView *v) {
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    UIColor *now = fillOf(v);
    return entry.after && sameFill(now,entry.after) ? entry.before : now;
}
static BOOL ownPlate(UIView *v, CGFloat *c) {
    if (pictureView(v) || (kindOf(v) & (FBPKindDraws | FBPKindSkip)) || !rgba(paintOf(v),v,c) || c[3] < .05) return NO;
    return c[3] < .3 || pagePaint(paintOf(v),v) || greyFill(paintOf(v),v) || (c[3] > .85 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) > .35);
}
static void platesIn(UIView *v, CGSize whole, int depth, NSMutableArray<UIView *> *out) {
    for (UIView *sub in v.subviews) {
        CGSize size = sub.bounds.size;
        if (sub.hidden || objc_getAssociatedObject(sub,&ownKey) || size.width < whole.width - 9 || size.height < .55 * whole.height || size.height > whole.height + 4) continue;
        CGFloat c[4];
        if (ownPlate(sub,c)) [out addObject:sub];
        if (depth < 7) platesIn(sub,whole,depth + 1,out);
    }
}
static char linedKey;
static BOOL paneNear(UIView *v) {
    CGSize size = v.bounds.size;
    int level = 0;
    for (UIView *up = v.superview; up && level < 12 && up.bounds.size.width <= size.width + 60 && up.bounds.size.height <= size.height + 26; up = up.superview, level++)
        if (FBPHasPane(up)) return YES;
    return NO;
}
// The rows of the menu, the chips, a button over the feed: one or two plain views, each with a
// thin white of its own. Asked as the button lays itself out, so nothing has to be found later.
static BOOL viewPlates(UIView *control, CGSize size) {
    BOOL menu = inMenu(control), lined = objc_getAssociatedObject(control,&linedKey) != nil;
    if (size.width < 40 || size.height < 26 || size.height > (menu ? 72 : 46) || size.width > control.window.bounds.size.width - 6) return NO;
    UIView *pane = objc_getAssociatedObject(control,&pillKey);
    if (pane && pane.tag != kCard) return NO;
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    platesIn(control,size,0,found);
    if (!found.count) {
        if (lined) { objc_setAssociatedObject(control,&linedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); objc_setAssociatedObject(control,&forcedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); removePill(control); }
        return NO;
    }
    UIView *big = nil;
    CGFloat radius = viewRadius(control), c[4] = {0}, tone[4] = {0};
    for (UIView *plate in found) {
        radius = MAX(radius,outerRadius(plate));
        if (!big || plate.bounds.size.height > big.bounds.size.height) big = plate;
        if (ownPlate(plate,c) && c[3] >= tone[3]) memcpy(tone,c,sizeof tone);
    }
    if (radius < 4) { if (!menu) return NO; radius = 12; }
    if (paneNear(control)) {
        for (UIView *plate in found) paint(plate,UIColor.clearColor);
        return YES;
    }
    UIColor *veil = nil;
    BOOL coloured = MAX(tone[0],MAX(tone[1],tone[2])) - MIN(tone[0],MIN(tone[1],tone[2])) > .3;
    if (coloured) veil = [UIColor colorWithRed:tone[0] green:tone[1] blue:tone[2] alpha:tone[3] > .6 ? kAccentVeil : .3];
    else if (tone[3] > .3 && MAX(tone[0],MAX(tone[1],tone[2])) < .45 && !menu) veil = [UIColor colorWithWhite:0 alpha:.26];
    CGRect frame = [control convertRect:big.bounds fromView:big];
    for (UIView *plate in found) paint(plate,UIColor.clearColor);
    objc_setAssociatedObject(control,&underKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!objc_getAssociatedObject(control,&fillKey)) paint(control,UIColor.clearColor);
    ((FBPFill *)objc_getAssociatedObject(control,&fillKey)).veil = veil;
    giveCard(control,frame,MIN(radius,frame.size.height / 2));
    objc_setAssociatedObject(control,&forcedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(control,&linedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}
// An empty view as large as the row, under it, for the light of a touch. The row has its own glass.
static BOOL linedInside(UIView *v, int depth) {
    if (objc_getAssociatedObject(v,&linedKey) || (objc_getAssociatedObject(v,&plateKey) && FBPHasPane(v))) return YES;
    if (depth < 6) for (UIView *sub in v.subviews) if (linedInside(sub,depth + 1)) return YES;
    return NO;
}
static BOOL backedRow(UIView *v) {
    CGSize size = v.bounds.size;
    if (size.height < 36 || size.height > 96) return NO;
    for (UIView *sub in v.subviews) if (!objc_getAssociatedObject(sub,&ownKey) && ![sub isKindOfClass:UIVisualEffectView.class]) return linedInside(v,0) && !objc_getAssociatedObject(v,&linedKey);
    BOOL past = NO;
    for (UIView *other in v.superview.subviews) {
        if (other == v) { past = YES; continue; }
        if (past && fabs(other.bounds.size.height - size.height) < 5 && fabs(CGRectGetMidY(other.frame) - CGRectGetMidY(v.frame)) < 4 && linedInside(other,0)) return YES;
    }
    return NO;
}
BOOL FBPAccentPainted(UIColor *color, UIView *v) { return color && accentFill(color,v); }
static BOOL storyPass;           // going through the screen a story is made on
void FBPPlateButton(UIView *control) {
    if (!sweptFills || !wallpaper || !control.window || !realGlass() || FBPViewerActive()) return;
    CGSize size = control.bounds.size;
    if (size.height < 24 || size.height > 64 || size.width < 26 || size.width > control.window.bounds.size.width) return;
    // Only the screens it is on count. The names of the views between, and of the app itself, said
    // no to buttons that had nothing to do with a story or a photo.
    if (!storyPass) for (UIResponder *r = control; r && ![r isKindOfClass:UIWindow.class]; r = r.nextResponder)
        if ([r isKindOfClass:UIViewController.class]) { if (opened_(r)) break; if (leftOut(r)) return; }
    int left = 30;
    if (!seekPlate(control,size,0,&left)) {
        UIView *old = plateHost(control,0);
        if (old) { plateStands(old); return; }
        __block BOOL done = NO;
        [UIView performWithoutAnimation:^{ done = viewPlates(control,size); }];
        if (!done) plateMissed(control,@"không nhận ra");
        return;
    }
    UIView *host = plateHost(control,0);
    static int told;
    BOOL fresh = !FBPHasPane(host);
    __block BOOL given = NO;
    [UIView performWithoutAnimation:^{ given = plateStands(host); }];
    if (given && fresh && told++ < 24) FBPTraceLine(@"glass: button on a dyed picture %.0fx%.0f in %@",size.width,size.height,NSStringFromClass(host.class));
}
static BOOL holdsPane(UIView *v, int depth);
static BOOL backedRow(UIView *v);
static BOOL card(UIView *v, CGFloat width, FBPPlace at) {
    if (objc_getAssociatedObject(v,&plateKey)) return plateStands(v);
    CGSize size0 = v.bounds.size;
    if (!(at.walled || at.head) || !realGlass()) return NO;
    UIView *pane = objc_getAssociatedObject(v,&pillKey);
    if (at.menu && !objc_getAssociatedObject(v,&forcedKey) && backedRow(v)) {
        if (pane && pane.tag == kCard) dropCard(v);
        if (pagePaint(fillOf(v),v)) paint(v,UIColor.clearColor);
        return NO;
    }
    if (objc_getAssociatedObject(v,&forcedKey)) {        // found by the hunt below: it stays as it is
        UIColor *now = fillOf(v);
        CGFloat p[4];
        if (pane.tag == kCard && pane.superview == v && (!now || (rgba(now,v,p) && p[3] < .05))) { giveCard(v,CGRectIsEmpty(pane.frame) ? v.bounds : pane.frame,pane.layer.cornerRadius); return YES; }
        objc_setAssociatedObject(v,&forcedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        removePill(v);
        pane = nil;
    }
    FBPCover *cover = objc_getAssociatedObject(v,&coverKey);
    if (cover) {
        UIImageView *plate = cover.view;
        if (!at.inGlass && pane && plate.superview == v && plate.alpha < .01 && plate.image == cover.image) return YES;
        objc_setAssociatedObject(v,&coverKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        plate.alpha = 1;
        [plates removeObject:plate];
        removePill(v);
        pane = nil;
    }
    NSHashTable *metal = objc_getAssociatedObject(v,&metalKey);
    if (metal) {
        UIView *plate = metal.anyObject;
        if (!at.inGlass && pane && plate.superview == v) { hush(plate); giveCard(v,plate.frame,pane.layer.cornerRadius); return YES; }
        objc_setAssociatedObject(v,&metalKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (plate) { plate.alpha = 1; [plates removeObject:plate]; }
        removePill(v);
        pane = nil;
    }
    if (objc_getAssociatedObject(v,&underKey)) {
        if (pane && (underPlate(v,width,at) || (at.menu && !at.inGlass && size0.width >= .8 * width && size0.width < width - 6 && size0.height <= 64))) return YES;
        objc_setAssociatedObject(v,&underKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        removePill(v);
        pane = nil;
    }
    CGSize size = v.bounds.size;
    CGFloat c[4];
    if (at.inGlass) {
        // Whatever holds this row got the glass: never two rims, one in the other.
        if (pane && pane.tag == kCard) dropCard(v);
        if (at.menu && size.height <= 40 && size.width <= 40 && size.height >= 14 && plateRadius(v) > .35 * size.height && pagePaint(fillOf(v),v)) paint(v,UIColor.clearColor);
        // A plate that fills that glass from edge to edge would only hide it.
        CGSize face = at.owner.bounds.size;
        UIColor *over = fillOf(v);
        if (face.width > 0 && v != at.owner && size.width >= .88 * face.width && size.height >= .8 * face.height &&
            !v.layer.contents && (pagePaint(over,v) || (greyFill(over,v) && rgba(over,v,c) && c[3] >= .05)))
            paint(v,UIColor.clearColor);
        if (face.width > 0 && (kindOf(v) & FBPKindMetal) && size.width >= .88 * face.width && size.height >= .8 * face.height) hush(v);
        return NO;
    }
    if (pane && pane.tag != kCard) return NO;
    BOOL shape = (kindOf(v) & FBPKindShape) != 0;
    UIColor *color = fillOf(v);
    CGFloat radius = plateRadius(v);
    if (radius < 0) { if (pane) dropCard(v); return NO; }
    BOOL grey = greyFill(color,v) && rgba(color,v,c) && c[3] >= .05;
    BOOL round = fabs(size.width - size.height) < 4 && radius > .4 * size.height;
    BOOL shaped = radius >= 3 && size.height >= 28 && size.height <= 220 &&
                  size.width >= .4 * width && size.width <= width + 1;
    // "Những người bạn có thể biết": a tall card with a picture in it.
    if (radius >= 6 && size.height > 220 && size.height <= 470 && size.width >= .4 * width && size.width <= .92 * width) shaped = YES;
    // The cards of the account switcher: wider, and as tall as there are accounts.
    BOOL broad = radius >= 10 && size.height >= 56 && size.height <= 640 && size.width > .9 * width && size.width <= .96 * width;
    if (broad) shaped = YES;
    // Small plates: "Tiếp", "Vị trí", "Bật". Their colour is what tells them from text.
    if (radius >= 6 && size.height >= 26 && size.height <= 60 && size.width >= (at.head && round ? 26 : 40) && size.width <= width &&
        (pane || grey) && (!round || at.head)) shaped = YES;
    BOOL accent = !round && radius >= 5 && size.height >= 28 && size.height <= 60 && size.width >= 60 && size.width <= width && accentFill(color,v);
    if (accent) shaped = YES;
    if (at.composer && radius >= 6 && size.height >= 26 && size.height <= 110 && size.width >= 40 &&
        size.width <= width) shaped = YES;
    if (at.field) shaped = radius >= 6 && size.height >= 28 && size.height <= 60 && size.width >= .35 * width;
    else if (at.inBar && (!at.head || size.height > 48 || size.width > .5 * width)) shaped = NO;
    BOOL bare = NO;
    if (objc_getAssociatedObject(v,&bareKey)) {
        // This view once lay round another pane and gave its own up. It stays without
        // only as long as that other pane is there: a row never ends up with none.
        bare = at.cell && holdsPane(at.cell,0);
        if (!bare) objc_setAssociatedObject(v,&bareKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL row = at.menu && !bare && !at.inBar && radius < 3 && at.cell && size.height >= 36 && size.height <= 96 &&
               size.width >= .8 * width && fabs(at.cell.bounds.size.height - size.height) <= 8;
    // A row that already stands in from the edges is the card, icon and all. Only one
    // that runs from edge to edge is drawn in, by less than its icon is.
    BOOL edges = size.width >= width - 6;
    if (row && edges && (innerRow(v,width,size.height,0) || wideControl(v,width,0))) {
        if (pane) dropCard(v);
        if (pagePaint(fillOf(v),v)) paint(v,UIColor.clearColor);
        return NO;
    }
    // One that stands in from the edges has room around it already, and an outline of
    // Facebook's own that a smaller pane left showing.
    CGRect frame = row && edges ? CGRectInset(v.bounds,4,2.5) : v.bounds;
    CGFloat corner = row ? 14 : (v.clipsToBounds || shape || at.field || size.height <= 60 ? radius : MAX(radius,12));
    BOOL text = at.field && [v isKindOfClass:UITextField.class];
    BOOL fits = (shaped || row) && (text || row || !coversWords(v)) && (text || (!v.layer.contents && !drawsItself(v)));
    if (pane) {
        if (fits && (!color || (rgba(color,v,c) && c[3] < .05))) {
            giveCard(v,frame,corner);
            if (size.height <= 110) clearFace(v,size,0);   // what was put in since
            return YES;
        }
        // Another job or another colour from Facebook: judge it afresh.
        dropCard(v);
        color = fillOf(v);
        grey = greyFill(color,v) && rgba(color,v,c) && c[3] >= .05;
        accent = accent && accentFill(color,v);
    }
    if (!fits || (kindOf(v) & FBPKindPicture)) return NO;
    if (!pagePaint(color,v) && !(shaped && grey) && !accent) return NO;
    // The rounded top of the page, lying over the foot of a cover photo: nothing in it, from
    // edge to edge. As glass it was a stray capsule across the photo.
    if (!row && !at.field && edges && size.height <= 70 && !v.subviews.count) { paint(v,UIColor.clearColor); return NO; }
    UIColor *veil = nil;
    if (accent) veil = [color colorWithAlphaComponent:kAccentVeil];
    // White words on a dark see-through plate, over a photo that may be white itself.
    else if (broad && size.height > 110) veil = [UIColor colorWithWhite:0 alpha:.22];
    else if (at.head && !at.walled && grey && rgba(color,v,c) && c[3] > .25 && MAX(c[0],MAX(c[1],c[2])) < .3) veil = [UIColor colorWithWhite:0 alpha:.24];
    paint(v,UIColor.clearColor);
    ((FBPFill *)objc_getAssociatedObject(v,&fillKey)).veil = veil;
    giveCard(v,frame,corner);
    // Its own light outline round the glass made it look cut out.
    if (broad && v.layer.borderWidth > 0 && v.layer.borderWidth <= 2 && v.layer.borderColor && !objc_getAssociatedObject(v,&borderKey)) {
        objc_setAssociatedObject(v,&borderKey,[UIColor colorWithCGColor:v.layer.borderColor],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        v.layer.borderColor = UIColor.clearColor.CGColor;
        if (!rims) rims = NSHashTable.weakObjectsHashTable;
        [rims addObject:v];
    }
    if (size.height <= 110) clearFace(v,size,0);
    return YES;
}

// The search field: the first rounded plate in it, or the text field itself.
static BOOL glassField(UIView *v, CGFloat width, FBPPlace at, int depth) {
    if (depth > 5 || v.hidden || objc_getAssociatedObject(v,&ownKey)) return NO;
    at.field = YES;
    if (card(v,width,at)) return YES;
    for (UIView *sub in v.subviews.copy) if (glassField(sub,width,at,depth+1)) return YES;
    return NO;
}

static void glassHead(UIView *bar);
static BOOL profileScreen(UIView *v);
static BOOL pageLayer(CALayer *layer, UIView *v);
// The strip on top of the keyboard while writing: one floating capsule of glass in place
// of its grey slab, as iOS 26 does it.
static void clearTray(UIView *v, CGFloat width, int depth) {
    if (depth > 30 || objc_getAssociatedObject(v,&ownKey)) return;
    if (v.bounds.size.width >= .3 * width && v.bounds.size.height >= 20 && ![v isKindOfClass:UIImageView.class] &&
        (pagePaint(fillOf(v),v))) paint(v,UIColor.clearColor);
    if (pageFade(v)) {
        if (!plates) plates = NSHashTable.weakObjectsHashTable;
        [plates addObject:v];
        v.alpha = 0;
        return;
    }
    for (UIView *sub in v.subviews.copy) clearTray(sub,width,depth+1);
}
static void glassTray(UIView *v, CGFloat width) {
    CGSize size = v.bounds.size;
    if (v.hidden || size.height < 30 || size.height > 90 || size.width < .8 * width) return;
    clearTray(v,width,0);
    CGRect frame = CGRectInset(v.bounds,6,3);
    giveCard(v,frame,frame.size.height / 2);
}
// The bubble of a comment: a stretched picture in a button of its own, with the words beside that
// button and not in it. So it took part in none of the ways a plate is found, and stayed grey.
static BOOL bubbleGlass(UIView *v) {
    static Class type; static dispatch_once_t once;
    dispatch_once(&once,^{ type = NSClassFromString(@"CKButtonWithExtendedTapArea"); });
    if (!type || ![v isKindOfClass:type]) return NO;
    static char bubbleKey;
    UIView *pane = objc_getAssociatedObject(v,&bubbleKey);
    CGSize size = v.bounds.size;
    UIImageView *plate = nil;
    for (UIView *sub in v.subviews)
        if ([sub isKindOfClass:UIImageView.class] && !sub.hidden && ((UIImageView *)sub).image && !sub.subviews.count && fabs(sub.bounds.size.width - size.width) < 3 && fabs(sub.bounds.size.height - size.height) < 3) { plate = (UIImageView *)sub; break; }
    BOOL fits = plate && realGlass() && size.width >= 34 && size.height >= 28 && size.height <= 420 && !FBPHasPane(v) && !FBPButtonStyled((UIButton *)v) && greyTone(plateTone(plate),plate);
    if (!fits) {
        if (pane) { [pane removeFromSuperview]; objc_setAssociatedObject(v,&bubbleKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); if (plate.alpha < .01) plate.alpha = 1; }
        return NO;
    }
    [UIView performWithoutAnimation:^{
        UIView *mine = pane;
        BOOL dark = v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        if (!mine) {
            mine = newPane();
            mine.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            objc_setAssociatedObject(v,&bubbleKey,mine,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (mine.superview != v) { [v insertSubview:mine atIndex:0]; [screenWalls addObject:mine]; }
        if (!CGRectEqualToRect(mine.frame,plate.frame)) mine.frame = plate.frame;
        CGFloat radius = MAX(plate.image.capInsets.left,plate.image.capInsets.top);
        mine.layer.cornerRadius = MIN(size.height / 2,radius >= 6 ? radius : 18);
        if ([mine isKindOfClass:UIVisualEffectView.class]) {
            ((UIVisualEffectView *)mine).contentView.backgroundColor = dark ? [UIColor colorWithWhite:0 alpha:.14] : [UIColor colorWithWhite:1 alpha:.34];
            FBPLSRim(mine);
        }
        hush(plate);
    }];
    return YES;
}
static BOOL sheetWalled(UIView *v);
static void sweepView(UIView *v, CGFloat width, FBPPlace at, int depth) {
    // Facebook nests the buttons of a profile more than thirty views deep.
    if (depth > 84) return;
    if (at.walled && !v.hidden && !objc_getAssociatedObject(v,&ownKey)) {
        if (at.menu && hidePlate(v,at.cell)) return;
        // The rules between rows, now that each row has its own edge. Their colour is
        // held by the true-black mode, so they are switched off as a whole.
        if (at.menu && v.bounds.size.height > 0 && v.bounds.size.height <= 1.6 && v.bounds.size.width >= .8 * width && !v.subviews.count) {
            if (!rules) rules = NSHashTable.weakObjectsHashTable;
            [rules addObject:v];
            v.alpha = 0;
            return;
        }
        if (at.menu && v.bounds.size.width >= .8 * width)
            for (CALayer *line in v.layer.sublayers) {
                if ([line.delegate isKindOfClass:UIView.class] || line.hidden || line.bounds.size.height <= 0 || line.bounds.size.height > 1.6 ||
                    line.bounds.size.width < .8 * width) continue;
                if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
                [hushedLayers addObject:line];
                line.hidden = YES;
            }
        if (rules.count && [rules containsObject:v]) { [rules removeObject:v]; v.alpha = 1; }
        if (at.composer && pageFade(v)) {
            if (!plates) plates = NSHashTable.weakObjectsHashTable;
            [plates addObject:v];
            v.alpha = 0;
            return;
        }
        // Pictures and text fields are left alone but for the page colour behind them.
        BOOL picture = pictureView(v);
        if ((picture || (at.composer && ([v isKindOfClass:UITextView.class] || [v isKindOfClass:UITextField.class]))) &&
            viewRadius(v) < 3 && pagePaint(v.backgroundColor,v)) paint(v,UIColor.clearColor);
        if (picture && !at.inGlass && !at.inBar && realGlass() && coverPlate((UIImageView *)v)) return;
    }
    if (at.walled && !at.inGlass && !v.hidden && (kindOf(v) & FBPKindMetal) && metalPlate(v,width)) return;
    // "FBSearchInputView" is the whole page of a search and not a field: once the field in it had its
    // glass, nothing else on that page was looked at, and the results stayed on Facebook's black.
    if ((kindOf(v) & FBPKindField) && v.bounds.size.height <= 160 && (at.walled || at.head) && !at.inGlass && glassField(v,width,at,0)) return;
    if (skipView(v)) return;
    if (at.walled && !at.inGlass && bubbleGlass(v)) return;
    // A button with its own glass is done. One that draws its face some other way is
    // looked at for a plate, and for nothing else.
    if (buttonView(v)) {
        if ([v isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)v)) return;
        if (v.bounds.size.width < .6 * width) at.button = YES;
    }
    if ([v isKindOfClass:UIRefreshControl.class]) { FBPRefreshLayout(v); return; }
    if ((kindOf(v) & FBPKindReply) && FBPReplyBar(v)) { at.inGlass = YES; at.owner = v; }
    BOOL bar = isBar(v);
    if (bar && !realGlass()) return;
    // A sheet or dialog keeps its paint unless glass can take its place.
    if (isPanel(v) && !holdsWall(v) && !sheetWalled(v) && !(at.walled && insideSheet(v)) && !(realGlass() && glassPanel(v,0))) return;
    at.inBar = at.inBar || bar;
    at.walled = at.walled || holdsWall(v);
    if (isCell(v) || [v isKindOfClass:UICollectionReusableView.class] ||
        [v isKindOfClass:UITableViewHeaderFooterView.class]) at.cell = v;
    if ([v.nextResponder isKindOfClass:UIViewController.class]) {
        if (!at.menu) at.menu = inMenu(v);
        if (kindOf(v.nextResponder) & FBPKindComposer) at.composer = YES;
        if (kindOf(v.nextResponder) & FBPKindProfile) at.profile = YES;
    }
    // Paint on a layer of its own, that no view knows of.
    if (at.walled && !at.inBar && !at.inGlass && v.bounds.size.width >= .9 * width)
        for (CALayer *layer in v.layer.sublayers) {
            if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < .9 * width ||
                layer.bounds.size.height < 3 || !pageLayer(layer,v)) continue;
            if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
            [hushedLayers addObject:layer];
            layer.hidden = YES;
        }
    if (kindOf(v) & FBPKindComposer) at.composer = YES;
    if (at.walled && (kindOf(v) & FBPKindTray) && realGlass()) { glassTray(v,width); return; }
    if (at.walled && (kindOf(v) & FBPKindHead)) glassHead(v);
    if (objc_getAssociatedObject(v,&headKey)) at.head = YES;
    // Over a cover photo the header is clear and has no glass of its own; its buttons do.
    if ((kindOf(v) & FBPKindHead) && realGlass()) at.head = YES;
    CGSize size = v.bounds.size;
    CGFloat radius = viewRadius(v);
    UIColor *color = fillOf(v);
    if (kindOf(v) & FBPKindShape) {
        radius = plateRadius(v);
        // Page colour drawn as a ring or a cut-out hides something on purpose.
        if (radius < 0 || size.width < .4 * width) radius = MAX(radius,3);
    }
    UIView *stripe = objc_getAssociatedObject(v,&pillKey);
    if (stripe.tag == kStrip && stripe.superview == v) { at.inGlass = YES; at.owner = v; }
    if (card(v,width,at)) {
        at.inGlass = YES;   // never a second sheet of glass inside the first
        at.owner = v;
    } else if (at.button) {
        // Only its plate was in question.
    } else if (at.walled && radius >= 6 && size.height > 56 && size.width >= .4 * width && pagePaint(color,v)) {
        paint(v,[color colorWithAlphaComponent:readable ? .74 : .55]);
    } else if (at.walled && radius < 3 && (size.height >= 2 || (size.width >= .5 * width && size.height > .2)) && size.width >= 24 && (pagePaint(color,v) || (size.width >= .97 * width && size.height >= 20 && paleStripe(color,v)))) {
        BOOL row = isCell(v) || [v isKindOfClass:UITableViewHeaderFooterView.class];
        if (!at.inBar && size.width >= .9 * width && size.height >= 28 && size.height <= 140 && floatsOverList(v)) {
            if (realGlass()) { glassStrip(v); at.inGlass = YES; at.owner = v; }
        } else if (!at.inBar) {
            // In a sheet one row holds the whole list: a veil on it was a grey slab under clear glass.
            UIColor *replacement = (readable && row && !at.menu && !insideSheet(v)) ? [color colorWithAlphaComponent:.60] : UIColor.clearColor;
            paint(v,replacement);
        }
    }
    if (at.walled) clearCellConfiguration(v);
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    // The rows of a list are looked after as they scroll in. Going through all of them
    // again each time a screen changes was half the work of a sweep.
    BOOL list = [v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class];
    CFTimeInterval now = list ? CACurrentMediaTime() : 0;
    for (UIView *child in v.subviews.copy) {
        if (child == own) continue;
        if (list) {
            FBPCellMark *mark = objc_getAssociatedObject(child,&markKey);
            if (mark && mark.generation == generation && now - mark.at < (mark.looks < 3 ? 1 : 6) && CGRectEqualToRect(mark.frame,child.frame)) continue;
        }
        sweepView(child,width,at,depth+1);
    }
    if ([v isKindOfClass:UIControl.class] && !own && !at.inGlass && (at.walled || at.head) &&
        ![v isKindOfClass:UIButton.class]) {
        // One that had nothing to give a few times over is not taken apart on each pass.
        static char triedKey;
        FBPCellMark *mark = objc_getAssociatedObject(v,&triedKey);
        if (!mark) { mark = [FBPCellMark new]; objc_setAssociatedObject(v,&triedKey,mark,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        BOOL same = mark.generation == generation && CGSizeEqualToSize(mark.frame.size,v.bounds.size);
        CFTimeInterval time = CACurrentMediaTime();
        if (same && mark.looks >= 3 && time - mark.at < 3) return;
        mark.looks = same ? mark.looks + 1 : 0; mark.generation = generation; mark.frame = v.bounds; mark.at = time;
        if (!holdsPane(v,0)) underPlate(v,width,at);
    }
}

// ---- The header --------------------------------------------------------------
// One strip of system glass from the top of the screen to the header's lower edge, in
// place of the solid colour. Posts scrolling under it stay readable, so it is the
// regular glass, not the clear one.
static __weak UIView *headPane;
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
        if (pagePaint(v.backgroundColor,v)) {
            static UIColor *open; static dispatch_once_t once;
            dispatch_once(&once,^{ open = [UIColor colorWithWhite:.5 alpha:.0011]; });
            paint(v,open);
            FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
            entry.bar = YES; entry.wantsClear = NO;
            solid = YES;
        }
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
static NSHashTable<UIView *> *headBars;
static UIView *readablePane(void) {
    UIView *pane = newPane();
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if ([pane isKindOfClass:UIVisualEffectView.class] && [glassClass respondsToSelector:@selector(effectWithStyle:)]) {
        id regular = ((id (*)(id,SEL,NSInteger))objc_msgSend)(glassClass,@selector(effectWithStyle:),0);
        if ([regular isKindOfClass:UIVisualEffect.class]) ((UIVisualEffectView *)pane).effect = regular;
        ((UIVisualEffectView *)pane).contentView.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:.28];
    }
    return pane;
}
static void openParts(UIView *v, int depth, int *parts, int *open) {
    FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
    if (entry.bar) { (*parts)++; if (entry.wantsClear || v.alpha < .3 || v.hidden) (*open)++; }
    if (depth < 9) for (UIView *sub in v.subviews) openParts(sub,depth+1,parts,open);
}
// "Bảng điều khiển dành cho người sáng tạo n…": set smaller, not cut off.
static void fitTitle(UIView *v, int depth) {
    static char fitKey;
    static SEL scale, cut, text; static dispatch_once_t once;
    dispatch_once(&once,^{ scale = NSSelectorFromString(@"setMinimumScaleFactor:"); cut = NSSelectorFromString(@"textIsTruncated"); text = NSSelectorFromString(@"attributedString"); });
    CGSize size = v.bounds.size;
    if (size.height > 14 && size.height < 34 && size.width > 120) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).numberOfLines == 1) {
            UILabel *label = (UILabel *)v;
            if (!label.adjustsFontSizeToFitWidth) { label.adjustsFontSizeToFitWidth = YES; label.minimumScaleFactor = .62; }
        } else if ([v.layer respondsToSelector:scale] && [v.layer respondsToSelector:cut] && [v.layer respondsToSelector:text]) {
            id words = ((id (*)(id,SEL))objc_msgSend)(v.layer,text);
            if (words && objc_getAssociatedObject(v,&fitKey) != words) {
                objc_setAssociatedObject(v,&fitKey,words,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (((BOOL (*)(id,SEL))objc_msgSend)(v.layer,cut)) {
                    @try { [v.layer setValue:@.62 forKey:@"minimumScaleFactor"]; [v.layer setNeedsDisplay]; } @catch (__unused NSException *e) {}
                }
            }
        }
    }
    if (depth < 9) for (UIView *sub in v.subviews) if (!objc_getAssociatedObject(sub,&ownKey)) fitTitle(sub,depth + 1);
}
static void glassHead(UIView *bar) {
    UIWindow *w = bar.window;
    if (!w || !wallpaper || !realGlass() || FBPViewerActive() || bar.hidden) return;
    CGFloat width = w.bounds.size.width;
    CGRect seen = [bar convertRect:bar.bounds toView:w];
    if (seen.size.width < .9 * width || seen.size.height < 30 || seen.size.height > 190 || CGRectGetMinY(seen) > 80) return;
    for (UIResponder *r = bar; r; r = r.nextResponder) { if (opened_(r)) break; if (leftOut(r)) return; }
    fitTitle(bar,0);
    // A bar inside a bar shares the outer one's strip.
    BOOL inner = NO;
    for (UIView *up = bar.superview; up && up != w; up = up.superview) {
        if (objc_getAssociatedObject(up,&headKey)) inner = YES;
        if (up.bounds.size.height <= 200 && up.bounds.size.width >= .9 * width && pagePaint(up.backgroundColor,up)) paint(up,UIColor.clearColor);
    }
    if (!hushed) { hushed = NSHashTable.weakObjectsHashTable; hushedLayers = NSHashTable.weakObjectsHashTable; }
    BOOL solid = clearHead(bar,width,0);
    UIView *pane = objc_getAssociatedObject(bar,&headKey);
    if (!headBars) headBars = NSHashTable.weakObjectsHashTable;
    [headBars addObject:bar];
    if (inner) { [pane removeFromSuperview]; objc_setAssociatedObject(bar,&headKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    if (!pane) {
        if (!solid) return;   // a header that was clear by design stays so
        pane = readablePane();
        pane.layer.zPosition = -1;
        objc_setAssociatedObject(bar,&headKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [screenWalls addObject:pane];
    }
    [UIView performWithoutAnimation:^{
        if (pane.superview != bar || bar.subviews.firstObject != pane) [bar insertSubview:pane atIndex:0];
        CGRect strip = [bar convertRect:CGRectMake(seen.origin.x,MIN(0,CGRectGetMinY(seen)),seen.size.width,
                                                   CGRectGetMaxY(seen)-MIN(0,CGRectGetMinY(seen))) fromView:w];
        if (!CGRectEqualToRect(pane.frame,strip)) pane.frame = strip;
        // Back at the top of a profile Facebook makes the header clear, over the cover photo.
        int parts = 0, open = 0;
        openParts(bar,0,&parts,&open);
        pane.hidden = parts && open == parts;
    }];
    headPane = pane;
}
// The page moves under a header without laying it out: ask it again now and then.
static void headsAgain(void) {
    static CFTimeInterval last;
    CFTimeInterval now = CACurrentMediaTime();
    if (!headBars.count || now - last < .12) return;
    last = now;
    for (UIView *bar in headBars.allObjects) if (bar.window) glassHead(bar);
}

// Slid over another page that stays under it for a while: it needs a wallpaper of its own.
static BOOL pushedPage(UIViewController *vc) {
    UIViewController *parent = vc.parentViewController;
    if (!parent || (![parent isKindOfClass:UINavigationController.class] && ![NSStringFromClass(parent.class) hasSuffix:@"NavigationController"])) return NO;
    NSArray *pages = [parent respondsToSelector:@selector(viewControllers)] ? [(UINavigationController *)parent viewControllers] : nil;
    return ![pages isKindOfClass:NSArray.class] || !pages.count || pages.firstObject != vc;
}
// Another whole page lies between this one and the wallpaper further out: a tab left on its
// place, say. Without a wallpaper of its own the one would show through the other.
static BOOL pageBehind(UIView *root, UIView *upTo) {
    CGSize size = root.bounds.size;
    for (UIView *v = root; v && v != upTo; v = v.superview)
        for (UIView *other in v.superview.subviews) {
            if (other == v) break;
            if (other.hidden || other.alpha < .02 || [other isKindOfClass:FBPWallpaper.class] || other.bounds.size.width < .9 * size.width ||
                other.bounds.size.height < .6 * size.height || !other.subviews.count) continue;
            if ([other.nextResponder isKindOfClass:UIViewController.class] && other.nextResponder != v.superview.nextResponder) return YES;
        }
    return NO;
}

// One that begins under its own bar left that bar see-through: swiping back, the page beneath was
// read through it. The picture reaches up to the top of the screen, behind the bar.
static void stretchWall(UIView *root, UIView *wall) {
    CGFloat y = [root convertPoint:CGPointZero toView:nil].y - root.bounds.origin.y, up = y > 4 && y < 200 && !root.clipsToBounds ? y : 0;
    if (up > 0) for (UIView *other in root.superview.subviews) {
        if (other == root) break;
        CGRect at = [other convertRect:other.bounds toView:nil];          // a bar that lies under the page would be hidden
        if (!other.hidden && at.size.height > 30 && at.size.height < 200 && CGRectGetMaxY(at) <= y + 8) up = 0;
    }
    CGRect frame = CGRectMake(0,-up,root.bounds.size.width,root.bounds.size.height + up);
    if (!CGRectEqualToRect(wall.frame,frame)) wall.frame = frame;
}
static void installWall(UIViewController *vc) {
    UIView *root = vc.viewIfLoaded;
    if (!root.window || FBPIsSettingsTable(root)) return;
    CGSize screen = root.window.bounds.size;
    if (root.bounds.size.width < .92 * screen.width || root.bounds.size.height < .6 * screen.height) return;
    if (presentedOver(vc) || panelName(NSStringFromClass(vc.class))) return;
    // One wallpaper for a screen. The feed had three on top of one another, each with its own
    // film, because "FBMovableNavigationBarViewController" was taken for a navigation controller
    // and the first page of a stack for one that had been pushed.
    if (!pushedPage(vc))
        for (UIView *above = root.superview; above; above = above.superview)
            for (UIView *child in above.subviews)
                if (child != root && [child isKindOfClass:FBPWallpaper.class] && !pageBehind(root,above)) {
                    for (UIView *mine in root.subviews.copy) if ([mine isKindOfClass:FBPWallpaper.class]) [mine removeFromSuperview];
                    if ([root isKindOfClass:UITableView.class] || [root isKindOfClass:UICollectionView.class])
                        if ([[(UITableView *)root backgroundView] isKindOfClass:FBPWallpaper.class]) [(UITableView *)root setBackgroundView:nil];
                    return;
                }
    // A page that cuts its edges cannot reach up there itself; the view that slides holds both.
    if (root.clipsToBounds) for (UIView *box = root.superview; box && ![box isKindOfClass:UIWindow.class]; box = box.superview)
        if ([NSStringFromClass(box.class) hasSuffix:@"TransitionContainerView"]) {
            if ([root convertPoint:CGPointZero toView:box].y < 4) break;
            for (UIView *mine in root.subviews.copy) if ([mine isKindOfClass:FBPWallpaper.class]) [mine removeFromSuperview];
            if (([root isKindOfClass:UITableView.class] || [root isKindOfClass:UICollectionView.class]) && [[(UITableView *)root backgroundView] isKindOfClass:FBPWallpaper.class]) [(UITableView *)root setBackgroundView:nil];
            root = box;
            break;
        }
    BOOL table = [root isKindOfClass:UITableView.class] || [root isKindOfClass:UICollectionView.class];
    if (table) {
        if ([(UITableView *)root backgroundView]) return;
        FBPWallpaper *wall = [[FBPWallpaper alloc] initWithFrame:root.bounds];
        [(UITableView *)root setBackgroundView:wall];
        [screenWalls addObject:wall];
        wallSerial++;
        return;
    }
    if ([root isKindOfClass:UIScrollView.class] || [root isKindOfClass:UIVisualEffectView.class]) return;
    UIView *first = root.subviews.firstObject;
    if ([first isKindOfClass:FBPWallpaper.class]) { stretchWall(root,first); return; }
    for (UIView *child in root.subviews)
        if ([child isKindOfClass:FBPWallpaper.class]) { [root sendSubviewToBack:child]; return; }
    FBPWallpaper *wall = [[FBPWallpaper alloc] initWithFrame:root.bounds];
    wall.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root insertSubview:wall atIndex:0];
    stretchWall(root,wall);
    [screenWalls addObject:wall];
    wallSerial++;
}

static CFTimeInterval opened, lastScroll, lastSlide, asked, sweepCost;
// Swiping from another tab to the home tab, Facebook lays two pictures over the page in use: one
// of that page, which moves, and one of the feed under it. The page itself stays where it is
// beneath them. Each was painted over by the next until the pages became see-through: then all
// three were read through one another. Each picture gets a wallpaper to lie on.
UIView *FBPWalledPage(UIView *page) {
    if (!wallpaper || !page || page.bounds.size.width < 200 || page.bounds.size.height < 300) return page;
    UIView *box = [[UIView alloc] initWithFrame:page.frame];
    box.clipsToBounds = YES;
    FBPWallpaper *wall = [[FBPWallpaper alloc] initWithFrame:box.bounds];
    wall.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [box addSubview:wall];
    page.frame = box.bounds;
    page.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [box addSubview:page];
    lastSlide = CACurrentMediaTime();
    static int told;
    if (told++ < 4) FBPTraceLine(@"vuốt về Trang chủ: đặt nền cho %@ %.0fx%.0f",NSStringFromClass(page.class),box.bounds.size.width,box.bounds.size.height);
    return box;
}

// Every full-size controller gets its own wallpaper, so two screens never show
// through each other during a push.
static void walkControllers(UIViewController *vc, BOOL root, BOOL shut) {
    if (!vc) return;
    if (kindOf(vc) & FBPKindExcluded) shut = !openPage(vc);      // under one that is left out only an opened page counts
    NSString *name = NSStringFromClass(vc.class);
    BOOL system = [name hasPrefix:@"_UI"] || [name hasPrefix:@"PH"];
    BOOL container = [vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class];
    if (wallpaper && !system && !shut && (root || !container)) installWall(vc);
    for (UIViewController *child in vc.childViewControllers) walkControllers(child,NO,shut);
}

// When the whole screen may be gone through again. Doing it while a finger scrolls or a
// screen slides in took its time from the very frames that show the movement.
static BOOL freshScreen;

// The strip under "Bảng điều khiển · Tạo" on a profile stayed solid: too deep, or painted where
// the pass above does not look. Here only layers are gone through, down to the last one.
static void openBand(CALayer *layer, UIWindow *w, BOOL barred, int *left) {
    if (--*left < 0 || layer.hidden || layer.opacity < .02) return;
    CGSize size = layer.bounds.size, screen = w.bounds.size;
    if (size.width < .9 * screen.width) return;       // nothing in it can be as wide as the page
    UIView *v = [layer.delegate isKindOfClass:UIView.class] ? (UIView *)layer.delegate : nil;
    if (v) {
        if (objc_getAssociatedObject(v,&ownKey) || [v isKindOfClass:FBPWallpaper.class] || isPanel(v) || skipView(v)) return;
        if (isBar(v)) barred = YES;
    }
    if (!barred && size.height >= 3 && size.height <= 220 && layer.backgroundColor) {
        CGFloat c[4];
        UIView *near = v ?: w;
        UIColor *color = [UIColor colorWithCGColor:layer.backgroundColor];
        if (rgba(color,near,c) && pagePaint(color,near)) {
            static int told;
            if (told++ < 6) FBPTraceLine(@"glass: opened a band %@ %.0fx%.0f",NSStringFromClass(v ? v.class : layer.class),size.width,size.height);
            if (v && !floatsOverList(v)) paint(v,UIColor.clearColor);
            else if (!v) {
                if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
                [hushedLayers addObject:layer];
                layer.hidden = YES;
            }
        }
    }
    for (CALayer *sub in layer.sublayers.copy) openBand(sub,w,barred,left);
}
static __weak UIScrollView *latestList;

// ---- What the passes above left as it was ------------------------------------
// The buttons of a profile, the search and "..." over a cover photo, the ring round the plus of
// "Tạo tin" and round one's own picture. Known by what is seen: a small rounded plate that is
// grey, a dark scrim or the accent colour, however deep it lies and whatever it is made of.
static BOOL underGlass(UIView *v) {
    CGSize size = v.bounds.size;
    if (FBPHasPane(v) || ([v isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)v))) return YES;
    int level = 0;
    for (UIView *up = v.superview; up && level < 24 && up.bounds.size.width <= size.width + 14 && up.bounds.size.height <= size.height + 14; up = up.superview, level++) {
        if (FBPHasPane(up) || [up isKindOfClass:UIVisualEffectView.class]) return YES;
        if ([up isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)up)) return YES;
    }
    return NO;
}
// Something nearly as large lies in the middle: then this is only the rim round it.
static BOOL rimOf(UIView *v, UIView *root, int depth) {
    if (depth > 10) return NO;
    CGSize b = v.bounds.size;
    CGFloat most = b.width > 90 ? 18 : 11;
    for (UIView *sub in root.subviews) {
        if (sub.hidden || sub.alpha < .02 || objc_getAssociatedObject(sub,&ownKey)) continue;
        CGSize a = sub.bounds.size;
        if (a.width <= b.width - 1.5 && a.width >= b.width - most && fabs(a.width - a.height) < 4) {
            CGFloat c[4];
            BOOL picture = [sub isKindOfClass:UIImageView.class] ? ((UIImageView *)sub).image != nil : sub.layer.contents != nil;
            if (picture || (kindOf(sub) & FBPKindPicture) || (rgba(fillOf(sub),sub,c) && c[3] > .9)) return YES;
        }
        if (rimOf(v,sub,depth + 1)) return YES;
    }
    return NO;
}
static CGFloat outerRadius(UIView *v) {
    CGFloat radius = plateRadius(v);
    CGSize size = v.bounds.size;
    int level = 0;
    for (UIView *up = v.superview; up && radius < 4 && level < 6 && fabs(up.bounds.size.width - size.width) < 3 && fabs(up.bounds.size.height - size.height) < 3; up = up.superview, level++)
        radius = viewRadius(up);
    return radius;
}
static void huntTold(NSString *what, UIView *v) {
    static int told;
    if (told++ < 40) FBPTraceLine(@"glass: hunt %@ %@ %.0fx%.0f %@ in %@ < %@",what,NSStringFromClass(v.class),v.bounds.size.width,v.bounds.size.height,FBPSurfaceWhy(v),
                                  NSStringFromClass(v.superview.class),NSStringFromClass(v.superview.superview.class));
}
// A round picture is a square one with its corners painted over, by a picture of its own with a
// hole in it. Over a wallpaper those corners are what is seen.
static BOOL cornerCover(UIImageView *v) {
    CGSize size = v.bounds.size;
    CGImageRef image = shownCG(v);
    if (!image || size.width < 24 || size.width > 90 || fabs(size.width - size.height) > 2 || v.subviews.count) return NO;
    static char lookedKey;
    NSArray *seen = objc_getAssociatedObject(v,&lookedKey);
    if (seen && [seen[0] pointerValue] == image) return [seen[1] boolValue];
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    BOOL cover = NO;
    if (w >= 8 && h >= 8) {
        uint8_t px[3][4] = {{0}};
        CGRect spots[3] = { CGRectMake(0,0,2,2), CGRectMake(w - 2,h - 2,2,2), CGRectMake(w / 2 - 1,h / 2 - 1,2,2) };
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        for (int i = 0; i < 3; i++) {
            CGImageRef bit = CGImageCreateWithImageInRect(image,spots[i]);
            CGContextRef c = CGBitmapContextCreate(px[i],1,1,8,4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
            if (c && bit) CGContextDrawImage(c,CGRectMake(0,0,1,1),bit);
            CGContextRelease(c); CGImageRelease(bit);
        }
        CGColorSpaceRelease(space);
        if (px[0][3] > 200 && px[1][3] > 200 && px[2][3] < 12) {
            CGFloat a = px[0][3] / 255.;
            UIColor *tone = v.image.renderingMode == UIImageRenderingModeAlwaysTemplate ? v.tintColor
                : [UIColor colorWithRed:MIN(1,px[0][0] / 255. / a) green:MIN(1,px[0][1] / 255. / a) blue:MIN(1,px[0][2] / 255. / a) alpha:1];
            cover = pagePaint(tone,v);
        }
    }
    objc_setAssociatedObject(v,&lookedKey,@[[NSValue valueWithPointer:image],@(cover)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return cover;
}
static void roundBelow(UIView *root, UIView *cover, int depth) {
    CGPoint centre = [cover convertPoint:CGPointMake(CGRectGetMidX(cover.bounds),CGRectGetMidY(cover.bounds)) toView:root.window];
    for (UIView *sub in root.subviews) {
        if (sub == cover) continue;
        CGSize a = sub.bounds.size, b = cover.bounds.size;
        CGPoint at = [sub convertPoint:CGPointMake(CGRectGetMidX(sub.bounds),CGRectGetMidY(sub.bounds)) toView:root.window];
        if ([sub isKindOfClass:UIImageView.class] && ((UIImageView *)sub).image && fabs(a.width - b.width) < 3 && fabs(a.height - b.height) < 3 && fabs(at.x - centre.x) < 2 && fabs(at.y - centre.y) < 2) {
            sub.layer.cornerRadius = a.width / 2;
            sub.layer.masksToBounds = YES;
        }
        if (depth < 4) roundBelow(sub,cover,depth + 1);
    }
}

// "Tạo tin". The tile cuts its own corners, and glass inside something that is cut has nothing
// behind it to show: it came out as a flat black slab. It lies outside the tile now, and so does
// the round "+", over the picture's edge.
@interface FBPTile : NSObject
@property(nonatomic,weak) UIView *face, *host, *row;
@property(nonatomic,strong) UIView *pane, *plus;
@property(nonatomic,strong) NSArray<UIView *> *hidden, *cleared;
@property(nonatomic) BOOL shaded, guessed;
@property(nonatomic,strong) CAGradientLayer *thinned;       // when words lie in the shade itself, only its colours are thinned
@property(nonatomic,copy) NSArray *colours;
@end
static BOOL smoothFace(UIView *v);
static BOOL hasRing(UIView *v, int depth);
@implementation FBPTile
// The row of the feed is darkened for its words. This one holds pictures only, but the same row
// carries a post later on, and has its veil back by then.
- (void)leaveRow {
    UIView *row = self.row;
    self.row = nil;
    FBPFill *entry = row ? objc_getAssociatedObject(row,&fillKey) : nil;
    if (entry.after && entry.before && readable) paint(row,[entry.before colorWithAlphaComponent:.60]);
}
- (void)takeRow {
    UIView *host = self.host, *row = host.superview;
    while (row && !(isCell(row) && row.bounds.size.width >= .9 * host.window.bounds.size.width)) row = row.superview;
    if (row == self.row) return;
    [self leaveRow];
    CGFloat c[4];
    if (row && objc_getAssociatedObject(row,&fillKey) && rgba(fillOf(row),row,c) && c[3] > .4 && c[3] < .8) { self.row = row; paint(row,UIColor.clearColor); }
}
- (void)undo {
    [self.pane removeFromSuperview]; [self.plus removeFromSuperview];
    for (UIView *v in self.hidden) { [plates removeObject:v]; v.alpha = 1; }
    if (self.thinned) self.thinned.colors = self.colours;
    for (UIView *v in self.cleared) {
        FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
        objc_setAssociatedObject(v,&fillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [entry restore];
        [sweptFills removeObject:entry];
    }
    [self leaveRow];
}
@end
static NSMutableArray<FBPTile *> *tiles;
static BOOL whiteDisc(UIView *v) {
    CGFloat c[4];
    CGSize size = v.bounds.size;
    return size.width >= 24 && size.width <= 40 && fabs(size.width - size.height) < 2 && rgba(fillOf(v),v,c) && c[3] > .9 && MIN(c[0],MIN(c[1],c[2])) > .95;
}
static UIView *findDisc(UIView *v, int depth, UIImageView **sign) {
    NSArray<UIView *> *all = v.subviews;
    for (NSUInteger i = 0; i < all.count; i++) {
        if (whiteDisc(all[i]))
            for (NSUInteger k = i + 1; k < all.count; k++)
                if ([all[k] isKindOfClass:UIImageView.class] && fabs(CGRectGetMidX(all[k].frame) - CGRectGetMidX(all[i].frame)) < 2 && fabs(CGRectGetMidY(all[k].frame) - CGRectGetMidY(all[i].frame)) < 2 && all[k].bounds.size.width <= 42) { *sign = (UIImageView *)all[k]; return all[i]; }
        if (depth < 6) { UIView *found = findDisc(all[i],depth + 1,sign); if (found) return found; }
    }
    return nil;
}
// Facebook's own rims round the plus. Each of them was found later as a plate of its own, and got a
// second pane of glass under the first.
static void roundPlus(FBPTile *tile, UIView *v, CGPoint middle, int depth) {
    for (UIView *sub in v.subviews) {
        if (objc_getAssociatedObject(sub,&ownKey) || sub.alpha < .02) continue;
        CGSize size = sub.bounds.size;
        if (size.width >= 20 && size.width <= 46 && fabs(size.width - size.height) < 2) {
            CGPoint at = [tile.host convertPoint:CGPointMake(size.width / 2,size.height / 2) fromView:sub];
            if (hypot(at.x - middle.x,at.y - middle.y) < 3) {
                removePill(sub);
                hush(sub);
                tile.hidden = [tile.hidden ?: @[] arrayByAddingObject:sub];
                continue;
            }
        }
        if (depth < 14) roundPlus(tile,sub,middle,depth + 1);
    }
}
static void checkTiles(void) {
    for (FBPTile *tile in tiles.copy) {
        UIView *face = tile.face, *host = tile.host;
        if (host && !host.window) { [tile leaveRow]; continue; }    // scrolled away for now
        // The row is handed round: what was a shade a moment ago can hold somebody's photo now.
        if (face && host && [face isDescendantOfView:host] && !face.hidden && (!tile.shaded || (tile.guessed ? !hasRing(host,0) : smoothFace(face)))) { [tile takeRow]; if (tile.plus) roundPlus(tile,host,tile.plus.center,0); continue; }
        [tile undo];
        [tiles removeObject:tile];
    }
}
// Is it one shade from edge to edge? A gradient of the system, or a picture whose every line has
// one colour: "Nhạc" is a tile of that kind, and which of the two it is changes with the app.
static BOOL evenLines(CGImageRef image) {
    enum { W = 5, H = 7 };
    uint8_t px[H][W][4] = {{{0}}};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,W,H,8,W * 4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!c) return NO;
    CGContextDrawImage(c,CGRectMake(0,0,W,H),image);
    CGContextRelease(c);
    int colour = 0;
    for (int y = 0; y < H; y++) for (int k = 0; k < 3; k++) {
        int lo = 255, hi = 0;
        for (int x = 0; x < W; x++) { if (px[y][x][3] < 200) return NO; lo = MIN(lo,px[y][x][k]); hi = MAX(hi,px[y][x][k]); }
        if (hi - lo > 16) return NO;
        colour = MAX(colour,abs(px[y][0][k] - px[y][0][(k + 1) % 3]));
    }
    return colour > 40;                              // a grey one is a photo on its way
}
static BOOL smoothFace(UIView *v) {
    if ([v.layer isKindOfClass:CAGradientLayer.class]) return ((CAGradientLayer *)v.layer).colors.count > 1;
    for (CALayer *layer in v.layer.sublayers)
        if ([layer isKindOfClass:CAGradientLayer.class] && ![layer.delegate isKindOfClass:UIView.class] && !layer.hidden && ((CAGradientLayer *)layer).colors.count > 1 &&
            layer.bounds.size.width >= .95 * v.bounds.size.width && layer.bounds.size.height >= .9 * v.bounds.size.height) return YES;
    CGImageRef image = NULL;
    if ([v isKindOfClass:UIImageView.class]) image = shownCG((UIImageView *)v);
    else if (v.layer.contents && CFGetTypeID((__bridge CFTypeRef)v.layer.contents) == CGImageGetTypeID()) image = (__bridge CGImageRef)v.layer.contents;
    if (!image) return NO;
    static char evenKey;
    NSArray *seen = objc_getAssociatedObject(v,&evenKey);
    if (seen && [seen[0] pointerValue] == image) return [seen[1] boolValue];
    BOOL even = evenLines(image);
    objc_setAssociatedObject(v,&evenKey,@[[NSValue valueWithPointer:image],@(even)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return even;
}
static UIView *faceIn(UIView *v, CGSize whole, int depth) {
    if (v.hidden || v.alpha < .3 || objc_getAssociatedObject(v,&ownKey) || v.bounds.size.width < .95 * whole.width || v.bounds.size.height < .95 * whole.height) return nil;
    if (smoothFace(v)) return v;
    if (depth < 12) for (UIView *sub in v.subviews) { UIView *found = faceIn(sub,whole,depth + 1); if (found) return found; }
    return nil;
}
static UIColor *anyTone(UIView *v);
static BOOL pureWhite(UIColor *color, UIView *v);
static UIView *centreDisc(UIView *v, UIView *tile, int depth) {
    CGSize size = v.bounds.size, whole = tile.bounds.size;
    if (v.hidden || objc_getAssociatedObject(v,&ownKey)) return nil;
    if (size.width >= 40 && size.width <= 64 && fabs(size.width - size.height) < 2) {
        CGPoint at = [v convertPoint:CGPointMake(size.width / 2,size.height / 2) toView:tile];
        if (fabs(at.x - whole.width / 2) < 6 && fabs(at.y - whole.height / 2) < 16 && pureWhite(anyTone(v),v)) return v;
    }
    // Or its sign alone, when the disc is drawn in a way of its own.
    if ([v isKindOfClass:UIImageView.class] && size.width >= 18 && size.width <= 34 && fabs(size.width - size.height) < 4) {
        CGPoint at = [v convertPoint:CGPointMake(size.width / 2,size.height / 2) toView:tile];
        if (fabs(at.x - whole.width / 2) < 6 && fabs(at.y - whole.height / 2) < 16) return v;
    }
    if (depth < 12) for (UIView *sub in v.subviews) { UIView *found = centreDisc(sub,tile,depth + 1); if (found) return found; }
    return nil;
}
// The largest thing in the tile that holds nothing else: its ground, whatever that is drawn with.
static UIView *groundOf(UIView *v, CGSize whole, int depth) {
    if (v.hidden || v.alpha < .3 || objc_getAssociatedObject(v,&ownKey) || v.bounds.size.width < .95 * whole.width || v.bounds.size.height < .95 * whole.height) return nil;
    if (depth < 14) for (UIView *sub in v.subviews) { UIView *found = groundOf(sub,whole,depth + 1); if (found) return found; }
    return depth > 0 && !v.subviews.count ? v : nil;
}
static BOOL hasRing(UIView *v, int depth) {
    if ([NSStringFromClass(v.class) containsString:@"ProfilePhotoRing"]) return YES;
    if (depth < 10) for (UIView *sub in v.subviews) if (hasRing(sub,depth + 1)) return YES;
    return NO;
}
static void clearWhole(UIView *v, UIView *face, CGSize whole, int depth, NSMutableArray<UIView *> *out) {
    if (v == face || objc_getAssociatedObject(v,&ownKey) || v.bounds.size.width < .95 * whole.width || v.bounds.size.height < .95 * whole.height) return;
    CGFloat c[4];
    if (!objc_getAssociatedObject(v,&fillKey) && rgba(fillOf(v),v,c) && c[3] > .05) { paint(v,UIColor.clearColor); if (objc_getAssociatedObject(v,&fillKey)) [out addObject:v]; }
    if (depth < 14) for (UIView *sub in v.subviews) clearWhole(sub,face,whole,depth + 1,out);
}
static void dressTile(UIView *v, BOOL shaded) {
    for (FBPTile *tile in tiles) if (tile.face == v) return;
    UIView *host = v;
    CGSize size = v.bounds.size;
    for (UIView *up = v.superview; up && ![up isKindOfClass:UIScrollView.class] && fabs(up.bounds.size.width - size.width) < 3 && fabs(up.bounds.size.height - size.height) < 3; up = up.superview) host = up;
    if (host == v && shaded) return;
    if (host == v) { giveCard(v,v.bounds,12); objc_setAssociatedObject(v,&forcedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    FBPTile *tile = [FBPTile new];
    tile.face = v; tile.host = host;
    UIView *pane = newPane();
    pane.frame = [host convertRect:v.bounds fromView:v];
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    pane.layer.cornerRadius = 12;
    pane.layer.zPosition = -1;
    FBPLSRim(pane);
    if ([pane isKindOfClass:UIVisualEffectView.class]) ((UIVisualEffectView *)pane).contentView.backgroundColor = [UIColor colorWithWhite:1 alpha:.08];
    [host insertSubview:pane atIndex:0];
    [screenWalls addObject:pane];
    tile.pane = pane;
    UIImageView *sign = nil;
    UIView *disc = findDisc(v,0,&sign) ?: findDisc(host,0,&sign);
    if (shaded) {
        // "Nhạc": its colours stay, thinly, on the glass; so does the white disc under its note.
        CAGradientLayer *shade = nil;
        if (v.subviews.count) {
            if ([v.layer isKindOfClass:CAGradientLayer.class]) shade = (CAGradientLayer *)v.layer;
            else for (CALayer *layer in v.layer.sublayers) if ([layer isKindOfClass:CAGradientLayer.class] && ![layer.delegate isKindOfClass:UIView.class]) shade = (CAGradientLayer *)layer;
        }
        if (shade) {
            NSMutableArray *thin = [NSMutableArray array];
            for (id one in shade.colors) { CGColorRef c = CGColorCreateCopyWithAlpha((__bridge CGColorRef)one,.34 * CGColorGetAlpha((__bridge CGColorRef)one)); if (c) { [thin addObject:(__bridge id)c]; CGColorRelease(c); } }
            tile.thinned = shade; tile.colours = shade.colors;
            shade.colors = thin;
        } else {
            if (!plates) plates = NSHashTable.weakObjectsHashTable;
            [plates addObject:v];
            v.alpha = .34;
            tile.hidden = @[v];
        }
        tile.shaded = YES;
        NSMutableArray *bare = [NSMutableArray array];
        clearWhole(host,v,size,0,bare);          // the grey that shows while a picture loads lies under it
        tile.cleared = bare;
    } else if (disc && sign) {
        static UIImage *plusSign;                 // looked up in the system's catalogue each time, it held up scrolling
        if (!plusSign) plusSign = [UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]];
        UIColor *accent = sign.image.renderingMode == UIImageRenderingModeAlwaysTemplate && accentFill(sign.tintColor,sign) ? sign.tintColor : (FBPInkAccent() ?: UIColor.systemBlueColor);
        UIView *plus = newPane();
        plus.frame = CGRectInset([host convertRect:sign.bounds fromView:sign],-2,-2);
        plus.layer.cornerRadius = plus.bounds.size.height / 2;
        plus.layer.zPosition = 5;
        UIView *inside = [plus isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)plus).contentView : plus;
        inside.backgroundColor = [accent colorWithAlphaComponent:.88];      // thinner, and the edge of the photo behind made it a muddy brown
        UIImageView *mark = [[UIImageView alloc] initWithImage:plusSign];
        mark.tintColor = UIColor.whiteColor;
        mark.center = CGPointMake(plus.bounds.size.width / 2,plus.bounds.size.height / 2);
        [inside addSubview:mark];
        [host addSubview:plus];
        [screenWalls addObject:plus];
        tile.plus = plus;
        tile.hidden = @[disc,sign];
        hush(disc); hush(sign);
        roundPlus(tile,host,plus.center,0);
    }
    [tile takeRow];
    if (!tiles) tiles = [NSMutableArray array];
    [tiles addObject:tile];
}
// A tile of the row of stories that is not somebody's story. Asked for every tile that comes into
// sight; the picture on it can come later than the tile.
static void actionTile(UIView *tile) {
    for (FBPTile *one in tiles) if (one.face && [one.face isDescendantOfView:tile]) return;
    if (hasRing(tile,0)) return;
    CGSize whole = tile.bounds.size;
    UIView *face = faceIn(tile,whole,0);
    BOOL guessed = !face && ![tile.accessibilityIdentifier containsString:@"story"] && centreDisc(tile,tile,0);
    if (guessed) face = groundOf(tile,whole,0);
    static int told;
    if (guessed && told < 3) {
        told++;
        NSMutableString *parts = [NSMutableString string];
        missedParts(tile,1,parts);
        FBPTraceLine(@"glass: ô có dấu ở giữa, nền %@%@",face ? NSStringFromClass(face.class) : @"không thấy",parts);
    }
    if (!face) return;
    huntTold(guessed ? @"guessed tile" : @"shaded tile",face);
    dressTile(face,YES);
    for (FBPTile *one in tiles) if (one.face == face) one.guessed = guessed;
}
static BOOL storyTile(UIView *v) {
    CGSize size = v.bounds.size;
    if (size.width < 90 || size.width > 190 || size.height < 170 || size.height > 290) return NO;
    static Class known;
    if (!known) known = NSClassFromString(@"FDSStoriesTileInternalPressStateBackingView");
    return known ? [v isKindOfClass:known] : [NSStringFromClass(v.class) containsString:@"StoriesTile"];
}
static void tilesIn(UIView *v, int depth) {
    if (v.hidden || depth > 16) return;
    if (storyTile(v)) { actionTile(v); return; }
    for (UIView *sub in v.subviews.copy) tilesIn(sub,depth + 1);
}
// The row of stories is pulled sideways while the page stands still, and the page is not gone
// through again for that: a tile that came in this way was never seen.
static void storyRow(UIScrollView *row) {
    CGSize size = row.bounds.size;
    if (!sweptFills || !realGlass() || size.height < 190 || size.height > 300 || size.width < .9 * row.window.bounds.size.width || row.contentSize.width < size.width + 20) return;
    static char waitKey;
    if (objc_getAssociatedObject(row,&waitKey)) return;
    objc_setAssociatedObject(row,&waitKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIScrollView *weak = row;
    for (NSNumber *wait in @[@.06,@.5,@1.4]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait.doubleValue * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIScrollView *now = weak;
        if (!now) return;
        if (wait.doubleValue < .1 || wait.doubleValue > 1) objc_setAssociatedObject(now,&waitKey,wait.doubleValue > 1 ? nil : @YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!now.window || !wallpaper || FBPViewerActive()) return;
        double cost = FBPCostBegin();
        [UIView performWithoutAnimation:^{ checkTiles(); tilesIn(now,0); }];
        FBPCostEnd(cost);
    });
}
// Shaded from edge to edge, with nothing of its own in it.
static BOOL wholeGradient(UIView *v) {
    if (v.subviews.count || [v isKindOfClass:UIImageView.class]) return NO;
    if ([v.layer isKindOfClass:CAGradientLayer.class]) return ((CAGradientLayer *)v.layer).colors.count > 1;
    for (CALayer *layer in v.layer.sublayers)
        if ([layer isKindOfClass:CAGradientLayer.class] && !layer.hidden && ((CAGradientLayer *)layer).colors.count > 1 &&
            layer.bounds.size.width >= .95 * v.bounds.size.width && layer.bounds.size.height >= .9 * v.bounds.size.height) return YES;
    return NO;
}
// "Điểm nhấn trong ngày…" over one's own picture: a solid white box, and a white tip under it.
static BOOL pureWhite(UIColor *color, UIView *v) {
    CGFloat c[4];
    return rgba(color,v,c) && c[3] > .85 && MIN(c[0],MIN(c[1],c[2])) > .96;
}
static UIColor *anyTone(UIView *v) {
    if ([v isKindOfClass:UIImageView.class]) return plateTone((UIImageView *)v);
    UIColor *own = fillOf(v);
    CGFloat c[4];
    if (rgba(own,v,c) && c[3] > .02) return own;
    for (CALayer *layer in v.layer.sublayers) {
        if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < .8 * v.bounds.size.width) continue;
        CGColorRef raw = [layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).path ? ((CAShapeLayer *)layer).fillColor : layer.backgroundColor;
        if (raw && CGColorGetAlpha(raw) > .02) return [UIColor colorWithCGColor:raw];
    }
    return nil;
}
static void hideTip(UIView *root, UIView *bubble, CGRect box, int depth) {
    for (UIView *sub in root.subviews) {
        if (sub == bubble || sub.hidden || sub.alpha < .02 || objc_getAssociatedObject(sub,&ownKey)) continue;
        CGRect at = [sub convertRect:sub.bounds toView:nil];
        if (at.size.width <= 34 && at.size.height <= 34 && CGRectIntersectsRect(CGRectInset(box,-4,-16),at) && !CGRectContainsRect(CGRectInset(box,3,3),at) && pureWhite(anyTone(sub),sub)) hush(sub);
        else if (depth < 6) hideTip(sub,bubble,box,depth + 1);
    }
}
static BOOL whiteBubble(UIView *v, CGFloat width) {
    CGSize size = v.bounds.size;
    if (size.height < 26 || size.height > 76 || size.width < 60 || size.width > .8 * width || v.traitCollection.userInterfaceStyle != UIUserInterfaceStyleDark) return NO;
    if (!pureWhite(anyTone(v),v) || underGlass(v)) return NO;
    CGRect box = [v convertRect:v.bounds toView:nil];
    if (CGRectGetMinY(box) > 460) return NO;
    BOOL picture = [v isKindOfClass:UIImageView.class];
    UIView *host = picture ? v.superview : v;
    if (picture && FBPHasPane(host)) return NO;
    CGFloat radius = MAX(outerRadius(v),picture ? ((UIImageView *)v).image.capInsets.left : 0);
    if (radius < 6) radius = 14;
    huntTold(@"white bubble",v);
    if (picture) hush(v);
    else for (CALayer *layer in v.layer.sublayers) {
        if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < .8 * size.width) continue;
        if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
        [hushedLayers addObject:layer];
        layer.hidden = YES;
    }
    paint(host,UIColor.clearColor);
    ((FBPFill *)objc_getAssociatedObject(host,&fillKey)).veil = [UIColor colorWithWhite:0 alpha:.7];     // its words are grey, on what may be a white photo
    giveCard(host,picture ? v.frame : v.bounds,MIN(radius,size.height / 2));
    if (!picture) objc_setAssociatedObject(v,&forcedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *root = host.superview;
    for (int i = 0; i < 3 && root.superview && root.superview.bounds.size.width <= size.width + 90; i++) root = root.superview;
    hideTip(root,v,box,0);
    return YES;
}
// The thick blue ring round the picture of a profile that has a story: a thin one, in the app's
// own accent colour, with the wallpaper showing between it and the picture.
static __weak UIView *ringView;
static BOOL blueTone(UIColor *color, UIView *v) {
    CGFloat c[4], h = 0, s = 0, b = 0, a = 0;
    if (!rgba(color,v,c) || c[3] < .5 || ![[UIColor colorWithRed:c[0] green:c[1] blue:c[2] alpha:1] getHue:&h saturation:&s brightness:&b alpha:&a]) return NO;
    return s > .5 && b > .45 && ((h > .52 && h < .7) || FBPInkIsAccent(h * 360));
}
static void thinRing(UIView *v) {
    CGSize size = v.bounds.size;
    if (size.width < 90 || size.width > 240 || viewRadius(v) < .4 * size.width) return;
    UIColor *accent = FBPInkAccent() ?: UIColor.systemBlueColor;
    if ([rings objectForKey:v]) { ringView = v; if (v.layer.borderWidth != 2.5) v.layer.borderWidth = 2.5; if (blueTone(fillOf(v),v)) paint(v,UIColor.clearColor); return; }
    CGColorRef edge = v.layer.borderWidth >= 1 ? v.layer.borderColor : NULL;
    BOOL filled = blueTone(fillOf(v),v) && !pictureView(v), lined = edge && blueTone([UIColor colorWithCGColor:edge],v);
    if (!filled && !lined) return;
    if (!rings) rings = NSMapTable.weakToStrongObjectsMapTable;
    [rings setObject:@[@(v.layer.borderWidth),v.layer.borderColor ? [UIColor colorWithCGColor:v.layer.borderColor] : (id)NSNull.null] forKey:v];
    if (filled) paint(v,UIColor.clearColor);
    v.layer.borderWidth = 2.5;
    v.layer.borderColor = accent.CGColor;
    ringView = v;
    FBPTraceLine(@"glass: vòng ảnh đại diện %@ %.0fx%.0f %@",NSStringFromClass(v.class),size.width,size.height,filled ? @"tô" : @"viền");
}
static void hunt(UIView *v, CGFloat width, BOOL profile, int depth, int *left) {
    // One that was switched off as a plate and has been given a picture since.
    if (v.alpha < .02 && [v isKindOfClass:UIImageView.class] && objc_getAssociatedObject(v,&dyedKey) &&
        ((FBPPlate *)objc_getAssociatedObject(v.superview,&plateKey)).view != v) showDyed((UIImageView *)v);
    if (--*left < 0 || depth > 120 || v.hidden || v.alpha < .02 || objc_getAssociatedObject(v,&ownKey) || [v isKindOfClass:FBPWallpaper.class] ||
        [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:UILabel.class]) return;
    if ((kindOf(v) & FBPKindSkip) && ![v isKindOfClass:UIImageView.class]) return;
    UIResponder *owner = v.nextResponder;
    if (owner != v.superview && [owner isKindOfClass:UIViewController.class] && leftOut(owner)) return;
    if (kindOf(v) & FBPKindReply) return;
    CGSize size = v.bounds.size;
    BOOL round = fabs(size.width - size.height) < 4;
    if (profile && !round && whiteBubble(v,width)) return;
    if (profile && round && size.width >= 90) thinRing(v);
    if (size.width >= .97 * width && size.height >= 20 && viewRadius(v) < 3 && paleStripe(fillOf(v),v)) { huntTold(@"stripe",v); paint(v,UIColor.clearColor); }
    // A rim drawn as the outline of a round picture, in the colour of the page.
    if (round && size.width >= 24 && v.layer.borderWidth >= 1.5 && v.layer.borderColor && !objc_getAssociatedObject(v,&borderKey)) {
        UIColor *edge = [UIColor colorWithCGColor:v.layer.borderColor];
        if (pagePaint(edge,v)) {
            objc_setAssociatedObject(v,&borderKey,edge,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            v.layer.borderColor = [UIColor colorWithWhite:1 alpha:.3].CGColor;
            if (!rims) rims = NSHashTable.weakObjectsHashTable;
            [rims addObject:v];
            huntTold(@"outline",v);
        }
    }
    BOOL button = size.height >= 24 && size.height <= 74 && size.width >= 24 && size.width <= .97 * width && (profile || size.width >= 56 || round);
    BOOL rim = round && size.width >= 24 && size.width <= 240;
    if (button || rim) {
        CGFloat c[4];
        if (button && size.height >= 26 && size.width >= 26 && ((kindOf(v) & FBPKindMetal) || [NSStringFromClass(v.layer.class) containsString:@"Metal"])) {
            if (!underGlass(v)) { huntTold(@"chip",v); metalPlate(v,width); }
            else hush(v);
            return;
        }
        UIColor *color = fillOf(v);
        BOOL seen = rgba(color,v,c) && c[3] >= .05;
        BOOL grey = seen && (pagePaint(color,v) || greyFill(color,v)), accent = seen && button && !round && size.width >= 60 && accentFill(color,v);
        CGFloat radius = (grey || accent) ? outerRadius(v) : 0;
        if ((grey || accent) && radius >= 4) {
            if (rim && grey && rimOf(v,v,0)) {
                huntTold(@"rim",v);
                paint(v,size.width > 90 && !(ringView.window && ringView != v && fabs(ringView.bounds.size.width - size.width) < 26) ? [UIColor colorWithWhite:1 alpha:.24] : UIColor.clearColor);
            } else if (button && !underGlass(v) && !drawsItself(v) && !v.layer.contents && !coversWords(v)) {
                huntTold(accent ? @"accent" : @"plate",v);
                // White signs and words lie on it, over a photo that may be white itself.
                UIColor *veil = accent ? [color colorWithAlphaComponent:kAccentVeil] : (c[3] > .25 && MAX(c[0],MAX(c[1],c[2])) < .45) ? [UIColor colorWithWhite:0 alpha:.26] : nil;
                paint(v,UIColor.clearColor);
                ((FBPFill *)objc_getAssociatedObject(v,&fillKey)).veil = veil;
                giveCard(v,v.bounds,MIN(radius,size.height / 2));
                objc_setAssociatedObject(v,&forcedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                clearFace(v,size,0);
                return;
            }
        } else if (button && !seen && size.height >= 26 && !underGlass(v)) {
            // The plate is a layer without a view, or a small picture stretched to size.
            for (CALayer *layer in v.layer.sublayers) {
                if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || fabs(layer.bounds.size.width - size.width) > 3 || fabs(layer.bounds.size.height - size.height) > 3) continue;
                CGColorRef raw = [layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).path ? ((CAShapeLayer *)layer).fillColor : layer.backgroundColor;
                UIColor *paintOf = raw ? [UIColor colorWithCGColor:raw] : nil;
                if (!rgba(paintOf,v,c) || c[3] < .05) continue;
                BOOL blue = !round && accentFill(paintOf,v);
                if (!blue && !pagePaint(paintOf,v) && !greyFill(paintOf,v)) continue;
                CGFloat corner = MAX(layer.cornerRadius,outerRadius(v));
                if (corner < 4) corner = round ? size.height / 2 : 9;
                if (coversWords(v)) break;
                huntTold(blue ? @"accent layer" : @"layer",v);
                if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
                [hushedLayers addObject:layer];
                layer.hidden = YES;
                if (blue || (c[3] > .25 && MAX(c[0],MAX(c[1],c[2])) < .45)) {
                    paint(v,UIColor.clearColor);
                    ((FBPFill *)objc_getAssociatedObject(v,&fillKey)).veil = blue ? [paintOf colorWithAlphaComponent:kAccentVeil] : [UIColor colorWithWhite:0 alpha:.26];
                }
                giveCard(v,v.bounds,MIN(corner,size.height / 2));
                objc_setAssociatedObject(v,&forcedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                clearFace(v,size,0);
                return;
            }
            if (v.superview && ![NSStringFromClass(v.superview.class) containsString:@"ExtendedTapArea"] && !objc_getAssociatedObject(v.superview,&plateKey) && platePicture(v)) {
                UIView *host = v.superview;
                huntTold(@"picture",v);
                hush(v);
                giveCard(host,v.frame,round ? size.height / 2 : MAX(9,MIN(outerRadius(v),size.height / 2)));
                return;
            }
        }
    } else if (size.width >= 90 && size.width <= 190 && size.height >= 170 && size.height <= 290) {
        // "Tạo tin": the card its picture stands on.
        CGFloat c[4];
        UIColor *color = fillOf(v);
        if (rgba(color,v,c) && c[3] >= .05 && c[3] < .25 && MIN(c[0],MIN(c[1],c[2])) > .9 && !underGlass(v) && !drawsItself(v) && !v.layer.contents) {
            huntTold(@"tile",v);
            paint(v,UIColor.clearColor);
            dressTile(v,NO);
        } else if (v.alpha > .9 && wholeGradient(v) && !underGlass(v)) {
            huntTold(@"shaded tile",v);
            dressTile(v,YES);
        }
    }
    if (storyTile(v)) actionTile(v);
    if (pictureView(v)) {
        if (cornerCover((UIImageView *)v)) {
            huntTold(@"corners",v);
            UIView *root = v.superview;
            for (int i = 0; i < 2 && root.superview && root.superview.bounds.size.width <= size.width + 30; i++) root = root.superview;
            roundBelow(root,v,0);
            hush(v);
        }
        return;
    }
    if ([v isKindOfClass:UIControl.class] && [NSStringFromClass(v.class) hasPrefix:@"FDSTouchState"]) { FBPPlateButton(v); FBPFacesLikeButton(v); }
    UIView *own = objc_getAssociatedObject(v,&pillKey);
    BOOL rolls = [v isKindOfClass:UIScrollView.class];
    for (UIView *sub in v.subviews.copy) {
        if (sub == own || (rolls && !CGRectIntersectsRect(sub.frame,v.bounds))) continue;
        hunt(sub,width,profile,depth + 1,left);
    }
}
static void floatingOnes(UIView *v, int depth) {
    static int told;
    static NSMutableSet *known;
    if (told > 5 || depth > 14) return;
    for (UIView *sub in v.subviews) {
        CGSize size = sub.bounds.size;
        if (sub.hidden || sub.alpha < .05 || [sub isKindOfClass:UIScrollView.class] || objc_getAssociatedObject(sub,&ownKey) || (kindOf(sub) & (FBPKindBar | FBPKindHead | FBPKindReply))) continue;
        if (size.height >= 26 && size.height <= 64 && size.width >= 80 && size.width <= 340 && [sub convertRect:sub.bounds toView:nil].origin.y > 118 && FBPFloatsFree(sub) && !holdsPane(sub,30)) {
            NSString *key = [NSString stringWithFormat:@"%@ %.0fx%.0f",NSStringFromClass(sub.class),size.width,size.height];
            if (!known) known = [NSMutableSet set];
            if (![known containsObject:key]) {
                NSMutableString *parts = [NSMutableString string];
                missedParts(sub,1,parts);
                [known addObject:key]; told++;
                FBPTraceLine(@"glass: nổi trên bảng tin chưa có kính %@%@",key,parts);
            }
            continue;
        }
        floatingOnes(sub,depth + 1);
    }
}
// Only while nothing moves, and no more than a few times over the same view of a page.
static void huntPlates(void) {
    static CFTimeInterval last, full;
    static CGFloat stood = -1e9;
    static int same;
    static __weak UIScrollView *of;
    UIScrollView *list = latestList;
    CFTimeInterval now = CACurrentMediaTime();
    if (!list.window || !wallpaper || !realGlass() || FBPViewerActive() || list.isDragging || list.isDecelerating || now - last < .35 ||
        inMenu(list) || FBPIsSettingsTable(list) || !walledList(list)) return;
    if (of == list && fabs(stood - list.contentOffset.y) < 2) { if (++same > 4 && now - full < 4) return; }
    else same = 0;
    of = list; stood = list.contentOffset.y; last = full = now;
    BOOL profile = profileScreen(list);
    CGFloat width = list.window.bounds.size.width;
    // The page with its bar and the trays at its foot. The tab bar lies outside of it.
    UIView *page = list;
    while (page.superview && ![page.superview isKindOfClass:UIWindow.class] && ![NSStringFromClass(page.class) containsString:@"NavigationContainer"]) page = page.superview;
    if (![NSStringFromClass(page.class) containsString:@"NavigationContainer"]) page = list;
    [UIView performWithoutAnimation:^{
        checkTiles();
        for (UIView *held in pills.allObjects) if (held.window && held.bounds.size.height <= 170 && FBPHasPane(held)) bareAgain(held);
        int budget = 7000;
        hunt(page,width,profile,0,&budget);
        floatingOnes(page,0);
        if (page == list && profile) for (UIView *bar in headBars.allObjects) if (bar.window == list.window) hunt(bar,width,YES,0,&budget);
    }];
}

// "Dạo này hay nghe bài hát nào…" over one's own picture: a white box with grey words.
void FBPNoteBubble(UIView *bubble) {
    if (!sweptFills || !bubble.window || !realGlass() || FBPViewerActive()) return;
    static char wordKey;
    UIView *(^part)(const char *) = ^UIView *(const char *name) {
        Ivar ivar = class_getInstanceVariable(bubble.class,name);
        id found = ivar ? object_getIvar(bubble,ivar) : nil;
        return [found isKindOfClass:UIView.class] ? found : nil;
    };
    UIView *plate = part("_contentBackgroundView");
    if (plate.bounds.size.height < 16) return;
    [UIView performWithoutAnimation:^{
        CGFloat c[4], radius = MAX(viewRadius(plate),12);
        if (rgba(plate.backgroundColor,plate,c) && c[3] > .05) paint(plate,UIColor.clearColor);
        FBPFill *entry = objc_getAssociatedObject(plate,&fillKey);
        entry.veil = [UIColor colorWithWhite:0 alpha:.34];
        giveCard(plate,plate.bounds,MIN(radius,plate.bounds.size.height / 2));
        for (UIView *dot in @[part("_bigThoughtBubble") ?: UIView.new,part("_smallThoughtBubble") ?: UIView.new])
            if (dot.superview && rgba(dot.backgroundColor,dot,c) && c[3] > .5) paint(dot,[UIColor colorWithWhite:.12 alpha:.45]);
        UILabel *words = (UILabel *)part("_notesLabel");
        if ([words isKindOfClass:UILabel.class]) {
            UIColor *light = [UIColor colorWithWhite:1 alpha:.92];
            if (![words.textColor isEqual:light]) {
                objc_setAssociatedObject(words,&wordKey,words.textColor,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                words.textColor = light;
            }
        }
    }];
}

// The bar that stands at the foot of the screen, with a word under each sign: what a phone gets
// that Facebook has not given the floating one. Its slab goes, and one strip of glass reaches
// from its upper edge down to the edge of the screen.
void FBPDockedBar(UIView *bar) {
    static char dockKey;
    static NSMapTable<UIVisualEffectView *,UIVisualEffect *> *blurs;
    if (!sweptFills || !bar.window) return;
    UIView *pane = objc_getAssociatedObject(bar,&dockKey);
    CGSize screen = bar.window.bounds.size;
    CGRect at = [bar convertRect:bar.bounds toView:bar.window];
    SEL floats = NSSelectorFromString(@"isFloating");
    BOOL docked = at.size.width >= .9 * screen.width && at.size.height >= 30 && at.size.height <= 140 && CGRectGetMidY(at) > .75 * screen.height &&
                  !([bar respondsToSelector:floats] && ((BOOL (*)(id,SEL))objc_msgSend)(bar,floats));
    if (!wallpaper || !realGlass() || !docked) {
        if (pane) { [pane removeFromSuperview]; objc_setAssociatedObject(bar,&dockKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        for (UIVisualEffectView *blur in blurs.keyEnumerator.allObjects) blur.effect = [blurs objectForKey:blur];
        [blurs removeAllObjects];
        return;
    }
    [UIView performWithoutAnimation:^{
        UIView *top = bar;
        for (UIView *up = bar; up && up.bounds.size.height <= 190; up = up.superview) {
            top = up;
            if (pagePaint(up.backgroundColor,up)) paint(up,UIColor.clearColor);
            for (UIView *sub in up.subviews) {
                if (sub == pane || sub.bounds.size.width < .9 * screen.width || objc_getAssociatedObject(sub,&ownKey)) continue;
                // Only its blur: the signs themselves may lie in it.
                if ([sub isKindOfClass:UIVisualEffectView.class]) {
                    UIVisualEffectView *blur = (UIVisualEffectView *)sub;
                    if (!blur.effect) continue;
                    if (!blurs) blurs = [NSMapTable weakToStrongObjectsMapTable];
                    [blurs setObject:blur.effect forKey:blur];
                    blur.effect = nil;
                }
                else if (!sub.subviews.count && sub.bounds.size.height > 2 && pagePaint(sub.backgroundColor,sub)) paint(sub,UIColor.clearColor);
            }
        }
        for (UIView *sub in top.superview.subviews)      // the piece under it, by the home indicator
            if (sub != top && [NSStringFromClass(sub.class) containsString:@"SafeAreaProtection"] && pagePaint(sub.backgroundColor,sub)) paint(sub,UIColor.clearColor);
        UIView *strip = pane;
        if (!strip) {
            strip = readablePane();
            strip.layer.zPosition = -1;
            objc_setAssociatedObject(bar,&dockKey,strip,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [screenWalls addObject:strip];
            FBPTraceLine(@"glass: docked bar %@ %.0fx%.0f",NSStringFromClass(bar.class),at.size.width,at.size.height);
        }
        if (strip.superview != bar) { [bar insertSubview:strip atIndex:0]; [screenWalls addObject:strip]; }
        CGRect whole = CGRectMake(0,0,bar.bounds.size.width,bar.bounds.size.height + MAX(0,screen.height - CGRectGetMaxY(at)));
        if (!CGRectEqualToRect(strip.frame,whole)) strip.frame = whole;
    }];
}
// Where a comment is written. Its slab was page colour and went with the rest, after which the
// comments sliding under it were read through the words in the box. It gets a strip of its own,
// from its upper edge to the edge of the screen, that blurs what is under it.
static void clearReply(UIView *v, CGFloat width, int depth) {
    if (depth > 12 || objc_getAssociatedObject(v,&ownKey) || [v isKindOfClass:UIScrollView.class]) return;
    if (v.bounds.size.width >= .9 * width) {
        if (pagePaint(fillOf(v),v)) paint(v,UIColor.clearColor);
        if (hushedLayers) for (CALayer *layer in v.layer.sublayers) {
            if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < .9 * width || layer.bounds.size.height < 20 || !pageLayer(layer,v)) continue;
            [hushedLayers addObject:layer]; layer.hidden = YES;
        }
    }
    // The field in it: a solid grey picture on the strip's glass. Half as strong, the glass is seen.
    if ([v isKindOfClass:UIImageView.class] && v.alpha > .9 && v.bounds.size.width >= .45 * width && v.bounds.size.height >= 32 && v.bounds.size.height <= 60 && platePicture(v)) {
        if (!plates) plates = NSHashTable.weakObjectsHashTable;
        [plates addObject:v];
        v.alpha = .5;
    }
    for (UIView *sub in v.subviews.copy) clearReply(sub,width,depth+1);
}
BOOL FBPReplyBar(UIView *bar) {
    static char replyKey;
    if (!sweptFills || !bar.window || (FBPViewerActive() && !objc_getAssociatedObject(bar,&replyKey))) return NO;
    // One kind can be wrapped in the other: the outer one has the strip.
    for (UIView *up = bar.superview; up; up = up.superview) if (objc_getAssociatedObject(up,&replyKey)) return YES;
    UIView *strip = objc_getAssociatedObject(bar,&replyKey);
    CGSize screen = bar.window.bounds.size;
    CGRect at = [bar convertRect:bar.bounds toView:bar.window];
    BOOL fits = at.size.width >= .9 * screen.width && at.size.height >= 36 && at.size.height <= .6 * screen.height && CGRectGetMaxY(at) > .3 * screen.height;
    if (!wallpaper || !fits || FBPViewerActive()) {
        if (strip) { [strip removeFromSuperview]; objc_setAssociatedObject(bar,&replyKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        static int told;
        if (wallpaper && !fits && told < 6) { told++; FBPTraceLine(@"glass: reply bar passed over %@ %@",NSStringFromClass(bar.class),NSStringFromCGRect(at)); }
        return NO;
    }
    [UIView performWithoutAnimation:^{
        if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
        if (objc_getAssociatedObject(bar,&pillKey)) removePill(bar);
        clearReply(bar,screen.width,0);
        UIView *pane = strip;
        if (!pane) {
            pane = readablePane();
            UIColor *shade = UIColor.systemBackgroundColor;
            if ([pane isKindOfClass:UIVisualEffectView.class]) ((UIVisualEffectView *)pane).contentView.backgroundColor = [shade colorWithAlphaComponent:realGlass() ? .52 : .80];
            else pane.backgroundColor = [shade colorWithAlphaComponent:.96];
            pane.layer.zPosition = -1;
            objc_setAssociatedObject(bar,&replyKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            FBPTraceLine(@"glass: reply bar %@ %.0f,%.0f %.0fx%.0f",NSStringFromClass(bar.class),at.origin.x,at.origin.y,at.size.width,at.size.height);
        }
        if (pane.superview != bar) { [bar insertSubview:pane atIndex:0]; [screenWalls addObject:pane]; }
        CGRect whole = CGRectMake(0,0,bar.bounds.size.width,bar.bounds.size.height + MAX(0,screen.height - CGRectGetMaxY(at)));
        if (!CGRectEqualToRect(pane.frame,whole)) pane.frame = whole;
    }];
    return YES;
}
static void openBands(void) {
    huntPlates();
    static CFTimeInterval last;
    CFTimeInterval now = CACurrentMediaTime();
    UIView *list = latestList;
    UIWindow *w = list.window;
    if (!w || !wallpaper || !realGlass() || now - last < .5 || FBPViewerActive() || !profileScreen(list)) return;
    last = now;
    int left = 9000;
    openBand(w.layer,w,NO,&left);
}

static void sweep(void) {
    if (!sweepPending) return;
    sweepPending = freshScreen = NO;
    lastSweep = CACurrentMediaTime();
    if (!wallpaper || FBPViewerActive()) return;
    double cost = FBPCostBegin();
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || window.windowLevel != UIWindowLevelNormal || !window.rootViewController) continue;
            UIViewController *vc = window.rootViewController;
            walkControllers(vc,YES,NO);
            for (UIViewController *over = vc.presentedViewController; over; over = over.presentedViewController)
                walkControllers(over,NO,NO);
            sweepView(window,window.bounds.size.width,(FBPPlace){0},0);
            // An opened page inside one that is left out is not reached from above.
            for (UIViewController *page in openPages.allObjects) {
                UIView *in = page.viewIfLoaded;
                if (in.window != window) continue;
                BOOL cut = NO, under = NO;
                for (UIViewController *up = page.parentViewController; up && !under; up = up.parentViewController) {
                    if (opened_(up)) under = YES;
                    else if (kindOf(up) & FBPKindExcluded) cut = YES;
                }
                if (cut && !under) sweepView(in,window.bounds.size.width,(FBPPlace){0},0);
            }
        }
    }
    for (NSInteger i = (NSInteger)sweptFills.count-1; i >= 0; i--)
        if (!sweptFills[i].view) [sweptFills removeObjectAtIndex:i];
    openBands();
    FBPCostEnd(cost);
    sweepCost = CACurrentMediaTime() - lastSweep;
    static int slow, passes;
    static CFTimeInterval most;
    passes++;
    if (sweepCost > .008) slow++;
    most = MAX(most,sweepCost);
    if (passes % 40 == 0) { FBPTraceLine(@"glass: 40 passes, %d over 8 ms, longest %.1f ms",slow,most * 1000); slow = 0; most = 0; }
}

// Core Animation sends the frame off at the end of a turn of the run loop, in an observer
// of its own. This one runs just ahead of it, so a new screen is seen with its glass the
// first time and not a moment later.
static void sweepBeforeFrame(void) {
    static CFRunLoopObserverRef once;
    if (once) return;
    once = CFRunLoopObserverCreateWithHandler(NULL,kCFRunLoopBeforeWaiting | kCFRunLoopExit,false,1990000,^(CFRunLoopObserverRef o, CFRunLoopActivity a) {
        CFRelease(once);
        once = NULL;
        sweep();
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(),once,kCFRunLoopCommonModes);
}
// A page on its way in: its wallpaper and its glass are there in the first frame it is seen in, and
// what is put into it while it is laid out follows one frame later. It used to slide in solid and
// change once it had arrived.
static void sweepNow(void) {
    if (!wallpaper || !sweptFills || FBPViewerActive()) return;
    if (!sweepPending) asked = CACurrentMediaTime();
    freshScreen = sweepPending = YES;
    sweepBeforeFrame();
}
void FBPScreenComing(UIViewController *vc) {
    UIView *root = vc.viewIfLoaded;
    UIWindow *w = root.window;
    if (!wallpaper || !w || root.bounds.size.width < .85 * w.bounds.size.width || root.bounds.size.height < .4 * w.bounds.size.height) return;
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    sweepNow();
    dispatch_async(dispatch_get_main_queue(),^{ waiting = NO; sweepNow(); });
}
static void sweepWhenCalm(void) {
    if (!sweepPending) return;
    CFTimeInterval now = CACurrentMediaTime();
    BOOL moving = now - lastScroll < .15 || now - lastSlide < .4;
    if (moving && !freshScreen && now - asked < 1.5) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.15 * NSEC_PER_SEC)),dispatch_get_main_queue(), ^{ sweepWhenCalm(); });
        return;
    }
    sweep();
}
static void scheduleSweep(void) {
    if (!wallpaper || !sweptFills || FBPViewerActive()) return;
    CFTimeInterval now = CACurrentMediaTime(), since = now - lastSweep;
    BOOL opening = now - opened < 5;
    // A pass that took long is not followed by another at once.
    CFTimeInterval gap = opening ? MAX(.08,MIN(.3,sweepCost * 6)) : MAX(.2,MIN(.8,sweepCost * 20));
    if (freshScreen && since >= MIN(gap,.12)) {
        if (!sweepPending) asked = now;
        sweepPending = YES;
        sweepBeforeFrame();
        return;
    }
    if (sweepPending) return;
    sweepPending = YES;
    asked = now;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(MAX(.02,gap - since) * NSEC_PER_SEC)),dispatch_get_main_queue(), ^{ sweepWhenCalm(); });
}

// ---- The screen a story is made on ----
// It has no wallpaper and is left alone by everything else here. Its tools, the choice of who sees
// it and "Chia sẻ" get glass; what lies on the picture itself is never touched, because that is
// what goes out.
static BOOL partOfStory(UIView *v) {
    static NSMutableDictionary<NSString *,NSNumber *> *known;
    if (!known) known = [NSMutableDictionary dictionary];
    NSString *name = NSStringFromClass(v.class);
    NSNumber *seen = known[name];
    if (seen) return seen.boolValue;
    BOOL part = NO;
    for (NSString *word in @[@"Sticker",@"Canvas",@"Doodle",@"CreativeElement",@"Player",@"Caption",@"Lyrics",@"StyleTextView",@"BaseTextView",@"Transform"])
        if ([name containsString:word]) part = YES;
    if ([name containsString:@"StickerTray"] || [name containsString:@"TrayButton"]) part = NO;
    known[name] = @(part);
    return part;
}
static BOOL tapped(UIView *v) {
    CGSize size = v.bounds.size;
    int level = 0;
    for (UIView *up = v; up && level < 9 && up.bounds.size.width <= size.width + 70 && up.bounds.size.height <= size.height + 70; up = up.superview, level++)
        if ([up isKindOfClass:UIControl.class] || up.gestureRecognizers.count) return YES;
    return NO;
}
// A long bar of tools is not tapped itself, the tools in it are.
static int tools(UIView *v, int depth) {
    int n = 0;
    for (UIView *sub in v.subviews) {
        if (sub.hidden || sub.alpha < .02) continue;
        if ([sub isKindOfClass:UIControl.class] || sub.gestureRecognizers.count) n++;
        else if (depth > 0) n += tools(sub,depth - 1);
    }
    return n;
}
// What was hidden under a piece of glass, so that it comes back when Facebook gives it another
// meaning: the chosen one of "Classic, Deco, Bubble" turns white with black words.
@interface FBPStoryPlate : NSObject
@property(nonatomic,weak) UIView *host;
@property(nonatomic,weak) UIImageView *picture;
@property(nonatomic,weak) CALayer *layer;
@end
@implementation FBPStoryPlate
@end
static NSMutableArray<FBPStoryPlate *> *storyPlates;
static BOOL storyGrey(UIColor *tone, UIView *v, BOOL *strong) {
    CGFloat c[4];
    if (!rgba(tone,v,c) || c[3] < .2) return NO;
    CGFloat hi = MAX(c[0],MAX(c[1],c[2])), lo = MIN(c[0],MIN(c[1],c[2]));
    *strong = hi - lo > .35 && c[3] > .8;
    return *strong || (hi < .46 && hi - lo < .14);
}
static CGColorRef layerTone(CALayer *layer) {
    return [layer isKindOfClass:CAShapeLayer.class] && ((CAShapeLayer *)layer).path ? ((CAShapeLayer *)layer).fillColor : layer.backgroundColor;
}
static void storyAgain(void) {
    for (NSInteger i = (NSInteger)storyPlates.count - 1; i >= 0; i--) {
        FBPStoryPlate *p = storyPlates[i];
        UIView *host = p.host;
        UIImageView *picture = p.picture;
        CALayer *layer = p.layer;
        BOOL strong = NO, same = NO;
        if (host && picture) same = picture.superview == host && storyGrey(plateTone(picture),picture,&strong);
        else if (host && layer) { CGColorRef raw = layerTone(layer); same = raw && storyGrey([UIColor colorWithCGColor:raw],host,&strong); }
        if (same && FBPHasPane(host)) continue;
        if (picture) { [plates removeObject:picture]; picture.alpha = 1; }
        if (layer) { [hushedLayers removeObject:layer]; layer.hidden = NO; }
        if (host) dropCard(host);
        [storyPlates removeObjectAtIndex:i];
    }
}
static void storyHunt(UIView *v, int depth, int *left, CGSize screen, BOOL row, int *given) {
    if (--*left < 0 || depth > 70 || v.hidden || v.alpha < .02 || objc_getAssociatedObject(v,&ownKey) || [v isKindOfClass:UILabel.class] ||
        [v isKindOfClass:UITextView.class] || [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:FBPWallpaper.class] || partOfStory(v)) return;
    CGSize size = v.bounds.size;
    if (openPages.count && [v.nextResponder isKindOfClass:UIViewController.class] && opened_(v.nextResponder)) return;     // a page of its own, seen to elsewhere
    if ([v isKindOfClass:UIControl.class] && [NSStringFromClass(v.class) hasPrefix:@"FDSTouchState"]) FBPPlateButton(v);
    if (FBPHasPane(v)) return;                                  // never glass inside glass
    if ([v isKindOfClass:UIScrollView.class] && size.height <= 100 && size.width > .4 * screen.width) row = YES;
    if (size.height >= 26 && size.height <= 66 && size.width >= 26 && size.width <= .72 * screen.width && !underGlass(v) &&
        (row || CGRectGetMidY([v convertRect:v.bounds toView:nil]) > .45 * screen.height) && (tapped(v) || tools(v,3) > 1)) {
        BOOL picture = [v isKindOfClass:UIImageView.class], round = fabs(size.width - size.height) < 3, strong = NO;
        UIColor *tone = anyTone(v);
        CGFloat caps = picture ? ((UIImageView *)v).image.capInsets.left : 0, radius = picture ? caps : outerRadius(v);
        if (round && (picture || radius < 6)) radius = size.height / 2;
        if (radius >= 6 && storyGrey(tone,v,&strong) && (!picture || partsAbove(v) || caps >= 3) && !coversWords(v)) {
            UIView *host = picture ? v.superview : v;
            FBPStoryPlate *kept = [FBPStoryPlate new];
            kept.host = host;
            if (picture) { hush(v); kept.picture = (UIImageView *)v; }
            else for (CALayer *layer in v.layer.sublayers) {
                if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < .8 * size.width || !layerTone(layer)) continue;
                if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
                [hushedLayers addObject:layer];
                layer.hidden = YES;
                kept.layer = layer;
            }
            if (!storyPlates) storyPlates = [NSMutableArray array];
            if (kept.picture || kept.layer) [storyPlates addObject:kept];
            paint(host,UIColor.clearColor);
            ((FBPFill *)objc_getAssociatedObject(host,&fillKey)).veil = strong ? [tone colorWithAlphaComponent:kAccentVeil] : [UIColor colorWithWhite:0 alpha:.24];
            giveCard(host,picture ? v.frame : v.bounds,MIN(radius,size.height / 2));
            (*given)++;
            static int told;
            if (told++ < 30) FBPTraceLine(@"đăng tin: kính cho %@ %.0fx%.0f trong %@",NSStringFromClass(v.class),size.width,size.height,NSStringFromClass(v.superview.class));
            return;
        }
    }
    for (UIView *sub in v.subviews.copy) storyHunt(sub,depth + 1,left,screen,row,given);
}
// "Classic", chosen: Facebook turns it white with black words. White glass cannot be, so it is
// the accent colour that tells it apart, and its word is dyed white.
static char chosenKey;
static BOOL chosenChip(UIView *control) {
    CGSize size = control.bounds.size;
    if (size.height < 28 || size.height > 56 || size.width < 44 || size.width > 200) return NO;
    NSMutableArray<UIView *> *look = [NSMutableArray arrayWithArray:control.subviews];
    for (int i = 0; i < 24 && look.count; i++) {
        UIView *v = look.firstObject;
        [look removeObjectAtIndex:0];
        if (v.hidden || objc_getAssociatedObject(v,&ownKey) || [v isKindOfClass:UIImageView.class] || v.bounds.size.width < size.width - 9 || v.bounds.size.height < .8 * size.height) continue;
        if (objc_getAssociatedObject(v,&chosenKey)) {
            FBPFill *entry = objc_getAssociatedObject(v,&fillKey);
            if (entry.after && pureWhite(entry.before,v) && FBPHasPane(v)) return YES;
            objc_setAssociatedObject(v,&chosenKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);     // another one is chosen now
            entry.veil = nil;
            removePill(v);
            return NO;
        }
        if (!pureWhite(fillOf(v),v)) { [look addObjectsFromArray:v.subviews]; continue; }
        NSMutableArray<UIView *> *inside = [NSMutableArray arrayWithArray:v.subviews];
        UIImageView *word = nil;
        for (int k = 0; k < 16 && inside.count && !word; k++) {
            UIView *one = inside.firstObject;
            [inside removeObjectAtIndex:0];
            if ([one isKindOfClass:UIImageView.class] && ((UIImageView *)one).image) word = (UIImageView *)one;
            else [inside addObjectsFromArray:one.subviews];
        }
        if (!word) return NO;                                   // black words that cannot be dyed stay on white
        UIColor *accent = FBPInkAccent() ?: UIColor.systemBlueColor;
        CGFloat radius = MAX(outerRadius(v),8);
        if (word.image.renderingMode != UIImageRenderingModeAlwaysTemplate) word.image = [word.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        word.tintColor = UIColor.whiteColor;
        paint(v,UIColor.clearColor);
        ((FBPFill *)objc_getAssociatedObject(v,&fillKey)).veil = [accent colorWithAlphaComponent:.62];
        giveCard(v,v.bounds,MIN(radius,size.height / 2));
        objc_setAssociatedObject(v,&chosenKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return YES;
    }
    return NO;
}
static void chosenIn(UIView *v, int depth) {
    if (v.hidden || depth > 24) return;
    if ([v isKindOfClass:UIControl.class] && chosenChip(v)) return;
    for (UIView *sub in v.subviews.copy) chosenIn(sub,depth + 1);
}
// The strip with "Aa", the colours and the alignment. What it is painted with is not known by
// name, so everything as large as the strip goes, whatever it is, and glass takes its place.
static UIView *toolStrip(UIView *v, CGFloat screen, int depth) {
    if (v.hidden || v.alpha < .02 || depth > 20 || [v isKindOfClass:UIScrollView.class] || objc_getAssociatedObject(v,&ownKey)) return nil;
    CGSize size = v.bounds.size;
    if (size.height >= 36 && size.height <= 64 && size.width >= 110 && size.width <= .85 * screen && tools(v,8) >= 3) return v;
    for (UIView *sub in v.subviews) { UIView *found = toolStrip(sub,screen,depth + 1); if (found) return found; }
    return nil;
}
static void stripSkins(UIView *v, UIView *strip, int depth, CGFloat *radius, int *found) {
    CGSize size = v.bounds.size, whole = strip.bounds.size;
    if (v.hidden || objc_getAssociatedObject(v,&ownKey) || size.width < whole.width - 18 || size.height < whole.height - 14) return;
    CGFloat c[4];
    *radius = MAX(*radius,outerRadius(v));
    if ([v isKindOfClass:UIImageView.class] || [v isKindOfClass:UIVisualEffectView.class]) { if ([v isKindOfClass:UIImageView.class]) *radius = MAX(*radius,((UIImageView *)v).image.capInsets.left); hush(v); (*found)++; return; }
    if (rgba(fillOf(v),v,c) && c[3] > .02) { paint(v,UIColor.clearColor); (*found)++; }
    for (CALayer *layer in v.layer.sublayers) {
        if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < whole.width - 18 || layer.bounds.size.height < whole.height - 14) continue;
        if (!layerTone(layer) && !layer.contents && ![layer isKindOfClass:CAGradientLayer.class]) continue;
        if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
        [hushedLayers addObject:layer];
        layer.hidden = YES;
        *radius = MAX(*radius,layer.cornerRadius);
        (*found)++;
    }
    if (depth < 8) for (UIView *sub in v.subviews.copy) stripSkins(sub,strip,depth + 1,radius,found);
}
static void textTray(UIViewController *vc) {
    Ivar ivar = class_getInstanceVariable(vc.class,"_textBottomTrayView");
    UIView *tray = ivar ? object_getIvar(vc,ivar) : nil;
    if (![tray isKindOfClass:UIView.class] || !tray.window) return;
    chosenIn(tray,0);
    UIView *strip = toolStrip(tray,tray.window.bounds.size.width,0);
    static int told;
    if (!strip) {
        if (told < 2) { told++; NSMutableString *parts = [NSMutableString string]; missedParts(tray,1,parts); FBPTraceLine(@"đăng tin: không thấy thanh chữ%@",parts); }
        return;
    }
    CGFloat radius = 0;
    int found = 0;
    BOOL fresh = !FBPHasPane(strip);
    NSMutableString *parts = [NSMutableString string];
    if (fresh && told < 4) missedParts(strip,1,parts);
    stripSkins(strip,strip,0,&radius,&found);
    if (!fresh && !found) return;
    if (!objc_getAssociatedObject(strip,&fillKey)) paint(strip,UIColor.clearColor);
    ((FBPFill *)objc_getAssociatedObject(strip,&fillKey)).veil = [UIColor colorWithWhite:0 alpha:.16];
    giveCard(strip,strip.bounds,MIN(radius >= 6 ? radius : 12,strip.bounds.size.height / 2));
    if (parts.length) { told++; FBPTraceLine(@"đăng tin: kính cho thanh chữ %@ %.0fx%.0f, bỏ %d lớp%@",NSStringFromClass(strip.class),strip.bounds.size.width,strip.bounds.size.height,found,parts); }
}
static NSHashTable<UIViewController *> *storyScreens;
static void storyLook(void) {
    static BOOL waiting;
    BOOL any = NO;
    if (sweptFills && realGlass()) for (UIViewController *vc in storyScreens.allObjects) {
        UIView *root = vc.viewIfLoaded;
        if (!root.window) continue;
        any = YES;
        [UIView performWithoutAnimation:^{ textTray(vc); }];
        BOOL inside = NO;                       // of one that is gone through already
        for (UIViewController *up = vc.parentViewController; up; up = up.parentViewController) if ([storyScreens containsObject:up]) inside = YES;
        if (inside) continue;
        __block int left = 2600, given = 0;
        storyPass = YES;
        [UIView performWithoutAnimation:^{ storyAgain(); storyHunt(root,0,&left,root.window.bounds.size,NO,&given); }];
        storyPass = NO;
    }
    if (!any || waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ waiting = NO; storyLook(); });
}
static void tellScreen(UIViewController *vc);
void FBPScreenChanged(UIViewController *vc) {
    freshScreen = YES; scheduleSweep(); tellScreen(vc);
    if (![NSStringFromClass(vc.class) containsString:@"Inspiration"]) return;
    if (!storyScreens) storyScreens = NSHashTable.weakObjectsHashTable;
    static int seen;
    if (![storyScreens containsObject:vc] && seen++ < 8) FBPTraceLine(@"đăng tin: màn %@",NSStringFromClass(vc.class));
    [storyScreens addObject:vc];
    storyLook();
}
void FBPComposerOpening(UIViewController *vc) {
    if (!wallpaper) return;
    // Only what covers the screen slides in; the small ones come and go inside it.
    UIView *root = vc.viewIfLoaded;
    BOOL large = root.bounds.size.height > .6 * UIScreen.mainScreen.bounds.size.height;
    if (large) lastSlide = CACurrentMediaTime();
    if (large && (kindOf(vc) & FBPKindComposer)) FBPTellComposer(root);
    if ((kindOf(vc) & FBPKindComposer) || (large && CACurrentMediaTime() - opened < 5)) { freshScreen = YES; scheduleSweep(); }
}

void FBPComposerLaidOut(UIView *composer) {
    if (!wallpaper || !composer.window || FBPViewerActive()) return;
    CGFloat width = composer.window.bounds.size.width;
    NSMutableString *state = [NSMutableString string];
    for (UIView *part in composer.subviews.copy) {
        if ((kindOf(part) & FBPKindTray) && realGlass()) [UIView performWithoutAnimation:^{ glassTray(part,width); }];
        [state appendFormat:@"%d%.0f ",part.hidden,part.bounds.size.height];
    }
    static char stateKey;
    if ([objc_getAssociatedObject(composer,&stateKey) isEqual:state]) return;
    objc_setAssociatedObject(composer,&stateKey,state,OBJC_ASSOCIATION_COPY_NONATOMIC);
    scheduleSweep();
}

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
        // A tray named after photos or media, at the foot of the composer, is part of it.
        if (leftOut(r) && !([r isKindOfClass:UIViewController.class] && ((UIViewController *)r).viewIfLoaded.window &&
            ((UIViewController *)r).view.bounds.size.height < .5 * list.window.bounds.size.height)) return NO;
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
    if (depth < 36) for (UIView *sub in v.subviews) if (holdsPane(sub,depth+1)) return YES;
    return NO;
}
// "Xem thêm", "Đăng xuất": one wide control, in from both edges, with a word in its
// middle and no sign before it. Facebook buries its plate deep and paints it in ways
// that change, so when nothing in the row was recognised the control itself is used.
static BOOL shortWord(UIView *v, int depth) {
    if (depth > 26 || v.hidden || v.alpha < .05) return NO;
    if ([v isKindOfClass:UILabel.class]) return ((UILabel *)v).text.length > 0;
    if (v.bounds.size.height >= 10 && v.bounds.size.height <= 40 && [NSStringFromClass(v.class) containsString:@"Text"]) return YES;
    for (UIView *sub in v.subviews) if (shortWord(sub,depth+1)) return YES;
    return NO;
}
static UIView *wideControl(UIView *v, CGFloat width, int depth) {
    if (depth > 34 || v.hidden) return nil;
    for (UIView *sub in v.subviews) {
        if (sub.hidden || objc_getAssociatedObject(sub,&ownKey)) continue;
        CGSize size = sub.bounds.size;
        if ([sub isKindOfClass:UIControl.class] && ![sub isKindOfClass:UISwitch.class] && size.width < width - 6 &&
            size.width >= .8 * width && size.height >= 28 && size.height <= 64) return sub;
        UIView *in = wideControl(sub,width,depth+1);
        if (in) return in;
    }
    return nil;
}
// Its plate can be lower than the button is: left alone it lay in the glass as a grey slab.
static void clearSlab(UIView *v, CGSize whole, int depth) {
    if (depth > 40) return;
    for (UIView *sub in v.subviews) {
        CGSize size = sub.bounds.size;
        if (objc_getAssociatedObject(sub,&ownKey) || [sub isKindOfClass:UILabel.class] || size.width < .85 * whole.width || size.height < .5 * whole.height) continue;
        if ((kindOf(sub) & FBPKindMetal) || platePicture(sub)) { hush(sub); continue; }
        UIColor *color = fillOf(sub);
        CGFloat c[4];
        if (rgba(color,sub,c) && c[3] > .02 && (pagePaint(color,sub) || greyFill(color,sub))) paint(sub,UIColor.clearColor);
        for (CALayer *layer in sub.layer.sublayers) {
            if ([layer.delegate isKindOfClass:UIView.class] || layer.hidden || layer.bounds.size.width < .85 * whole.width || layer.bounds.size.height < .5 * whole.height || !layer.backgroundColor) continue;
            UIColor *fill = [UIColor colorWithCGColor:layer.backgroundColor];
            if (!pagePaint(fill,sub) && !greyFill(fill,sub)) continue;
            if (!hushedLayers) hushedLayers = NSHashTable.weakObjectsHashTable;
            [hushedLayers addObject:layer];
            layer.hidden = YES;
        }
        clearSlab(sub,whole,depth + 1);
    }
}
static void wideButton(UIView *cell, CGFloat width) {
    if (!realGlass() || cell.bounds.size.height > 120) return;
    // Its own pane is asked about first: it has to keep up with the control's size.
    UIView *control = wideControl(cell,width,0);
    if (!control || (!FBPHasPane(control) && holdsPane(cell,0))) return;
    if ([control isKindOfClass:UIButton.class] && FBPButtonStyled((UIButton *)control)) return;
    UIView *pane = objc_getAssociatedObject(control,&pillKey);
    if (pane && pane.tag != kCard) return;
    if (!pane && !shortWord(control,0)) return;
    CGFloat radius = drawnPlate(control,control.bounds.size,0);
    if (radius < 0) return;   // a coloured button keeps its colour
    objc_setAssociatedObject(control,&underKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    giveCard(control,control.bounds,radius >= 4 ? MIN(radius,16) : 12);
    clearSlab(control,control.bounds.size,0);
}
static void bareRow(UIView *cell, CGFloat width) {
    CGSize size = cell.bounds.size;
    if (!realGlass() || !isCell(cell) || size.height < 36 || size.height > 96 || size.width < .95 * width || holdsPane(cell,0) ||
        innerRow(cell,width,size.height,0) ||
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
    for (FBPTile *tile in tiles) if (tile.row == cell && ![tile.host isDescendantOfView:cell]) [tile leaveRow];
    FBPCellMark *mark = objc_getAssociatedObject(cell,&markKey);
    if (!mark) {
        mark = [FBPCellMark new];
        objc_setAssociatedObject(cell,&markKey,mark,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    mark.looks = mark.generation == generation && CGRectEqualToRect(mark.frame,cell.frame) ? mark.looks + 1 : 0;
    mark.generation = generation;
    mark.at = CACurrentMediaTime();
    mark.frame = cell.frame;
    BOOL covered = NO, composer = NO, profile = NO;
    UIView *owner = nil;
    for (UIView *up = cell.superview; up && ![up isKindOfClass:UIWindow.class]; up = up.superview) {
        UIView *pane = objc_getAssociatedObject(up,&pillKey);
        // A sheet of glass as large as the page is nobody's card: it kept every plate in it bare.
        if (pane && pane.tag == kCard && up.bounds.size.height <= 480) { covered = YES; if (!owner) owner = up; }
        UIResponder *owner = up.nextResponder;
        if ((owner != up.superview && (kindOf(owner) & FBPKindComposer)) || (kindOf(up) & FBPKindComposer)) composer = YES;
        if (owner != up.superview && (kindOf(owner) & FBPKindProfile)) profile = YES;
    }
    sweepView(cell,width,(FBPPlace){ .walled = YES, .menu = menu, .inGlass = covered, .composer = composer, .profile = profile, .owner = owner },8);
    if (menu && !covered) { wideButton(cell,width); bareRow(cell,width); }
}

// Which screen a list is on does not change between two frames: has a wallpaper, is the menu.
static NSArray<NSNumber *> *placeOf(UIScrollView *list) {
    static char placeKey;
    CFTimeInterval now = CACurrentMediaTime();
    NSArray<NSNumber *> *place = objc_getAssociatedObject(list,&placeKey);
    // A wallpaper hung since then counts at once: the rows that came in the next half second stayed solid.
    if (!place || place[2].unsignedIntegerValue != generation || place[4].unsignedIntegerValue != wallSerial || now - place[3].doubleValue > .5) {
        place = @[@(walledList(list)),@(inMenu(list)),@(generation),@(now),@(wallSerial)];
        objc_setAssociatedObject(list,&placeKey,place,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return place;
}

// Whatever path gave it, one sheet of glass never lies in another: the menu is measured
// on the screen, not in the view tree, and the outer of two is taken away.
static void collectGlass(UIView *v, CGFloat width, int depth, NSMutableArray<UIView *> *out) {
    if (depth > 40 || v.hidden || v.alpha < .02) return;
    if ([v isKindOfClass:UIVisualEffectView.class]) {
        CGSize size = v.bounds.size;
        if (((UIVisualEffectView *)v).effect && size.width >= .6 * width && size.height >= 26 && size.height <= 110) [out addObject:v];
        return;
    }
    for (UIView *sub in v.subviews) collectGlass(sub,width,depth+1,out);
}
static UIView *cellOf(UIView *v, UIView *list) {
    while (v.superview && v.superview != list && !isCell(v)) v = v.superview;
    return v;
}
static void singleGlass(UIScrollView *list) {
    CGFloat width = list.bounds.size.width;
    NSMutableArray<UIView *> *all = [NSMutableArray array];
    collectGlass(list,width,0,all);
    if (all.count < 2) return;
    CGRect rects[128];
    NSUInteger count = MIN(all.count,(NSUInteger)128);
    for (NSUInteger i = 0; i < count; i++) rects[i] = [all[i] convertRect:all[i].bounds toView:list];
    for (NSUInteger i = 0; i < count; i++) {
        UIView *outer = all[i], *host = outer.superview;
        if (outer.tag != kCard || objc_getAssociatedObject(host,&pillKey) != outer) continue;
        for (NSUInteger k = 0; k < count; k++) {
            if (k == i || rects[k].size.width >= rects[i].size.width - 2 || rects[k].size.height < .45 * rects[i].size.height ||
                !CGRectContainsRect(CGRectInset(rects[i],-3,-6),rects[k])) continue;
            // Only if the inner one is there to stay: it belongs to a view of its own.
            UIView *inner = all[k].superview;
            if (inner == host || ![inner isDescendantOfView:cellOf(host,list)]) continue;
            objc_setAssociatedObject(host,&bareKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            dropCard(host);
            if (pagePaint(fillOf(host),host)) paint(host,UIColor.clearColor);
            break;
        }
    }
}

static void describe(UIView *v, int depth, NSMutableString *out) {
    if (out.length > 1400 || depth > 40 || v.hidden) return;
    CGFloat c[4] = {0};
    rgba(fillOf(v),v,c);
    [out appendFormat:@"%d:%@ %.0fx%.0f r%.0f a%.2f%@ | ",depth,NSStringFromClass(v.class),v.bounds.size.width,v.bounds.size.height,viewRadius(v),c[3],v.layer.contents ? @" pic" : @""];
    for (UIView *sub in v.subviews) describe(sub,depth+1,out);
}

// For the log: the plates of the composer that are still opaque grey, class and size only.
static void tellGrey(UIView *v, int depth, int *left) {
    if (depth > 60 || *left <= 0 || v.hidden || v.alpha < .05 || objc_getAssociatedObject(v,&ownKey)) return;
    CGSize size = v.bounds.size;
    CGFloat c[4];
    UIColor *color = fillOf(v);
    BOOL grey = size.width >= 30 && size.height >= 20 && rgba(color,v,c) && c[3] > .5 && (pagePaint(color,v) || greyFill(color,v));
    BOOL fade = size.width >= 12 && size.height >= 20 && size.height <= 90 && [v.layer isKindOfClass:CAGradientLayer.class];
    BOOL chip = (kindOf(v) & FBPKindMetal) != 0;
    if (grey || fade || chip) {
        --*left;
        FBPTraceLine(@"glass: still %@ %@ %.0fx%.0f r%.0f in %@ %@",chip ? @"chip-painted" : grey ? @"grey" : @"fading",NSStringFromClass(v.class),size.width,size.height,viewRadius(v),
               NSStringFromClass(v.superview.class),NSStringFromClass(v.superview.superview.class));
    }
    for (UIView *sub in v.subviews) tellGrey(sub,depth+1,left);
}
void FBPTellComposer(UIView *composer) {
    static int told;
    if (!wallpaper || told >= 4) return;
    told++;
    __weak UIView *weak = composer;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.5 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        int left = 10;
        if (weak.window) tellGrey(weak,0,&left);
    });
}

// The same for a profile, a few times after start.
static void tellScreen(UIViewController *vc) {
    static int told;
    UIView *root = vc.viewIfLoaded;
    if (!wallpaper || told >= 4 || !root.window || root.bounds.size.height < .6 * root.window.bounds.size.height || !profileScreen(root)) return;
    told++;
    __weak UIView *weak = root;
    for (NSNumber *wait in @[ @2.5, @8 ])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait.doubleValue * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            int left = 12;
            if (weak.window) tellGrey(weak,0,&left);
        });
}

// What mounts after the last layout is met by one more look, once things are quiet.
static void sweepNewCells(UIScrollView *list);
static void lookAgain(UIScrollView *list) {
    static char pendingKey;
    if (objc_getAssociatedObject(list,&pendingKey)) return;
    objc_setAssociatedObject(list,&pendingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIScrollView *weak = list;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIScrollView *now = weak;
        if (!now) return;
        objc_setAssociatedObject(now,&pendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (now.window && !now.isDragging && !now.isDecelerating && !FBPViewerActive())
            [UIView performWithoutAnimation:^{ sweepNewCells(now); openBands(); }];
    });
}

static void clearInside(UIView *v, CGFloat width, int depth);
static void quickClear(UIView *cell, CGFloat width) {
    if (isCell(cell) && viewRadius(cell) < 3 && cell.bounds.size.width >= .8 * width && pagePaint(cell.backgroundColor,cell))
        paint(cell,readable && !insideSheet(cell) ? [cell.backgroundColor colorWithAlphaComponent:.6] : UIColor.clearColor);
    clearInside(cell,width,0);
}
// Facebook puts the contents of many rows in while the row itself is laid out, after its list was
// and after the row had been dressed empty. They stayed solid until the next look, a third of a
// second later: grey first, glass after.
static char lateAtKey;                                                 // when something was last put into a row
static UIView *rowOf(UIView *v, int most) {
    for (int up = 0; v && up < most; v = v.superview, up++) if (isCell(v)) return v;
    return nil;
}
void FBPMounted(UIView *root) {
    if (!wallpaper || !sweptFills || !root.window || root.bounds.size.width < .3 * root.window.bounds.size.width) return;
    UIView *cell = rowOf(root,6);
    if (cell && objc_getAssociatedObject(cell,&markKey)) markLate(root);
}
void FBPHostLaidOut(UIView *host) {
    if (!wallpaper || !sweptFills || !host.window || FBPViewerActive()) return;
    CGSize size = host.bounds.size, screen = host.window.bounds.size;
    if (size.width < .3 * screen.width || size.height < 28) return;
    static char seenHostKey;
    int seen = [objc_getAssociatedObject(host,&seenHostKey) intValue];
    UIView *cell = rowOf(host,8);
    if (!cell) {
        // A page or a sheet of its own. A few times each: some are laid out again and again.
        if (seen >= 4 || size.width < .9 * screen.width || size.height < .25 * screen.height) return;
        objc_setAssociatedObject(host,&seenHostKey,@(seen + 1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        freshScreen = YES;
        scheduleSweep();
        return;
    }
    FBPCellMark *mark = objc_getAssociatedObject(cell,&markKey);
    if (!mark) return;                                                  // not dressed yet: its list will do that
    NSNumber *late = objc_getAssociatedObject(cell,&lateAtKey);
    if (!late || late.doubleValue < mark.at) {
        if (host == cell || seen >= 3) return;                          // nothing came in since it was dressed
        objc_setAssociatedObject(host,&seenHostKey,@(seen + 1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *list = cell.superview;
    while (list && ![list isKindOfClass:UIScrollView.class]) list = list.superview;
    if (!list || FBPIsSettingsTable(list) || !placeOf((UIScrollView *)list)[0].boolValue) return;
    static CFTimeInterval frame, spent;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - frame > .012) { frame = now; spent = 0; }
    double cost = FBPCostBegin();
    BOOL moving = ((UIScrollView *)list).isDragging || ((UIScrollView *)list).isDecelerating;
    [UIView performWithoutAnimation:^{
        if (spent < (moving ? .003 : .012)) sweepCell(cell,list.bounds.size.width,placeOf((UIScrollView *)list)[1].boolValue);
        else { quickClear(cell,list.bounds.size.width); markLate(host); }
    }];
    spent += CACurrentMediaTime() - now;
    FBPCostEnd(cost);
}
// A cell entering the screen is restyled at once, or it flashes its grey first.
static void sweepNewCells(UIScrollView *list) {
    if (!wallpaper || !list.window || ![list respondsToSelector:@selector(visibleCells)]) return;
    if (FBPIsSettingsTable(list)) return;
    CFTimeInterval now = CACurrentMediaTime();
    NSArray<NSNumber *> *place = placeOf(list);
    if (!place[0].boolValue) return;
    BOOL menu = place[1].boolValue;
    // Rows already styled get a few more looks, for what mounts late: one at a time
    // while the finger scrolls, and seldom once they have settled.
    static CFTimeInterval lastAgain;
    int again = 2;
    if (list.isDragging || list.isDecelerating) {
        again = now - lastAgain > .1 ? 1 : 0;   // not in every frame of the movement
        if (again) lastAgain = now;
    }
    BOOL calm = !list.isDragging && !list.isDecelerating, swept = NO, young = NO;
    if (calm) again = 40;   // nothing is moving: finish the job in one go
    CFTimeInterval began = now;
    NSArray *cells = [(UITableView *)list visibleCells];
    // In the menu, section headers and the mod's own row are not cells.
    if (menu) cells = list.subviews;
    for (UIView *cell in cells) {
        if ([cell isKindOfClass:FBPWallpaper.class] || objc_getAssociatedObject(cell,&ownKey)) continue;
        FBPCellMark *mark = objc_getAssociatedObject(cell,&markKey);
        if (mark && mark.generation == generation && CGRectEqualToRect(mark.frame,cell.frame)) {
            if (mark.looks < 3) young = YES;
            if (again == 0 || now - mark.at < (mark.looks < 3 ? .3 : 2.5)) continue;
            again--;
        }
        else {
            young = YES;
            // Several rows arriving at once are not all dressed within one frame.
            // The rest lose their grey now and get their glass in the next one.
            if (!calm && swept && CACurrentMediaTime() - began > .004) { quickClear(cell,list.bounds.size.width); continue; }
        }
        sweepCell(cell,list.bounds.size.width,menu);
        swept = YES;
    }
    if (menu && swept) {
        singleGlass(list);
        static int told;
        for (UIView *cell in cells) {
            CGSize size = cell.bounds.size;
            FBPCellMark *mark = objc_getAssociatedObject(cell,&markKey);
            if (told >= 6 || mark.looks != 3 || size.height < 36 || size.height > 96 || size.width < .8 * list.bounds.size.width || holdsPane(cell,0)) continue;
            told++;
            NSMutableString *line = [NSMutableString string];
            describe(cell,0,line);
            FBPTraceLine(@"menu: row without glass %@",line);
        }
    }
    if (young) lookAgain(list);
}

// A view painted after its cell was already styled: restyle that one cell.
static NSHashTable<UIView *> *lateCells;
static BOOL markLate(UIView *view) {
    if (!NSThread.isMainThread) return YES;
    UIView *up = view;
    for (int i = 0; up && i < 14; i++, up = up.superview) {
        if (!isCell(up)) continue;
        if (!objc_getAssociatedObject(up,&markKey)) return YES;
        objc_setAssociatedObject(up,&lateAtKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!lateCells) lateCells = NSHashTable.weakObjectsHashTable;
        BOOL idle = !lateCells.allObjects.count;
        [lateCells addObject:up];
        if (idle) dispatch_async(dispatch_get_main_queue(),^{
            NSArray<UIView *> *cells = lateCells.allObjects;
            [lateCells removeAllObjects];
            if (!wallpaper || FBPViewerActive()) return;
            for (UIView *cell in cells) {
                FBPCellMark *mark = objc_getAssociatedObject(cell,&markKey);
                if (mark && mark.at > [objc_getAssociatedObject(cell,&lateAtKey) doubleValue]) continue;   // dressed since then
                UIView *list = cell.superview;
                while (list && ![list isKindOfClass:UIScrollView.class]) list = list.superview;
                if (list.window && !FBPIsSettingsTable(list) && walledList(list))
                    sweepCell(cell,list.bounds.size.width,inMenu(list));
            }
        });
        return YES;
    }
    return NO;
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
        // Only a header that lies over this list: the one of the feed is pushed aside
        // while the menu is open, and says nothing about the menu.
        CGFloat shared = MIN(CGRectGetMaxX(over),CGRectGetMaxX(seen)) - MAX(CGRectGetMinX(over),CGRectGetMinX(seen));
        if (CGRectGetMaxY(over) >= top - 2 && CGRectGetMinY(over) < top && shared >= .7 * seen.size.width) want = NO;
    }
    if (!want) { band.hidden = YES; return; }
    if (!band) {
        band = newPane();
        band.layer.zPosition = 20;
        objc_setAssociatedObject(host,&bandKey,band,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([band isKindOfClass:UIVisualEffectView.class]) {
            // Clear glass bent the row's words into the clock. The regular one blurs them.
            Class glassClass = NSClassFromString(@"UIGlassEffect");
            if ([glassClass respondsToSelector:@selector(effectWithStyle:)]) {
                id regular = ((id (*)(id,SEL,NSInteger))objc_msgSend)(glassClass,@selector(effectWithStyle:),0);
                if ([regular isKindOfClass:UIVisualEffect.class]) ((UIVisualEffectView *)band).effect = regular;
            }
            ((UIVisualEffectView *)band).contentView.backgroundColor =
                [UIColor.systemBackgroundColor colorWithAlphaComponent:.34];
        }
        [screenWalls addObject:band];
    }
    if (band.superview != host) [host addSubview:band];
    // Its edges bend what is behind them, so three of them lie off the screen.
    CGRect frame = [host convertRect:CGRectMake(seen.origin.x-10,-14,seen.size.width+10,top+14) fromView:w];
    if (!CGRectEqualToRect(band.frame,frame)) band.frame = frame;
    band.hidden = NO;
}

static void restoreSweep(void) {
    [tiles removeAllObjects]; [openPages removeAllObjects];
    for (UIView *v in rings.keyEnumerator.allObjects) { NSArray *was = [rings objectForKey:v]; v.layer.borderWidth = [was[0] doubleValue]; v.layer.borderColor = was[1] == NSNull.null ? nil : ((UIColor *)was[1]).CGColor; }
    [rings removeAllObjects];
    for (UIView *v in pills.allObjects) removePill(v);
    [pills removeAllObjects];
    for (FBPFill *entry in sweptFills.reverseObjectEnumerator) {
        if (entry.view) objc_setAssociatedObject(entry.view,&fillKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [entry restore];
    }
    [sweptFills removeAllObjects];
    for (UIView *v in hushed.allObjects) v.alpha = 1;
    for (UIView *v in plates.allObjects) v.alpha = 1;
    for (UIView *v in rules.allObjects) v.alpha = 1;
    [rules removeAllObjects];
    for (CALayer *layer in hushedLayers.allObjects) layer.hidden = NO;
    [hushed removeAllObjects]; [plates removeAllObjects]; [hushedLayers removeAllObjects];
    for (UIView *v in rims.allObjects) {
        UIColor *edge = objc_getAssociatedObject(v,&borderKey);
        if (edge) v.layer.borderColor = edge.CGColor;
        objc_setAssociatedObject(v,&borderKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [rims removeAllObjects];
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
        if (viewRadius(child) < 3 && child.bounds.size.width >= .8 * width &&
            child.bounds.size.height >= 2 && pagePaint(child.backgroundColor,child)) paint(child,UIColor.clearColor);
        clearCellConfiguration(child);
        clearInside(child,width,depth+1);
    }
}

// Sheets, popovers, dialogs and toasts: swap the panel's own fill for glass.
// Only a fill that is already visible is replaced, so an empty full-screen
// container never turns into a sheet of glass.
static char sheetKey;                                                  // a sheet that FBPSheetLayout looks after
static BOOL glassPanel(UIView *v, int depth) {
    if (depth == 0) for (UIView *up = v; up; up = up.superview) if (objc_getAssociatedObject(up,&sheetKey)) return NO;
    if (depth > 4 || v.hidden || FBPIsSettingsTable(v) || objc_getAssociatedObject(v,&ownKey) ||
        !v.window || buttonView(v) || [v isKindOfClass:UIScrollView.class] ||
        [v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class] ||
        [v isKindOfClass:UILabel.class] || pictureView(v)) return NO;
    CGSize screen = v.window.bounds.size, size = v.bounds.size;
    BOOL made = objc_getAssociatedObject(v,&pillKey) != nil;
    if (size.width >= .4 * screen.width && size.height >= 36 && size.height <= .96 * screen.height &&
        (made || pagePaint(v.backgroundColor,v))) {
        if (pagePaint(v.backgroundColor,v)) paint(v,UIColor.clearColor);
        givePill(v,viewRadius(v) > 0 ? viewRadius(v) : 24,2);
        clearInside(v,v.bounds.size.width,0);
        return YES;
    }
    for (UIView *child in v.subviews.copy) if (glassPanel(child,depth+1)) return YES;
    return NO;
}

// The sheet behind "...": two boxes of choices on a plate. The plate came out clear, with the page
// and its words running through it, and the boxes stayed solid. One pane that blurs lies under all of
// it now, and the boxes are only a little lighter than it.
static void sheetParts(UIView *v, UIView *plate, UIView *pane, BOOL inBox, int depth) {
    CGFloat width = plate.bounds.size.width;
    for (UIView *sub in v.subviews.copy) {
        if (sub == pane || sub.hidden || pictureView(sub) || [sub isKindOfClass:UILabel.class]) continue;
        if (objc_getAssociatedObject(sub,&ownKey)) { if (sub.bounds.size.width >= .9 * width) sub.hidden = YES; continue; }
        CGSize size = sub.bounds.size;
        CGFloat c[4];
        // One that draws for itself keeps its paint, but what lies in it is looked at: the sheet of a
        // story has its rows in a scroll view, and they were never reached.
        BOOL draws = (kindOf(sub) & FBPKindDraws) && ![sub isKindOfClass:UIScrollView.class];
        BOOL filled = !draws && rgba(fillOf(sub),sub,c) && c[3] > .02, box = inBox;
        if (filled && size.width >= .92 * width && size.height >= 20) paint(sub,UIColor.clearColor);
        else if (filled && size.width >= .6 * width && size.height >= 30 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) < .08) {
            BOOL dark = pane.overrideUserInterfaceStyle == UIUserInterfaceStyleDark;
            if (!inBox) {
                paint(sub,[UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? .09 : .06]);
                if (FBPLiquidLS() && sub.layer.cornerRadius >= 6 && sub.layer.borderWidth <= 0) {   // the thin bright edge
                    sub.layer.borderWidth = .8;
                    sub.layer.borderColor = [UIColor colorWithWhite:1 alpha:dark ? .22 : .6].CGColor;
                }
            }
            else paint(sub,UIColor.clearColor);          // the same thin white again on each row made stripes of them
            objc_setAssociatedObject(sub,&thinKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            box = YES;
        }
        if (depth < 24) sheetParts(sub,plate,pane,box,depth + 1);
    }
}
static BOOL darkSheet(UIView *v, int depth, BOOL *found) {               // told by its boxes, not by the phone: Facebook has a dark of its own
    CGFloat c[4];
    if (v.bounds.size.height >= 30 && v.bounds.size.width > 200 && rgba(fillOf(v),v,c) && c[3] > .9) { *found = YES; return MAX(c[0],MAX(c[1],c[2])) < .45; }
    if (depth < 24) for (UIView *sub in v.subviews) { BOOL dark = darkSheet(sub,depth + 1,found); if (*found) return dark; }
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}
void FBPSheetLayout(UIView *plate) {
    if (!plate.window || !sweptFills || !realGlass() || plate.bounds.size.height < 60) return;
    UIView *pane = objc_getAssociatedObject(plate,&sheetKey);
    if (!pane) {
        pane = readablePane();
        pane.tag = 0;
        pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        pane.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        objc_setAssociatedObject(plate,&sheetKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        removePill(plate);
        FBPScreensFloated(plate);
    }
    // Dark or light is settled by the first solid box seen: the rows may come after the plate.
    if (pane.tag != 7) {
        BOOL found = NO, dark = darkSheet(plate,0,&found);
        if (found) pane.tag = 7;
        pane.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        if ([pane isKindOfClass:UIVisualEffectView.class]) ((UIVisualEffectView *)pane).contentView.backgroundColor = dark ? [UIColor colorWithRed:.06 green:.065 blue:.085 alpha:FBPLiquidLS() ? .46 : .62] : [UIColor colorWithWhite:1 alpha:.55];
    }
    CGFloat radius = MAX(16,viewRadius(plate));
    [UIView performWithoutAnimation:^{
        if (pane.superview != plate || plate.subviews.firstObject != pane) [plate insertSubview:pane atIndex:0];
        if (!CGRectEqualToRect(pane.frame,plate.bounds)) pane.frame = plate.bounds;
        pane.layer.cornerRadius = radius;
        CGFloat c[4];
        if (rgba(fillOf(plate),plate,c) && c[3] > .02) paint(plate,UIColor.clearColor);
        sheetParts(plate,plate,pane,NO,0);
    }];
}

// A page of components comes in when its answer does, with a solid ground of its own: the results
// under a search, the list in a sheet. By then the last look around was over.
void FBPSurfaceArrived(UIView *page) {
    if (!page.window || !sweptFills) return;
    __weak UIView *weak = page;
    for (NSNumber *wait in @[@0,@.12,@.4,@1.0])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait.doubleValue * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *me = weak;
            if (!me.window) return;
            for (UIView *up = me.superview; up; up = up.superview) if (objc_getAssociatedObject(up,&sheetKey)) { FBPSheetLayout(up); return; }
            if (me.bounds.size.width >= .9 * me.window.bounds.size.width) { if (wait.doubleValue < .05) sweepNow(); else { freshScreen = YES; scheduleSweep(); } }   // seen with its glass at once, not when things are calm
        });
}

#pragma mark - On somebody's story

// "Tạo trạng thái", the row of faces, "Gửi tin nhắn" and the bubble of a status: thin grey pills
// over the picture. The picture itself is not touched.
static void storyGlass(UIView *v) {
    static char glassKey;
    UIView *pane = objc_getAssociatedObject(v,&glassKey);
    if (!pane) {
        pane = newPane();
        pane.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        if ([pane isKindOfClass:UIVisualEffectView.class]) ((UIVisualEffectView *)pane).contentView.backgroundColor = [UIColor colorWithWhite:0 alpha:.16];
        objc_setAssociatedObject(v,&glassKey,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (pane.superview != v) { [v insertSubview:pane atIndex:0]; [screenWalls addObject:pane]; }
    if (!CGRectEqualToRect(pane.frame,v.bounds)) pane.frame = v.bounds;
    pane.layer.cornerRadius = v.bounds.size.height / 2;
    if ([pane isKindOfClass:UIVisualEffectView.class]) FBPLSRim(pane);
}
static void storyParts(UIView *v, BOOL chrome, int depth, int *left) {
    if (depth > 36 || --*left < 0 || v.hidden || objc_getAssociatedObject(v,&ownKey)) return;
    static char doneKey;
    static Class words, press; static dispatch_once_t once;
    dispatch_once(&once,^{ words = NSClassFromString(@"FBRichTextComponentView"); press = NSClassFromString(@"FBSnacksPressStateAnnouncingButton"); });
    if (words && [v isKindOfClass:words]) { if (chrome) FBPEmojiFace(v); return; }
    if (chrome && v.bounds.size.height <= 60 && bubbleGlass(v)) return;        // the camera beside "Gửi tin nhắn"
    CGSize s = v.bounds.size;
    if (realGlass() && s.height >= 22 && s.height <= 50 && s.width >= 40 && s.width <= 360) {
        CGFloat c[4];
        BOOL thin = rgba(fillOf(v),v,c) && c[3] > .1 && c[3] <= .75 && MAX(c[0],MAX(c[1],c[2])) - MIN(c[0],MIN(c[1],c[2])) < .08 && outerRadius(v) >= s.height * .35, field = NO;
        if (chrome && !thin && press && [v isKindOfClass:press] && s.width >= 160 && s.height >= 34)
            for (UIView *sub in v.subviews)              // "Gửi tin nhắn…": its plate is a picture
                if ([sub isKindOfClass:UIImageView.class] && !sub.subviews.count && fabs(sub.bounds.size.width - s.width) < 3 && fabs(sub.bounds.size.height - s.height) < 3) { hush(sub); field = YES; break; }
        if (thin) { paint(v,UIColor.clearColor); objc_setAssociatedObject(v,&thinKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        if (thin || field) objc_setAssociatedObject(v,&doneKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (objc_getAssociatedObject(v,&doneKey)) storyGlass(v);
    }
    for (UIView *sub in v.subviews.copy) if (![sub isKindOfClass:UIImageView.class] && ![sub isKindOfClass:UILabel.class]) storyParts(sub,chrome,depth + 1,left);
}
void FBPStoryChrome(UIView *root) {
    static char waitKey;
    if (!root.window || !sweptFills || objc_getAssociatedObject(root,&waitKey)) return;
    objc_setAssociatedObject(root,&waitKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weak = root;
    for (NSNumber *wait in @[@0,@.15,@.5,@1.2])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait.doubleValue * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIView *me = weak;
            if (!me) return;
            if (wait.doubleValue > 1) objc_setAssociatedObject(me,&waitKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!me.window) return;
            double cost = FBPCostBegin();
            [UIView performWithoutAnimation:^{
                int left = 1500, rest = 700;
                storyParts(me,YES,0,&left);
                for (UIView *other in me.superview.subviews.copy) if (other != me) storyParts(other,NO,0,&rest);
            }];
            FBPCostEnd(cost);
        });
}

// A sheet that rises over a page ("Bạn đang cảm thấy thế nào?", "Vị trí", "Nhạc"). Its head, the
// strip with the handle above it and its rows each had a solid ground, and where those were taken
// away the page beneath was read through it. One as tall as a page gets the wallpaper, like a page;
// a low one stays a sheet of glass, which blurs now.
static UIView *containedIn(UIView *sheet) {
    static Class type; static dispatch_once_t once;
    dispatch_once(&once,^{ type = NSClassFromString(@"FBBottomSheetView"); if (![type instancesRespondToSelector:@selector(containedView)]) type = Nil; });
    if (!type || ![sheet isKindOfClass:type]) return nil;
    UIView *in = ((id (*)(id,SEL))objc_msgSend)(sheet,@selector(containedView));
    return [in isKindOfClass:UIView.class] && in.superview ? in : nil;
}
static BOOL sheetWalled(UIView *v) { UIView *in = containedIn(v); return in && holdsWall(in); }
static BOOL insideSheet(UIView *v) {
    for (UIView *up = v; up.superview; up = up.superview) if (containedIn(up.superview) == up) return holdsWall(up);
    return NO;
}
static BOOL hardInside(UIViewController *vc, int depth) {
    if (!vc) return NO;
    if (hardName(NSStringFromClass(vc.class))) return YES;
    if (depth < 4) for (UIViewController *child in vc.childViewControllers) if (hardInside(child,depth + 1)) return YES;
    return NO;
}
static UIView *handleStrip(UIView *sheet, UIView *in) {
    for (UIView *v in sheet.subviews) {
        CGRect f = v.frame;
        if (v == in || v.class != UIView.class || v.hidden || f.size.width < .9 * in.bounds.size.width || f.size.height < 4 || f.size.height > 40 ||
            fabs(CGRectGetMaxY(f) - CGRectGetMinY(in.frame)) > 2) continue;
        if (holdsWall(v) || objc_getAssociatedObject(v,&bandKey) || pagePaint(v.backgroundColor,v)) return v;
    }
    return nil;
}
static void hangIn(UIView *v, CGRect frame) {
    FBPWallpaper *wall = nil;
    for (UIView *sub in v.subviews) if ([sub isKindOfClass:FBPWallpaper.class]) { wall = (FBPWallpaper *)sub; break; }
    if (!wall) {
        wall = [[FBPWallpaper alloc] initWithFrame:frame];
        wall.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [v insertSubview:wall atIndex:0];
        [screenWalls addObject:wall];
        wallSerial++;
    }
    else if (v.subviews.firstObject != wall) [v sendSubviewToBack:wall];
    if (!CGRectEqualToRect(wall.frame,frame)) wall.frame = frame;
}
// YES when the sheet has its wallpaper.
static BOOL sheetGround(UIView *sheet) {
    UIView *in = containedIn(sheet);
    CGSize screen = sheet.window.bounds.size, size = in.bounds.size;
    if (!in || size.width < .9 * screen.width) return NO;
    BOOL had = holdsWall(in);
    UIView *strip = handleStrip(sheet,in);
    CGFloat lift = strip ? strip.bounds.size.height : 0;
    BOOL tall = wallpaper && size.height >= .6 * screen.height && ![in isKindOfClass:UIScrollView.class] && ![in isKindOfClass:UIVisualEffectView.class];
    if (tall && !had) {
        UIResponder *owner = in.nextResponder;
        int left = 300;
        if (([owner isKindOfClass:UIViewController.class] && hardInside((UIViewController *)owner,0)) || liveLayer(in.layer,screen,0,&left)) tall = NO;
    }
    [UIView performWithoutAnimation:^{
        if (tall) {
            if (!had) { removePill(in); UIView *band = strip ? objc_getAssociatedObject(strip,&bandKey) : nil; [band removeFromSuperview]; if (band) objc_setAssociatedObject(strip,&bandKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
            CGRect whole = CGRectMake(0,0,size.width,size.height + lift);           // both show parts of one picture
            hangIn(in,CGRectOffset(whole,0,-lift));
            if (pagePaint(in.backgroundColor,in)) paint(in,UIColor.clearColor);
            if (strip) {
                strip.clipsToBounds = YES;
                hangIn(strip,whole);
                if (pagePaint(strip.backgroundColor,strip)) paint(strip,UIColor.clearColor);
            }
        } else if (strip) {
            objc_setAssociatedObject(in,&liftKey,@(lift),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UIView *under = objc_getAssociatedObject(in,&pillKey), *band = objc_getAssociatedObject(strip,&bandKey);
            if (under) {
                if (!band) {
                    band = readablePane();
                    objc_setAssociatedObject(strip,&bandKey,band,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    [screenWalls addObject:band];
                }
                strip.clipsToBounds = YES;
                if (band.superview != strip) [strip insertSubview:band atIndex:0];
                CGRect whole = CGRectMake(0,0,size.width,size.height + lift);
                if (!CGRectEqualToRect(band.frame,whole)) band.frame = whole;
                band.layer.cornerRadius = under.layer.cornerRadius;
                if ([band isKindOfClass:UIVisualEffectView.class] && [under isKindOfClass:UIVisualEffectView.class]) {
                    ((UIVisualEffectView *)band).contentView.backgroundColor = ((UIVisualEffectView *)under).contentView.backgroundColor;
                    FBPLSRim(band);
                }
                if (pagePaint(strip.backgroundColor,strip)) paint(strip,UIColor.clearColor);
            }
        }
    }];
    if (tall && !had) {
        static int told;
        if (told++ < 12) FBPTraceLine(@"glass: nền cho bảng trượt %@ %.0fx%.0f, tay nắm %.0f",NSStringFromClass([in.nextResponder class]),size.width,size.height,lift);
        // This runs while the first frame is being laid out, often after the pass that comes ahead of
        // it: what is in the sheet is laid out and dressed here, or its head and field rise solid.
        double cost = FBPCostBegin();
        [UIView performWithoutAnimation:^{
            [in layoutIfNeeded];
            if (in.window && holdsWall(in)) sweepView(in,screen.width,(FBPPlace){0},0);
        }];
        FBPCostEnd(cost);
        sweepNow();
        dispatch_async(dispatch_get_main_queue(),^{ sweepNow(); });
    }
    return tall;
}

void FBPFloatingLayout(UIView *view) {
    if (view.window) FBPScreensFloated(view);
    if (!realGlass() || !view.window || !sweptFills || FBPViewerActive()) return;
    if (sheetGround(view)) return;
    if (glassPanel(view,0) && containedIn(view)) sheetGround(view);         // its glass is there now: the strip joins it
}

// "Tất cả · Reels · Ảnh": a heading of the list that stays at the top while the rows go on
// under it. Cleared like the rest, its words ran through theirs.
static void pinnedHeads(UIScrollView *list) {
    if (!realGlass() || !placeOf(list)[0].boolValue || placeOf(list)[1].boolValue) return;
    CGFloat width = list.bounds.size.width;
    NSArray<UIView *> *all = list.subviews;
    for (NSUInteger i = 0; i < all.count; i++) {
        UIView *head = all[i];
        CGRect mine = head.frame;
        if (head.hidden || mine.size.width < .9 * width || mine.size.height < 28 || mine.size.height > 130 ||
            !([head isKindOfClass:UICollectionReusableView.class] || [head isKindOfClass:UITableViewHeaderFooterView.class] || isCell(head))) continue;
        UIView *pane = objc_getAssociatedObject(head,&pinKey);
        BOOL over = NO;
        if (mine.origin.y < CGRectGetMinY(list.bounds) + 260)
            for (NSUInteger k = 0; k < all.count && !over; k++) {
                UIView *row = all[k];
                if (row == head || row.hidden || row.alpha < .05 || row.bounds.size.height < 8 || [row isKindOfClass:FBPWallpaper.class] ||
                    !([row isKindOfClass:UICollectionReusableView.class] || isCell(row))) continue;
                CGRect shared = CGRectIntersection(mine,row.frame);
                CGFloat a = head.layer.zPosition, b = row.layer.zPosition;
                over = !CGRectIsNull(shared) && shared.size.height > 6 && shared.size.width > 40 && (a > b || (a == b && i > k));
            }
        if (!over) { if (pane && !pane.hidden) pane.hidden = YES; continue; }
        [UIView performWithoutAnimation:^{
            UIView *glassPane = pane;
            if (!glassPane) {
                glassPane = readablePane();
                glassPane.layer.zPosition = -1;
                glassPane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                objc_setAssociatedObject(head,&pinKey,glassPane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [screenWalls addObject:glassPane];
                FBPTraceLine(@"glass: heading over the rows %@",NSStringFromClass(head.class));
            }
            if (glassPane.superview != head) { glassPane.frame = head.bounds; [head insertSubview:glassPane atIndex:0]; }
            glassPane.hidden = NO;
        }];
    }
}

void FBPListDetached(UIScrollView *list) {
    objc_setAssociatedObject(list,&seenKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The rows of a sheet arrive after the sheet was laid out (who reacted, a list of comments), each
// with the sheet's own solid grey. The glass behind them was there and never seen.
static void sheetRows(UIScrollView *list) {
    if (!realGlass() || !sweptFills || ![list respondsToSelector:@selector(visibleCells)]) return;
    UIView *sheet = nil;
    int up = 0;
    for (UIView *v = list.superview; v && ![v isKindOfClass:UIWindow.class] && up < 9; v = v.superview, up++) {
        UIView *pane = objc_getAssociatedObject(v,&pillKey);
        if (pane && !pane.hidden && pane.superview && v.bounds.size.height > 200) { sheet = v; break; }
    }
    if (!sheet) return;
    CGFloat width = sheet.bounds.size.width;
    for (UIView *v = list; v && v != sheet; v = v.superview)
        if (v.bounds.size.width >= .8 * width && pagePaint(v.backgroundColor,v)) paint(v,UIColor.clearColor);
    for (UIView *cell in [(UITableView *)list visibleCells]) {
        if (objc_getAssociatedObject(cell,&ownKey)) continue;
        if (cell.bounds.size.width >= .8 * width && pagePaint(cell.backgroundColor,cell)) paint(cell,UIColor.clearColor);
        clearCellConfiguration(cell);
    }
}

void FBPListLayout(UIScrollView *list) {
    if (list.window && (list.isDragging || list.isDecelerating)) { FBPTitleScrolling(); FBPFramesScrolled(); }
    if (list.window && glass && !FBPViewerActive() && !FBPIsSettingsTable(list)) sheetRows(list);
    if (!wallpaper || !list.window || FBPViewerActive() || FBPIsSettingsTable(list)) return;
    if (list.isDragging || list.isDecelerating) {
        lastScroll = CACurrentMediaTime();
        [FBPWallpaper scrolling];
        FBPScreensScrolled(list);
    }
    double cost = FBPCostBegin();
    if (list.bounds.size.height > .6 * list.window.bounds.size.height) latestList = list;
    if ([objc_getAssociatedObject(list,&seenKey) unsignedIntegerValue] != generation) {
        objc_setAssociatedObject(list,&seenKey,@(generation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        scheduleSweep();
    }
    sweepNewCells(list);
    storyRow(list);
    pinnedHeads(list);
    headsAgain();
    statusBand(list);
    FBPCostEnd(cost);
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
    lsState = -1;
    NSArray *options = @[@(FBPVideoContrast()), @(FBPEnabled(FBPWallGlass) && FBPLight() < 2), @(FBPEnabled(FBPWallCards)),
                         @(FBPEnabled(FBPWallEnabled)), [FBPPrefs.shared stringForKey:FBPWallFile] ?: @"",
                         @(UIAccessibilityIsReduceTransparencyEnabled()), @(FBPEnabled(FBPKeyGlassTabBar)), @(FBPLiquidLS())];
    if ([lastOptions isEqual:options]) { [FBPWallpaper refresh]; return; }
    lastOptions = options;
    ++generation;
    glass = FBPEnabled(FBPWallGlass) && FBPLight() < 2;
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

void FBPSettingsWarm(void);
void FBPStartSurfaces(void) {
    if (started) return;
    started = YES;
    opened = CACurrentMediaTime();
    sweptFills = [NSMutableArray array];
    pills = NSHashTable.weakObjectsHashTable;
    screenWalls = NSHashTable.weakObjectsHashTable;
    for (NSString *event in @[FBPSettingsDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                                   usingBlock:^(__unused NSNotification *note) { refresh(); }];
    }
    refresh();
    // The signs of the settings: whoever goes from the menu to the settings at once was faster than they were.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(9 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ FBPSettingsWarm(); });
}
