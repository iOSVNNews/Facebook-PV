#import "FBPExtras.h"
#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <objc/runtime.h>

// The mod owns these controls. Never apply the host's generic button or
// wallpaper pass to their content or to the grid cell around the tiles.
static char settingsKey, savedBackgroundKey, originalSeparatorsKey;

BOOL FBPSettingsGlassEnabled(void) {
    return FBPEnabled(FBPWallGlass) && FBPLight() < 2 && !UIAccessibilityIsReduceTransparencyEnabled();
}
BOOL FBPIsSettingsTable(UIView *view) {
    return [view isKindOfClass:UITableView.class] && objc_getAssociatedObject(view,&settingsKey) != nil;
}

@interface FBPSettingsBackdrop : UIView
@end
@implementation FBPSettingsBackdrop {
    FBPWallpaper *_wall;                         // the same moving one as in the app
    UIView *_shade;
}
- (void)show {
    BOOL on = FBPEnabled(FBPWallEnabled) && [FBPPrefs.shared stringForKey:FBPWallFile].length > 0 && !UIAccessibilityIsReduceTransparencyEnabled();
    if (on && !_wall) {
        _wall = [[FBPWallpaper alloc] initWithFrame:self.bounds];
        _shade = [[UIView alloc] initWithFrame:self.bounds];
        _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:.28];
        for (UIView *v in @[_wall,_shade]) {
            v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:v];
        }
    }
    _wall.hidden = _shade.hidden = !on;
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) [self show]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(show) name:FBPSettingsDidChangeNotification object:nil];
        CAGradientLayer *g = (CAGradientLayer *)self.layer;
        g.startPoint = CGPointMake(.06,0);
        g.endPoint = CGPointMake(.94,1);
        g.colors = @[(id)[UIColor colorWithRed:.27 green:.145 blue:.10 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.075 green:.075 blue:.096 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.065 green:.096 blue:.16 alpha:1].CGColor];
        g.locations = @[@0,@.43,@1];
    }
    return self;
}
@end

// System glass given to a background as its effect keeps square corners, whatever radius is
// asked for: every row had its corners cut. The pane used here rounds itself.
static UIBackgroundConfiguration *settingsMaterial(CGFloat radius, CGFloat gap) {
    UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
    bg.customView = FBPGlassPlate(radius,UIEdgeInsetsMake(gap,0,gap,0),.12);
    bg.backgroundColor = UIColor.clearColor;
    return bg;
}
// The page runs on under the bar, blurred once something passes beneath.
void FBPStyleSettingsBar(UINavigationBar *bar) {
    if (!bar || !FBPSettingsGlassEnabled()) return;
    UINavigationBarAppearance *clear = [bar.standardAppearance copy];
    NSDictionary *title = clear.titleTextAttributes;
    [clear configureWithTransparentBackground];
    clear.titleTextAttributes = title;
    UINavigationBarAppearance *under = [clear copy];
    under.backgroundEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    bar.scrollEdgeAppearance = clear;
    bar.standardAppearance = bar.compactAppearance = under;
}

void FBPStyleSettingsTile(UIButton *tile, CGFloat radius, UIColor *base) {
    BOOL on = FBPSettingsGlassEnabled();
    tile.backgroundColor = on ? UIColor.clearColor : base;
    radius = on ? MAX(radius,24) : radius;   // like the rows, and like the edge iOS cuts the first and last along
    tile.layer.cornerRadius = radius;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    tile.layer.borderWidth = on ? 0 : 1;
    if (!on) { tile.configuration = nil; return; }
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.background = settingsMaterial(radius,0);
    c.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    c.contentInsets = NSDirectionalEdgeInsetsZero;
    tile.configuration = c;
}

void FBPStyleSettingsRow(UITableViewCell *cell) {
    // Rows of tiles: each tile is a pane, and one more under the pair drew every edge twice.
    NSString *kind = NSStringFromClass(cell.class);
    if ([kind containsString:@"Grid"] || [kind isEqual:@"FBPAppIconRowCell"]) return;
    if (!FBPSettingsGlassEnabled()) {
        if (objc_getAssociatedObject(cell,&settingsKey)) {
            id old = objc_getAssociatedObject(cell,&settingsKey);
            cell.backgroundConfiguration = old == NSNull.null ? nil : old;
            if (old == NSNull.null) cell.backgroundColor = [UIColor colorWithWhite:.11 alpha:1];
            objc_setAssociatedObject(cell,&settingsKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!objc_getAssociatedObject(cell,&settingsKey)) {
        objc_setAssociatedObject(cell,&settingsKey,cell.backgroundConfiguration ?: (id)NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        cell.selectedBackgroundView = nil;
        cell.backgroundView = nil;
    }
    if (!cell.backgroundConfiguration.customView)
        cell.backgroundConfiguration = settingsMaterial(24,2.5);
}

void FBPStyleSettingsTable(UITableView *table) {
    BOOL on = FBPSettingsGlassEnabled();
    NSNumber *last = objc_getAssociatedObject(table,&settingsKey);
    if (last && last.boolValue == on) return;
    if (!last) {
        objc_setAssociatedObject(table,&savedBackgroundKey,table.backgroundView,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(table,&originalSeparatorsKey,@(table.separatorStyle),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(table,&settingsKey,@(on),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    table.separatorStyle = on ? UITableViewCellSeparatorStyleNone :
        [objc_getAssociatedObject(table,&originalSeparatorsKey) integerValue];
    table.backgroundView = on ? [[FBPSettingsBackdrop alloc] initWithFrame:table.bounds]
                              : objc_getAssociatedObject(table,&savedBackgroundKey);
    for (UITableViewCell *cell in table.visibleCells) FBPStyleSettingsRow(cell);
}
