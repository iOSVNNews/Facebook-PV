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
NSDictionary<NSString *,NSData *> *FBPOwnFacesData(void);
void FBPOwnFacesReplace(NSDictionary<NSString *,NSData *> *faces);
void FBPFacesReady(void);                    // once, as the app starts
// The set's picture for a reaction by Facebook's number of it, in what Facebook hands such pictures
// round in; nil for its own. Asked on any thread.
id FBPFacesWrapped(NSInteger key, NSString *called, CGFloat side);      // called: Facebook's own word for it
void FBPFacesLikeGoing(id sender);           // a tap on a like button is handed on to Facebook
void FBPFacesLikeTapped(UIView *control);    // follows it frame by frame for a moment
void FBPFacesLikeButton(UIView *control);    // the filled thumb of a post that is liked
#ifdef __cplusplus
}
#endif
