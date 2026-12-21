// Install material in the real UIButton configuration. UIKit remains the
// owner of the label, image, gesture recognizers and state transitions.
#import "FBPWallpaper.h"
#import <objc/message.h>
#import <objc/runtime.h>

@interface FBPButtonStyle : NSObject
@property(nonatomic,strong) UIButtonConfiguration *original;
@property(nonatomic,strong) UIColor *fill, *layerFill;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *, UIImage *> *images;
@property(nonatomic) BOOL writing;
@end
@implementation FBPButtonStyle
@end

static char buttonKey;
static NSHashTable<UIButton *> *styledButtons;

static FBPButtonStyle *styleFor(UIButton *button) {
    return objc_getAssociatedObject(button,&buttonKey);
}

static BOOL eligible(UIButton *b) {
    if (!b.window || b.window.windowLevel != UIWindowLevelNormal ||
        b.bounds.size.width < 12 || b.bounds.size.height < 12 ||
        b.configuration.background.customView) return NO;
    BOOL facebook = NO;
    for (UIResponder *r = b; r; r = r.nextResponder) {
        if (r != b && [r isKindOfClass:UIButton.class]) return NO;
        NSString *n = NSStringFromClass(r.class);
        if ([n hasPrefix:@"FBPSettings"] || [n hasPrefix:@"FBPWallpaper"] ||
            [n hasPrefix:@"FBPFont"] || [n hasPrefix:@"FBPSheet"] ||
            [n hasPrefix:@"FBPWelcome"] || [n hasPrefix:@"FBPDownload"] ||
            [n hasPrefix:@"FBPAppIcon"] || [n hasPrefix:@"FBPToast"] ||
            (r == b && [n hasPrefix:@"_UI"]) || [n hasPrefix:@"WK"] ||
            [n containsString:@"Keyboard"] || [n containsString:@"Avatar"] ||
            [n containsString:@"ProfilePicture"] || [n containsString:@"Thumbnail"] ||
            [n containsString:@"Payment"] || [n containsString:@"Login"] ||
            [n containsString:@"Checkpoint"] || [n containsString:@"Camera"] ||
            [n containsString:@"CallView"] || [n containsString:@"WebView"] ||
            [r isKindOfClass:UIAlertController.class] || [r isKindOfClass:UITextField.class] ||
            [r isKindOfClass:UISearchBar.class] || [r isKindOfClass:UISegmentedControl.class]) return NO;
        if ([n hasPrefix:@"FB"] || [n hasPrefix:@"CK"] || [n hasPrefix:@"RCT"]) facebook = YES;
        if ([r isKindOfClass:UIViewController.class] && facebook) break;
    }
    return facebook;
}

static UIButtonConfiguration *material(UIButton *b, UIButtonConfiguration *source) {
    SEL factory = NSSelectorFromString(@"glassButtonConfiguration");
    UIButtonConfiguration *native = nil;
    if ([UIButtonConfiguration respondsToSelector:factory])
        native = ((id (*)(id,SEL))objc_msgSend)(UIButtonConfiguration.class,factory);
    // On older/custom buttons preserve the host's foreground, insets and
    // attributed strings. Do not replace the configurationUpdateHandler.
    UIButtonConfiguration *c = [source copy] ?: native ?: [UIButtonConfiguration plainButtonConfiguration];
    if (source || !native) {
        UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
        bg.visualEffect = FBPGlassMaterial();
        bg.backgroundColor = UIColor.clearColor;
        bg.cornerRadius = b.layer.cornerRadius > 0 ? b.layer.cornerRadius : MIN(24,b.bounds.size.height/2);
        c.background = bg;
        c.baseBackgroundColor = UIColor.clearColor;
        c.cornerStyle = UIButtonConfigurationCornerStyleFixed;
    }
    if (!source) {
        UIEdgeInsets insets = b.contentEdgeInsets;
        BOOL rtl = b.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        c.contentInsets = NSDirectionalEdgeInsetsMake(insets.top,rtl ? insets.right : insets.left,
                                                     insets.bottom,rtl ? insets.left : insets.right);
        // Leave title and image unset so setTitle:/setImage: still resolve
        // independently for normal, selected, disabled and highlighted.
        if (b.currentTitleColor) c.baseForegroundColor = b.currentTitleColor;
    }
    return c;
}

