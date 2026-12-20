%config(generator=internal);

// Only adapt ordinary media playback. Facebook and CallKit exclusively own
// activation/deactivation, recording and the entire call audio lifecycle.

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPReelsPiP.h"

#import <AVFoundation/AVFoundation.h>
#import <CallKit/CallKit.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static const NSTimeInterval kTapRecency      = 0.85; // a content tap reads as intent this long
static const NSTimeInterval kFeedVideoWindow = 1.5;  // a re-tap on a video bypasses the guard
static const NSTimeInterval kReelsWindow     = 3.0;
static const NSTimeInterval kStoryWindow     = 5.0;
static const NSTimeInterval kReleaseGuard    = 3.0;  // passive autoplay may not re-grab this soon
static const NSTimeInterval kTapMaxDuration  = 0.45;
static const CGFloat        kTapMaxTravel    = 14.0;

static NSTimeInterval gLastContentTap = 0.0;
static NSTimeInterval gFeedVideoUntil = 0.0;
static NSTimeInterval gReelsUntil     = 0.0;
static NSTimeInterval gStoryUntil     = 0.0;
static NSTimeInterval gGuardUntil     = 0.0;

static NSMapTable<UITouch *, NSValue *>  *gTouchPoint; // touch -> began location
static NSMapTable<UITouch *, NSNumber *> *gTouchTime;  // touch -> began uptime

static inline NSTimeInterval FBPNow(void) { return NSProcessInfo.processInfo.systemUptime; }

static inline BOOL FBPIsPlayback(AVAudioSessionCategory category) {
    return [category isEqualToString:AVAudioSessionCategoryPlayback];
}

/// A deliberate playback is in progress or was just requested.
static BOOL FBPIntentActive(void) {
    NSTimeInterval now = FBPNow();
    return (gLastContentTap > 0.0 && now - gLastContentTap <= kTapRecency) ||
           gFeedVideoUntil > now || gReelsUntil > now || gStoryUntil > now;
}

static BOOL FBPNoActiveCall(void) {
    static CXCallObserver *observer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ observer = [CXCallObserver new]; });
    for (CXCall *call in observer.calls) {
        if (!call.hasEnded) return NO;
    }
    return YES;
}

static BOOL gHeldFocus = NO; // a deliberate tap let Facebook take exclusive playback

// Facebook PV: an in-app call (the usual case on a re-signed build, which gets no
// VoIP push and so no CallKit call) is invisible to CXCallObserver. Any request
// for a microphone category or a chat mode latches "call in progress": while it
// holds, and for a while after, nothing here touches the session.
static NSTimeInterval gCallLatchUntil = 0.0;
static const NSTimeInterval kCallLatch = 20.0;
static void FBPNoteCallAudio(AVAudioSessionCategory category, AVAudioSessionMode mode) {
    BOOL mic = [category isEqualToString:AVAudioSessionCategoryPlayAndRecord] ||
               [category isEqualToString:AVAudioSessionCategoryRecord] ||
               [category isEqualToString:AVAudioSessionCategoryMultiRoute];
    BOOL chat = [mode isEqualToString:AVAudioSessionModeVoiceChat] ||
                [mode isEqualToString:AVAudioSessionModeVideoChat];
    if (mic || chat) {
        gCallLatchUntil = FBPNow() + kCallLatch;
        gHeldFocus = NO;
        FBPLog(@"[audio] call audio %@/%@: hands off for %.0fs", category, mode ?: @"-", kCallLatch);
    }
}
static BOOL FBPCallLatched(AVAudioSession *session) {
    AVAudioSessionCategory c = session.category;
    if ([c isEqualToString:AVAudioSessionCategoryPlayAndRecord] ||
        [c isEqualToString:AVAudioSessionCategoryRecord]) gCallLatchUntil = FBPNow() + kCallLatch;
    return gCallLatchUntil > FBPNow();
}

// A call may still be dialling while the audio category is Playback. Conversely
// an in-app call or recording may use the microphone without a CallKit call.
static BOOL FBPAllowsMediaAdjustment(AVAudioSession *session,
                                     AVAudioSessionCategory requested,
                                     AVAudioSessionMode mode) {
    if (!FBPIsPlayback(requested) || !FBPEnabled(FBPKeyAudioFocus)) return NO;
    if (FBPCallLatched(session)) return NO;
    if (mode && ![mode isEqualToString:AVAudioSessionModeDefault]) return NO;
    if (![session.mode isEqualToString:AVAudioSessionModeDefault]) return NO;
    AVAudioSessionCategory current = session.category;
    if (!FBPIsPlayback(current) &&
        ![current isEqualToString:AVAudioSessionCategoryAmbient] &&
        ![current isEqualToString:AVAudioSessionCategorySoloAmbient]) return NO;

    return FBPNoActiveCall() && ![FBPReelsPiP isActive];
}

