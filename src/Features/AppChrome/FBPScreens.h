// What each screen is made of, and where the time goes: for the log a person sends when
// something looks wrong or the app is slow. Class names, sizes and colours only, never a
// word, a name or a picture from the screen.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
void FBPScreensStart(void);
void FBPScreensAppeared(UIViewController *vc);
void FBPFramesScrolled(void);                          // how smoothly a list moves, for the log
void FBPScreensScrolled(UIScrollView *list);
void FBPScreensFloated(UIView *panel);       // a sheet, popover, dialog or toast
void FBPScreensPressed(UIControl *button, SEL action, id target);
void FBPScreensNote(NSString *what);         // something worth writing down that is no screen of its own
// Around the mod's own work on the main thread, so the log can tell its share.
double FBPCostBegin(void);
void FBPCostEnd(double began);
NSString *FBPScreensText(void);              // also starts afresh: the next visits are written down anew
#ifdef __cplusplus
}
#endif
