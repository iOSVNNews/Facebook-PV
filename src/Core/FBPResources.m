// Resource-bundle location and the image, tint, and font helper implementations.

#import "FBPResources.h"
#import "FBPPrefs.h"

#import <dlfcn.h>

// The tweak's own strings and colour marks, carried inside the dylib so it still
// reads right when FacebookPV.bundle was left out of the IPA. Written by
// scripts/embed_resources.py on every make; absent in a tree that never ran it.
#if __has_include("Generated/FBPEmbeddedResources.h")
#import "Generated/FBPEmbeddedResources.h"
#endif

#if __has_include(<rootless.h>)
#import <rootless.h>
#endif

static NSString *const kBundleName = @"FacebookPV.bundle";

/// The bundle ships beside the dylib in every packaging layout, so asking the
/// loader where this code came from finds it whatever the jailbreak root is
/// called. A roothide root is named afresh on each jailbreak, so no path baked
/// in at build time can name it.
static NSString *FBPCodePath(void) {
    Dl_info info;
    if (!dladdr((const void *)&FBPCodePath, &info) || !info.dli_fname) return nil;
    NSString *image = @(info.dli_fname);
    return image.length ? image : nil;
}

static NSString *FBPBundleBesideCode(void) {
    NSString *image = FBPCodePath();
    if (!image) return nil;
    // <root>/Library/MobileSubstrate/DynamicLibraries/FacebookPV.dylib
    NSString *library = image.stringByDeletingLastPathComponent
                             .stringByDeletingLastPathComponent
                             .stringByDeletingLastPathComponent;
    if (![library.lastPathComponent isEqualToString:@"Library"]) return nil;
    return [library stringByAppendingPathComponent:
        [@"Application Support" stringByAppendingPathComponent:kBundleName]];
}

static BOOL gFBPOwnBundle;

@implementation NSBundle (FBPV)

+ (BOOL)fbp_hasResourceBundle {
    (void)NSBundle.fbp_resourceBundle;
    return gFBPOwnBundle;
}

+ (NSBundle *)fbp_resourceBundle {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];

        NSString *beside = FBPBundleBesideCode();
        if (beside) [candidates addObject:beside];

#if __has_include(<rootless.h>)
        // Rootless / roothide: the real path is prefixed at build time.
        [candidates addObject:ROOT_PATH_NS(@"/Library/Application Support/FacebookPV.bundle")];
#endif
        [candidates addObject:@"/var/jb/Library/Application Support/FacebookPV.bundle"];
        [candidates addObject:@"/Library/Application Support/FacebookPV.bundle"];

        for (NSString *path in candidates) {
            if ([NSFileManager.defaultManager fileExistsAtPath:path]) {
                bundle = [NSBundle bundleWithPath:path];
                if (bundle) break;
            }
        }

        if (!bundle) {
            // Injected by a signer: the bundle sits beside the dylib (often in
            // Frameworks/), or next to the app's executable.
            NSMutableArray<NSString *> *injected = [NSMutableArray array];
            NSString *code = FBPCodePath();
            if (code) [injected addObject:[code.stringByDeletingLastPathComponent
                                              stringByAppendingPathComponent:kBundleName]];
            NSString *app = NSBundle.mainBundle.bundlePath;
            [injected addObject:[app stringByAppendingPathComponent:kBundleName]];
            [injected addObject:[[app stringByAppendingPathComponent:@"Frameworks"]
                                    stringByAppendingPathComponent:kBundleName]];
            for (NSString *path in injected) {
                if (![NSFileManager.defaultManager fileExistsAtPath:path]) continue;
                bundle = [NSBundle bundleWithPath:path];
                if (bundle) break;
            }
        }

        if (bundle) {
            gFBPOwnBundle = YES;
        } else {
            // Text and the colour marks still come from inside the dylib; only
            // the reaction sets and the bundled font are missing.
            FBPLog(@"resource bundle not found — using the text built into the dylib");
            bundle = NSBundle.mainBundle;
        }
    });
    return bundle;
}

@end

// Looking one up goes through the system's whole catalogue. The settings asked for dozens of the
// same ones with every row that came into sight, and that is what made them stutter.
static UIImage *kept(NSString *key, UIImage *(^make)(void)) {
    // A name that is not there is remembered as well: looking for it read the whole folder each time.
    static NSCache<NSString *,id> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    id known = [cache objectForKey:key];
    if (!known) {
        known = make() ?: (id)NSNull.null;
        [cache setObject:known forKey:key];
    }
    return known == NSNull.null ? nil : known;
}

