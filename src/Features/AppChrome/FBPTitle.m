#import "FBPTitle.h"
#import "FBPInk.h"
#import "FBPPrefs.h"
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
    CAGradientLayer *_paint;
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
    }
    return self;
}
- (CGFloat)wide { return ceil([_label sizeThatFits:CGSizeMake(CGFLOAT_MAX,_size * 1.5)].width) + 2; }
- (void)setWords:(NSString *)words { _words = [words copy]; [self redraw]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _paint.frame = self.bounds;
    _label.frame = self.bounds;
    [CATransaction commit];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) { _state = nil; [self redraw]; } }   // an animation ends when its view leaves
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self redraw]; }
- (void)redraw {
    NSString *style = [FBPPrefs.shared stringForKey:FBPTitleStyle] ?: @"plain", *words = _words ?: @"";
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    BOOL still = UIAccessibilityIsReduceMotionEnabled() || NSProcessInfo.processInfo.lowPowerModeEnabled;
    NSArray<UIColor *> *colours = FBPTitleColours(dark);
    NSString *state = [NSString stringWithFormat:@"%@|%@|%@|%d%d|%.1f",words,style,colours,dark,still,_size];
    if ([state isEqualToString:_state]) return;
    _state = state;
    _label.font = [UIFont systemFontOfSize:_size weight:UIFontWeightHeavy];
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
    BOOL painted = blend || flow;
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
        _paint.colors = stops;
        _paint.startPoint = CGPointMake(flow ? -1 : 0,.5);
        _paint.endPoint = CGPointMake(1,.5);
        if (flow && !still) {
            CABasicAnimation *start = [CABasicAnimation animationWithKeyPath:@"startPoint"], *end = [CABasicAnimation animationWithKeyPath:@"endPoint"];
            start.fromValue = [NSValue valueWithCGPoint:CGPointMake(-1,.5)]; start.toValue = [NSValue valueWithCGPoint:CGPointMake(0,.5)];
            end.fromValue = [NSValue valueWithCGPoint:CGPointMake(1,.5)]; end.toValue = [NSValue valueWithCGPoint:CGPointMake(2,.5)];
            CAAnimationGroup *run = [CAAnimationGroup animation];
            run.animations = @[start,end];
            run.duration = 5;
            run.repeatCount = HUGE_VALF;
            run.removedOnCompletion = NO;
            [_paint addAnimation:run forKey:@"flow"];
        }
    } else {
        _paint.mask = nil;
        if (_label.superview != self) [self addSubview:_label];
    }
    _paint.hidden = !painted;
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