static void restore(UIButton *button) {
    FBPButtonStyle *state = styleFor(button);
    if (!state || state.writing) return;
    objc_setAssociatedObject(button,&buttonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button.layer,&buttonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [styledButtons removeObject:button];
    button.configuration = state.original;
    for (NSNumber *key in state.images)
        [button setBackgroundImage:state.images[key] forState:key.unsignedIntegerValue];
    button.backgroundColor = state.fill;
    if (state.layerFill) button.layer.backgroundColor = state.layerFill.CGColor;
}

void FBPResetButtons(void) {
    for (UIButton *button in styledButtons.allObjects) restore(button);
}

void FBPButtonLayout(UIButton *button) {
    if (!FBPSurfaceGlass() && !styledButtons.count) return;
    FBPButtonStyle *state = styleFor(button);
    if (state.writing) return;
    if (!button.window || !FBPSurfaceGlass() || UIAccessibilityIsReduceTransparencyEnabled()) {
        if (state) restore(button);
        return;
    }
    if (state || !eligible(button)) return;
    if (!styledButtons) styledButtons = NSHashTable.weakObjectsHashTable;
    state = [FBPButtonStyle new];
    state.original = button.configuration;
    state.fill = button.backgroundColor;
    if (button.layer.backgroundColor && (!state.fill || !CGColorEqualToColor(button.layer.backgroundColor,state.fill.CGColor)))
        state.layerFill = [UIColor colorWithCGColor:button.layer.backgroundColor];
    state.images = [NSMutableDictionary dictionary];
    state.writing = YES;
    objc_setAssociatedObject(button,&buttonKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button.layer,&buttonKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [styledButtons addObject:button];
    UIControlState states[] = { UIControlStateNormal, UIControlStateHighlighted, UIControlStateSelected,
        UIControlStateDisabled, UIControlStateFocused, UIControlStateSelected|UIControlStateHighlighted,
        UIControlStateSelected|UIControlStateDisabled };
    for (NSUInteger i=0; i<sizeof(states)/sizeof(states[0]); ++i) {
        UIImage *image = [button backgroundImageForState:states[i]];
        if (!image) continue;
        state.images[@(states[i])] = image;
        [button setBackgroundImage:nil forState:states[i]];
    }
    button.backgroundColor = UIColor.clearColor;
    button.layer.backgroundColor = NULL;
    button.configuration = material(button,state.original);
    state.writing = NO;
}

// The app can supply new foreground content at any time. Substitute only
// the background and save its latest requested value for reuse / opt-out.
UIButtonConfiguration *FBPButtonConfiguration(UIButton *button, UIButtonConfiguration *requested) {
    FBPButtonStyle *state = styleFor(button);
    if (!state || state.writing) return requested;
    if (requested.background.customView) { restore(button); return requested; }
    UIButtonConfiguration *next = [requested copy];
    if (requested && [requested.background isEqual:button.configuration.background] && state.original) {
        next.background = state.original.background;
        next.baseBackgroundColor = state.original.baseBackgroundColor;
        next.cornerStyle = state.original.cornerStyle;
    }
    state.original = next;
    return material(button,requested);
}

BOOL FBPButtonAcceptImage(UIButton *button, UIImage *image, UIControlState key) {
    FBPButtonStyle *state = styleFor(button);
    if (!state || state.writing) return YES;
    if (image) state.images[@(key)] = image;
    else [state.images removeObjectForKey:@(key)];
    return NO;
}

UIColor *FBPButtonFill(UIButton *button, UIColor *requested) {
    FBPButtonStyle *state = styleFor(button);
    if (!state || state.writing) return requested;
    state.fill = requested;
    state.layerFill = nil;
    return UIColor.clearColor;
}

CGColorRef FBPButtonLayerFill(CALayer *layer, CGColorRef requested) {
    if (!requested || !FBPSurfaceGlass()) return requested;
    FBPButtonStyle *state = objc_getAssociatedObject(layer,&buttonKey);
    if (!state || state.writing || CGColorGetAlpha(requested) == 0) return requested;
    state.layerFill = [UIColor colorWithCGColor:requested];
    return NULL;
}
