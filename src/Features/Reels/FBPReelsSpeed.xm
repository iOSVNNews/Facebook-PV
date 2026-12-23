// The speed picked for one reel holds for the next ones.
//
// Facebook keeps a speed for each video and puts it back to normal as you leave. What is
// remembered here is the speed the user picked, from the reel's own menu or its controls; each
// reel that starts at normal speed is then given it through the player's own setter. Holding a
// reel down for 2x is not a pick, and letting go is not one either.
//
// Verified in FBSharedFramework 591 (selector, type encoding):
//   FBShortsPlaybackSpeedStateModel  -setOptionsMenuPlaybackRateWithRate:forVideoID:modelPosition:  v40@0:8d16@24q32
//   FBShortsVideoPlayerControlsEventListenerAnnouncer -shortsPlayerControlsDidSelectPlaybackSpeed:forVideoID: v32@0:8d16@24
//   FBVideoPlaybackController        -setRate:callsite:  v32@0:8d16@24, -rate  d16@0:8
//   FBShortsViewerVideoPlayerComponentController -videoPlaybackControllerDidStartPlayback:info:  v32@0:8@16@24
//   FBShortsVideoPlaybackEventListenerAnnouncer  -didLongPressVideo:isSpeedLocked:  v24@0:8B16B20

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

@protocol FBPRated
- (double)rate;
- (void)setRate:(double)rate callsite:(NSString *)callsite;
@end

static BOOL holding, giving;                   // a finger rests on a reel; the rate being set is ours
static CFTimeInterval held;                    // when that last began or ended

static BOOL keeping(void) { return FBPEnabled(FBPKeyReelsKeepSpeed); }
static void picked(double rate, const char *from) {
    if (!keeping() || !(rate >= .25 && rate <= 4)) return;
    dispatch_async(dispatch_get_main_queue(),^{
        if (fabs([FBPPrefs.shared doubleForKey:FBPKeyReelsSpeed] - rate) < .01) return;
        [FBPPrefs.shared setDouble:rate forKey:FBPKeyReelsSpeed];
        FBPTraceLine(@"reel speed: %.2f picked, %s",rate,from);
    });
}

%group FBPSpeedMenu
%hook FBPSpeedMenuModel
- (void)setOptionsMenuPlaybackRateWithRate:(double)rate forVideoID:(id)video modelPosition:(long long)position {
    %orig;
    picked(rate,"menu");
}
%end
%end

%group FBPSpeedControls
%hook FBShortsVideoPlayerControlsEventListenerAnnouncer
- (void)shortsPlayerControlsDidSelectPlaybackSpeed:(double)rate forVideoID:(id)video {
    %orig;
    picked(rate,"controls");
}
%end
%end

%group FBPSpeedHold
%hook FBShortsVideoPlaybackEventListenerAnnouncer
- (void)didLongPressVideo:(BOOL)pressing isSpeedLocked:(BOOL)locked {
    holding = pressing; held = CACurrentMediaTime();
    %orig;
}
- (void)didLongPressVideo:(BOOL)pressing isSpeedLocked:(BOOL)locked sourceReelID:(id)reel {
    holding = pressing; held = CACurrentMediaTime();
    %orig;
}
%end
%end

%group FBPSpeedRate
%hook FBVideoPlaybackController
- (void)setRate:(double)rate callsite:(NSString *)callsite {
    %orig;
    if (giving || !NSThread.isMainThread || ![callsite isKindOfClass:NSString.class]) return;
    // Which path set a speed is the app's own word, and worth having in the log.
    static NSMutableSet *told;
    if (!told) told = [NSMutableSet set];
    NSString *line = [NSString stringWithFormat:@"%.2f %@",rate,callsite];
    if (told.count < 24 && ![told containsObject:line]) { [told addObject:line]; FBPTraceLine(@"reel speed: set to %@",line); }
    if (!keeping() || ![callsite hasPrefix:@"PlayerRateToggle"]) return;
    // The same word may serve a finger held down: it is a pick if it still stands with no finger there.
    __weak id<FBPRated> player = (id<FBPRated>)self;
    CFTimeInterval at = CACurrentMediaTime();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.6 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        id<FBPRated> now = player;
        if (!now || holding || held > at - .6 || fabs([now rate] - rate) > .01) return;
        picked(rate,"player");
    });
}
%end
%end

%group FBPSpeedReel
%hook FBShortsViewerVideoPlayerComponentController
- (void)videoPlaybackControllerDidStartPlayback:(id<FBPRated>)player info:(id)info {
    %orig;
    if (!keeping() || holding || ![(id)player respondsToSelector:@selector(setRate:callsite:)] || ![(id)player respondsToSelector:@selector(rate)]) return;
    double kept = [FBPPrefs.shared doubleForKey:FBPKeyReelsSpeed];
    if (kept < .25 || fabs(kept - 1) < .01) return;
    __weak id<FBPRated> weak = player;
    // After whatever else the start sets off: one of those steps puts the speed back to normal.
    dispatch_async(dispatch_get_main_queue(),^{
        id<FBPRated> now = weak;
        if (!now || holding || fabs([now rate] - 1) > .01) return;
        giving = YES;
        [now setRate:kept callsite:@"PlayerRateToggleVDDComponent"];
        giving = NO;
        FBPTraceFire("reels.speed.givenToNextReel");
    });
}
%end
%end

void FBPInitReelsSpeed(void) {
    Class menu = objc_getClass("_TtC31FBShortsPlaybackSpeedStateModel31FBShortsPlaybackSpeedStateModel");
    if (menu && [menu instancesRespondToSelector:@selector(setOptionsMenuPlaybackRateWithRate:forVideoID:modelPosition:)]) {
        FBP_ONCE(gSpeedMenu) { %init(FBPSpeedMenu, FBPSpeedMenuModel = menu); }
    }
    Class controls = objc_getClass("FBShortsVideoPlayerControlsEventListenerAnnouncer");
    if (controls && [controls instancesRespondToSelector:@selector(shortsPlayerControlsDidSelectPlaybackSpeed:forVideoID:)]) {
        FBP_ONCE(gSpeedControls) { %init(FBPSpeedControls); }
    }
    Class hold = objc_getClass("FBShortsVideoPlaybackEventListenerAnnouncer");
    if (hold && [hold instancesRespondToSelector:@selector(didLongPressVideo:isSpeedLocked:)] &&
        [hold instancesRespondToSelector:@selector(didLongPressVideo:isSpeedLocked:sourceReelID:)]) {
        FBP_ONCE(gSpeedHold) { %init(FBPSpeedHold); }
    }
    Class player = objc_getClass("FBVideoPlaybackController");
    if (player && [player instancesRespondToSelector:@selector(setRate:callsite:)]) {
        FBP_ONCE(gSpeedRate) { %init(FBPSpeedRate); }
    }
    Class reel = objc_getClass("FBShortsViewerVideoPlayerComponentController");
    if (reel && [reel instancesRespondToSelector:@selector(videoPlaybackControllerDidStartPlayback:info:)]) {
        FBP_ONCE(gSpeedReel) { %init(FBPSpeedReel); }
    }
}
