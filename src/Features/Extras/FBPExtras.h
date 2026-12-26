// The page "Tiện ích": a light mode, looks for the seasons, a lock, a daily limit, reading and
// keeping posts, ready-made replies, and a book of the comments under one's own posts.
#import <UIKit/UIKit.h>
#define FBPKeyLight @"extras.light"              // "auto", "on", "off"
#define FBPKeySeason @"extras.season"            // "auto", "noel", "tet", "dao", "off"
#define FBPKeyPetalsDao @"extras.season.dao"     // which petals; both: mixed
#define FBPKeyPetalsMai @"extras.season.mai"
extern double FBPPetalsFall(UIView *view, BOOL dao, BOOL mai);       // seconds until the last one is down, 0: no pictures
#define FBPKeySeasonSkip @"extras.season.skip"   // the season somebody chose other faces in
#define FBPKeyLock @"extras.lock"                // "off", or the seconds away after which it locks
#define FBPKeyLimit @"extras.limit"              // "off", or minutes a day
#define FBPKeyReader @"extras.reader"
#define FBPKeyTapCopy @"extras.tapcopy"
#define FBPKeyPhrases @"extras.phrases"          // JSON, a list of strings
#define FBPKeyBook @"extras.book"
#ifdef __cplusplus
extern "C" {
#endif
void FBPExtrasStart(void);                       // as the app is launched
// 0: everything runs. 1: no film, nothing moves. 2: no glass either. Asked on any thread.
int FBPLight(void);
void FBPLightStart(void);
// The set of faces of the season, or nil. Asked on any thread.
NSString *FBPSeason(void);
void FBPSeasonOverruled(void);                   // other faces were picked meanwhile
void FBPSeasonStart(void);
void FBPSeasonTry(void);                         // shown at once, whatever the date
void FBPLockStart(void);
BOOL FBPLocked(void);
void FBPLockChoose(NSString *value, dispatch_block_t done);      // asks for the face first
void FBPLockTry(void);                           // the cover, once
void FBPLimitStart(void);
double FBPUsed(NSInteger daysAgo);               // seconds
void FBPReaderStart(void);
void FBPReaderTry(void);                         // its page, with a few words of its own
void FBPTapCopyAttach(UIWindow *window);         // two taps on words copy them
NSArray<NSString *> *FBPPhrases(void);
void FBPBookModel(id model);                     // comments of a post are about to be shown
void FBPBookRows(UIViewController *page);        // a row of them has come up
NSUInteger FBPBookCount(void);
NSUInteger FBPSavedCount(void);
UIViewController *FBPTopPage(void);
#ifdef __cplusplus
}
#endif
@interface FBPLimitController : UITableViewController
@end
@interface FBPSavedController : UITableViewController
@end
@interface FBPPhrasesController : UITableViewController
@end
@interface FBPBookController : UITableViewController
@end
