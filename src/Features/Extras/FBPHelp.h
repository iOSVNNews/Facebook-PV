// "Hỏi đáp" and "Báo lỗi": answers carried by the dylib, and a report that goes to iOSVN when, and
// only when, somebody presses send, after having been able to read all of it.
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
#ifdef __cplusplus
extern "C" {
#endif
// By the settings, which know the pages: "reels", "setting", "wall"… nil when there is none.
UIViewController *FBPSettingsPage(NSString *name, NSString *_Nullable *_Nullable title);
#ifdef __cplusplus
}
#endif
@interface FBPHelpController : UITableViewController
@end
@interface FBPReportController : UITableViewController
@end
NS_ASSUME_NONNULL_END
