#import "FBPWallpaper.h"
#import "FBPExtras.h"
#import "FBPPrefs.h"
#import "FBPInk.h"
#import "FBPWallVideo.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// Only the picker-supplied file lives here. Never resolve an arbitrary path
// from preferences, even when deleting the last wallpaper.
static NSURL *directory(void) {
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                      inDomains:NSUserDomainMask].firstObject;
    return [base URLByAppendingPathComponent:@"FacebookPV.Wallpaper" isDirectory:YES];
}

static NSURL *file(NSString *name) {
    if (!name.length || ![[NSUUID alloc] initWithUUIDString:name.stringByDeletingPathExtension] ||
        ![@[@"mov", @"mp4", @"m4v", @"img"] containsObject:name.pathExtension]) return nil;
    return [directory() URLByAppendingPathComponent:name];
}

static dispatch_queue_t mediaQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.iosvn.pv.wallpaper", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

@interface FBPWallMedia : NSObject
@property(nonatomic,strong) UIImage *poster;
@property(nonatomic,strong) AVAsset *video;
@end
@implementation FBPWallMedia
@end

// The first picture of the wallpaper, kept small and ready beside it. Taking it out of a
// video, or shrinking a photo, took most of a second at each launch, and until then the
// app stood there in plain black.
static NSURL *posterFile(NSURL *url) { return [url.URLByDeletingPathExtension URLByAppendingPathExtension:@"poster.jpg"]; }
static UIImage *quickPoster(NSURL *url) {
    CGImageSourceRef source = url ? CGImageSourceCreateWithURL((__bridge CFURLRef)posterFile(url),NULL) : NULL;
    if (!source) return nil;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source,0,(__bridge CFDictionaryRef)@{ (id)kCGImageSourceShouldCacheImmediately:@YES });
    CFRelease(source);
    UIImage *poster = image ? [UIImage imageWithCGImage:image] : nil;
    CGImageRelease(image);
    return poster;
}
static void keepPoster(UIImage *poster, NSURL *url) {
    NSURL *to = posterFile(url);
    if (!poster || [NSFileManager.defaultManager fileExistsAtPath:to.path]) return;
    [UIImageJPEGRepresentation(poster,.86) writeToURL:to options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
}

static FBPWallMedia *prepare(NSURL *url) {
    FBPWallMedia *media = [FBPWallMedia new];
    CGImageRef image = NULL;
    if ([url.pathExtension isEqual:@"img"]) {
        CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
        if (!source) return nil;
        NSDictionary *options = @{
            (id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (id)kCGImageSourceShouldCacheImmediately:@YES,
            (id)kCGImageSourceThumbnailMaxPixelSize:@2200
        };
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
        CFRelease(source);
    } else {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (!track || !asset.playable || !CMTIME_IS_NUMERIC(track.timeRange.duration) ||
            CMTimeGetSeconds(track.timeRange.duration) <= 0) return nil;
        // No audio track, even for an imported clip with music. Don't change
        // the app's audio session, including when leaving a call.
        AVMutableComposition *movie = [AVMutableComposition composition];
        AVMutableCompositionTrack *v = [movie addMutableTrackWithMediaType:AVMediaTypeVideo
                                                        preferredTrackID:kCMPersistentTrackID_Invalid];
        if (![v insertTimeRange:track.timeRange ofTrack:track atTime:kCMTimeZero error:nil]) return nil;
        v.preferredTransform = track.preferredTransform;
        AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:movie];
        gen.appliesPreferredTrackTransform = YES;
        gen.maximumSize = CGSizeMake(1600,1600);
        image = [gen copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
        media.video = movie;
    }
    if (!image) return nil;
    media.poster = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    keepPoster(media.poster,url);
    return media;
}

static NSString *const kLight = @"chrome.wall.light";    // the file that has been made small, or was so already
static NSHashTable<FBPWallpaper *> *walls;
static NSString *loaded;
static FBPWallMedia *current;
static AVQueuePlayer *player;
static AVPlayerLooper *looper;
static NSUInteger revision;

// One stationary shade, below the entire host UI. Never sample frames,
// change the brightness of media in a post or mutate the colour of labels.
@interface FBPWallShade : UIView
@end
@implementation FBPWallShade
+ (Class)layerClass { return CAGradientLayer.class; }
@end

BOOL FBPVideoContrast(void) {
    NSString *fileName = [FBPPrefs.shared stringForKey:FBPWallFile];
    return FBPEnabled(FBPWallContrast) && FBPEnabled(FBPWallEnabled) && fileName.length &&
           ![fileName.pathExtension isEqual:@"img"];
}

static NSHashTable<UIViewController *> *viewers;
static char viewerSinceKey;
// A viewer that was dropped without viewDidDisappear must not switch every
// glass off for good: only one that is on screen, or just opening, counts.
BOOL FBPViewerActive(void) {
    if (!viewers.count) return NO;
    for (UIViewController *vc in viewers) {
        if (vc.viewIfLoaded.window) return YES;
        if (CACurrentMediaTime() - [objc_getAssociatedObject(vc,&viewerSinceKey) doubleValue] < 1) return YES;
    }
    return NO;
}

@interface FBPWallpaper (Playback)
+ (void)updatePlayback;
@end

void FBPViewerVisibility(UIViewController *vc, BOOL visible) {
    if (!visible) {
        if (![viewers containsObject:vc]) return;
        [viewers removeObject:vc];
        if (!FBPViewerActive()) {
            [FBPWallpaper updatePlayback];
            FBPViewerClosed();
        }
        return;
    }
    if ([viewers containsObject:vc] || (!FBPSurfaceGlass() && !player && !walls.count)) return;
    NSString *name = NSStringFromClass(vc.class);
    if (![name hasPrefix:@"FB"] ||
        !([name containsString:@"PhotoViewController"] || [name containsString:@"PhotoViewer"] ||
          [name containsString:@"PhotoStory"] || [name containsString:@"Lightbox"] ||
          [name containsString:@"MediaViewer"] || [name containsString:@"ImageViewer"] ||
          [name containsString:@"MediaSplitScreen"] || [name containsString:@"ImageSplitScreen"] ||
          [name containsString:@"FullScreenVideo"] || [name containsString:@"SnacksViewer"])) return;
    UIView *view = vc.viewIfLoaded;
    if (view.window && view.bounds.size.height < view.window.bounds.size.height * .62 && !vc.presentingViewController) return;
    if (!viewers) viewers = NSHashTable.weakObjectsHashTable;
    [viewers addObject:vc];
    objc_setAssociatedObject(vc,&viewerSinceKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [player pause]; // retain player, decoder, current frame and playback position
}

void FBPQuietScreen(UIViewController *vc, BOOL quiet) {
    if (!quiet) { FBPViewerVisibility(vc,NO); return; }
    if (!viewers) viewers = NSHashTable.weakObjectsHashTable;
    [viewers addObject:vc];
    objc_setAssociatedObject(vc,&viewerSinceKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [player pause];
}

@implementation FBPWallpaper {
    UIImageView *_poster;
    UIView *_shade;
    AVPlayerLayer *_movie;
    CFTimeInterval _lost;                        // since when its film is out of sight, or 0
}
+ (void)initialize {
    if (self != FBPWallpaper.class) return;
    walls = NSHashTable.weakObjectsHashTable;
    for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidBecomeActiveNotification,
                              UIAccessibilityReduceMotionStatusDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) {
            if ([note.name isEqual:UIApplicationWillResignActiveNotification]) [player pause];
            else [FBPWallpaper updatePlayback];
        }];
    }
}

+ (void)discard:(NSString *)name {
    NSURL *old = file(name);
    if (old) dispatch_async(mediaQueue(), ^{
        [NSFileManager.defaultManager removeItemAtURL:old error:nil];
        [NSFileManager.defaultManager removeItemAtURL:posterFile(old) error:nil];
    });
}

+ (void)installURL:(NSURL *)URL video:(BOOL)video completion:(void (^)(BOOL))completion {
    // NSItemProvider owns URL only until the caller returns. Stage the copy
    // synchronously in that background callback, validate before committing.
    NSString *ext = URL.pathExtension.lowercaseString;
    if (![@[@"mp4",@"mov",@"m4v"] containsObject:ext]) ext = @"mov";
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:video ? ext : @"img"];
    NSURL *dest = file(name);
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL copied = URL.isFileURL && dest &&
        [fm createDirectoryAtURL:directory() withIntermediateDirectories:YES attributes:nil error:nil] &&
        [fm copyItemAtURL:URL toURL:dest error:nil];
    dispatch_async(mediaQueue(), ^{
        // As the phone recorded it, 4K perhaps, the film alone kept the graphics chip busy.
        if (copied && video) { FBPWallVideoLighten(dest); dispatch_async(dispatch_get_main_queue(),^{ [FBPPrefs.shared setString:name forKey:kLight]; }); }
        FBPWallMedia *next = copied ? prepare(dest) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (next) {
                FBPPrefs *p = FBPPrefs.shared;
                NSString *old = [p stringForKey:FBPWallFile];
                [p setString:name forKey:FBPWallFile];
                [p setBool:YES forKey:FBPWallEnabled];
                [self display:next name:name];
                [p commit];
                [self discard:old];
            } else [self discard:name];
            completion(next != nil);
        });
    });
}

