// One file with everything set in the mod, to keep or to take to another phone.
//
// It is a property list: the settings that were changed, the wallpaper, the user's own reaction
// pictures and the fonts brought in. Nothing of Facebook's is in it: no account, no session, no
// messages, no log. Reading one back takes nothing on trust: only plain strings and numbers go
// into the settings, and a picture, film or font goes in the way a chosen one does.

#import "FBPBackup.h"
#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPWallpaper.h"
#import "FBPFaces.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

extern NSString *FBPUserFontsDirectoryPath(void);
extern void FBPReloadFonts(void);

static NSString *const kKind = @"com.iosvn.facebookvn.settings";
static const unsigned long long kMost = 300ull << 20;                    // a file larger than this is not one of ours

// What this phone noted for itself, which another phone must not take over.
static NSSet<NSString *> *mine(void) {
    static NSSet *set; static dispatch_once_t once;
    dispatch_once(&once,^{ set = [NSSet setWithArray:@[FBPWallFile,@"chrome.wall.light",@"chrome.ink.file",FBPKeyLastNotifiedVersion,FBPKeyLastCacheSweep,FBPKeyResolvedGitHubOwner]]; });
    return set;
}
static BOOL plainValue(id key, id value) {
    if (![key isKindOfClass:NSString.class] || ![key length] || [key length] > 100 || [mine() containsObject:key]) return NO;
    return [value isKindOfClass:NSNumber.class] || ([value isKindOfClass:NSString.class] && [value length] < 60000);
}
static BOOL fontName(NSString *name) {
    return [name isKindOfClass:NSString.class] && name.length < 200 && [name isEqualToString:name.lastPathComponent] && ![name hasPrefix:@"."] &&
           [@[@"ttf",@"otf",@"ttc"] containsObject:name.pathExtension.lowercaseString];
}

static NSURL *writeBackup(void) {
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    [FBPPrefs.shared.stored enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, __unused BOOL *stop) { if (plainValue(key,value)) settings[key] = value; }];
    NSMutableDictionary *all = [@{@"kind":kKind,@"format":@1,@"version":FBP_VERSION,@"date":NSDate.date,@"settings":settings} mutableCopy];
    NSURL *wall = FBPWallpaper.mediaURL;
    NSData *film = wall ? [NSData dataWithContentsOfURL:wall options:NSDataReadingMappedIfSafe error:nil] : nil;
    if (film.length) { all[@"wallpaper"] = film; all[@"wallpaperType"] = wall.pathExtension; }
    NSDictionary *faces = FBPOwnFacesData();
    if (faces.count) all[@"faces"] = faces;
    NSMutableDictionary *fonts = [NSMutableDictionary dictionary];
    NSString *folder = FBPUserFontsDirectoryPath();
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil])
        if (fontName(name)) fonts[name] = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:name] options:NSDataReadingMappedIfSafe error:nil];
    if (fonts.count) all[@"fonts"] = fonts;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:all format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    NSDateFormatter *day = [NSDateFormatter new];
    day.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; day.dateFormat = @"yyyy-MM-dd-HHmm";
    NSURL *to = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"FacebookVN-%@.fbvn",[day stringFromDate:NSDate.date]]]];
    return data && [data writeToURL:to options:NSDataWritingAtomic error:nil] ? to : nil;
}

void FBPBackupShare(UIViewController *page, UIView *from) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSURL *file = writeBackup();
        NSNumber *size = nil;
        [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        FBPTraceLine(@"backup: %@, %lld KB",file ? @"written" : @"not written",size.longLongValue / 1024);
        dispatch_async(dispatch_get_main_queue(),^{
            if (!file) { [FBPToastManager.shared showMessage:FBPL(@"backup.failed") success:NO]; return; }
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
            share.completionWithItemsHandler = ^(UIActivityType type, BOOL finished, __unused NSArray *items, __unused NSError *error) {
                // One way of sending given up leaves the sheet, and the file with it, for another.
                if (finished || !type) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
            };
            UIView *over = from ?: page.view;
            share.popoverPresentationController.sourceView = over;
            share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(over.bounds),CGRectGetMidY(over.bounds),0,0);
            [page presentViewController:share animated:YES completion:nil];
        });
    });
}

#pragma mark - Back again

static NSDictionary *readBackup(NSURL *url) {
    NSNumber *size = nil;
    if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || !size.unsignedLongLongValue || size.unsignedLongLongValue > kMost) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil];
    NSDictionary *all = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil] : nil;
    if (![all isKindOfClass:NSDictionary.class] || ![all[@"kind"] isEqual:kKind] || ![all[@"settings"] isKindOfClass:NSDictionary.class]) return nil;
    return all;
}

