#import <UIKit/UIKit.h>

@interface FBPWallpaperController : UITableViewController
@end

@interface FBPWallpaper : UIView
@property(nonatomic) BOOL preview;
- (void)activate;
+ (void)installURL:(NSURL *)URL video:(BOOL)video completion:(void (^)(BOOL))completion;
+ (void)removeMedia;
+ (void)refresh;
@end

#ifdef __cplusplus
extern "C" {
#endif
void FBPStartSurfaces(void);
BOOL FBPSettingsGlassEnabled(void);
BOOL FBPIsSettingsTable(UIView *view);
void FBPStyleSettingsTable(UITableView *table);
void FBPStyleSettingsRow(UITableViewCell *cell);
void FBPStyleSettingsTile(UIButton *tile, CGFloat radius, UIColor *base);
void FBPButtonLayout(UIButton *button);
void FBPResetButtons(void);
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
BOOL FBPVideoContrast(void);
void FBPScreenChanged(void);
void FBPViewerClosed(void);
// This view already carries a glass pane of ours.
BOOL FBPHasPane(UIView *view);
// A pull-to-refresh control, restyled as it stretches.
void FBPRefreshLayout(UIView *control);
// A sheet, popover, dialog or toast that lives outside the screens.
void FBPFloatingLayout(UIView *view);
BOOL FBPSurfaceGlass(void);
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
