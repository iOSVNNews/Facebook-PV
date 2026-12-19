// Facebook PV: auto-scroll Reels.
//
// Facebook 590 ships its own Reels auto-advance (the reel moves on after a set
// number of loops, with a toggle in the reel's "…" menu), held shut by
// MobileConfig/QE gates. With the switch on, those gates answer "eligible,
// default on, one loop, show the toggle"; with it off every getter calls
// through, so the app behaves as shipped. Each class is hooked only if it
// exists and answers the selector, so a renamed gate costs the feature, never
// the app.
//
// Gates verified in FBSharedFramework 590.1.0 (selector · type encoding):
//   FBUddConfig                       -autoAdvanceDefaultOff  B
//                                     -autoAdvanceLoopCount   q
//                                     -enableAutoscrollToggleUI B
//   FBVideoHomeShortsVDDConfiguration -autoAdvanceDefaultOff  B / -autoAdvanceLoopCount q
//   FBVideoHomeExperimentConfigurationProviderAbstractDefaultImplementation (same two)
//   FBVideoFeedShortsChannelContext   -isAutoAdvanceEnabled   B
//   FBShortsVDDAutoAdvanceEligibility +FBShortsVDDAutoAdvanceIsEligibleWithLaunchLocation:isChainingDisabled:session: B
//   FBShortsInlineOptionsPluginContextImpl -enableAutoscrollToggleUI B

#import "FBPlus.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <objc/runtime.h>

static inline BOOL FBPAutoScrollOn(void) {
    return FBPEnabled(FBPKeyReelsAutoScroll);
}

#pragma mark - FBUddConfig

%group FBPAutoScrollUdd
%hook _TtC11FBUddConfig11FBUddConfig
- (BOOL)autoAdvanceDefaultOff {
    if (FBPAutoScrollOn()) return NO;
    return %orig;
}
- (long long)autoAdvanceLoopCount {
    long long loops = %orig;
    if (FBPAutoScrollOn()) return 1;
    return loops;
}
- (BOOL)enableAutoscrollToggleUI {
    if (FBPAutoScrollOn()) return YES;
    return %orig;
}
%end
%end

#pragma mark - Video home configurations

%group FBPAutoScrollVDD
%hook _TtC50FBVideoHomeShortsVDDConfigurationProviderImplSwift33FBVideoHomeShortsVDDConfiguration
- (BOOL)autoAdvanceDefaultOff {
    if (FBPAutoScrollOn()) return NO;
    return %orig;
}
- (long long)autoAdvanceLoopCount {
    long long loops = %orig;
    if (FBPAutoScrollOn()) return 1;
    return loops;
}
%end
%end

%group FBPAutoScrollExperiment
%hook _TtC47FBVideoHomeExperimentConfigurationProviderSwift71FBVideoHomeExperimentConfigurationProviderAbstractDefaultImplementation
- (BOOL)autoAdvanceDefaultOff {
    if (FBPAutoScrollOn()) return NO;
    return %orig;
}
- (long long)autoAdvanceLoopCount {
    long long loops = %orig;
    if (FBPAutoScrollOn()) return 1;
    return loops;
}
%end
%end

#pragma mark - Channel context and eligibility

%group FBPAutoScrollContext
%hook FBVideoFeedShortsChannelContext
- (BOOL)isAutoAdvanceEnabled {
    FBPTraceFire("reels.autoscroll.channelContext");
    if (FBPAutoScrollOn()) return YES;
    return %orig;
}
%end
%end

%group FBPAutoScrollEligibility
%hook _TtC33FBShortsVDDAutoAdvanceEligibility33FBShortsVDDAutoAdvanceEligibility
+ (BOOL)FBShortsVDDAutoAdvanceIsEligibleWithLaunchLocation:(unsigned long long)location
                                         isChainingDisabled:(BOOL)chainingDisabled
                                                    session:(id)session {
    FBPTraceFire("reels.autoscroll.eligibility");
    if (FBPAutoScrollOn()) return YES;
    return %orig;
}
%end
%end

%group FBPAutoScrollToggleUI
%hook FBShortsInlineOptionsPluginContextImpl
- (BOOL)enableAutoscrollToggleUI {
    if (FBPAutoScrollOn()) return YES;
    return %orig;
}
%end
%end

#pragma mark - Init

static BOOL FBPAutoScrollHas(const char *className, SEL selector, BOOL classMethod) {
    Class cls = objc_getClass(className);
    if (!cls) return NO;
    return classMethod ? [cls respondsToSelector:selector]
                       : [cls instancesRespondToSelector:selector];
}

void FBPInitReelsAutoScrollHooks(void) {
    if (FBPAutoScrollHas("_TtC11FBUddConfig11FBUddConfig",
                         @selector(autoAdvanceLoopCount), NO)) {
        FBP_ONCE(gAutoScrollUdd) { %init(FBPAutoScrollUdd); }
    }
    if (FBPAutoScrollHas("_TtC50FBVideoHomeShortsVDDConfigurationProviderImplSwift33FBVideoHomeShortsVDDConfiguration",
                         @selector(autoAdvanceLoopCount), NO)) {
        FBP_ONCE(gAutoScrollVDD) { %init(FBPAutoScrollVDD); }
    }
    if (FBPAutoScrollHas("_TtC47FBVideoHomeExperimentConfigurationProviderSwift71FBVideoHomeExperimentConfigurationProviderAbstractDefaultImplementation",
                         @selector(autoAdvanceLoopCount), NO)) {
        FBP_ONCE(gAutoScrollExperiment) { %init(FBPAutoScrollExperiment); }
    }
    if (FBPAutoScrollHas("FBVideoFeedShortsChannelContext",
                         @selector(isAutoAdvanceEnabled), NO)) {
        FBP_ONCE(gAutoScrollContext) { %init(FBPAutoScrollContext); }
    }
    if (FBPAutoScrollHas("_TtC33FBShortsVDDAutoAdvanceEligibility33FBShortsVDDAutoAdvanceEligibility",
                         @selector(FBShortsVDDAutoAdvanceIsEligibleWithLaunchLocation:isChainingDisabled:session:), YES)) {
        FBP_ONCE(gAutoScrollEligibility) { %init(FBPAutoScrollEligibility); }
    }
    if (FBPAutoScrollHas("FBShortsInlineOptionsPluginContextImpl",
                         @selector(enableAutoscrollToggleUI), NO)) {
        FBP_ONCE(gAutoScrollToggleUI) { %init(FBPAutoScrollToggleUI); }
    }
}
