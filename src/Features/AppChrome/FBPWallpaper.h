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
void FBPListLayout(UIScrollView *list);
void FBPListDetached(UIScrollView *list);
void FBPBarLayout(UIView *bar);
BOOL FBPSurfaceGlass(void);
UIVisualEffect *FBPGlassMaterial(void);
#ifdef __cplusplus
}
#endif

#define FBPWallFile @"chrome.wall.file"
#define FBPWallDim @"chrome.wall.dim"
#define FBPWallEnabled @"chrome.wall.enabled"
#define FBPWallGlass @"chrome.wall.glass"
#define FBPWallCards @"chrome.wall.cards"
