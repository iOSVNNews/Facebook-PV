#import "FBPWallVideo.h"
#import "FBPTrace.h"
#import <AVFoundation/AVFoundation.h>
#import <VideoToolbox/VideoToolbox.h>
#import <UIKit/UIKit.h>

static const double kShort = 720, kLong = 1560, kRate = 30, kBits = 2800000;

static NSDictionary *settings(CGSize size, double fps, NSString *codec) {
    BOOL old = [codec isEqualToString:AVVideoCodecTypeH264];
    return @{ AVVideoCodecKey: codec, AVVideoWidthKey: @(size.width), AVVideoHeightKey: @(size.height),
        AVVideoColorPropertiesKey: @{ AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2 },
        // No picture waits for a later one: the loop starts again without a pause.
        AVVideoCompressionPropertiesKey: @{ AVVideoAverageBitRateKey: @(old ? kBits * 1.5 : kBits), AVVideoAllowFrameReorderingKey: @NO, AVVideoMaxKeyFrameIntervalDurationKey: @2, AVVideoExpectedSourceFrameRateKey: @(fps) } };
}
static double number(NSURL *file, NSString *key) { NSNumber *n = nil; [file getResourceValue:&n forKey:key error:nil]; return n.doubleValue; }

BOOL FBPWallVideoLighten(NSURL *file) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:@{ AVURLAssetPreferPreciseDurationAndTimingKey: @YES }];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    double length = track ? CMTimeGetSeconds(track.timeRange.duration) : 0, fps = track.nominalFrameRate;
    if (!(length > .2) || !(length < 1800)) return NO;
    CGRect shown = CGRectApplyAffineTransform((CGRect){ CGPointZero, track.naturalSize }, track.preferredTransform);
    double w = fabs(shown.size.width), h = fabs(shown.size.height);
    if (w < 16 || h < 16) return NO;
    BOOL sound = [asset tracksWithMediaType:AVMediaTypeAudio].count > 0;
    double k = MIN(1, MIN(kShort / MIN(w, h), kLong / MAX(w, h)));
    FBPTraceLine(@"video: wallpaper %.0fx%.0f fps=%.0f mbps=%.1f sec=%.1f sound=%d",w,h,fps,track.estimatedDataRate / 1e6,length,sound);
    if (k > .95 && fps < kRate + 1.5 && track.estimatedDataRate < kBits * 1.3 && !sound) return NO;   // light already
    if (!(fps > 1)) fps = kRate;
    fps = MIN(kRate, fps);
    CGSize size = CGSizeMake(2 * round(w * k / 2), 2 * round(h * k / 2));

    AVMutableVideoCompositionLayerInstruction *how = [AVMutableVideoCompositionLayerInstruction videoCompositionLayerInstructionWithAssetTrack:track];
    CGAffineTransform t = CGAffineTransformConcat(track.preferredTransform, CGAffineTransformMakeTranslation(-shown.origin.x, -shown.origin.y));
    [how setTransform:CGAffineTransformConcat(t, CGAffineTransformMakeScale(size.width / w, size.height / h)) atTime:kCMTimeZero];
    AVMutableVideoCompositionInstruction *all = [AVMutableVideoCompositionInstruction videoCompositionInstruction];
    all.timeRange = CMTimeRangeMake(kCMTimeZero, CMTimeMaximum(asset.duration, CMTimeRangeGetEnd(track.timeRange)));
    all.layerInstructions = @[ how ];
    AVMutableVideoComposition *plan = [AVMutableVideoComposition videoComposition];
    plan.instructions = @[ all ];
    plan.renderSize = size;
    plan.frameDuration = CMTimeMake(1000, (int32_t)lround(fps * 1000));
    plan.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2;         // HDR would come out pale otherwise
    plan.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2;
    plan.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2;

    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    reader.timeRange = track.timeRange;
    AVAssetReaderVideoCompositionOutput *from = [AVAssetReaderVideoCompositionOutput assetReaderVideoCompositionOutputWithVideoTracks:@[ track ]
        videoSettings:@{ (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) }];
    from.videoComposition = plan;
    from.alwaysCopiesSampleData = NO;
    NSURL *made = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[@"pvwall-" stringByAppendingFormat:@"%@.mp4", NSUUID.UUID.UUIDString]];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:made fileType:AVFileTypeMPEG4 error:nil];
    if (!reader || !writer || ![reader canAddOutput:from]) return NO;
    [reader addOutput:from];
    NSDictionary *look = settings(size, fps, AVVideoCodecTypeHEVC);
    if (!VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) || ![writer canApplyOutputSettings:look forMediaType:AVMediaTypeVideo]) look = settings(size, fps, AVVideoCodecTypeH264);
    if (![writer canApplyOutputSettings:look forMediaType:AVMediaTypeVideo]) return NO;
    AVAssetWriterInput *to = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:look];
    to.expectsMediaDataInRealTime = NO;
    if (![writer canAddInput:to]) return NO;
    [writer addInput:to];
    writer.shouldOptimizeForNetworkUse = YES;
    if (![reader startReading] || ![writer startWriting]) { [reader cancelReading]; [writer cancelWriting]; [NSFileManager.defaultManager removeItemAtURL:made error:nil]; return NO; }
    CMTime begin = track.timeRange.start;
    [writer startSessionAtSourceTime:begin];
    dispatch_semaphore_t ready = dispatch_semaphore_create(0);
    __block BOOL over = NO;
    [to requestMediaDataWhenReadyOnQueue:dispatch_queue_create("pv.wallvideo", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0)) usingBlock:^{
        while (!over && to.readyForMoreMediaData) @autoreleasepool {
            CMSampleBufferRef one = [from copyNextSampleBuffer];
            BOOL took = one && [to appendSampleBuffer:one];
            if (one) CFRelease(one);
            if (!took) { over = YES; [to markAsFinished]; dispatch_semaphore_signal(ready); }
        }
    }];
    dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
    BOOL good = reader.status == AVAssetReaderStatusCompleted && writer.status == AVAssetWriterStatusWriting;
    if (good) {
        [writer endSessionAtSourceTime:CMTimeRangeGetEnd(track.timeRange)];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        good = writer.status == AVAssetWriterStatusCompleted;
    } else { [reader cancelReading]; [writer cancelWriting]; }
    double before = number(file, NSURLFileSizeKey), after = good ? number(made, NSURLFileSizeKey) : 0;
    if (good) {   // the whole length, and readable
        AVURLAsset *look = [AVURLAsset URLAssetWithURL:made options:nil];
        AVAssetTrack *new = [look tracksWithMediaType:AVMediaTypeVideo].firstObject;
        good = new && fabs(CMTimeGetSeconds(new.timeRange.duration) - length) < .25 && after > 1000;
    }
    if (good) {
        [NSFileManager.defaultManager setAttributes:@{ NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication } ofItemAtPath:made.path error:nil];
        good = rename(made.fileSystemRepresentation, file.fileSystemRepresentation) == 0;   // one that plays keeps the old bytes
    }
    if (!good) [NSFileManager.defaultManager removeItemAtURL:made error:nil];
    FBPTraceLine(@"video: lighter ok=%d %dx%d kb=%d to %d code=%ld", good, (int)size.width, (int)size.height, (int)(before / 1024), (int)(after / 1024), good ? 0L : (long)(writer.error ?: reader.error).code);
    return good;
}
