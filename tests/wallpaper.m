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

// Exercise the same setters as the production adapter, using only UIKit.
@interface FBActionButton : UIButton
@end
@implementation FBActionButton
- (void)setConfiguration:(UIButtonConfiguration *)value {
    [super setConfiguration:FBPButtonConfiguration(self,value)];
}
- (void)setBackgroundColor:(UIColor *)value {
    [super setBackgroundColor:FBPButtonFill(self,value)];
}
- (void)setBackgroundImage:(UIImage *)value forState:(UIControlState)state {
    if (FBPButtonAcceptImage(self,value,state)) [super setBackgroundImage:value forState:state];
}
- (void)didMoveToWindow {
    [super didMoveToWindow]; FBPButtonLayout(self);
}
@end
@interface FBAvatarButton : FBActionButton
@end
@implementation FBAvatarButton
@end

@interface FBPhotoViewController : UIViewController
@end
@implementation FBPhotoViewController
@end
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
    CHECK([p boolForKey:FBPWallGlass]);
    [p setBool:NO forKey:FBPWallGlass];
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
    UIButton *button = [[FBActionButton alloc] initWithFrame:CGRectMake(10,10,42,32)];
    [button setTitle:@"Go" forState:UIControlStateNormal];
    [button setTitle:@"OK" forState:UIControlStateSelected];
    UIImage *old = [UIImage systemImageNamed:@"circle"];
    [button setBackgroundImage:old forState:UIControlStateNormal];
    button.backgroundColor = UIColor.blueColor;
    __block NSInteger taps = 0;
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *action) { taps++; }]
      forControlEvents:UIControlEventTouchUpInside];
    UIButton *configured = [[FBActionButton alloc] initWithFrame:CGRectMake(0,135,200,64)];
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.title = @"Follow";
    config.image = [UIImage systemImageNamed:@"person"];
    config.baseBackgroundColor = UIColor.systemBlueColor;
    configured.configuration = config;
    [root addSubview:configured];
    UIButton *avatar = [[FBAvatarButton alloc] initWithFrame:CGRectMake(0,200,42,42)];
    [root addSubview:avatar];
    [bar addSubview:button];
    FBPBarLayout(bar); FBPListLayout(list);
    CHECK(!list.backgroundView && bar.subviews.count == 1);
    [p setBool:YES forKey:FBPWallGlass];
    [p commit];
    for (int i=0;i<100;++i) { FBPBarLayout(bar); FBPListLayout(list); }
    CHECK(bar.subviews.count == 1 && bar.subviews.firstObject == button);
    CHECK(button.configuration.background.backgroundInsets.leading >= 2);
    CHECK(button.configuration.background.backgroundInsets.top >= 2);
    // Five device regressions: menu hit rows, profile/notification tap
    // wrappers, Reels comment text/metadata, adjacent feed header actions.
    NSArray *cases = @[
        @[@350,@54,@"Menu"], @[@200,@48,@""], @[@152,@40,@"3 days"],
        @[@320,@145,@"A long comment"], @[@130,@40,@"Two\nlines"],
        @[@42,@42,@""], @[@255,@64,@"Compose"]
    ];
    for (NSArray *fixture in cases) {
        FBActionButton *hit = [[FBActionButton alloc] initWithFrame:CGRectMake(0,0,
            [fixture[0] doubleValue],[fixture[1] doubleValue])];
        [hit setTitle:fixture[2] forState:UIControlStateNormal];
        hit.backgroundColor = UIColor.blueColor;
        [root addSubview:hit];
        FBPButtonLayout(hit);
        CHECK(!hit.configuration && [hit.backgroundColor isEqual:UIColor.blueColor]);
        [hit removeFromSuperview];
    }
    FBActionButton *icon = [[FBActionButton alloc] initWithFrame:CGRectMake(10,10,44,44)];
    [icon setImage:[UIImage systemImageNamed:@"magnifyingglass"] forState:UIControlStateNormal];
    [root addSubview:icon];
    CHECK(icon.configuration.background.visualEffect && icon.currentImage);
    CHECK(icon.configuration.background.backgroundInsets.leading > 0);
    icon.frame = CGRectMake(0,0,320,100);
    FBPButtonLayout(icon);
    CHECK(!icon.configuration && icon.currentImage);
    [icon removeFromSuperview];
    UIView *group = [[UIView alloc] initWithFrame:CGRectMake(10,70,88,44)];
    [root addSubview:group];
    icon.frame = CGRectMake(0,0,44,44);
    [group addSubview:icon];
    FBActionButton *more = [[FBActionButton alloc] initWithFrame:CGRectMake(44,0,44,44)];
    [more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
    [group addSubview:more];
    CHECK(icon.configuration.background.backgroundInsets.trailing +
          more.configuration.background.backgroundInsets.leading >= 6);
    UIVisualEffectView *shared = [[UIVisualEffectView alloc] initWithEffect:FBPGlassMaterial()];
    shared.frame = group.bounds;
    [group insertSubview:shared atIndex:0];
    FBPButtonLayout(icon);
    FBPButtonLayout(more);
    CHECK(!icon.configuration && !more.configuration && group.subviews.count == 3);
    CHECK([group hitTest:CGPointMake(20,20) withEvent:nil] == icon);
    [group removeFromSuperview];
    UITableView *settings = [[UITableView alloc] initWithFrame:root.bounds style:UITableViewStyleInsetGrouped];
    FBPStyleSettingsTable(settings);
    CHECK(FBPIsSettingsTable(settings) && settings.backgroundView);
    UITableViewCell *row = [UITableViewCell new];
    UISwitch *toggle = [UISwitch new];
    row.accessoryView = toggle;
    FBPStyleSettingsRow(row);
    CHECK([row.backgroundConfiguration.visualEffect isKindOfClass:NSClassFromString(@"UIGlassEffect")]);
    CHECK(row.accessoryView == toggle && toggle.userInteractionEnabled);
    UIButton *tile = [[UIButton alloc] initWithFrame:CGRectMake(0,0,158,136)];
    FBPStyleSettingsTile(tile,18,UIColor.blackColor);
    CHECK(tile.configuration.background.visualEffect && tile.configuration.background.cornerRadius == 18);
    CHECK([bar hitTest:CGPointMake(22,25) withEvent:nil] == button);
    CHECK([FBPGlassMaterial() isKindOfClass:NSClassFromString(@"UIGlassEffect")]);
    CHECK(button.configuration && ![button backgroundImageForState:UIControlStateNormal]);
    CHECK(!avatar.configuration);
    CHECK([button.currentTitle isEqual:@"Go"]);
    button.selected = YES;
    CHECK([button.currentTitle isEqual:@"OK"]);
    button.selected = NO;
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    CHECK(taps == 1);
    CHECK([configured.configuration.background.visualEffect isKindOfClass:NSClassFromString(@"UIGlassEffect")]);
    CHECK([configured.configuration.title isEqual:@"Follow"] && configured.configuration.image);
    CHECK(!FBPButtonLayerFill(configured.layer,UIColor.redColor.CGColor));
    CHECK(FBPButtonLayerFill(avatar.layer,UIColor.redColor.CGColor) != NULL);
    UIImage *replacement = [UIImage systemImageNamed:@"square"];
    for (int i=0;i<100;++i) {
        button.backgroundColor = UIColor.greenColor;
        [button setBackgroundImage:replacement forState:UIControlStateNormal];
        FBPButtonLayout(button);
    }
    CHECK(![button backgroundImageForState:UIControlStateNormal]);
    CHECK([button.backgroundColor isEqual:UIColor.clearColor]);
    config.title = @"Following";
    configured.configuration = config;
    CHECK([configured.configuration.title isEqual:@"Following"]);
    CHECK([configured.configuration.background.visualEffect isKindOfClass:NSClassFromString(@"UIGlassEffect")]);
    [configured removeFromSuperview];
    CHECK([configured.configuration.baseBackgroundColor isEqual:UIColor.systemBlueColor]);
    [root addSubview:configured];
    UIEdgeInsets before = list.contentInset;
    later(.25,^{
        UITableViewCell *cell = list.visibleCells.firstObject;
        CHECK([cell.backgroundConfiguration.backgroundColor isEqual:UIColor.whiteColor]);
        CHECK(!cell.backgroundConfiguration.visualEffect);
        for (UIView *v in cell.contentView.subviews) CHECK(![v isKindOfClass:UIVisualEffectView.class]);
        for (int i=0;i<100;i++) FBPListLayout(list);
        later(.2,^{
            [p setBool:NO forKey:FBPWallGlass];
            [p commit];
            FBPStyleSettingsTable(settings);
            FBPStyleSettingsRow(row);
            FBPStyleSettingsTile(tile,18,UIColor.blackColor);
            CHECK(!tile.configuration && !row.backgroundConfiguration.visualEffect);
            CHECK(!settings.backgroundView && row.accessoryView == toggle);
            CHECK([cell.backgroundConfiguration.backgroundColor isEqual:UIColor.whiteColor]);
            CHECK(bar.subviews.count == 1 && [bar.backgroundColor isEqual:UIColor.whiteColor]);
            CHECK(UIEdgeInsetsEqualToEdgeInsets(before,list.contentInset));
            CHECK(!button.configuration && [button.backgroundColor isEqual:UIColor.greenColor]);
            CHECK([[button backgroundImageForState:UIControlStateNormal] isEqual:replacement]);
            CHECK([configured.configuration.title isEqual:@"Following"]);
            CHECK([configured.configuration.baseBackgroundColor isEqual:UIColor.systemBlueColor]);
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
                        CHECK([root.subviews.firstObject isKindOfClass:FBPWallpaper.class]);
                        CHECK(!grid.backgroundView && !carousel.backgroundView);
                        FBPListDetached(grid);
                        [grid removeFromSuperview];
                        [carousel removeFromSuperview];
                        list.backgroundView = nil;
                        FBPListDetached(list);
                        NSURL *clip = [NSBundle.mainBundle URLForResource:@"test" withExtension:@"mp4"];
                        [FBPWallpaper installURL:clip video:YES completion:^(BOOL success) {
                            CHECK(success);
                            FBPListLayout(list);
                            later(.7,^{
                                FBPWallpaper *wall = (FBPWallpaper *)root.subviews.firstObject;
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
                                    CHECK(root.subviews.firstObject == wall && layer.superlayer == wall.layer);
                                    CHECK(layer.player.rate > 0 && layer.player.currentItem.status == AVPlayerItemStatusReadyToPlay);
                                    CHECK(CGRectEqualToRect(layer.frame,wall.bounds));
                                    CHECK(FBPVideoContrast());
                                    CAGradientLayer *shade = (CAGradientLayer *)wall.subviews.lastObject.layer;
                                    CHECK([shade isKindOfClass:CAGradientLayer.class] && shade.colors.count == 4);
                                    CGFloat base = CGColorGetAlpha((__bridge CGColorRef)shade.colors[1]);
                                    CHECK(base >= .56 && CGColorGetAlpha((__bridge CGColorRef)shade.colors[0]) > base);
                                    FBPhotoViewController *photo = [FBPhotoViewController new];
                                    FBPViewerVisibility(photo,YES);
                                    CHECK(FBPViewerActive() && layer.player.rate == 0);
                                    for (int i=0; i<100; ++i) { FBPListLayout(list); FBPScreenChanged(); }
                                    CHECK(layer.superlayer == wall.layer);
                                    FBPViewerVisibility(photo,NO);
                                    CHECK(!FBPViewerActive() && layer.player.rate > 0);
                                    [p setBool:NO forKey:FBPWallContrast];
                                    [FBPWallpaper refresh];
                                    CHECK(CGColorGetAlpha((__bridge CGColorRef)shade.colors[1]) < base);
                                    [FBPWallpaper removeMedia];
                                    CHECK(![p stringForKey:FBPWallFile] && !list.backgroundView);
                                    FBPWallpaperController *editor = [FBPWallpaperController new];
                                    [editor loadViewIfNeeded];
                                    CHECK([editor.tableView numberOfRowsInSection:0] == 4);
                                    result(@"PASS menu, search group, header, notifications, comments, avatar, settings grid and rows, native controls, reuse, video contrast, viewer pause and resume, loop, scroll, removal");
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
