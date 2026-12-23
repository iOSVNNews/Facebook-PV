#import "FBPTitle.h"
#import "FBPInk.h"
#import "FBPExtras.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import <objc/runtime.h>

static UIColor *fromHex(NSString *hex) {
    unsigned value = 0;
    if (hex.length != 6 || ![[NSScanner scannerWithString:hex] scanHexInt:&value]) return nil;
    return [UIColor colorWithRed:((value >> 16) & 255) / 255. green:((value >> 8) & 255) / 255. blue:(value & 255) / 255. alpha:1];
}
static UIColor *turned(UIColor *color, CGFloat degrees, BOOL dark) {
    CGFloat h = 0, s = 0, b = 0, a = 0;
    [color getHue:&h saturation:&s brightness:&b alpha:&a];
    h = fmod(h + degrees / 360 + 1,1);
    return [UIColor colorWithHue:h saturation:MIN(1,MAX(dark ? .45 : .7,s)) brightness:dark ? MAX(.9,b) : MIN(.85,b) alpha:1];
}
NSArray<UIColor *> *FBPTitleColours(BOOL dark) {
    NSString *wish = [FBPPrefs.shared stringForKey:FBPTitleColour] ?: @"auto";
    if ([wish isEqualToString:@"rainbow"]) {
        NSMutableArray *all = [NSMutableArray array];
        for (NSNumber *hue in @[@0,@32,@52,@135,@195,@265,@320])
            [all addObject:[UIColor colorWithHue:hue.doubleValue / 360 saturation:dark ? .62 : .85 brightness:dark ? 1 : .82 alpha:1]];
        return all;
    }
    NSArray<NSString *> *own = [wish componentsSeparatedByString:@","];
    UIColor *first = fromHex(own.firstObject);
    if (first && own.count > 1 && fromHex(own[1])) return @[first,fromHex(own[1])];
    // One colour, picked or the app's accent: its neighbours go with it.
    if (first) return @[first,turned(first,38,dark),turned(first,-34,dark)];
    UIColor *base = turned(FBPInkAccent() ?: [UIColor colorWithRed:.16 green:.52 blue:1 alpha:1],0,dark);
    return @[base,turned(base,38,dark),turned(base,-34,dark)];
}

// The word moves on top of a bar of glass. At the full rate of the screen everything under it was
// drawn anew a hundred and twenty times a second, and the feed scrolled badly. Twenty-odd will do.
static void slowly(CAAnimation *a) { if (@available(iOS 15.0, *)) a.preferredFrameRateRange = CAFrameRateRangeMake(10,30,24); }
static NSHashTable<FBPTitleView *> *shown;