static BOOL FBPShouldDowngrade(AVAudioSession *session) {
    if (FBPIntentActive()) return NO;
    return gGuardUntil > FBPNow() || session.isOtherAudioPlaying;
}

// Leaving a player invalidates UI intent only. A stale playback request must
// never cause setActive:NO or a category change after a call takes over.
static void FBPResetPlaybackIntent(BOOL armGuard) {
    gGuardUntil = armGuard ? FBPNow() + kReleaseGuard : 0.0;
    gLastContentTap = gFeedVideoUntil = gReelsUntil = gStoryUntil = 0.0;
}

// Hand the music back to other apps after a deliberate video, but only from
// plain media playback: never during a CallKit call, never from a recording or
// call category or a non-default mode, never while PiP plays. Deactivation only;
// the category is left alone so a call that follows finds it untouched.
static void FBPHandBackAudio(void) {
    if (!gHeldFocus || !FBPEnabled(FBPKeyAudioFocus)) return;
    // Playing on in the background is the point of that setting; leave it be.
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    gHeldFocus = NO;
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (!FBPIsPlayback(session.category)) return;
    if (![session.mode isEqualToString:AVAudioSessionModeDefault]) return;
    if (!FBPNoActiveCall() || [FBPReelsPiP isActive] || FBPCallLatched(session)) return;
    FBPLog(@"[audio] hand back to other apps");
    [session setActive:NO
           withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                 error:nil];
}

/// Classify a finished tap. Only the video/story content surfaces grant intent;
/// a tab-bar or chrome tap resolves here with none. Everything else falls
/// through without arming anything, so passive scrolling never counts.
static void FBPClassifyTap(UIView *view) {
    for (UIView *cursor = view; cursor; cursor = cursor.superview) {
        NSString *name = NSStringFromClass(cursor.class);
        if ([name isEqualToString:@"FBVideoPlaybackContainerView"]) {
            gLastContentTap = FBPNow();
            gFeedVideoUntil = FBPNow() + kFeedVideoWindow;
            return;
        }
        if ([name isEqualToString:@"FDSStoriesTileInternalPressStateBackingView"]) {
            gLastContentTap = FBPNow();
            gStoryUntil = FBPNow() + kStoryWindow;
            return;
        }
        if ([name isEqualToString:@"FBTabBarItemDefaultView"] ||
            [name isEqualToString:@"FBFloatingTabBar.FBFloatingTabBarItemView"]) {
            NSString *label = cursor.accessibilityLabel ?: @"";
            if ([label localizedCaseInsensitiveContainsString:@"reel"] ||
                [label localizedCaseInsensitiveContainsString:@"video"]) {
                gLastContentTap = FBPNow();
                gReelsUntil = FBPNow() + kReelsWindow;
            }
            return;
        }
    }
}

#pragma mark - AVAudioSession

%group FBPAudioSession
%hook AVAudioSession

- (BOOL)setCategory:(AVAudioSessionCategory)category error:(NSError **)error {
    FBPNoteCallAudio(category, nil);
    if (FBPAllowsMediaAdjustment(self, category, nil)) {
        if (FBPShouldDowngrade(self)) { FBPLog(@"[audio] autoplay mixed with other audio"); return %orig(AVAudioSessionCategoryAmbient, error); }
        if (FBPIntentActive()) gHeldFocus = YES;
    }
    return %orig;
}

- (BOOL)setCategory:(AVAudioSessionCategory)category
        withOptions:(AVAudioSessionCategoryOptions)options
              error:(NSError **)error {
    FBPNoteCallAudio(category, nil);
    if (!FBPAllowsMediaAdjustment(self, category, nil)) return %orig;
    if (FBPShouldDowngrade(self))
        return %orig(AVAudioSessionCategoryAmbient,
                     options | AVAudioSessionCategoryOptionMixWithOthers, error);
    if (FBPIntentActive()) { options &= ~AVAudioSessionCategoryOptionMixWithOthers; gHeldFocus = YES; }
    return %orig(category, options, error);
}

