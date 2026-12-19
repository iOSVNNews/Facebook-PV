// Facebook PV: "long story" by splitting.
//
// The story length cap lives in a C function inside FBSharedFramework
// (FBInspirationStoriesMaxVideoDurationForVideoDuration, which reads a
// MobileConfig value). A sideloaded build cannot patch machine code, so the cap
// itself cannot be raised. Instead the user picks a long video, it is cut into
// consecutive 60-second parts with a passthrough export (no re-encode, no
// quality loss), and the parts are saved to Photos in order with increasing
// creation dates, ready to be added to a story together.

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

#import "FBPlus.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "../Downloads/FBPPhotoSave.h"

static const NSTimeInterval kFBPStorySegmentSeconds = 60.0;

@interface FBPLongStorySplitter : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, strong) FBPToastView *progress;
@property (nonatomic, copy) NSArray<NSURL *> *parts;
@end

static const void *kFBPLongStoryKey = &kFBPLongStoryKey;

@implementation FBPLongStorySplitter

- (void)finishWithMessage:(NSString *)message success:(BOOL)success {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.progress hideWithDelay:0];
        [FBPToastManager.shared showMessage:message success:success];
        for (NSURL *url in self.parts) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        UIViewController *presenter = self.presenter;
        if (presenter) objc_setAssociatedObject(presenter, kFBPLongStoryKey, nil,
                                                OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!provider || ![provider hasItemConformingToTypeIdentifier:@"public.movie"]) {
        [self finishWithMessage:FBPL(@"longstory.cancelled") success:NO];
        return;
    }
    self.progress = [FBPToastManager.shared showProgress:FBPL(@"longstory.preparing")
                                          stopCompletion:nil];
    [provider loadFileRepresentationForTypeIdentifier:@"public.movie"
                                    completionHandler:^(NSURL *url, NSError *error) {
        // The provided file is deleted when this block returns: copy it first.
        if (!url) {
            [self finishWithMessage:FBPL(@"longstory.failed") success:NO];
            return;
        }
        NSString *ext = url.pathExtension.length ? url.pathExtension : @"mov";
        NSURL *copy = [NSURL fileURLWithPath:[NSTemporaryDirectory()
            stringByAppendingPathComponent:[NSString stringWithFormat:@"FBPV-long-%@.%@",
                                            NSUUID.UUID.UUIDString, ext]]];
        if (![NSFileManager.defaultManager copyItemAtURL:url toURL:copy error:nil]) {
            [self finishWithMessage:FBPL(@"longstory.failed") success:NO];
            return;
        }
        [self splitFileAtURL:copy];
    }];
}

- (void)splitFileAtURL:(NSURL *)source {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:source options:nil];
    [asset loadValuesAsynchronouslyForKeys:@[@"duration", @"tracks"] completionHandler:^{
        NSTimeInterval total = CMTimeGetSeconds(asset.duration);
        if (!isfinite(total) || total <= 0) {
            [NSFileManager.defaultManager removeItemAtURL:source error:nil];
            [self finishWithMessage:FBPL(@"longstory.failed") success:NO];
            return;
        }
        if (total <= kFBPStorySegmentSeconds + 0.5) {
            [NSFileManager.defaultManager removeItemAtURL:source error:nil];
            [self finishWithMessage:FBPL(@"longstory.short") success:YES];
            return;
        }
        NSUInteger count = (NSUInteger)ceil(total / kFBPStorySegmentSeconds);
        NSMutableArray<NSURL *> *parts = [NSMutableArray arrayWithCapacity:count];
        [self exportPart:0 of:count asset:asset total:total source:source into:parts];
    }];
}

- (void)exportPart:(NSUInteger)index
                of:(NSUInteger)count
             asset:(AVURLAsset *)asset
             total:(NSTimeInterval)total
            source:(NSURL *)source
              into:(NSMutableArray<NSURL *> *)parts {
    if (index >= count) {
        [NSFileManager.defaultManager removeItemAtURL:source error:nil];
        self.parts = parts;
        [self saveParts:parts];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.progress updateText:[NSString stringWithFormat:FBPL(@"longstory.progress"),
                                   (long)(index + 1), (long)count]
                         progress:(float)index / (float)count];
    });

    AVAssetExportSession *session =
        [[AVAssetExportSession alloc] initWithAsset:asset presetName:AVAssetExportPresetPassthrough];
    NSURL *out = [NSURL fileURLWithPath:[NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"FBPV-story-%02lu-%@.mov",
                                        (unsigned long)(index + 1), NSUUID.UUID.UUIDString]]];
    session.outputURL = out;
    session.outputFileType = AVFileTypeQuickTimeMovie;
    NSTimeInterval start = index * kFBPStorySegmentSeconds;
    NSTimeInterval length = MIN(kFBPStorySegmentSeconds, total - start);
    session.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(start, 600),
                                        CMTimeMakeWithSeconds(length, 600));
    [session exportAsynchronouslyWithCompletionHandler:^{
        if (session.status != AVAssetExportSessionStatusCompleted) {
            FBPLog(@"[longstory] part %lu failed: %@", (unsigned long)(index + 1), session.error);
            [NSFileManager.defaultManager removeItemAtURL:source error:nil];
            self.parts = parts;
            [self finishWithMessage:FBPL(@"longstory.failed") success:NO];
            return;
        }
        [parts addObject:out];
        [self exportPart:index + 1 of:count asset:asset total:total source:source into:parts];
    }];
}

- (void)saveParts:(NSArray<NSURL *> *)parts {
    NSDate *base = [NSDate date];
    FBPPhotoSavePerformChanges(^{
        // Increasing creation dates keep the parts in order in Photos and in
        // Facebook's story picker.
        [parts enumerateObjectsUsingBlock:^(NSURL *url, NSUInteger i, BOOL *stop) {
            PHAssetCreationRequest *request = [PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypeVideo fileURL:url options:nil];
            request.creationDate = [base dateByAddingTimeInterval:(NSTimeInterval)i];
        }];
    }, ^(BOOL success, NSError *error) {
        if (!success) {
            [self finishWithMessage:error.localizedDescription ?: FBPL(@"longstory.failed")
                            success:NO];
            return;
        }
        [self finishWithMessage:[NSString stringWithFormat:FBPL(@"longstory.done"),
                                 (long)parts.count]
                        success:YES];
    });
}

@end

void FBPLongStoryPresentPicker(UIViewController *presenter) {
    if (!presenter) return;
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter videosFilter];
    config.selectionLimit = 1;
    config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;

    FBPLongStorySplitter *splitter = [[FBPLongStorySplitter alloc] init];
    splitter.presenter = presenter;
    // Kept alive by the presenter until the work finishes.
    objc_setAssociatedObject(presenter, kFBPLongStoryKey, splitter,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = splitter;
    [presenter presentViewController:picker animated:YES completion:nil];
}
