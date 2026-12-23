// What each screen is made of, and where the time goes: for the log a person sends when
// something looks wrong or the app is slow. Class names, sizes and colours only, never a
// word, a name or a picture from the screen.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
void FBPScreensStart(void);
void FBPScreensAppeared(UIViewController *vc);
void FBPScreensScrolled(UIScrollView *list);
// Around the mod's own work on the main thread, so the log can tell its share.
double FBPCostBegin(void);
void FBPCostEnd(double began);
NSString *FBPScreensText(void);              // also starts afresh: the next visits are written down anew
#ifdef __cplusplus
}
#endif
