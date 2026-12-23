// The accent colour: Facebook's blue, everywhere it is used, in a colour that suits the
// wallpaper or one the person picked. Changed where Facebook makes its colours, so nothing
// is painted over while a screen is up.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
#define FBPInkMode @"chrome.ink.mode"      // "off", "auto", or a hue in degrees
#define FBPInkHue @"chrome.ink.hue"        // the one found for the wallpaper; 0 none
void FBPInkStart(void);
void FBPInkRefresh(void);
// The hue to go with a picture, kept for the next start.
void FBPInkLearn(UIImage *poster);
UIColor *FBPInkMap(UIColor *color, BOOL dark);
unsigned long long FBPInkHex(unsigned long long rgba, BOOL dark);
BOOL FBPInkIsAccent(double hue);
UIColor *FBPInkAccent(void);               // nil while Facebook keeps its blue
#ifdef __cplusplus
}
#endif
