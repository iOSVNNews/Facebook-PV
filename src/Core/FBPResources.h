#import "FBPV.h"

NS_ASSUME_NONNULL_BEGIN

/// Located by absolute path; on rootless jailbreaks it is relative to the
/// jbroot, so several candidates are tried in order.
@interface NSBundle (FBPV)
@property (class, readonly) NSBundle *fbp_resourceBundle;
/// NO when FacebookPV.bundle was not found and fbp_resourceBundle is only the
/// app's main bundle. Text and the colour marks then come from the dylib itself.
@property (class, readonly) BOOL fbp_hasResourceBundle;
@end

@interface UIImage (FBPV)
+ (nullable UIImage *)fbp_imageNamed:(NSString *)name;
/// A colour mark (logo, facebook, telegram) in its own colours, from the bundle
/// or, when the bundle is missing, from the copy built into the dylib.
+ (nullable UIImage *)fbp_artworkNamed:(NSString *)name;
+ (nullable UIImage *)fbp_symbolNamed:(NSString *)name size:(CGFloat)size;
+ (nullable UIImage *)fbp_symbolNamed:(NSString *)name
                                 size:(CGFloat)size
                               weight:(UIImageSymbolWeight)weight;
@end

// C linkage: the .xm files compile as Objective-C++ and the rest as
// Objective-C, so otherwise the two halves disagree on the symbol names.
#ifdef __cplusplus
extern "C" {
#endif

extern UIColor *FBPTintColor(void);

/// Fixed dark palette, pinned regardless of the host theme. Views that use
/// these must be FBP-prefixed so the OLED sweep leaves their colours alone.
extern UIColor *FBPPanelColor(void);
extern UIColor *FBPCardColor(void);
extern UIColor *FBPIconColor(void);

extern UIFont *FBPFont(CGFloat size, UIFontWeight weight);

/// Centres an alert's title and message, which iOS 26 lays out leading-aligned.
extern void FBPCenterAlertText(UIAlertController *alert);

/// The repository mark that sits opposite the back button on every page of the
/// tweak's own UI: the bundle artwork redrawn at bar size, tinted to match, and
/// without the glass capsule iOS 26 puts behind a bar item.
extern UIBarButtonItem *FBPRepositoryBarButtonItem(id target, SEL action);

/// A picture of the reaction sets ("face_1_love", "turn_11_like.webp"), from the bundle or
/// from the copy inside the dylib. Nil when there is none.
extern NSData * _Nullable FBPArtData(NSString *file);
extern UIImage * _Nullable FBPArtImage(NSString *name);

extern NSString *FBPLocalizedString(NSString *key);

#define FBPL(key) FBPLocalizedString(key)

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
