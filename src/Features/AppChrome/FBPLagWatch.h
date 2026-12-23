// Who keeps the main thread busy. While the app is slow to answer, the place it stands in is
// noted: file + offset, never a name, a word or a number of the person's.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
void FBPLagWatchStart(void);
void FBPLagTurnBegan(double when);
void FBPLagTurnEnded(void);
void FBPLagPlace(NSString *screen, BOOL scrolling);
NSString *FBPLagText(void);                  // the whole tally so far, for the log
#ifdef __cplusplus
}
#endif