static void putBack(NSDictionary *all, dispatch_block_t done) {              // on the main thread
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    [all[@"settings"] enumerateKeysAndObjectsUsingBlock:^(id key, id value, __unused BOOL *stop) { if (plainValue(key,value)) settings[key] = value; }];
    // This phone's own notes stay; its wallpaper goes only once the new one is in.
    NSDictionary *now = FBPPrefs.shared.stored;
    for (NSString *key in mine()) if (now[key]) settings[key] = now[key];
    BOOL wallOn = [settings[FBPWallEnabled] boolValue];
    NSData *film = [all[@"wallpaper"] isKindOfClass:NSData.class] ? all[@"wallpaper"] : nil;
    NSString *type = [all[@"wallpaperType"] isKindOfClass:NSString.class] ? all[@"wallpaperType"] : @"";
    if (![@[@"mov",@"mp4",@"m4v",@"img"] containsObject:type]) film = nil;
    [FBPPrefs.shared replaceStoredWith:settings];
    if (!film) [FBPWallpaper removeMedia];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        FBPOwnFacesReplace([all[@"faces"] isKindOfClass:NSDictionary.class] ? all[@"faces"] : @{});
        NSDictionary *fonts = [all[@"fonts"] isKindOfClass:NSDictionary.class] ? all[@"fonts"] : nil;
        for (NSString *name in fonts) {
            if (!fontName(name) || ![fonts[name] isKindOfClass:NSData.class]) continue;
            [fonts[name] writeToFile:[FBPUserFontsDirectoryPath() stringByAppendingPathComponent:name] atomically:YES];
        }
        NSURL *temp = nil;
        if (film) {
            temp = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:type]]];
            if (![film writeToURL:temp options:NSDataWritingAtomic error:nil]) temp = nil;
        }
        void (^finish)(BOOL) = ^(BOOL whole) {                                  // on the main thread
            if (fonts.count) FBPReloadFonts();
            [FBPPrefs.shared commit];
            FBPTraceLine(@"backup: put back, %lu settings, wallpaper %@",(unsigned long)settings.count,!film ? @"none" : whole ? @"in" : @"refused");
            [FBPToastManager.shared showMessage:FBPL(whole ? @"backup.done" : @"backup.nowall") success:whole];
            if (done) done();
        };
        if (!temp) { dispatch_async(dispatch_get_main_queue(),^{ finish(!film); }); return; }
        [FBPWallpaper installURL:temp video:![type isEqualToString:@"img"] completion:^(BOOL ok) {
            [NSFileManager.defaultManager removeItemAtURL:temp error:nil];
            if (!wallOn) [FBPPrefs.shared setBool:NO forKey:FBPWallEnabled];     // choosing one turns it on
            finish(ok);
        }];
    });
}

@interface FBPBackupPicker : NSObject <UIDocumentPickerDelegate>
@property(nonatomic,weak) UIViewController *page;
@property(nonatomic,copy) dispatch_block_t done;
@end
@implementation FBPBackupPicker
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    UIViewController *page = self.page;
    dispatch_block_t done = self.done;
    if (!url || !page) return;
    BOOL open = [url startAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSDictionary *all = readBackup(url);
        if (open) [url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(),^{
            if (!all) { [FBPToastManager.shared showMessage:FBPL(@"backup.bad") success:NO]; return; }
            NSDateFormatter *day = [NSDateFormatter new];
            day.dateStyle = NSDateFormatterMediumStyle; day.timeStyle = NSDateFormatterShortStyle;
            NSString *when = [all[@"date"] isKindOfClass:NSDate.class] ? [day stringFromDate:all[@"date"]] : @"-";
            UIAlertController *ask = [UIAlertController alertControllerWithTitle:FBPL(@"backup.ask.title") message:[NSString stringWithFormat:FBPL(@"backup.ask.body"),when] preferredStyle:UIAlertControllerStyleAlert];
            FBPCenterAlertText(ask);
            [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
            [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"backup.ask.yes") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) { putBack(all,done); }]];
            [page presentViewController:ask animated:YES completion:nil];
        });
    });
}
@end

void FBPBackupPick(UIViewController *page, dispatch_block_t done) {
    static char keepKey;
    FBPBackupPicker *hand = [FBPBackupPicker new];
    hand.page = page; hand.done = done;
    // The kind of file is ours alone, so the phone knows it only as a file.
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.delegate = hand;
    objc_setAssociatedObject(picker,&keepKey,hand,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [page presentViewController:picker animated:YES completion:nil];
}