/// One of the colour marks the dylib carries, at @3x. Nil for any other name.
static UIImage *FBPEmbeddedImage(NSString *name) {
#ifdef FBP_HAS_EMBEDDED_RESOURCES
    const char *wanted = name.UTF8String;
    if (!wanted) return nil;
    for (size_t i = 0; i < sizeof(kFBPEmbeddedImages) / sizeof(kFBPEmbeddedImages[0]); i++) {
        if (strcmp(kFBPEmbeddedImages[i].name, wanted) != 0) continue;
        NSData *data = [NSData dataWithBytesNoCopy:(void *)kFBPEmbeddedImages[i].bytes
                                            length:kFBPEmbeddedImages[i].length
                                      freeWhenDone:NO];
        return [UIImage imageWithData:data scale:3.0];
    }
#endif
    return nil;
}

@implementation UIImage (FBPV)

+ (UIImage *)fbp_artworkNamed:(NSString *)name {
    if (!name.length) return nil;
    return kept([@"art/" stringByAppendingString:name], ^UIImage *{
        UIImage *image = NSBundle.fbp_hasResourceBundle
            ? [UIImage imageNamed:name inBundle:NSBundle.fbp_resourceBundle compatibleWithTraitCollection:nil]
            : nil;
        image = image ?: FBPEmbeddedImage(name);
        return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    });
}

+ (UIImage *)fbp_imageNamed:(NSString *)name {
    if (!name.length) return nil;
    return kept(name, ^UIImage *{ return [self fbp_readImageNamed:name]; });
}

+ (UIImage *)fbp_readImageNamed:(NSString *)name {
    // Facebook VN: its own glyph set (SF Symbols) instead of the bundled one.
    static NSDictionary<NSString *, NSString *> *symbols;
    static dispatch_once_t symbolsOnce;
    dispatch_once(&symbolsOnce, ^{
        symbols = @{ @"ads" : @"megaphone.fill", @"alert" : @"exclamationmark.bubble.fill",
                     @"at" : @"at", @"download" : @"arrow.down.circle.fill", @"eye" : @"eye.fill",
                     @"github" : @"chevron.left.forwardslash.chevron.right", @"group" : @"person.3.fill",
                     @"incognito" : @"eye.slash.fill", @"magic" : @"wand.and.stars",
                     @"people" : @"person.2.fill", @"reels" : @"play.rectangle.on.rectangle.fill",
                     @"setting" : @"gearshape.fill" };
    });
    NSString *symbol = symbols[name];
    if (symbol) {
        UIImage *sf = [UIImage systemImageNamed:symbol
                              withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20
                                                                                                weight:UIImageSymbolWeightSemibold]];
        if (sf) return [sf imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    // Without the bundle, Facebook's own artwork of the same name must not stand in.
    UIImage *image = NSBundle.fbp_hasResourceBundle
        ? [UIImage imageNamed:name inBundle:NSBundle.fbp_resourceBundle compatibleWithTraitCollection:nil]
        : nil;
    image = image ?: FBPEmbeddedImage(name);
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

+ (UIImage *)fbp_symbolNamed:(NSString *)name size:(CGFloat)size {
    return [self fbp_symbolNamed:name size:size weight:UIImageSymbolWeightRegular];
}

+ (UIImage *)fbp_symbolNamed:(NSString *)name
                        size:(CGFloat)size
                      weight:(UIImageSymbolWeight)weight {
    if (!name.length) return nil;
    return kept([NSString stringWithFormat:@"%@/%.1f/%ld", name, size, (long)weight], ^UIImage *{
        UIImageSymbolConfiguration *config =
            [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
        UIImage *image = [UIImage systemImageNamed:name withConfiguration:config];
        return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });
}

@end

UIColor *FBPTintColor(void) {
    static UIColor *tint;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tint = [UIColor colorWithRed:1.0 green:106.0/255.0 blue:19.0/255.0 alpha:1.0]; // #FF6A13 iOSVN orange (M7C10)
    });
    return tint;
}

UIColor *FBPPanelColor(void) {
    static UIColor *panel;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        panel = [UIColor colorWithRed:17.0/255.0 green:17.0/255.0 blue:19.0/255.0 alpha:1.0]; // #111113 charcoal
    });
    return panel;
}

UIColor *FBPCardColor(void) {
    static UIColor *card;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        card = [UIColor colorWithRed:27.0/255.0 green:27.0/255.0 blue:31.0/255.0 alpha:1.0]; // #1B1B1F surface
    });
    return card;
}

UIColor *FBPIconColor(void) { return FBPTintColor(); }

#pragma mark - Navigation bar

/// YES drops the glass capsule iOS 26 puts behind a bar item.
@interface FBPBarButtonItem : UIBarButtonItem
@property (nonatomic) BOOL fbpPlain;
@end

