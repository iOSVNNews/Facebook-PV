// UIKit integration fixture. Only synthetic content and host views.
#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <AVFoundation/AVFoundation.h>
NSString *FBPLocalizedString(NSString *key) { return key; }

static void result(NSString *s) {
    [s writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/result"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
#define CHECK(x) if (!(x)) { result([NSString stringWithFormat:@"FAIL line %d: %s",__LINE__,#x]); return; }
static void later(double seconds, dispatch_block_t block) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),block);
}

@interface FBNewsFeedViewController : UIViewController <UITableViewDataSource>
@end
@implementation FBNewsFeedViewController
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section { return 40; }
- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"row"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"row"];
    UIBackgroundConfiguration *bg = [UIBackgroundConfiguration clearConfiguration];
    bg.backgroundColor = UIColor.whiteColor;
    cell.backgroundConfiguration = bg;
    return cell;
}
@end

static void run(UIWindow *window) {
    NSLog(@"Simulator runtime iOS %@", UIDevice.currentDevice.systemVersion);
    FBPPrefs *p = FBPPrefs.shared;
    [p resetToDefaults];
    FBPStartSurfaces();
    UIView *root = window.rootViewController.view;
    UITableView *list = [[UITableView alloc] initWithFrame:root.bounds style:UITableViewStylePlain];
    list.dataSource = (FBNewsFeedViewController *)window.rootViewController;
    list.rowHeight = 85;
    [root addSubview:list];
    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    UICollectionView *grid = [[UICollectionView alloc] initWithFrame:root.bounds collectionViewLayout:layout];
    [root insertSubview:grid belowSubview:list];
    UICollectionView *carousel = [[UICollectionView alloc] initWithFrame:root.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    carousel.pagingEnabled = YES;
    [root insertSubview:carousel belowSubview:grid];
    [list reloadData]; [list layoutIfNeeded];
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0,55,root.bounds.size.width,53)];
    [root addSubview:bar];
    bar.backgroundColor = UIColor.whiteColor;
    UIButton *button = [[UIButton alloc] initWithFrame:CGRectMake(10,10,42,32)];
    [bar addSubview:button];
    FBPBarLayout(bar); FBPListLayout(list);
    CHECK(!list.backgroundView && bar.subviews.count == 1);
    [p setBool:YES forKey:FBPWallGlass];
    [p commit];
    for (int i=0;i<100;++i) { FBPBarLayout(bar); FBPListLayout(list); }
    CHECK(bar.subviews.count == 2 && !bar.subviews.firstObject.userInteractionEnabled);
    CHECK([bar hitTest:CGPointMake(22,25) withEvent:nil] == button);
    CHECK([FBPGlassMaterial() isKindOfClass:NSClassFromString(@"UIGlassEffect")]);
    UIEdgeInsets before = list.contentInset;
    later(.25,^{
        UITableViewCell *cell = list.visibleCells.firstObject;
        CHECK([cell.backgroundConfiguration.backgroundColor isEqual:UIColor.clearColor]);
        for (int i=0;i<100;i++) FBPListLayout(list);
        later(.2,^{
            [p setBool:NO forKey:FBPWallGlass];
            [p commit];
            CHECK([cell.backgroundConfiguration.backgroundColor isEqual:UIColor.whiteColor]);
            CHECK(bar.subviews.count == 1 && [bar.backgroundColor isEqual:UIColor.whiteColor]);
            CHECK(UIEdgeInsetsEqualToEdgeInsets(before,list.contentInset));
            NSURL *pic = [NSBundle.mainBundle URLForResource:@"test" withExtension:@"png"];
            [FBPWallpaper installURL:pic video:NO completion:^(BOOL ok) {
                CHECK(ok && [p boolForKey:FBPWallEnabled]);
                FBPListLayout(grid);
                FBPListLayout(carousel);
                NSString *name = [p stringForKey:FBPWallFile];
                [FBPWallpaper installURL:nil video:NO completion:^(BOOL invalid) {
                    CHECK(!invalid && [name isEqual:[p stringForKey:FBPWallFile]]);
                    UIView *empty = [UIView new];
                    list.backgroundView = empty;
                    FBPListLayout(list);
                    later(.2,^{
                        CHECK(list.backgroundView == empty);
                        CHECK([grid.backgroundView isKindOfClass:FBPWallpaper.class]);
                        CHECK(!carousel.backgroundView);
                        FBPListDetached(grid);
                        CHECK(!grid.backgroundView);
                        [grid removeFromSuperview];
                        [carousel removeFromSuperview];
                        list.backgroundView = nil;
                        FBPListDetached(list);
                        NSURL *clip = [NSBundle.mainBundle URLForResource:@"test" withExtension:@"mp4"];
                        [FBPWallpaper installURL:clip video:YES completion:^(BOOL success) {
                            CHECK(success);
                            FBPListLayout(list);
                            later(.7,^{
                                FBPWallpaper *wall = (FBPWallpaper *)list.backgroundView;
                                CHECK([wall isKindOfClass:FBPWallpaper.class] && !wall.userInteractionEnabled);
                                AVPlayerLayer *layer = nil;
                                for (CALayer *sub in wall.layer.sublayers)
                                    if ([sub isKindOfClass:AVPlayerLayer.class]) layer = (AVPlayerLayer *)sub;
                                CHECK(layer && layer.player.muted);
                                CHECK([layer.player.currentItem.asset tracksWithMediaType:AVMediaTypeAudio].count == 0);
                                CHECK([layer.videoGravity isEqual:AVLayerVideoGravityResizeAspectFill]);
                                list.contentOffset = CGPointMake(0,340);
                                [list layoutIfNeeded]; FBPListLayout(list);
                                later(2.6,^{
                                    CHECK(list.backgroundView == wall && layer.superlayer == wall.layer);
                                    CHECK(layer.player.rate > 0 && layer.player.currentItem.status == AVPlayerItemStatusReadyToPlay);
                                    CHECK(CGRectEqualToRect(layer.frame,wall.bounds));
                                    [FBPWallpaper removeMedia];
                                    CHECK(!list.backgroundView && ![p stringForKey:FBPWallFile]);
                                    FBPWallpaperController *editor = [FBPWallpaperController new];
                                    [editor loadViewIfNeeded];
                                    CHECK([editor.tableView numberOfRowsInSection:0] == 4);
                                    result(@"PASS glass, touch, restoration, image, failed import, empty state, silent loop, scroll, removal and settings");
                                });
                            });
                        }];
                    });
                }];
            }];
        });
    });
}
@interface TestApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation TestApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [FBNewsFeedViewController new];
    [self.window makeKeyAndVisible];
    later(.7,^{ run(self.window); });
    return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(TestApp.class)); }
}
