// Preference store implementation. Registers default values at launch and posts
// a change notification on commit.

#import "FBPPrefs.h"
#import "FBPHealth.h"
#import "FBPWallpaper.h"
#import "FBPFaces.h"
#import "FBPTitle.h"
#import "FBPExtras.h"

static NSString *const kSuiteName = @"com.iosvn.facebookpv.prefs";

@implementation FBPPrefs {
    NSUserDefaults *_defaults;
}

+ (FBPPrefs *)shared {
    static FBPPrefs *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[self alloc] init]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuiteName];
        [_defaults registerDefaults:[self.class defaultValues]];
    }
    return self;
}

+ (NSDictionary<NSString *, id> *)defaultValues {
    // Every feature ships enabled, so the tweak works out of the box; the user
    // turns off whatever they do not want. Only onboarding state starts off.
    return @{
        FBPKeyNoAds            : @YES,
        // Off: which suggested posts are worth seeing is a matter of taste, so
        // the choice stays the user's rather than one the tweak makes for them.
        FBPKeyNoRecs           : @YES,   // Facebook VN: suggested posts hidden by default
        FBPKeyNoPYMK           : @YES,
        FBPKeyNoReels          : @YES,
        FBPKeyNoStories        : @YES,
        // Off: the tray is the one piece of feed clutter people often want,
        // so removing it is opt-in rather than something an update does.
        FBPKeyNoMainStories    : @NO,
        FBPKeyNoStoryPYMK      : @YES,
        FBPKeyNoThreads        : @YES,
        FBPKeyNoGroupSuggestions : @YES,
        FBPKeyNoSuggestedPages : @YES,
        FBPKeyNoSurveys        : @YES,
        FBPKeyKeepFeedPosition : @YES,
        FBPKeyNoAutoRefresh    : @YES,
        // Off: each takes something away that not everyone wants gone. Whole
        // posts by honest creators, posts worth a second look, the record the
        // Reels feed avoids repeats with, and what Facebook hears from iOS.
        FBPKeyNoAILabels       : @NO,
        FBPKeyNoSeenPosts      : @NO,
        FBPKeyNoTelemetry      : @NO,
        FBPKeyNoSystemUpdate   : @YES,   // the warning itself is still told once, see FBPSystemUpdate
        FBPKeyNoWatchHistory   : @NO,
        FBPKeyReelsKeepSpeed   : @YES,   // does nothing until a speed is picked
        FBPKeyHDPhotos         : @YES,
        FBPKeyHideTyping       : @NO,
        FBPKeyNoAppUpdate      : @YES,
        FBPKeyOwnSeal          : @NO,
        FBPKeyOwnColour        : @NO,
        FBPKeyNoCommentProductBanner : @YES,
        FBPKeyPublicAlias : @YES,
        FBPKeyNoSearchHistory  : @NO,
        FBPKeyNoVisitHistory   : @NO,
        FBPKeyNoCommentEmojiBar : @YES,
        FBPKeyAllComments      : @YES,
        FBPKeyReelsAutoScroll    : @YES,
        FBPKeyBlockCalls         : @YES,  // only with Messenger installed, see FBPCallBlocker
        FBPKeyNoReelsRecommended : @YES,
        FBPKeyNoReelsSearchBar : @YES,
        FBPKeyNoReelsCards     : @YES,
        FBPKeyNoReelsFollow    : @YES,
        FBPKeyConfirmComment   : @NO,
        FBPKeyConfirmFriend    : @NO,
        FBPKeyConfirmShare     : @NO,
        FBPKeyConfirmFollow    : @NO,
        FBPKeyConfirmPost      : @NO,
        FBPKeyReelsDownloaderEnabled : @YES,
        FBPKeyStoryDownloaderEnabled : @YES,
        FBPKeyDownloadQualityPicker : @YES,
        FBPKeyReelsHideOverlay : @YES,
        FBPKeyReelsPiPEnabled  : @NO,
        FBPKeyBackgroundPlay   : @NO,
        FBPKeyReelsCinema      : @NO,
        FBPKeyAnonymousStories : @YES,
        FBPKeyNoAutoNext       : @NO,    // Facebook VN: stories advance on their own, as in the app
        FBPKeyFeedLike         : @YES,
        FBPKeyOLED             : @NO,
        FBPKeyOLEDDividers     : @YES,
        // Off by default: both hide a whole left-menu section, and a section
        // whose run cannot be bounded took the rest of the menu with it.
        FBPKeyHideSidebarUpgrades     : @NO,
        FBPKeyHideSidebarAlsoFromMeta : @NO,
        FBPKeyGlassTabBar      : @NO,
        FBPKeyDeepLog          : @YES,
        FBPFacesSet            : @"1",
        FBPFacesSuper          : @YES,
        FBPTitleShine          : @YES,
        FBPKeyLight            : @"auto",
        FBPKeySeason           : @"auto",
        FBPKeyPetalsDao        : @YES,
        FBPKeyPetalsMai        : @YES,
        FBPKeyLock             : @"off",
        FBPKeyLimit            : @"off",
        FBPKeyReader           : @YES,
        FBPKeyTapCopy          : @NO,    // a single tap on words then waits a moment: theirs to choose
        FBPKeyBook             : @NO,
        FBPWallGlass           : @YES,
        FBPWallCards           : @YES,
        FBPWallLS              : @NO,
        FBPWallDim             : @0.35,
        FBPWallContrast        : @YES,
        FBPWallEnabled         : @NO,
        // On: Facebook drives the display's EDR headroom for an HDR reel, so
        // the video is brighter in the app than in the picture-in-picture
        // window, and leaving and re-entering the app swings the brightness
        // back and forth. Standard range keeps it steady.
        FBPKeyDisableHDR       : @NO,    // Facebook VN: HDR video plays as Facebook ships it; tone-mapping to SDR read as lower quality
        // Facebook VN: the tweak's own interface defaults to Vietnamese.
        FBPKeyLanguage         : @"vi",
        FBPKeyAudioFocus       : @YES,
        FBPKeyLinksInSafari    : @YES,
        // The diagnostic log is kept across launches by default; everything the
        // tweak does is captured into it, so there are no per-feature log toggles.
        FBPKeyLogsKeep         : @YES,
        FBPKeyOLEDGreyDiag     : @NO,
        FBPKeyKeychainRebind   : @YES,
        FBPKeyNotifClientSync  : @YES,
        FBPKeyNotifFlatList    : @YES,
        FBPKeyNotifNewestFirst : @YES,
        FBPKeyLogFeedUnits     : @YES,
        FBPKeyLogKeychain      : @YES,
        // The Facebook VN repo is private: the public releases API cannot see
        // it, so the launch check stays off unless switched on.
        FBPKeyNotifyUpdates    : @NO,
        // Off: sweeping on every launch makes a cold start of every start, and
        // the schedule below covers the same ground without that cost.
        FBPKeyAutoClearCache   : @NO,
        // "off", "12" or "24": the UTC clock times an automatic sweep runs at.
        // A day is enough to keep the caches from growing without throwing
        // away what the app just prefetched.
        FBPKeyCacheSchedule    : @"24",
    };
}