+ (NSURL *)mediaURL {
    NSURL *url = file([FBPPrefs.shared stringForKey:FBPWallFile]);
    return url && [NSFileManager.defaultManager fileExistsAtPath:url.path] ? url : nil;
}

+ (void)removeMedia {
    FBPPrefs *p = FBPPrefs.shared;
    NSString *old = [p stringForKey:FBPWallFile];
    [p setString:nil forKey:FBPWallFile];
    [p setBool:NO forKey:FBPWallEnabled];
    [self display:nil name:nil];
    [p commit];
    [self discard:old];
}

+ (void)display:(FBPWallMedia *)media name:(NSString *)name {
    ++revision;
    [player pause];
    [looper disableLooping];
    for (FBPWallpaper *wall in walls.allObjects) [wall dropMovie];
    looper = nil;
    player = nil;
    current = media;
    loaded = name;
    // Once per wallpaper, and once for one chosen before there was such a thing.
    static NSString *const kLearnt = @"chrome.ink.file";
    if (media.poster && name && ![[FBPPrefs.shared stringForKey:kLearnt] isEqualToString:name]) {
        FBPInkLearn(media.poster);
        [FBPPrefs.shared setString:name forKey:kLearnt];
    }
    for (FBPWallpaper *wall in walls.allObjects) [wall redraw];
    [self updatePlayback];
}