@implementation FBPTitleView {
    CGFloat _wide;
    CALayer *_glow;                                                    // pictures of the light round the word, one for a colour
    UILabel *_label;
    CAGradientLayer *_paint, *_sheen;
    UILabel *_stencil;                                                 // the word again, for the glint to run in
    NSArray<CALayer *> *_stars;
    NSString *_state;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        _size = 27;
        _label = [UILabel new];
        _label.adjustsFontSizeToFitWidth = YES;
        _label.minimumScaleFactor = .6;
        _label.lineBreakMode = NSLineBreakByTruncatingTail;
        _label.layer.contentsScale = UIScreen.mainScreen.scale;   // also while it is only a mask
        _paint = [CAGradientLayer layer];
        _paint.startPoint = CGPointMake(0,.5);
        _paint.endPoint = CGPointMake(1,.5);
        _glow = [CALayer layer];
        [self.layer addSublayer:_glow];
        [self.layer addSublayer:_paint];
        if (!shown) shown = NSHashTable.weakObjectsHashTable;
        [shown addObject:self];
        [self addSubview:_label];
        _stencil = [UILabel new];
        _stencil.adjustsFontSizeToFitWidth = YES;
        _stencil.minimumScaleFactor = .6;
        _stencil.lineBreakMode = NSLineBreakByTruncatingTail;
        _stencil.layer.contentsScale = UIScreen.mainScreen.scale;
        _sheen = [CAGradientLayer layer];
        UIColor *clear = [UIColor colorWithWhite:1 alpha:0];
        _sheen.colors = @[(id)clear.CGColor,(id)[UIColor colorWithWhite:1 alpha:.95].CGColor,(id)clear.CGColor];
        _sheen.mask = _stencil.layer; _sheen.zPosition = 5; _sheen.hidden = YES;
        [self.layer addSublayer:_sheen];
    }
    return self;
}
- (CGFloat)wide { return _wide > 0 ? _wide : (_wide = ceil([_label sizeThatFits:CGSizeMake(CGFLOAT_MAX,_size * 1.5)].width) + 2); }
- (void)setWords:(NSString *)words { _words = [words copy]; [self redraw]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _paint.frame = self.bounds;
    _label.frame = _stencil.frame = _sheen.frame = self.bounds;
    static const CGFloat spots[4][2] = {{.05,.26},{.36,.80},{.66,.20},{.96,.62}};
    CGFloat wide = MIN(self.bounds.size.width,self.wide);
    CGFloat small = self.wide > 0 ? MAX(.6,wide / self.wide) : 1;        // a long name is written smaller
    _glow.position = CGPointMake(wide / 2,self.bounds.size.height / 2);
    _glow.affineTransform = CGAffineTransformMakeScale(small,small);
    for (NSUInteger i = 0; i < _stars.count; i++) _stars[i].position = CGPointMake(wide * spots[i][0],self.bounds.size.height * spots[i][1]);
    [CATransaction commit];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) { _state = nil; [self redraw]; } }   // an animation ends when its view leaves
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self redraw]; }
// The glow behind the word, in its colours by turns; a glint that runs over it; four stars.
- (void)shineIn:(NSArray<UIColor *> *)colours moving:(BOOL)moving on:(BOOL)on {
    [_glow removeAllAnimations];
    [_sheen removeAllAnimations];
    for (CALayer *star in _stars) [star removeFromSuperlayer];
    _stars = nil;
    _sheen.hidden = !on || !moving;
    _glow.hidden = !on;
    if (!on) { _glow.contents = nil; return; }
    CGSize box = CGSizeMake(self.wide + 24,ceil(_size * 1.4) + 24);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 2; format.opaque = NO;
    UIGraphicsImageRenderer *paper = [[UIGraphicsImageRenderer alloc] initWithSize:box format:format];
    NSMutableArray *lights = [NSMutableArray array];
    for (UIColor *c in moving ? colours : @[colours.firstObject]) {
        NSShadow *light = [NSShadow new];
        light.shadowOffset = CGSizeZero; light.shadowBlurRadius = 9; light.shadowColor = c;
        NSDictionary *how = @{ NSFontAttributeName:_label.font, NSForegroundColorAttributeName:c, NSShadowAttributeName:light };
        CGSize size = [_words ?: @"" sizeWithAttributes:how];
        UIImage *image = [paper imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            for (int twice = 0; twice < 2; twice++) [self->_words ?: @"" drawAtPoint:CGPointMake((box.width - size.width) / 2,(box.height - size.height) / 2) withAttributes:how];
        }];
        [lights addObject:(id)image.CGImage];
    }
    _glow.bounds = (CGRect){CGPointZero,box};
    _glow.contents = lights.firstObject;
    _glow.opacity = .9;
    if (!moving) return;
    [lights addObject:lights.firstObject];
    CAKeyframeAnimation *tint = [CAKeyframeAnimation animationWithKeyPath:@"contents"];
    tint.values = lights; tint.calculationMode = kCAAnimationLinear; tint.duration = 1.3 * colours.count; tint.repeatCount = HUGE_VALF; tint.removedOnCompletion = NO;
    CAKeyframeAnimation *breath = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    breath.values = @[@.55,@1,@.55]; breath.duration = 2.4; breath.repeatCount = HUGE_VALF; breath.removedOnCompletion = NO;
    slowly(tint); slowly(breath);
    [_glow addAnimation:tint forKey:@"tint"]; [_glow addAnimation:breath forKey:@"breath"];
    // It crosses in under a second, and then rests.
    _sheen.startPoint = CGPointMake(-.45,.2); _sheen.endPoint = CGPointMake(-.05,.8);
    CAKeyframeAnimation *start = [CAKeyframeAnimation animationWithKeyPath:@"startPoint"], *end = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
    start.values = @[[NSValue valueWithCGPoint:CGPointMake(-.45,.2)],[NSValue valueWithCGPoint:CGPointMake(1.05,.2)],[NSValue valueWithCGPoint:CGPointMake(1.05,.2)]];
    end.values = @[[NSValue valueWithCGPoint:CGPointMake(-.05,.8)],[NSValue valueWithCGPoint:CGPointMake(1.45,.8)],[NSValue valueWithCGPoint:CGPointMake(1.45,.8)]];
    start.keyTimes = end.keyTimes = @[@0,@.36,@1];
    CAAnimationGroup *run = [CAAnimationGroup animation];
    run.animations = @[start,end]; run.duration = 2.6; run.repeatCount = HUGE_VALF; run.removedOnCompletion = NO;
    slowly(run); [_sheen addAnimation:run forKey:@"run"];
    static UIImage *glint;
    if (!glint) glint = [UIImage imageWithContentsOfFile:[NSBundle.fbp_resourceBundle pathForResource:@"face_spark@3x" ofType:@"png"] ?: @""];
    if (!glint) return;
    NSMutableArray *stars = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        CALayer *star = [CALayer layer];
        CGFloat side = _size * (i % 2 ? .44 : .60);
        star.contents = (id)glint.CGImage; star.bounds = CGRectMake(0,0,side,side); star.opacity = 0; star.zPosition = 6;
        CAKeyframeAnimation *see = [CAKeyframeAnimation animationWithKeyPath:@"opacity"], *grow = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"], *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
        see.values = @[@0,@1,@0,@0]; grow.values = @[@.2,@1.1,@.2,@.2]; turn.values = @[@0,@.5,@1,@1];
        see.keyTimes = grow.keyTimes = turn.keyTimes = @[@0,@.16,@.34,@1];
        CAAnimationGroup *wink = [CAAnimationGroup animation];
        wink.animations = @[see,grow,turn]; wink.duration = 2.6; wink.repeatCount = HUGE_VALF; wink.timeOffset = 2.6 - .62 * i; wink.removedOnCompletion = NO;
        slowly(wink); [star addAnimation:wink forKey:@"wink"];
        [self.layer addSublayer:star];
        [stars addObject:star];
    }
    _stars = stars;
}
- (void)redraw {
    NSString *style = [FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain", *words = _words ?: @"";
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL still = UIAccessibilityIsReduceMotionEnabled() || NSProcessInfo.processInfo.lowPowerModeEnabled || FBPLight();
    NSArray<UIColor *> *colours = FBPTitleColours(dark);
    BOOL cycle = [style isEqualToString:@"cycle"], shine = FBPEnabled(FBPTitleShine) && ![style isEqualToString:@"plain"];
    // Three neighbours are hardly a change: going round, the accent goes through every colour.
    if (cycle && [([FBPPrefs.shared stringForKey:FBPTitleColour] ?: @"auto") isEqualToString:@"auto"]) {
        NSMutableArray *all = [NSMutableArray array];
        for (int i = 0; i < 7; i++) [all addObject:turned(colours.firstObject,i * 360 / 7.,dark)];
        colours = all;
    }
    NSString *state = [NSString stringWithFormat:@"%@|%@|%@|%d%d%d|%.1f",words,style,colours,dark,still,shine,_size];
    if ([state isEqualToString:_state]) return;
    _state = state;
    _wide = 0;
    _label.font = [UIFont systemFontOfSize:_size weight:UIFontWeightHeavy];
    _stencil.font = _label.font; _stencil.text = words; _stencil.textColor = UIColor.blackColor;
    [_paint removeAnimationForKey:@"flow"];
    BOOL blend = [style isEqualToString:@"blend"], flow = [style isEqualToString:@"flow"];
    if ([style isEqualToString:@"letters"]) {
        NSMutableAttributedString *all = [[NSMutableAttributedString alloc] initWithString:words attributes:@{ NSFontAttributeName:_label.font }];
        __block NSUInteger n = 0;
        [words enumerateSubstringsInRange:NSMakeRange(0,words.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *one, NSRange range, NSRange around, BOOL *stop) {
            if ([one stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length)
                [all addAttribute:NSForegroundColorAttributeName value:colours[n++ % colours.count] range:range];
        }];
        _label.attributedText = all;
    } else {
        _label.attributedText = nil;
        _label.text = words;
        _label.textColor = [style isEqualToString:@"solid"] ? colours.firstObject : dark ? UIColor.whiteColor : FBPInkAccent() ?: [UIColor colorWithRed:.03 green:.4 blue:1 alpha:1];
    }
    BOOL painted = blend || flow || cycle;
    if (painted) {
        if (_label.superview == self) [_label removeFromSuperview];
        _label.textColor = UIColor.blackColor;
        _paint.mask = _label.layer;
        NSMutableArray *stops = [NSMutableArray array];
        for (UIColor *c in colours) [stops addObject:(id)c.CGColor];
        if (flow) {   // the same colours twice, and back to the first: it runs round without a seam
            [stops addObjectsFromArray:[stops copy]];
            [stops addObject:(id)colours.firstObject.CGColor];
        }
        if (cycle) {                                                   // the whole word turns from colour to colour
            NSMutableArray *turns = [NSMutableArray array];
            for (NSUInteger i = 0; i <= stops.count; i++) [turns addObject:@[stops[i % stops.count],stops[(i + 1) % stops.count]]];
            stops = turns.firstObject;
            if (!still) {
                CAKeyframeAnimation *round = [CAKeyframeAnimation animationWithKeyPath:@"colors"];
                round.values = turns; round.duration = MAX(3,1.3 * colours.count); round.repeatCount = HUGE_VALF; round.removedOnCompletion = NO;
                slowly(round); [_paint addAnimation:round forKey:@"flow"];
            }
        }
        _paint.colors = stops;
        _paint.startPoint = CGPointMake(flow ? -1 : 0,.5);
        _paint.endPoint = CGPointMake(1,.5);
        if (flow && !still) {
            CABasicAnimation *start = [CABasicAnimation animationWithKeyPath:@"startPoint"], *end = [CABasicAnimation animationWithKeyPath:@"endPoint"];
            start.fromValue = [NSValue valueWithCGPoint:CGPointMake(-1,.5)]; start.toValue = [NSValue valueWithCGPoint:CGPointMake(0,.5)];
            end.fromValue = [NSValue valueWithCGPoint:CGPointMake(1,.5)]; end.toValue = [NSValue valueWithCGPoint:CGPointMake(2,.5)];
            CAAnimationGroup *run = [CAAnimationGroup animation];
            run.animations = @[start,end];
            run.duration = 3.6;
            run.repeatCount = HUGE_VALF;
            run.removedOnCompletion = NO;
            slowly(run); [_paint addAnimation:run forKey:@"flow"];
        }
    } else {
        _paint.mask = nil;
        if (_label.superview != self) [self addSubview:_label];
    }
    _paint.hidden = !painted;
    [self shineIn:colours moving:!still on:shine];
    [self setNeedsLayout];
}
@end

static CFTimeInterval lastMove;
static BOOL held;
static void letGo(void) {
    double left = .3 - (CACurrentMediaTime() - lastMove);
    if (left > 0) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(left * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ letGo(); }); return; }
    held = NO;
    for (FBPTitleView *title in shown.allObjects) {
        CALayer *l = title.layer;
        if (l.speed != 0) continue;
        CFTimeInterval stopped = l.timeOffset;
        l.speed = 1; l.timeOffset = 0; l.beginTime = 0;
        l.beginTime = [l convertTime:CACurrentMediaTime() fromLayer:nil] - stopped;
    }
}
void FBPTitleScrolling(void) {
    lastMove = CACurrentMediaTime();
    if (held || !shown.count) return;
    held = YES;
    for (FBPTitleView *title in shown.allObjects) {
        CALayer *l = title.layer;
        if (l.speed == 0) continue;
        CFTimeInterval now = [l convertTime:CACurrentMediaTime() fromLayer:nil];
        l.speed = 0; l.timeOffset = now;
    }
    letGo();
}

