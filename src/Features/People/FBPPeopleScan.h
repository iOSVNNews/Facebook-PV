#import "FBPPeopleStore.h"
#import <UIKit/UIKit.h>
// Opens Facebook's own list of friends, then of followers, then of those followed, and goes down
// each to its end, as a finger would. Nothing is asked of Facebook that the lists do not ask.
@interface FBPPeopleScanController : UIViewController
- (instancetype)initWithStore:(FBPPeopleStore *)store account:(NSString *)account session:(id)session done:(void (^)(NSString *report, BOOL whole))done;
@end
