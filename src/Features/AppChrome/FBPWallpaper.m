#import "FBPWallpaper.h"
#import "FBPPrefs.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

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
    return media;
}

static NSHashTable<FBPWallpaper *> *walls;
static NSString *loaded;
static FBPWallMedia *current;
static AVQueuePlayer *player;
static AVPlayerLooper *looper;
static AVPlayerLayer *movieLayer;
static NSUInteger revision;
static __weak FBPWallpaper *preferred;

@implementation FBPWallpaper {
    UIImageView *_poster;
    UIView *_shade;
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
    if (old) dispatch_async(mediaQueue(), ^{ [NSFileManager.defaultManager removeItemAtURL:old error:nil]; });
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
    [movieLayer removeFromSuperlayer];
    movieLayer = nil;
    looper = nil;
    player = nil;
    current = media;
    loaded = name;
    for (FBPWallpaper *wall in walls.allObjects) [wall redraw];
    [self updatePlayback];
}

+ (void)refresh {
    NSString *name = [FBPPrefs.shared stringForKey:FBPWallFile];
    if (![name isEqual:loaded] && (name || loaded)) {
        NSString *old = loaded;
        [self display:nil name:name];
        if (!name) [self discard:old];
        NSURL *url = file(name);
        if (!url) return;
        NSUInteger ticket = revision;
        dispatch_async(mediaQueue(), ^{
            FBPWallMedia *media = prepare(url);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ticket == revision) [self display:media name:name];
            });
        });
    }
    for (FBPWallpaper *wall in walls.allObjects) [wall redraw];
    [self updatePlayback];
}

+ (void)updatePlayback {
    FBPWallpaper *target = nil;
    if (!UIAccessibilityIsReduceTransparencyEnabled() && FBPEnabled(FBPWallEnabled) && current.video && !UIAccessibilityIsReduceMotionEnabled() && !NSProcessInfo.processInfo.lowPowerModeEnabled) {
        for (FBPWallpaper *wall in walls.allObjects) {
            if (!wall.window || wall.hidden || !wall.superview) continue;
            BOOL visible = YES;
            for (UIView *v = wall.superview; v; v = v.superview) {
                if (v.hidden || v.alpha < .01) { visible = NO; break; }
            }
            if (!visible || !CGRectIntersectsRect(wall.window.bounds,[wall convertRect:wall.bounds toView:wall.window])) continue;
            if (!target || wall.preview || preferred == wall) target = wall;
            if (wall.preview) break;
        }
    }
    if (!target) {
        [player pause];
        [movieLayer removeFromSuperlayer];
        return;
    }
    if (!player) {
        player = [AVQueuePlayer new];
        player.muted = YES;
        player.allowsExternalPlayback = NO;
        AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:current.video];
        looper = [AVPlayerLooper playerLooperWithPlayer:player templateItem:item];
        movieLayer = [AVPlayerLayer playerLayerWithPlayer:player];
        movieLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    }
    if (movieLayer.superlayer != target.layer) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [movieLayer removeFromSuperlayer];
        movieLayer.frame = target.bounds;
        [target.layer insertSublayer:movieLayer below:target->_shade.layer];
        [CATransaction commit];
    }
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive && player.rate == 0) [player play];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        _poster = [[UIImageView alloc] initWithFrame:self.bounds];
        _poster.contentMode = UIViewContentModeScaleAspectFill;
        _shade = [[UIView alloc] initWithFrame:self.bounds];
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
    _shade.backgroundColor = show ? [UIColor.systemBackgroundColor colorWithAlphaComponent:dim] : UIColor.clearColor;
    self.backgroundColor = show ? UIColor.systemBackgroundColor : (_preview ? [UIColor colorWithRed:.13 green:.31 blue:.65 alpha:1] : UIColor.systemBackgroundColor);
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self activate];
        // A push can mount the incoming list while it is still off screen.
        // Recheck once after the transition, not on every scroll frame.
        __weak FBPWallpaper *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 550 * NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (weakSelf.window && preferred == weakSelf) [FBPWallpaper updatePlayback];
        });
    }
    else {
        [walls removeObject:self];
        [FBPWallpaper updatePlayback];
    }
}
- (void)activate {
    if (!self.window) return;
    [walls addObject:self];
    [self redraw];
    preferred = self;
    [FBPWallpaper updatePlayback];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (movieLayer.superlayer != self.layer || CGRectEqualToRect(movieLayer.frame,self.bounds)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    movieLayer.frame = self.bounds;
    [CATransaction commit];
}
@end
