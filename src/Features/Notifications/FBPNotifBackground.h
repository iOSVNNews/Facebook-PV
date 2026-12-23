#pragma once
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Looks through Facebook's own notifications list while the app is in the background.
/// `why` only goes to the log.
void FBPNotifBackgroundCheck(NSString *why);

/// YES while a list that comes in belongs to such a look, and not to somebody opening the app.
BOOL FBPNotifChecking(void);
/// Marks the start of one. A push that woke the app counts as well.
void FBPNotifCheckBegan(void);
/// A list came back from the network, with this many worth showing.
void FBPNotifCheckAnswered(NSUInteger shown);

/// How far back a notification may have been sent and still be new to the user, in seconds:
/// since the app was last left, at least a quarter of an hour, at most twelve hours.
NSTimeInterval FBPNotifWindow(void);

/// The last look that brought an answer, or nil.
NSDate *FBPNotifLastCheck(void);

/// In FBPNotifClientSync.xm: asks the list to load. NO when there is nothing to ask with.
BOOL FBPNotifAskList(void);

#ifdef __cplusplus
}
#endif
