// Install material in the real UIButton configuration. UIKit remains the
// owner of the label, image, gesture recognizers and state transitions.
#import "FBPWallpaper.h"
#import <objc/runtime.h>

@interface FBPButtonStyle : NSObject
@property(nonatomic,strong) UIButtonConfiguration *original;
@property(nonatomic,strong) UIVisualEffect *effect;
@property(nonatomic,strong) UIColor *fill, *layerFill;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *, UIImage *> *images;
@property(nonatomic) BOOL writing;
@property(nonatomic) CGSize size;
@property(nonatomic,weak) UIView *parent;
@end
@implementation FBPButtonStyle
@end

static char buttonKey;
static NSHashTable<UIButton *> *styledButtons;

static FBPButtonStyle *styleFor(UIButton *button) {
    return objc_getAssociatedObject(button,&buttonKey);
}

// ComponentKit also uses empty UIButtons as hit targets for entire rows,
// comment bodies, link previews and avatars. Only a real button that owns
// its own short label or glyph can safely take a UIButtonConfiguration.
static BOOL ownsContent(UIButton *b, UIButtonConfiguration *config) {
    CGSize size = b.bounds.size;
    // A large accessibility action can still own both its icon and title.
    // An empty hit target or a composer has no such configuration.
    BOOL labelledAction = config.image && (config.title.length || config.attributedTitle.length);
    if (size.width < 26 || size.height < 26 || size.height > (labelledAction ? 72 : 56) ||
        size.width > MIN(265, b.window.bounds.size.width * .67) ||
        config.background.customView || b.layer.contents) return NO;
    NSString *title = config.attributedTitle.string ?: config.title ?: b.currentAttributedTitle.string ?: b.currentTitle;
    UIImage *image = config.image ?: b.currentImage;
    if (config.subtitle.length || config.attributedSubtitle.length) return NO;
    if (title.length) {
        if (title.length > 32 || [title rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound ||
            [title rangeOfString:@"://"].location != NSNotFound ||
            [NSCharacterSet.decimalDigitCharacterSet characterIsMember:[title characterAtIndex:0]]) return NO;
    } else if (!image || size.width > 68 || size.width > size.height * 1.65) return NO;
    if (image && !image.isSymbolImage && (MAX(image.size.width,image.size.height) > 32 ||
        (image.renderingMode != UIImageRenderingModeAlwaysTemplate &&
         MIN(image.size.width,image.size.height) >= .69 * MIN(size.width,size.height)))) return NO;
    return YES;
}

// What a responder's class says about the buttons inside it, looked up once per
// class: this used to compare some thirty words for every ancestor of every button.
typedef NS_OPTIONS(NSUInteger, FBPHost) { FBPHostKnown = 1, FBPHostDeny = 2, FBPHostFacebook = 4, FBPHostSystem = 8, FBPHostGlass = 16 };
static FBPHost hostOf(UIResponder *r) {
    static CFMutableDictionaryRef hosts;
    if (!hosts) hosts = CFDictionaryCreateMutable(NULL,0,NULL,NULL);
    const void *type = (__bridge const void *)object_getClass(r);
    FBPHost host = (FBPHost)CFDictionaryGetValue(hosts,type);
    if (host) return host;
    host = FBPHostKnown;
    NSString *n = NSStringFromClass(r.class);
    for (NSString *start in @[@"FBPCategory",@"FBPSettings",@"FBPWallpaper",@"FBPFont",@"FBPSheet",@"FBPWelcome",
                              @"FBPDownload",@"FBPAppIcon",@"FBPToast",@"WK"])
        if ([n hasPrefix:start]) host |= FBPHostDeny;
    for (NSString *part in @[@"Keyboard",@"Avatar",@"SearchBar",@"SearchField",@"SearchBox",@"CommentInput",
                             @"PhotoViewController",@"PhotoViewer",@"Lightbox",@"Timestamp",@"TimeStamp",@"CommentBody",
                             @"CommentText",@"CommentBubble",@"LinkPreview",@"StoryTray",@"TabBar",@"Facepile",
                             @"InlineComposer",@"ProfilePicture",@"Thumbnail",@"Payment",@"Login",@"Checkpoint",
                             @"Camera",@"CallView",@"WebView"])
        if ([n containsString:part]) host |= FBPHostDeny;
    for (Class c in @[UIVisualEffectView.class,UIAlertController.class,UITextField.class,UISearchBar.class,UISegmentedControl.class])
        if ([r isKindOfClass:c]) host |= FBPHostDeny;
    if ([n hasPrefix:@"_UI"]) host |= FBPHostSystem;
    if ([n containsString:@"Platter"] || [n containsString:@"LiquidGlass"]) host |= FBPHostGlass;
    if ([n hasPrefix:@"FB"] || [n hasPrefix:@"CK"] || [n hasPrefix:@"RCT"]) host |= FBPHostFacebook;
    CFDictionarySetValue(hosts,type,(const void *)host);
    return host;
}

// A native search group can supply its own material before or after
// the button mounts. Only check local siblings, never traverse a window.
static BOOL hasBacking(UIButton *b) {
    UIView *parent = b.superview;
    if (!parent) return NO;
    CGRect face = b.frame;
    if (parent.layer.cornerRadius >= 8 && parent.bounds.size.height <= 70 &&
        CGColorGetAlpha(parent.backgroundColor.CGColor ?: UIColor.clearColor.CGColor) > .09) return YES;
    // Inside a sheet, card or system platter that is glass already: glass on
    // glass turns into a muddy double pane.
    UIView *up = parent;
    for (int i = 0; up && i < 6; i++, up = up.superview) {
        if ([up isKindOfClass:UIScrollView.class] || [up isKindOfClass:UIWindow.class]) break;
        if (FBPHasPane(up)) return YES;
        if (hostOf(up) & FBPHostGlass) return YES;
    }
    for (UIView *sibling in parent.subviews) {
        if (sibling == b || sibling.hidden || sibling.alpha < .05 ||
            [sibling isKindOfClass:UIControl.class] || sibling.frame.size.height > 76) continue;
        if (![sibling isKindOfClass:UIVisualEffectView.class] &&
            !(sibling.layer.cornerRadius >= 6 && sibling.backgroundColor &&
              CGColorGetAlpha(sibling.backgroundColor.CGColor) > .09)) continue;
        if (CGRectContainsRect(CGRectInset(sibling.frame,-6,-6),face)) return YES;
    }
    return NO;
}

static BOOL eligible(UIButton *b) {
    if (!b.window || b.window.windowLevel != UIWindowLevelNormal || b.hidden ||
        !ownsContent(b,b.configuration) || b.configuration.background.visualEffect || hasBacking(b)) return NO;
    BOOL facebook = NO;
    for (UIResponder *r = b; r; r = r.nextResponder) {
        if (r != b && [r isKindOfClass:UIButton.class]) return NO;
        FBPHost host = hostOf(r);
        if ((host & FBPHostDeny) || (r == b && (host & FBPHostSystem)) || FBPIsSettingsTable((UIView *)r)) return NO;
        if (host & FBPHostFacebook) facebook = YES;
        if ([r isKindOfClass:UIViewController.class] && facebook) break;
    }
    return facebook;
}

static UIButtonConfiguration *material(UIButton *b, UIButtonConfiguration *source) {
    // A button's hit rect is usually larger than its visible face. Leave
    // spacing inside that rect, without shrinking or moving the control.
    UIButtonConfiguration *c = [source copy] ?: [UIButtonConfiguration plainButtonConfiguration];
    UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
    FBPButtonStyle *style = styleFor(b);
    if (!style.effect) style.effect = FBPGlassMaterial();
    bg.visualEffect = style.effect;
    bg.backgroundColor = UIColor.clearColor;
    CGSize size = b.bounds.size;
    CGFloat padY = MIN(6, MAX(3, (size.height-34)/2));
    CGFloat padX = MIN(6, MAX(3, (size.width-34)/2));
    BOOL icon = !(source.title.length || source.attributedTitle.length || b.currentTitle.length || b.currentAttributedTitle.length);
    if (icon) {
        CGFloat side = MIN(size.width-2*padX,size.height-2*padY);
        padX = (size.width-side)*.5;
        padY = (size.height-side)*.5;
    }
    bg.backgroundInsets = NSDirectionalEdgeInsetsMake(padY,padX,padY,padX);
    bg.cornerRadius = MIN(icon ? 24 : 13, (size.height-2*padY)*.5);
    c.background = bg;
    c.baseBackgroundColor = UIColor.clearColor;
    c.cornerStyle = UIButtonConfigurationCornerStyleFixed;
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
    if (!FBPSurfaceGlass() || UIAccessibilityIsReduceTransparencyEnabled()) {
        if (state) restore(button);
        return;
    }
    // Off screen or mid-reuse keeps its glass, so it is already there when the
    // button comes back. Taking it away and adding it again is what blinks.
    if (!button.window || FBPViewerActive() || button.bounds.size.width < 2 || button.bounds.size.height < 2) return;
    if (state) {
        if (ownsContent(button,button.configuration) && !hasBacking(button)) {
            state.parent = button.superview;
            if (!CGSizeEqualToSize(state.size,button.bounds.size)) {
                state.size = button.bounds.size;
                state.writing = YES;
                [UIView performWithoutAnimation:^{ button.configuration = material(button,state.original); }];
                state.writing = NO;
            }
            return;
        }
        restore(button);
    }
    if (!eligible(button)) return;
    if (!styledButtons) styledButtons = NSHashTable.weakObjectsHashTable;
    state = [FBPButtonStyle new];
    state.size = button.bounds.size;
    state.parent = button.superview;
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
    [UIView performWithoutAnimation:^{
        button.configuration = material(button,state.original);
    }];
    state.writing = NO;
}

// The app can supply new foreground content at any time. Substitute only
// the background and save its latest requested value for reuse / opt-out.
UIButtonConfiguration *FBPButtonConfiguration(UIButton *button, UIButtonConfiguration *requested) {
    FBPButtonStyle *state = styleFor(button);
    if (!state || state.writing) return requested;
    if (requested && !ownsContent(button,requested)) { restore(button); return requested; }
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