BOOL FBPTitleOwn(void) {
    return [FBPPrefs.shared stringForKey:FBPTitleText].length > 0 || ![([FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain") isEqualToString:@"plain"];
}
static char titleKey;
void FBPTitleApply(UIView *logo) {
    UIView *host = logo.superview;
    if (!logo || !host) return;
    NSString *text = [[FBPPrefs.shared stringForKey:FBPTitleText] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *style = [FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain";
    // Facebook's own picture of the word can only be white: in colour it is written anew.
    if (!text.length && ![style isEqualToString:@"plain"]) text = @"facebook";
    FBPTitleView *title = objc_getAssociatedObject(logo,&titleKey);
    if (!text.length) {
        if (!title) return;
        [title removeFromSuperview];
        objc_setAssociatedObject(logo,&titleKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        logo.alpha = 1;
        return;
    }
    if (!title) {
        title = [FBPTitleView new];
        title.isAccessibilityElement = YES;
        title.accessibilityTraits = UIAccessibilityTraitHeader;
        objc_setAssociatedObject(logo,&titleKey,title,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (logo.alpha > .01) logo.alpha = 0;
    if (title.superview != host) [host addSubview:title];
    CGFloat high = MAX(24,logo.bounds.size.height), size = MIN(28,high * .96);
    if (fabs(title.size - size) > .5) title.size = size;
    if (![title.words isEqualToString:text]) { title.words = text; title.accessibilityLabel = text; }
    // Room up to the first button at the right, whatever its wrappers.
    UIWindow *w = logo.window;
    CGFloat left = [logo convertPoint:CGPointZero toView:w].x, room = w ? w.bounds.size.width * .56 - left : 160;
    CGRect at = CGRectMake(logo.frame.origin.x,CGRectGetMidY(logo.frame) - (high + 8) / 2,MIN(MAX(60,room),title.wide),high + 8);
    if (!CGRectEqualToRect(title.frame,at)) title.frame = at;
    for (UIView *up = host; up && up.bounds.size.height < 90 && up.bounds.size.width < at.size.width + at.origin.x; up = up.superview)
        if (up.clipsToBounds) up.clipsToBounds = NO;
}
void FBPTitleRefresh(UIView *logo) {
    [(FBPTitleView *)objc_getAssociatedObject(logo,&titleKey) redraw];
    FBPTitleApply(logo);
}
