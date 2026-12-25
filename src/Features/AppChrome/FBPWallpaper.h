#import <UIKit/UIKit.h>

@interface FBPWallpaperController : UITableViewController
@end

@interface FBPWallpaper : UIView
@property(nonatomic) BOOL preview;
- (void)activate;
+ (void)installURL:(NSURL *)URL video:(BOOL)video completion:(void (^)(BOOL))completion;
+ (void)removeMedia;
+ (NSURL *)mediaURL;       // the wallpaper in use, or nil
+ (void)refresh;
+ (void)scrolling;   // a list moves: the film stands still for that long
@end

// System glass with a light shade of ours on it, none of it the glass's own tint.
@interface FBPShadedGlass : UIVisualEffectView
@end

#ifdef __cplusplus
extern "C" {
#endif
void FBPStartSurfaces(void);
// The page with a wallpaper of its own beneath it, or the page as it is when there is no wallpaper.
UIView *FBPWalledPage(UIView *page);
BOOL FBPSettingsGlassEnabled(void);
BOOL FBPIsSettingsTable(UIView *view);
void FBPStyleSettingsBar(UINavigationBar *bar);
// The mod's own rounded pane; the shade makes words on it easier to read.
UIView *FBPGlassPlate(CGFloat radius, UIEdgeInsets margin, CGFloat shade);
UIVisualEffect *FBPReadableMaterial(void);   // blurs what is behind it
void FBPStyleSettingsTable(UITableView *table);
void FBPStyleSettingsRow(UITableViewCell *cell);
void FBPStyleSettingsTile(UIButton *tile, CGFloat radius, UIColor *base);
void FBPButtonLayout(UIButton *button);
// The same from the button's own layout, where most calls change nothing.
void FBPButtonLaidOut(UIButton *button);
BOOL FBPButtonStyled(UIButton *button);
// The one colour a picture comes down to.
UIColor *FBPImageTone(UIImage *image);
void FBPResetButtons(void);
// Round glass behind one of the mod's own buttons (Reels: eye, download, PiP).
void FBPRoundButton(UIButton *button);
UIButtonConfiguration *FBPButtonConfiguration(UIButton *button, UIButtonConfiguration *requested);
BOOL FBPButtonAcceptImage(UIButton *button, UIImage *image, UIControlState key);
UIColor *FBPButtonFill(UIButton *button, UIColor *requested);
CGColorRef FBPButtonLayerFill(CALayer *layer, CGColorRef requested);
UIColor *FBPSurfaceFill(UIView *view, UIColor *requested);
void FBPListLayout(UIScrollView *list);
void FBPListDetached(UIScrollView *list);
void FBPBarLayout(UIView *bar);
// Suspend expensive decoration and video during media transitions.
BOOL FBPViewerActive(void);
void FBPViewerVisibility(UIViewController *controller, BOOL visible);
// A page of the mod's own that covers the screen: no glass is looked for and no film runs behind it.
void FBPQuietScreen(UIViewController *controller, BOOL quiet);
BOOL FBPVideoContrast(void);
void FBPScreenChanged(UIViewController *controller);
void FBPScreenComing(UIViewController *controller);   // before the first frame it is seen in
void FBPMounted(UIView *root);                        // something was put into it
void FBPHostLaidOut(UIView *host);                    // the contents of a row or a page were put in
void FBPViewerClosed(void);
// For the log: something of `v` came and went, counted on `counted`; the fourth time in a moment is written down.
void FBPFlipped(UIView *counted, UIView *v, UIView *host, NSString *what);
// This view already carries a glass pane of ours.
BOOL FBPHasPane(UIView *view);
// Glass for a card of the mod's own, in the menu.
void FBPCardGlass(UIView *view);
// A post is about to be written: dress the screen as it comes up.
void FBPComposerOpening(UIViewController *controller);
void FBPComposerLaidOut(UIView *composer);
// A pull-to-refresh control, restyled as it stretches.
void FBPRefreshLayout(UIView *control);
// A sheet, popover, dialog or toast that lives outside the screens.
void FBPFloatingLayout(UIView *view);
// The plate of a sheet of choices, each time it is laid out.
void FBPSheetLayout(UIView *plate);
void FBPSurfaceArrived(UIView *page);       // a page of components was put on the screen
void FBPStoryChrome(UIView *root);          // the buttons that lie over a story
void FBPEmojiFace(UIView *words);           // a line that is one emoji: the chosen set's face in its place
void FBPEmojiChanged(CALayer *words);       // other words were put where such a face is
BOOL FBPSurfaceGlass(void);
void FBPNoteBubble(UIView *bubble);
void FBPDockedBar(UIView *bar);
BOOL FBPReplyBar(UIView *bar);
void FBPPlateButton(UIView *control);
BOOL FBPFloatsFree(UIView *v);                         // hangs over a list that scrolls beneath it
BOOL FBPAccentPainted(UIColor *color, UIView *v);      // Facebook's blue, or the colour put in its place
UIColor *FBPLineFill(UIView *line, UIColor *requested);
NSString *FBPPlateWhy(UIView *control);        // for the log: what a button is made of
NSString *FBPButtonWhy(UIButton *button);      // for the log: why it is, or is not, glass
BOOL FBPLiquidLS(void);
void FBPLSRim(UIView *pane);         // its thin bright edge, or none when it is off
CGFloat FBPLSRadius(CGFloat radius, CGFloat height);
NSString *FBPSurfaceWhy(UIView *view);       // for the log
UIVisualEffect *FBPGlassMaterial(void);
#ifdef __cplusplus
}
#endif

#define FBPWallFile @"chrome.wall.file"
#define FBPWallContrast @"chrome.wall.videoContrast"
#define FBPWallDim @"chrome.wall.dim"
#define FBPWallEnabled @"chrome.wall.enabled"
#define FBPWallGlass @"chrome.wall.glass"
#define FBPWallCards @"chrome.wall.cards"
#define FBPWallLS @"chrome.wall.ls"             // glass in the look of LSNguyen's ZaloLiquidGlass
