// Install material in the real UIButton configuration. UIKit remains the
// owner of the label, image, gesture recognizers and state transitions.
#import "FBPWallpaper.h"
#import <objc/runtime.h>
#import <objc/message.h>

// The face of a glass button. A configuration does not round system glass that is
// handed to it as its visual effect: the corners stay square. This one clips itself.
@interface FBPGlassFace : UIView
@property(nonatomic) CGFloat radius;
@property(nonatomic) UIEdgeInsets margin;
@property(nonatomic,readonly) UIVisualEffectView *glass;
@end
@implementation FBPGlassFace {
    UIVisualEffectView *_glass;
}
- (instancetype)initWithShade:(CGFloat)shade {
    if ((self = [super initWithFrame:CGRectZero])) {
        _glass = [[UIVisualEffectView alloc] initWithEffect:FBPGlassMaterial()];
        _glass.clipsToBounds = YES;
        _glass.layer.cornerCurve = kCACornerCurveContinuous;
        if (shade > 0) _glass.contentView.backgroundColor = [UIColor colorWithWhite:0 alpha:shade];
        [self addSubview:_glass];
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect face = UIEdgeInsetsInsetRect(self.bounds,_margin);
    if (face.size.width < 1 || face.size.height < 1) return;
    _glass.frame = face;
    _glass.layer.cornerRadius = MIN(FBPLSRadius(_radius,face.size.height),MIN(face.size.width,face.size.height)/2);
    FBPLSRim(_glass);
}
@end

UIVisualEffect *FBPReadableMaterial(void) {
    Class cls = NSClassFromString(@"UIGlassEffect");
    if (!FBPGlassMaterial()) return nil;
    if (![cls respondsToSelector:@selector(effectWithStyle:)]) return FBPGlassMaterial();
    id regular = ((id (*)(id,SEL,NSInteger))objc_msgSend)(cls,@selector(effectWithStyle:),0);
    return [regular isKindOfClass:UIVisualEffect.class] ? regular : FBPGlassMaterial();
}
UIView *FBPGlassPlate(CGFloat radius, UIEdgeInsets margin, CGFloat shade) {
    FBPGlassFace *face = [[FBPGlassFace alloc] initWithShade:shade];
    face.radius = radius;
    face.margin = margin;
    return face;
}

@interface FBPButtonStyle : NSObject
@property(nonatomic,strong) FBPGlassFace *face;
@property(nonatomic,strong) UIButtonConfiguration *original;
@property(nonatomic,strong) UIColor *fill, *layerFill;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *, UIImage *> *images;
@property(nonatomic) BOOL writing;
@property(nonatomic) CGSize size;
@property(nonatomic,weak) UIView *parent;
@property(nonatomic) CFTimeInterval checked;
@end
@implementation FBPButtonStyle
@end

// A button that was looked at and left alone.
@interface FBPButtonPass : NSObject
@property(nonatomic) CGSize size;
@property(nonatomic) CFTimeInterval at;
@property(nonatomic,weak) UIView *parent;
@end
@implementation FBPButtonPass
@end

static char buttonKey, discKey;
static NSHashTable<UIButton *> *styledButtons;

static FBPButtonStyle *styleFor(UIButton *button) {
    return objc_getAssociatedObject(button,&buttonKey);
}
BOOL FBPButtonStyled(UIButton *button) {
    return styleFor(button) != nil || [objc_getAssociatedObject(button,&discKey) isKindOfClass:FBPGlassFace.class];
}

UIColor *FBPImageTone(UIImage *image) {
    static char toneKey;
    if (!image) return nil;
    UIColor *tone = objc_getAssociatedObject(image,&toneKey);
    if (tone) return tone;
    uint8_t px[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,1,1,8,4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (c && image.CGImage) CGContextDrawImage(c,CGRectMake(0,0,1,1),image.CGImage);
    CGContextRelease(c); CGColorSpaceRelease(space);
    CGFloat k = px[3] ? px[3] : 1;
    tone = [UIColor colorWithRed:px[0]/k green:px[1]/k blue:px[2]/k alpha:px[3]/255.];
    objc_setAssociatedObject(image,&toneKey,tone,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return tone;
}

// ComponentKit also uses empty UIButtons as hit targets for entire rows,
// comment bodies, link previews and avatars. Only a real button that owns
// its own short label or glyph can safely take a UIButtonConfiguration.
// A wide button ("Xem thêm") has the same grey plate as the small ones. A coloured
// plate is the button's meaning and stays.
static BOOL greyPlate(UIButton *b, UIButtonConfiguration *config) {
    if (styleFor(b)) return YES;
    UIColor *fill = config.background.backgroundColor ?: b.backgroundColor;
    UIImage *image = b.currentBackgroundImage ?: config.background.image;
    CGFloat r = 0, g = 0, bl = 0, a = 0;
    if (image) fill = FBPImageTone(image);
    if (!fill || ![[fill resolvedColorWithTraitCollection:b.traitCollection] getRed:&r green:&g blue:&bl alpha:&a]) return NO;
    return a > .03 && MAX(r,MAX(g,bl)) - MIN(r,MIN(g,bl)) < .1;
}

static BOOL ownsContent(UIButton *b, UIButtonConfiguration *config) {
    CGSize size = b.bounds.size;
    // A large accessibility action can still own both its icon and title.
    // An empty hit target or a composer has no such configuration.
    BOOL labelledAction = config.image && (config.title.length || config.attributedTitle.length);
    BOOL wide = size.width > MIN(265, b.window.bounds.size.width * .67);
    if (wide && (size.width > b.window.bounds.size.width || size.height > 56 ||
                 !(config.title.length || config.attributedTitle.length || b.currentTitle.length || b.currentAttributedTitle.length) ||
                 !greyPlate(b,config))) return NO;
    if (size.width < 26 || size.height < 26 || size.height > (labelledAction ? 72 : 56) ||
        (config.background.customView && ![config.background.customView isKindOfClass:FBPGlassFace.class]) || b.layer.contents) return NO;
    NSString *title = config.attributedTitle.string ?: config.title ?: b.currentAttributedTitle.string ?: b.currentTitle;
    UIImage *image = config.image ?: b.currentImage;
    if (config.subtitle.length || config.attributedSubtitle.length) return NO;
    if (title.length) {
        if (title.length > 32 || [title rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound ||
            [title rangeOfString:@"://"].location != NSNotFound ||
            [NSCharacterSet.decimalDigitCharacterSet characterIsMember:[title characterAtIndex:0]]) return NO;
        // Drawn by a configuration a title gets other margins: "Xong" broke into two lines.
        if (!config) {
            UIEdgeInsets edge = b.contentEdgeInsets;
            CGFloat needs = ceil([title sizeWithAttributes:@{NSFontAttributeName: b.titleLabel.font ?: [UIFont systemFontOfSize:15]}].width) + (b.currentImage ? b.currentImage.size.width : 0);
            if (needs + edge.left + edge.right > size.width + .5) return NO;
        }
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
                             @"Camera",@"CallView",@"WebView",@"Inspiration"])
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
    if (objc_getAssociatedObject(b,&discKey) || FBPHasPane(b)) return NO;   // has its own glass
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

// For the log.
NSString *FBPButtonWhy(UIButton *b) {
    if (styleFor(b)) return @"kính của nút";
    if (FBPHasPane(b) || [objc_getAssociatedObject(b,&discKey) isKindOfClass:FBPGlassFace.class]) return @"có kính riêng";
    if (!ownsContent(b,b.configuration)) return @"không hợp cỡ, chữ hoặc hình";
    if (b.configuration.background.visualEffect) return @"đã có hiệu ứng của app";
    if (hasBacking(b)) return @"có tấm nền phía sau";
    for (UIResponder *r = b; r; r = r.nextResponder)
        if (hostOf(r) & FBPHostDeny) return [@"bị loại vì " stringByAppendingString:NSStringFromClass(r.class)];
    return eligible(b) ? @"đủ điều kiện, chưa tới lượt" : @"không thuộc màn hình Facebook";
}

#pragma mark - The spring of Liquid LS

@interface FBPSpring : NSObject
@end
@implementation FBPSpring
static char springKey;
+ (void)down:(UIControl *)c {
    if (!FBPLiquidLS() || !FBPSurfaceGlass() || c.bounds.size.height > 64 || c.bounds.size.width > 220 || !CGAffineTransformIsIdentity(c.transform) || UIAccessibilityIsReduceMotionEnabled()) return;
    objc_setAssociatedObject(c,&springKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView animateWithDuration:.15 delay:0 usingSpringWithDamping:.6 initialSpringVelocity:.9
        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ c.transform = CGAffineTransformMakeScale(1.08,1.08); } completion:nil];
}
+ (void)up:(UIControl *)c {
    if (!objc_getAssociatedObject(c,&springKey)) return;
    objc_setAssociatedObject(c,&springKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView animateWithDuration:.34 delay:0 usingSpringWithDamping:.52 initialSpringVelocity:.7
        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ c.transform = CGAffineTransformIdentity; } completion:nil];
}
@end
static void bounce(UIControl *c) {
    static char asked;
    if (objc_getAssociatedObject(c,&asked)) return;
    objc_setAssociatedObject(c,&asked,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [c addTarget:FBPSpring.class action:@selector(down:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [c addTarget:FBPSpring.class action:@selector(up:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
}

static UIButtonConfiguration *material(UIButton *b, UIButtonConfiguration *source) {
    // A button's hit rect is usually larger than its visible face. Leave
    // spacing inside that rect, without shrinking or moving the control.
    UIButtonConfiguration *c = [source copy] ?: [UIButtonConfiguration plainButtonConfiguration];
    UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
    FBPButtonStyle *style = styleFor(b);
    if (!style.face) style.face = [[FBPGlassFace alloc] initWithShade:0];
    style.face.glass.contentView.backgroundColor = FBPFloatsFree(b) ? [UIColor colorWithWhite:.04 alpha:.6] : nil;
    bg.customView = style.face;
    bg.backgroundColor = UIColor.clearColor;
    CGSize size = b.bounds.size;
    CGFloat padY = MIN(6, MAX(3, (size.height-34)/2));
    CGFloat padX = MIN(6, MAX(3, (size.width-34)/2));
    BOOL icon = !(source.title.length || source.attributedTitle.length || b.currentTitle.length || b.currentAttributedTitle.length);
    if (size.width > MIN(265, b.window.bounds.size.width * .67)) padX = padY = 0;   // its plate is its full size
    if (icon) {
        CGFloat side = MIN(size.width-2*padX,size.height-2*padY);
        padX = (size.width-side)*.5;
        padY = (size.height-side)*.5;
    }
    bg.backgroundInsets = NSDirectionalEdgeInsetsMake(padY,padX,padY,padX);
    style.face.radius = MIN(icon ? 24 : 13, (size.height-2*padY)*.5);
    bg.cornerRadius = style.face.radius;
    [style.face setNeedsLayout];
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
        // Its own lettering, on one line.
        UIFont *font = b.titleLabel.font;
        c.titleLineBreakMode = NSLineBreakByTruncatingTail;
        if (font && !b.currentAttributedTitle) c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *given) {
            NSMutableDictionary *with = [given mutableCopy] ?: [NSMutableDictionary dictionary];
            with[NSFontAttributeName] = font;
            return with;
        };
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

// The mod's own buttons over a video: a round piece of glass, the sign in its centre.
void FBPRoundButton(UIButton *button) {
    FBPGlassFace *disc = objc_getAssociatedObject(button,&discKey);
    // Asked on every frame while the buttons are up.
    if ([disc isKindOfClass:FBPGlassFace.class] && disc.superview == button && disc.hidden != FBPSurfaceGlass() &&
        CGRectEqualToRect(disc.frame,button.bounds)) return;
    if (!FBPSurfaceGlass() || !FBPGlassMaterial()) {
        if ([disc isKindOfClass:FBPGlassFace.class]) disc.hidden = YES;
        else if (!disc) objc_setAssociatedObject(button,&discKey,NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (![disc isKindOfClass:FBPGlassFace.class]) {
        disc = [[FBPGlassFace alloc] initWithShade:.16];   // a white sign on a white picture
        disc.radius = 100;
        disc.margin = UIEdgeInsetsMake(3,3,3,3);
        disc.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(button,&discKey,disc,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    disc.hidden = NO;
    bounce(button);
    if (disc.superview != button) [button insertSubview:disc atIndex:0];
    disc.layer.zPosition = -1;
    disc.frame = button.bounds;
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
    bounce(button);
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

// Buttons lay out again and again while a list scrolls, and reading their title, their
// picture and every parent each time cost more than drawing them.
void FBPButtonLaidOut(UIButton *button) {
    if (!FBPSurfaceGlass()) { FBPButtonLayout(button); return; }
    static char passKey;
    CFTimeInterval now = CACurrentMediaTime();
    CGSize size = button.bounds.size;
    FBPButtonStyle *state = styleFor(button);
    if (state) {
        if (state.writing) return;
        if (CGSizeEqualToSize(state.size,size) && state.parent == button.superview && now - state.checked < .6) return;
        state.checked = now;
    } else {
        FBPButtonPass *pass = objc_getAssociatedObject(button,&passKey);
        if (pass && CGSizeEqualToSize(pass.size,size) && pass.parent == button.superview && now - pass.at < .25) return;
        if (!pass) {
            pass = [FBPButtonPass new];
            objc_setAssociatedObject(button,&passKey,pass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        pass.size = size; pass.at = now; pass.parent = button.superview;
    }
    FBPButtonLayout(button);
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