// A wallpaper chosen in an earlier version: made small once, a while after the start.
+ (void)lighten:(NSString *)name {
    if ([name.pathExtension isEqual:@"img"] || [[FBPPrefs.shared stringForKey:kLight] isEqualToString:name]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(12 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (![name isEqual:loaded] || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        dispatch_async(mediaQueue(),^{
            NSURL *url = file(name);
            FBPWallMedia *media = url && FBPWallVideoLighten(url) ? prepare(url) : nil;
            dispatch_async(dispatch_get_main_queue(),^{
                // Leaving the app stops the work: then it is tried again at the next start.
                if (media || UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [FBPPrefs.shared setString:name forKey:kLight];
                if (media && [name isEqual:loaded]) [self display:media name:name];
            });
        });
    });
}
static CFTimeInterval lastScroll;
static BOOL held;
+ (void)letGo {
    double left = .35 - (CACurrentMediaTime() - lastScroll);
    if (left > 0) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(left * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [self letGo]; }); return; }
    held = NO;
    [self updatePlayback];
}
+ (void)scrolling {
    lastScroll = CACurrentMediaTime();
    if (held || !player) return;
    held = YES;
    [player pause];
    [self letGo];
}

+ (void)refresh {
    NSString *name = [FBPPrefs.shared stringForKey:FBPWallFile];
    if (![name isEqual:loaded] && (name || loaded)) {
        NSString *old = loaded;
        NSURL *url = file(name);
        FBPWallMedia *ready = nil;
        UIImage *poster = quickPoster(url);
        if (poster) { ready = [FBPWallMedia new]; ready.poster = poster; }
        [self display:ready name:name];
        if (!name) [self discard:old];
        if (!url) return;
        NSUInteger ticket = revision;
        dispatch_async(mediaQueue(), ^{
            FBPWallMedia *media = prepare(url);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ticket != revision) return;
                [self display:media name:name];
                [self lighten:name];
            });
        });
    }
    for (FBPWallpaper *wall in walls.allObjects) [wall redraw];
    [self updatePlayback];
}

- (void)dropMovie {
    [_movie removeFromSuperlayer];
    _movie.player = nil;
    _movie = nil;
}

- (BOOL)onScreen {
    if (!self.window || self.hidden || !self.superview) return NO;
    for (UIView *v = self.superview; v; v = v.superview)
        if (v.hidden || v.alpha < .01) return NO;
    return CGRectIntersectsRect(self.window.bounds,[self convertRect:self.bounds toView:self.window]);
}

- (BOOL)covers:(FBPWallpaper *)below {
    if (self.window != below.window) return NO;
    CGRect mine = [self convertRect:self.bounds toView:nil], its = [below convertRect:below.bounds toView:nil];
    if (!CGRectContainsRect(CGRectInset(mine,-1,-1),CGRectIntersection(its,self.window.bounds))) return NO;
    for (UIView *a = self; a.superview; a = a.superview) {
        if (a.alpha < .99) return NO;
        for (UIView *b = below; b.superview; b = b.superview) {
            if (a.superview != b.superview) continue;
            NSArray *all = a.superview.subviews;
            return a != b && [all indexOfObjectIdenticalTo:a] > [all indexOfObjectIdenticalTo:b];
        }
    }
    return NO;
}

