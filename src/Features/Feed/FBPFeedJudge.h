// Whether a row of the feed is an ad or a suggestion, asked just before it is shown.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef NS_OPTIONS(NSUInteger, FBPRow) { FBPRowPlain = 0, FBPRowAd = 1, FBPRowSuggested = 2, FBPRowUnwanted = 4 };
FBPRow FBPJudgeRow(id _Nullable row);               // remembered with the row
void FBPJudgeAgain(void);                           // the settings or the rules have changed

/// While a row is looked at, the filter on Facebook's models has to let through what it would
/// otherwise take away, or there is nothing left to look at. It says here what it would have done.
BOOL FBPJudgeLooking(void);
void FBPJudgeNote(FBPRow what);
void FBPJudgePause(BOOL yes);                       // around the filter's own questions

/// Is there anything paid in this one model? No setting is asked.
BOOL FBPModelIsPaid(id _Nullable model);
#ifdef __cplusplus
}
#endif
