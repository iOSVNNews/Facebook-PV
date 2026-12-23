// Posts that carry one of the user's words, or come from one of the names, stay out of the feed.
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
BOOL FBPFeedWordsAny(void);            // is there anything to look for; asked for every model
BOOL FBPFeedWordsHit(id edge);         // a row of the feed, asked on Facebook's threads
NSUInteger FBPFeedWordsCount(void);
#ifdef __cplusplus
}
#endif
@interface FBPFeedWordsController : UITableViewController
@end
