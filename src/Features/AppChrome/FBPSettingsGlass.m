#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <objc/runtime.h>

// The mod owns these controls. Never apply the host's generic button or
// wallpaper pass to their content or to the grid cell around the tiles.
static char settingsKey, savedBackgroundKey, originalSeparatorsKey;

BOOL FBPSettingsGlassEnabled(void) {
    return FBPEnabled(FBPWallGlass) && !UIAccessibilityIsReduceTransparencyEnabled();
}
BOOL FBPIsSettingsTable(UIView *view) {
    return [view isKindOfClass:UITableView.class] && objc_getAssociatedObject(view,&settingsKey) != nil;
}

@interface FBPSettingsBackdrop : UIView
@end
@implementation FBPSettingsBackdrop
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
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

static UIBackgroundConfiguration *settingsMaterial(CGFloat radius, CGFloat gap) {
    UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
    bg.visualEffect = FBPGlassMaterial();
    bg.backgroundColor = UIColor.clearColor;
    bg.backgroundInsets = NSDirectionalEdgeInsetsMake(gap,0,gap,0);
    bg.cornerRadius = radius;
    return bg;
}

void FBPStyleSettingsTile(UIButton *tile, CGFloat radius, UIColor *base) {
    BOOL on = FBPSettingsGlassEnabled();
    tile.backgroundColor = on ? UIColor.clearColor : base;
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
    if ([NSStringFromClass(cell.class) containsString:@"Grid"]) return;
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
    if (!cell.backgroundConfiguration.visualEffect)
        cell.backgroundConfiguration = settingsMaterial(14,2.5);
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
