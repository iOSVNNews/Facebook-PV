#import "FBPTitle.h"
#import "FBPInk.h"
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

@implementation FBPTitleView {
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
        [self.layer addSublayer:_paint];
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
- (CGFloat)wide { return ceil([_label sizeThatFits:CGSizeMake(CGFLOAT_MAX,_size * 1.5)].width) + 2; }
- (void)setWords:(NSString *)words { _words = [words copy]; [self redraw]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _paint.frame = self.bounds;
    _label.frame = _stencil.frame = _sheen.frame = self.bounds;
    static const CGFloat spots[4][2] = {{.05,.26},{.36,.80},{.66,.20},{.96,.62}};
    CGFloat wide = MIN(self.bounds.size.width,self.wide);
    for (NSUInteger i = 0; i < _stars.count; i++) _stars[i].position = CGPointMake(wide * spots[i][0],self.bounds.size.height * spots[i][1]);
    [CATransaction commit];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) { _state = nil; [self redraw]; } }   // an animation ends when its view leaves
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self redraw]; }
// The glow behind the word, in its colours by turns; a glint that runs over it; four stars.
- (void)shineIn:(NSArray<UIColor *> *)colours moving:(BOOL)moving on:(BOOL)on {
    [self.layer removeAnimationForKey:@"glow"];
    [_sheen removeAllAnimations];
    for (CALayer *star in _stars) [star removeFromSuperlayer];
    _stars = nil;
    _sheen.hidden = !on || !moving;
    self.layer.shadowOpacity = on ? .85 : 0;
    if (!on) return;
    self.layer.shadowOffset = CGSizeZero;
    self.layer.shadowRadius = 5;
    self.layer.shadowColor = colours.firstObject.CGColor;
    if (!moving) return;
    NSMutableArray *round = [NSMutableArray array];
    for (UIColor *c in colours) [round addObject:(id)c.CGColor];
    [round addObject:round.firstObject];
    CAKeyframeAnimation *tint = [CAKeyframeAnimation animationWithKeyPath:@"shadowColor"], *breath = [CAKeyframeAnimation animationWithKeyPath:@"shadowRadius"];
    tint.values = round; tint.duration = 1.1 * colours.count; tint.repeatCount = HUGE_VALF;
    breath.values = @[@3.5,@8,@3.5]; breath.duration = 2.2; breath.repeatCount = HUGE_VALF;
    CAAnimationGroup *glow = [CAAnimationGroup animation];
    glow.animations = @[tint,breath]; glow.duration = 1.1 * colours.count * 20; glow.repeatCount = HUGE_VALF; glow.removedOnCompletion = NO;
    [self.layer addAnimation:glow forKey:@"glow"];
    // It crosses in under a second, and then rests.
    _sheen.startPoint = CGPointMake(-.45,.2); _sheen.endPoint = CGPointMake(-.05,.8);
    CAKeyframeAnimation *start = [CAKeyframeAnimation animationWithKeyPath:@"startPoint"], *end = [CAKeyframeAnimation animationWithKeyPath:@"endPoint"];
    start.values = @[[NSValue valueWithCGPoint:CGPointMake(-.45,.2)],[NSValue valueWithCGPoint:CGPointMake(1.05,.2)],[NSValue valueWithCGPoint:CGPointMake(1.05,.2)]];
    end.values = @[[NSValue valueWithCGPoint:CGPointMake(-.05,.8)],[NSValue valueWithCGPoint:CGPointMake(1.45,.8)],[NSValue valueWithCGPoint:CGPointMake(1.45,.8)]];
    start.keyTimes = end.keyTimes = @[@0,@.36,@1];
    CAAnimationGroup *run = [CAAnimationGroup animation];
    run.animations = @[start,end]; run.duration = 2.6; run.repeatCount = HUGE_VALF; run.removedOnCompletion = NO;
    [_sheen addAnimation:run forKey:@"run"];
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
        [star addAnimation:wink forKey:@"wink"];
        [self.layer addSublayer:star];
        [stars addObject:star];
    }
    _stars = stars;
}
- (void)redraw {
    NSString *style = [FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain", *words = _words ?: @"";
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL still = UIAccessibilityIsReduceMotionEnabled() || NSProcessInfo.processInfo.lowPowerModeEnabled;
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
                [_paint addAnimation:round forKey:@"flow"];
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
            [_paint addAnimation:run forKey:@"flow"];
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