- (BOOL)boolForKey:(NSString *)key {
    FBPHealthAsked(key);
    return [_defaults boolForKey:key];
}

- (void)setBool:(BOOL)value forKey:(NSString *)key {
    [_defaults setBool:value forKey:key];
}

- (double)doubleForKey:(NSString *)key {
    return [_defaults doubleForKey:key];
}

- (void)setDouble:(double)value forKey:(NSString *)key {
    [_defaults setDouble:value forKey:key];
}

- (NSString *)stringForKey:(NSString *)key {
    id value = [_defaults objectForKey:key];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

- (void)setString:(NSString *)value forKey:(NSString *)key {
    if (value) {
        [_defaults setObject:value forKey:key];
    } else {
        [_defaults removeObjectForKey:key];
    }
}

- (void)commit {
    [_defaults synchronize];
    [NSNotificationCenter.defaultCenter
        postNotificationName:FBPSettingsDidChangeNotification
                      object:nil];
}

- (NSDictionary<NSString *, id> *)stored {
    return [_defaults persistentDomainForName:kSuiteName] ?: @{};
}

- (void)replaceStoredWith:(NSDictionary<NSString *, id> *)values {
    for (NSString *key in self.stored) if (!values[key]) [_defaults removeObjectForKey:key];
    [values enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, __unused BOOL *stop) { [self->_defaults setObject:value forKey:key]; }];
    [self commit];
}

- (void)resetToDefaults {
    [_defaults removePersistentDomainForName:kSuiteName];
    [_defaults registerDefaults:[self.class defaultValues]];
    [self commit];
}

@end