- (BOOL)setCategory:(AVAudioSessionCategory)category
               mode:(AVAudioSessionMode)mode
            options:(AVAudioSessionCategoryOptions)options
              error:(NSError **)error {
    FBPNoteCallAudio(category, mode);
    if (!FBPAllowsMediaAdjustment(self, category, mode)) return %orig;
    if (FBPShouldDowngrade(self))
        return %orig(AVAudioSessionCategoryAmbient, mode,
                     options | AVAudioSessionCategoryOptionMixWithOthers, error);
    if (FBPIntentActive()) { options &= ~AVAudioSessionCategoryOptionMixWithOthers; gHeldFocus = YES; }
    return %orig(category, mode, options, error);
}

- (BOOL)setCategory:(AVAudioSessionCategory)category
               mode:(AVAudioSessionMode)mode
 routeSharingPolicy:(AVAudioSessionRouteSharingPolicy)policy
            options:(AVAudioSessionCategoryOptions)options
              error:(NSError **)error {
    FBPNoteCallAudio(category, mode);
    if (!FBPAllowsMediaAdjustment(self, category, mode)) return %orig;
    if (FBPShouldDowngrade(self))
        return %orig(AVAudioSessionCategoryAmbient, mode, policy,
                     options | AVAudioSessionCategoryOptionMixWithOthers, error);
    if (FBPIntentActive()) { options &= ~AVAudioSessionCategoryOptionMixWithOthers; gHeldFocus = YES; }
    return %orig(category, mode, policy, options, error);
}

- (BOOL)setMode:(AVAudioSessionMode)mode error:(NSError **)error {
    FBPNoteCallAudio(self.category, mode);
    return %orig;
}

%end
%end // FBPAudioSession

#pragma mark - Tap intent

%group FBPAudioIntent
%hook UIApplication

- (void)sendEvent:(UIEvent *)event {
    %orig;
    if (!FBPEnabled(FBPKeyAudioFocus) || event.type != UIEventTypeTouches) return;
    for (UITouch *touch in event.allTouches) {
        if (touch.phase == UITouchPhaseBegan) {
            [gTouchPoint setObject:[NSValue valueWithCGPoint:[touch locationInView:nil]] forKey:touch];
            [gTouchTime setObject:@(FBPNow()) forKey:touch];
            continue;
        }
        if (touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled) continue;

        NSValue *startValue = [gTouchPoint objectForKey:touch];
        NSNumber *startTime = [gTouchTime objectForKey:touch];
        [gTouchPoint removeObjectForKey:touch];
        [gTouchTime removeObjectForKey:touch];
        if (touch.phase != UITouchPhaseEnded || !startValue || !startTime) continue;

        CGPoint start = startValue.CGPointValue;
        CGPoint end = [touch locationInView:nil];
        CGFloat travel = hypot(end.x - start.x, end.y - start.y);
        if (FBPNow() - startTime.doubleValue > kTapMaxDuration || travel > kTapMaxTravel) continue;
        FBPClassifyTap(touch.view);
    }
}

%end
%end // FBPAudioIntent

#pragma mark - Reset intent on feed return

%group FBPAudioFeedRelease
%hook FBNewsFeedViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    FBPResetPlaybackIntent(YES);
    FBPHandBackAudio();
}

%end
%end // FBPAudioFeedRelease

#pragma mark - Story viewer lifecycle

%group FBPAudioStory
%hook FBSnacksViewerViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (FBPEnabled(FBPKeyAudioFocus)) gStoryUntil = FBPNow() + kStoryWindow;
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    if (((UIViewController *)self).isBeingDismissed) { FBPResetPlaybackIntent(YES); FBPHandBackAudio(); }
}

%end
%end // FBPAudioStory

#pragma mark - Init

void FBPInitAudioFocus(void) {
    FBP_ONCE(gAudioSession) {
        gTouchPoint = [NSMapTable weakToStrongObjectsMapTable];
        gTouchTime = [NSMapTable weakToStrongObjectsMapTable];
        %init(FBPAudioSession);
        %init(FBPAudioIntent);
        // Clear only local tap state, including when a call backgrounds Facebook.
        [NSNotificationCenter.defaultCenter
            addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) { FBPResetPlaybackIntent(NO); }];
    }

    if (objc_getClass("FBNewsFeedViewController")) {
        FBP_ONCE(gFeedRelease) { %init(FBPAudioFeedRelease); }
    } else {
        FBPLogOnce(@"audio: FBNewsFeedViewController not found — no feed-return release");
    }

    if (objc_getClass("FBSnacksViewerViewController")) {
        FBP_ONCE(gStoryLifecycle) { %init(FBPAudioStory); }
    } else {
        FBPLogOnce(@"audio: FBSnacksViewerViewController not found — no story release");
    }
}
