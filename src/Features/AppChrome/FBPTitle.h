// The word at the top of the feed: another name, another colour, several colours at once.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
#define FBPTitleText @"chrome.title.text"      // in place of "facebook"
#define FBPTitleStyle @"chrome.title.style"    // "plain", "solid", "blend", "flow", "cycle", "letters"
#define FBPTitleColour @"chrome.title.colour"  // "auto", "rainbow", "RRGGBB" or "RRGGBB,RRGGBB"
#define FBPTitleShine @"chrome.title.shine"    // glow, a glint running over it, stars
BOOL FBPTitleOwn(void);                        // a name or a colour of one's own is set
void FBPTitleApply(UIView *logo);              // over the hidden picture of the word
void FBPTitleRefresh(UIView *logo);            // after a setting changed
void FBPTitleScrolling(void);                  // a list moves under it: it holds still
NSArray<UIColor *> *FBPTitleColours(BOOL dark);
#ifdef __cplusplus
}
#endif
// The word itself, drawn in the colours chosen.
@interface FBPTitleView : UIView
@property(nonatomic,copy) NSString *words;
@property(nonatomic) CGFloat size;
- (void)redraw;                                // reads the settings anew
- (CGFloat)wide;
@end