@implementation FBPBarButtonItem
- (BOOL)hidesSharedBackground { return self.fbpPlain; }
@end

UIBarButtonItem *FBPRepositoryBarButtonItem(id target, SEL action) {
    // The artwork is 40pt square, which a bar item would otherwise show at its
    // full size, so it is redrawn at bar size first.
    UIImage *art = [UIImage fbp_imageNamed:@"github"];
    UIImage *mark = art;
    if (art) {
        UIGraphicsImageRenderer *renderer =
            [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(22, 22)];
        mark = [[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [art drawInRect:CGRectMake(0, 0, 22, 22)];
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }

    FBPBarButtonItem *item = [[FBPBarButtonItem alloc] initWithImage:mark
                                                               style:UIBarButtonItemStylePlain
                                                              target:target
                                                              action:action];
    // The glyph is a disc with the mark cut out of it, so the icon colour paints
    // the disc, the way the about card carries it.
    item.tintColor = FBPIconColor();
    item.fbpPlain = YES;
    return item;
}

#pragma mark - Localization

// The language picked inside the tweak (not the system language), then Base.
// For each, the copy built into the dylib comes first: it always matches this
// build, where a bundle left over from an older install may lack newer keys.
// The bundle's copy fills in anything else. Without our own bundle, the main
// bundle is never read: Facebook's Localizable.strings knows none of our keys.

static NSDictionary<NSString *, NSString *> *FBPParseStrings(NSData *data) {
    if (data.length == 0) return nil;
    id list = [NSPropertyListSerialization propertyListWithData:data
                                                        options:NSPropertyListImmutable
                                                         format:NULL
                                                          error:NULL];
    if (![list isKindOfClass:NSDictionary.class]) {
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        list = text.propertyListFromStringsFileFormat;
    }
    return [list isKindOfClass:NSDictionary.class] ? list : nil;
}

static NSDictionary<NSString *, NSString *> *FBPEmbeddedStringsFor(NSString *language) {
#ifdef FBP_HAS_EMBEDDED_RESOURCES
    const char *wanted = language.UTF8String;
    if (!wanted) return nil;
    for (size_t i = 0; i < sizeof(kFBPEmbeddedStrings) / sizeof(kFBPEmbeddedStrings[0]); i++) {
        if (strcmp(kFBPEmbeddedStrings[i].name, wanted) != 0) continue;
        NSData *data = [NSData dataWithBytesNoCopy:(void *)kFBPEmbeddedStrings[i].bytes
                                            length:kFBPEmbeddedStrings[i].length
                                      freeWhenDone:NO];
        return FBPParseStrings(data);
    }
#endif
    return nil;
}

static NSDictionary<NSString *, NSString *> *FBPBundleStringsFor(NSString *language) {
    if (!NSBundle.fbp_hasResourceBundle) return nil;
    NSString *path = [NSBundle.fbp_resourceBundle pathForResource:@"Localizable"
                                                           ofType:@"strings"
                                                      inDirectory:nil
                                                  forLocalization:language];
    return path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
}

static NSDictionary<NSString *, NSString *> *FBPStringsForLanguage(NSString *language) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });

    if (language.length == 0) language = @"Base";

    @synchronized(cache) {
        NSDictionary *strings = cache[language];
        if (strings) return strings;

        NSMutableDictionary *merged = [NSMutableDictionary dictionary];
        NSDictionary *fromBundle = FBPBundleStringsFor(language);
        if (fromBundle) [merged addEntriesFromDictionary:fromBundle];
        NSDictionary *built = FBPEmbeddedStringsFor(language);
        if (built) [merged addEntriesFromDictionary:built];
        static BOOL logged;
        if (!built && !fromBundle && !logged) {
            logged = YES;
            FBPLog(@"no strings for %@ in the dylib or the bundle", language);
        }

        strings = [merged copy];   // an empty result is cached so a missing file is not re-probed
        cache[language] = strings;
        return strings;
    }
}

NSString *FBPLocalizedString(NSString *key) {
    if (key.length == 0) return key;
    NSString *language = [FBPPrefs.shared stringForKey:FBPKeyLanguage];

    NSString *value = FBPStringsForLanguage(language)[key];
    if (value) return value;

    value = FBPStringsForLanguage(@"Base")[key];
    return value ?: key;
}

UIFont *FBPFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    if (@available(iOS 13.0, *)) {
        UIFontDescriptor *rounded = [base.fontDescriptor
            fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
        if (rounded) return [UIFont fontWithDescriptor:rounded size:size];
    }
    return base;
}
