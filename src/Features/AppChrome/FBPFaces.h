// The mod's own set of reaction faces, laid over Facebook's in the tray that opens on a long
// press. Only this phone draws them; what is sent stays the ordinary reaction.
#import <UIKit/UIKit.h>
#define FBPFacesSet @"chrome.faces.set"        // "1" to "4", or "off" for Facebook's own
@interface FBPFacesController : UITableViewController
@end
#ifdef __cplusplus
extern "C" {
#endif
void FBPFacesShow(id presenter);
#ifdef __cplusplus
}
#endif