+ (void)updatePlayback {
    if (FBPViewerActive()) { [player pause]; return; }
    BOOL moving = !UIAccessibilityIsReduceTransparencyEnabled() && FBPEnabled(FBPWallEnabled) && current.video &&
                  !UIAccessibilityIsReduceMotionEnabled() && !NSProcessInfo.processInfo.lowPowerModeEnabled && !FBPLight();
    NSMutableArray<FBPWallpaper *> *visible = [NSMutableArray array];
    if (moving) for (FBPWallpaper *wall in walls.allObjects) if ([wall onScreen]) [visible addObject:wall];
    // A wallpaper under another one needs no film: each took its share of the graphics chip.
    for (FBPWallpaper *wall in visible.copy)
        for (FBPWallpaper *other in visible.copy)
            if (other != wall && [other covers:wall]) { [visible removeObject:wall]; break; }
    // The film goes only when its wallpaper stays out of sight. Between two pages of the settings it
    // was taken away and put back three times in a second, with the still picture in between.
    for (FBPWallpaper *wall in walls.allObjects) {
        if ([visible containsObject:wall]) { wall->_lost = 0; continue; }
        if (!wall->_movie || wall->_lost) continue;
        wall->_lost = CACurrentMediaTime();
        CFTimeInterval mark = wall->_lost;
        __weak FBPWallpaper *weak = wall;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.2 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            FBPWallpaper *later = weak;
            if (later && later->_lost == mark) { later->_lost = 0; [later dropMovie]; }
        });
    }
    if (!visible.count) {
        [player pause];
        return;
    }
    if (!player) {
        player = [AVQueuePlayer new];
        player.muted = YES;
        player.allowsExternalPlayback = NO;
        AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:current.video];
        looper = [AVPlayerLooper playerLooperWithPlayer:player templateItem:item];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (FBPWallpaper *wall in visible) {
        if (wall->_movie && wall->_movie.player != player) [wall dropMovie];      // another film was chosen
        if (!wall->_movie) {
            FBPFlipped(wall,wall,wall.superview,@"phim tắt rồi bật");
            wall->_movie = [AVPlayerLayer playerLayerWithPlayer:player];
            wall->_movie.videoGravity = AVLayerVideoGravityResizeAspectFill;
            [wall.layer insertSublayer:wall->_movie below:wall->_shade.layer];
        }
        wall->_movie.frame = wall.bounds;
    }
    [CATransaction commit];
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive && player.rate == 0 && !held) [player play];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        _poster = [[UIImageView alloc] initWithFrame:self.bounds];
        _poster.contentMode = UIViewContentModeScaleAspectFill;
        _shade = [[FBPWallShade alloc] initWithFrame:self.bounds];
        for (UIView *v in @[_poster,_shade]) {
            v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:v];
        }
        [self redraw];
    }
    return self;
}
- (void)redraw {
    BOOL show = !UIAccessibilityIsReduceTransparencyEnabled() && FBPEnabled(FBPWallEnabled) && current.poster != nil;
    _poster.image = show ? current.poster : nil;
    CGFloat dim = MIN(.85,MAX(0,[FBPPrefs.shared doubleForKey:FBPWallDim]));
    BOOL readable = show && current.video && FBPVideoContrast();
    CGFloat base = !show ? 0 : (readable ? .56 + .38 * dim : dim);
    CGFloat edge = readable ? MIN(.94,base+.12) : base;
    UIColor *ink = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.blackColor : UIColor.whiteColor;
    UIColor *middle = [ink colorWithAlphaComponent:base];
    UIColor *end = [ink colorWithAlphaComponent:edge];
    CAGradientLayer *shade = (CAGradientLayer *)_shade.layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    shade.locations = @[@0,@.22,@.78,@1];
    shade.colors = @[(id)end.CGColor,(id)middle.CGColor,(id)middle.CGColor,(id)end.CGColor];
    [CATransaction commit];
    self.backgroundColor = show ? UIColor.systemBackgroundColor : (_preview ? [UIColor colorWithRed:.13 green:.31 blue:.65 alpha:1] : UIColor.systemBackgroundColor);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) [self redraw];
}
- (void)setHidden:(BOOL)hidden {
    if (hidden != self.hidden && self.window) FBPFlipped(_shade,self,self.superview,@"ẩn rồi hiện");
    [super setHidden:hidden];
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    // Made anew each time it is another view: the one that holds it counts.
    if (self.superview.window) FBPFlipped(self.superview,self,self.superview,@"gỡ ra gắn lại");
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self activate];
        // A push can mount the incoming screen while it is still off screen.
        // Recheck once after the transition, not on every scroll frame.
        __weak FBPWallpaper *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 550 * NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (weakSelf.window) [FBPWallpaper updatePlayback];
        });
    } else {
        [self dropMovie];
        [walls removeObject:self];
        [FBPWallpaper updatePlayback];
    }
}
- (void)activate {
    if (!self.window) return;
    [walls addObject:self];
    [self redraw];
    [FBPWallpaper updatePlayback];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_movie || CGRectEqualToRect(_movie.frame,self.bounds)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _movie.frame = self.bounds;
    [CATransaction commit];
}
@end
