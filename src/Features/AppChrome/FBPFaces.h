// The mod's own set of reaction faces, laid over Facebook's in the tray that opens on a long
// press. Only this phone draws them; what is sent stays the ordinary reaction.
#import <UIKit/UIKit.h>
#define FBPFacesSet @"chrome.faces.set"        // "1" to "10", "own" for the person's pictures, "off" for Facebook's
#define FBPFacesFill @"chrome.faces.fill"      // the set that fills in where an own picture is missing
@interface FBPFacesController : UITableViewController
@end
#ifdef __cplusplus
extern "C" {
#endif
void FBPFacesShow(id presenter);
void FBPFacesReady(void);                    // once, as the app starts
#ifdef __cplusplus
}
#endif
