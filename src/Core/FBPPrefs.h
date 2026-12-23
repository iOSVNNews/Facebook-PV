// Preference store backed by the com.iosvn.facebookpv defaults suite, plus the
// FBPEnabled() shorthand used throughout the hooks.

#import "FBPV.h"

NS_ASSUME_NONNULL_BEGIN

/// Preference store, backed by the @c com.iosvn.facebookpv suite.
///
/// Defaults are registered once at launch so an unset option reads as its
/// intended value rather than NO.
@interface FBPPrefs : NSObject

@property (class, readonly) FBPPrefs *shared;

- (BOOL)boolForKey:(NSString *)key;
- (void)setBool:(BOOL)value forKey:(NSString *)key;

/// For values the tweak records rather than the user sets — a timestamp, say.
/// Unlike the setters above these are not followed by -commit, so writing one
/// does not announce a settings change to the hooks.
- (double)doubleForKey:(NSString *)key;
- (void)setDouble:(double)value forKey:(NSString *)key;

- (nullable NSString *)stringForKey:(NSString *)key;
- (void)setString:(nullable NSString *)value forKey:(NSString *)key;

/// Writes, synchronises, and posts @c FBPSettingsDidChangeNotification.
- (void)commit;

/// What the user changed and the tweak noted, without the defaults.
- (NSDictionary<NSString *, id> *)stored;
/// Puts these in the place of all of it, then commits. Plain strings and numbers.
- (void)replaceStoredWith:(NSDictionary<NSString *, id> *)values;

/// Restores every option to its default, then commits.
- (void)resetToDefaults;

@end

/// Shorthand used throughout the hooks.
static inline BOOL FBPEnabled(NSString *key) {
    return [FBPPrefs.shared boolForKey:key];
}

NS_ASSUME_NONNULL_END
