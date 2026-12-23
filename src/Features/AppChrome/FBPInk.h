// The accent colour: Facebook's blue, everywhere it is used, in a colour that suits the
// wallpaper or one the person picked. Changed where Facebook makes its colours, so nothing
// is painted over while a screen is up.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
#define FBPInkMode @"chrome.ink.mode"      // "off", "auto", or a hue in degrees
#define FBPInkHue @"chrome.ink.hue"        // the one found for the wallpaper; 0 none
#define FBPTitleText @"chrome.title.text"  // in place of the "facebook" on top
void FBPInkStart(void);
void FBPInkRefresh(void);
// The hue to go with a picture, kept for the next start.
void FBPInkLearn(UIImage *poster);
UIColor *FBPInkMap(UIColor *color);
unsigned long long FBPInkHex(unsigned long long rgba);
BOOL FBPInkIsAccent(double hue);
UIColor *FBPInkAccent(void);               // nil while Facebook keeps its blue
// The name on top, over the hidden picture of the word.
void FBPTitleApply(UIView *logo);
#ifdef __cplusplus
}
#endif
