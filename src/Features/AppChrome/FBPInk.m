#import "FBPInk.h"
#import "FBPInkCore.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <objc/runtime.h>
#import <stdatomic.h>

// Colours are asked for on every thread: one number, read at once. Below zero: leave them.
static _Atomic int inkHue = -1;

static int wantedHue(void) {
    NSString *mode = [FBPPrefs.shared stringForKey:FBPInkMode] ?: @"auto";
    if ([mode isEqualToString:@"off"]) return -1;
    if ([mode isEqualToString:@"auto"]) {
        int hue = (int)[FBPPrefs.shared doubleForKey:FBPInkHue];
        return hue > 0 && FBPEnabled(FBPWallEnabled) ? hue : -1;
    }
    int hue = mode.intValue;
    return hue > 0 && hue <= 360 ? hue : -1;
}
void FBPInkRefresh(void) { atomic_store(&inkHue,wantedHue()); }
void FBPInkStart(void) {
    FBPInkRefresh();
    [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:nil
                                                usingBlock:^(__unused NSNotification *note) { FBPInkRefresh(); }];
    FBPTraceLine(@"ink: hue=%d",atomic_load(&inkHue));
}
BOOL FBPInkIsAccent(double hue) {
    int mine = atomic_load(&inkHue);
    double off = mine < 0 ? 180 : fabs(hue - mine);
    return (hue > 203 && hue < 230) || MIN(off,360 - off) < 12;
}

// Facebook's blue in another hue, as light or dark as it was, so white words on a button and
// blue words on the page are read as well as before.
static BOOL inkTurn(PVRGB *color, BOOL greys) {
    int hue = atomic_load_explicit(&inkHue,memory_order_relaxed);
    return hue >= 0 && pvTurnBlue(color,(float)hue,greys);
}
UIColor *FBPInkMap(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (atomic_load_explicit(&inkHue,memory_order_relaxed) < 0 || ![color getRed:&r green:&g blue:&b alpha:&a] || a < .02) return color;
    PVRGB c = {(float)r,(float)g,(float)b};
    return inkTurn(&c,NO) ? [UIColor colorWithRed:c.r green:c.g blue:c.b alpha:a] : color;
}
// An entry of Facebook's palette: 0xRRGGBBAA.
unsigned long long FBPInkHex(unsigned long long hex) {
    if (hex > 0xffffffffULL || (hex & 0xff) < 6) return hex;
    PVRGB c = {((hex >> 24) & 255) / 255.f,((hex >> 16) & 255) / 255.f,((hex >> 8) & 255) / 255.f};
    if (!inkTurn(&c,(hex & 0xff) > 150)) return hex;
    unsigned long long r = (unsigned long long)lroundf(c.r * 255), g = (unsigned long long)lroundf(c.g * 255), b = (unsigned long long)lroundf(c.b * 255);
    return r << 24 | g << 16 | b << 8 | (hex & 0xff);
}
UIColor *FBPInkAccent(void) {
    return atomic_load(&inkHue) < 0 ? nil : FBPInkMap([UIColor colorWithRed:.27 green:.60 blue:1 alpha:1]);
}

void FBPInkLearn(UIImage *poster) {
    CGImageRef image = poster.CGImage;
    if (!image) return;
    enum { side = 40 };
    unsigned char *px = calloc(side * side,4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = px ? CGBitmapContextCreate(px,side,side,8,side * 4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast) : NULL;
    if (c) CGContextDrawImage(c,CGRectMake(0,0,side,side),image);
    if (c) {
        float h, s, l;
        pvToHSL(pvPickInk(px,side * side,1,0,-1),&h,&s,&l);
        int hue = (int)lroundf(h);
        if (hue <= 0) hue = 360;
        // Next to Facebook's own blue there is nothing to change.
        if (hue > 203 && hue < 230) hue = 0;
        [FBPPrefs.shared setDouble:hue forKey:FBPInkHue];
    }
    CGContextRelease(c); CGColorSpaceRelease(space); free(px);
    FBPInkRefresh();
}

#pragma mark - The name on top

static char titleKey;
void FBPTitleApply(UIView *logo) {
    UIView *host = logo.superview;
    if (!logo || !host) return;
    NSString *text = [[FBPPrefs.shared stringForKey:FBPTitleText] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    UILabel *label = objc_getAssociatedObject(logo,&titleKey);
    if (!text.length) {
        if (!label) return;
        [label removeFromSuperview];
        objc_setAssociatedObject(logo,&titleKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        logo.alpha = 1;
        return;
    }
    if (!label) {
        label = [UILabel new];
        label.userInteractionEnabled = NO;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .6;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.accessibilityTraits = UIAccessibilityTraitHeader;
        objc_setAssociatedObject(logo,&titleKey,label,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (logo.alpha > .01) logo.alpha = 0;
    if (label.superview != host) [host addSubview:label];
    CGFloat high = MAX(24,logo.bounds.size.height);
    if (![label.text isEqualToString:text] || fabs(label.tag - high) > 1) {
        label.text = text;
        label.tag = (NSInteger)high;
        label.font = [UIFont systemFontOfSize:MIN(28,high * .96) weight:UIFontWeightHeavy];
    }
    BOOL dark = logo.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *color = dark ? UIColor.whiteColor : (FBPInkMap([UIColor colorWithRed:.03 green:.4 blue:1 alpha:1]));
    if (![label.textColor isEqual:color]) label.textColor = color;
    // Room up to the first button at the right, whatever its wrappers.
    UIWindow *w = logo.window;
    CGFloat left = [logo convertPoint:CGPointZero toView:w].x, room = w ? w.bounds.size.width * .56 - left : 160;
    CGSize fit = [label sizeThatFits:CGSizeMake(CGFLOAT_MAX,high)];
    CGRect at = CGRectMake(logo.frame.origin.x,CGRectGetMidY(logo.frame) - (high + 8) / 2,MIN(MAX(60,room),ceil(fit.width) + 2),high + 8);
    if (!CGRectEqualToRect(label.frame,at)) label.frame = at;
    for (UIView *up = host; up && up.bounds.size.height < 90 && up.bounds.size.width < at.size.width + at.origin.x; up = up.superview)
        if (up.clipsToBounds) up.clipsToBounds = NO;
}
