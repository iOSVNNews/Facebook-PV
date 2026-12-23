// Three small switches: photos go up as HD, chats inside Facebook do not tell that you type, and
// Facebook does not ask to be updated.
//
// Verified in Facebook 591 (selector, type encoding):
//   FBMediaUploadQualitySettingsService  -isHDPhotoUploadEnabled  B16@0:8
//   FBPhotoAssetUploadDataPreparer       -prepareUploadDataForPhotoAttachment:uploadDimension:...  v84@0:8@16i24f28B32B36@40@48@56@?64B72@?76
//                                        -prepareUploadDataForOriginalImage:...  v100@0:8@16@24@32i40f44B48B52@56@64@72@?80B88@?92
//   MSGTypingIndicatorSender             +sendTypingIndicatorWithMailbox:threadViewContext:isTyping:  v36@0:8@16@24B32
//                                        +_sendTypingIndicatorViaGraphQLWithMailbox:threadKey:isTyping:  v36@0:8@16@24B32
//                                        +sendTypingStatusChangeWithMailbox:input:  v32@0:8@16@24
//   FBQuickPromotionFBAppUpgrade{Interstitial,Megaphone}Filter  -passesFilterWithEligibilityContext:...  B48@0:8@16@24^@32@40

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <objc/runtime.h>

#pragma mark - HD photos

static int hd(int side) {
    if (!FBPEnabled(FBPKeyHDPhotos) || side <= 0 || side >= 2048) return side;
    FBPTraceFire("upload.photo.raisedToHD");
    return 2048;
}

%group FBPHDSetting
%hook FBMediaUploadQualitySettingsService
- (BOOL)isHDPhotoUploadEnabled { return FBPEnabled(FBPKeyHDPhotos) ? YES : %orig; }
%end
%end

%group FBPHDUpload
%hook FBPhotoAssetUploadDataPreparer
- (void)prepareUploadDataForPhotoAttachment:(id)photo uploadDimension:(int)side compressionRate:(float)rate shouldRequestSSIMScore:(BOOL)ssim skipsMediaProcessing:(BOOL)skips session:(id)session waterfallId:(id)waterfall logger:(id)logger loggingBlock:(id)logging includeProvenance:(BOOL)provenance completionBlock:(id)completion {
    %orig(photo,hd(side),rate,ssim,skips,session,waterfall,logger,logging,provenance,completion);
}
- (void)prepareUploadDataForOriginalImage:(id)image photoAttachment:(id)photo assetURL:(id)url uploadDimension:(int)side compressionRate:(float)rate shouldRequestSSIMScore:(BOOL)ssim skipsMediaProcessing:(BOOL)skips session:(id)session waterfallId:(id)waterfall logger:(id)logger loggingBlock:(id)logging includeProvenance:(BOOL)provenance completionBlock:(id)completion {
    %orig(image,photo,url,hd(side),rate,ssim,skips,session,waterfall,logger,logging,provenance,completion);
}
%end
%end

#pragma mark - Typing

static BOOL quiet(void) {
    if (!FBPEnabled(FBPKeyHideTyping)) return NO;
    FBPTraceFire("chat.typing.kept");
    return YES;
}

%group FBPTyping
%hook MSGTypingIndicatorSender
+ (void)sendTypingIndicatorWithMailbox:(id)mailbox threadViewContext:(id)context isTyping:(BOOL)typing { if (!quiet()) %orig; }
+ (void)_sendTypingIndicatorViaGraphQLWithMailbox:(id)mailbox threadKey:(id)key isTyping:(BOOL)typing { if (!quiet()) %orig; }
+ (void)sendTypingStatusChangeWithMailbox:(id)mailbox input:(id)input { if (!quiet()) %orig; }
%end
%end

#pragma mark - "Update Facebook"

%group FBPUpgradePage
%hook FBQuickPromotionFBAppUpgradeInterstitialFilter
- (BOOL)passesFilterWithEligibilityContext:(id)eligibility triggerContext:(id)trigger withDebugInfo:(id *)info forPromotion:(id)promotion {
    if (!FBPEnabled(FBPKeyNoAppUpdate)) return %orig;
    FBPTraceFire("promotion.appUpgradePage.refused");
    return NO;
}
%end
%end

%group FBPUpgradeCard
%hook FBQuickPromotionFBAppUpgradeMegaphoneFilter
- (BOOL)passesFilterWithEligibilityContext:(id)eligibility triggerContext:(id)trigger withDebugInfo:(id *)info forPromotion:(id)promotion {
    if (!FBPEnabled(FBPKeyNoAppUpdate)) return %orig;
    FBPTraceFire("promotion.appUpgradeCard.refused");
    return NO;
}
%end
%end

void FBPInitSmallHooks(void) {
    Class setting = objc_getClass("FBMediaUploadQualitySettingsService");
    if (setting && [setting instancesRespondToSelector:@selector(isHDPhotoUploadEnabled)]) {
        FBP_ONCE(gHDSetting) { %init(FBPHDSetting); }
    }
    Class upload = objc_getClass("FBPhotoAssetUploadDataPreparer");
    if (upload && [upload instancesRespondToSelector:@selector(prepareUploadDataForPhotoAttachment:uploadDimension:compressionRate:shouldRequestSSIMScore:skipsMediaProcessing:session:waterfallId:logger:loggingBlock:includeProvenance:completionBlock:)] &&
        [upload instancesRespondToSelector:@selector(prepareUploadDataForOriginalImage:photoAttachment:assetURL:uploadDimension:compressionRate:shouldRequestSSIMScore:skipsMediaProcessing:session:waterfallId:logger:loggingBlock:includeProvenance:completionBlock:)]) {
        FBP_ONCE(gHDUpload) { %init(FBPHDUpload); }
    }
    Class typing = objc_getClass("MSGTypingIndicatorSender");
    if (typing && [typing respondsToSelector:@selector(sendTypingIndicatorWithMailbox:threadViewContext:isTyping:)] &&
        [typing respondsToSelector:@selector(_sendTypingIndicatorViaGraphQLWithMailbox:threadKey:isTyping:)] &&
        [typing respondsToSelector:@selector(sendTypingStatusChangeWithMailbox:input:)]) {
        FBP_ONCE(gTyping) { %init(FBPTyping); }
    }
    SEL passes = @selector(passesFilterWithEligibilityContext:triggerContext:withDebugInfo:forPromotion:);
    if ([objc_getClass("FBQuickPromotionFBAppUpgradeInterstitialFilter") instancesRespondToSelector:passes]) {
        FBP_ONCE(gUpgradePage) { %init(FBPUpgradePage); }
    }
    if ([objc_getClass("FBQuickPromotionFBAppUpgradeMegaphoneFilter") instancesRespondToSelector:passes]) {
        FBP_ONCE(gUpgradeCard) { %init(FBPUpgradeCard); }
    }
}
