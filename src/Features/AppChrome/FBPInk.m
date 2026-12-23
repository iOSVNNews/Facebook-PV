#import "FBPInk.h"
#import "FBPExtras.h"
#import "FBPInkCore.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <objc/runtime.h>
#import <stdatomic.h>

// Colours are asked for on every thread: one number, read at once. Below zero: leave them.
static _Atomic int inkHue = -1;
// With a wallpaper the grey plates of buttons let it through. Changed where Facebook keeps its
// colours: whatever draws the plate, a view, a shape or the graphics chip, gets it that way.
// Going from view to view missed the tiles under a new post three times over.
static _Atomic bool openPlates;
static const unsigned char kPlate = 0x21;      // white, 13 of 100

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
void FBPInkRefresh(void) {
    atomic_store(&inkHue,wantedHue());
    atomic_store(&openPlates,FBPEnabled(FBPWallEnabled) && FBPEnabled(FBPWallGlass) && FBPLight() < 2 && [FBPPrefs.shared stringForKey:FBPWallFile].length > 0);
}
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
static BOOL plateGrey(int r, int g, int b) {
    int hi = MAX(r,MAX(g,b)), lo = MIN(r,MIN(g,b));
    return hi >= 0x31 && hi <= 0x40 && hi - lo <= 5;   // darker is the page, lighter a menu that floats
}
UIColor *FBPInkMap(UIColor *color, BOOL dark) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    BOOL plates = dark && atomic_load_explicit(&openPlates,memory_order_relaxed);
    if ((atomic_load_explicit(&inkHue,memory_order_relaxed) < 0 && !plates) || ![color getRed:&r green:&g blue:&b alpha:&a] || a < .02) return color;
    if (plates && a > .99 && plateGrey((int)lround(r * 255),(int)lround(g * 255),(int)lround(b * 255))) return [UIColor colorWithWhite:1 alpha:kPlate / 255.];
    PVRGB c = {(float)r,(float)g,(float)b};
    return inkTurn(&c,NO) ? [UIColor colorWithRed:c.r green:c.g blue:c.b alpha:a] : color;
}
// An entry of Facebook's palette: 0xRRGGBBAA.
unsigned long long FBPInkHex(unsigned long long hex, BOOL dark) {
    if (dark && atomic_load_explicit(&openPlates,memory_order_relaxed)) {
        if (hex <= 0xffffffffULL && (hex & 0xff) == 0xff && plateGrey((int)(hex >> 24) & 255,(int)(hex >> 16) & 255,(int)(hex >> 8) & 255)) return 0xffffff00ULL | kPlate;
        if (hex == 0x10101199ULL) return 0x10101100ULL;   // the gaps between the parts of a feed
    }
    if (hex > 0xffffffffULL || (hex & 0xff) < 6) return hex;
    PVRGB c = {((hex >> 24) & 255) / 255.f,((hex >> 16) & 255) / 255.f,((hex >> 8) & 255) / 255.f};
    if (!inkTurn(&c,(hex & 0xff) > 150)) return hex;
    unsigned long long r = (unsigned long long)lroundf(c.r * 255), g = (unsigned long long)lroundf(c.g * 255), b = (unsigned long long)lroundf(c.b * 255);
    return r << 24 | g << 16 | b << 8 | (hex & 0xff);
}
UIColor *FBPInkAccent(void) {
    return atomic_load(&inkHue) < 0 ? nil : FBPInkMap([UIColor colorWithRed:.27 green:.60 blue:1 alpha:1],NO);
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
