// The last question before a row goes into the feed: may this one be shown? Everything goes past
// it, whether it came from the network, from the copy kept on the phone, or was put in later in
// the place of something else. "No" is an answer Facebook knows well: a row shown already gets it.
#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "FBPFeedJudge.h"
#import "FBPFeedRules.h"
#import <objc/runtime.h>
#import <stdatomic.h>

@interface FBCSRWrappedModel : NSObject
- (id)model;
@end

static Class gModel;
static BOOL turnedAway(id wrapped) {
    BOOL ads = FBPEnabled(FBPKeyNoAds), recs = FBPEnabled(FBPKeyNoRecs);
    if (!gModel || ![wrapped respondsToSelector:@selector(model)]) return NO;
    id row = [(FBCSRWrappedModel *)wrapped model];
    if (![row isKindOfClass:gModel]) return NO;
    FBPRow is = FBPJudgeRow(row);
    if (ads && (is & FBPRowAd)) { FBPTraceFire("ads.feed.turnedAway"); return YES; }
    if (recs && (is & FBPRowSuggested)) { FBPTraceFire("feed.recommendation.turnedAway"); return YES; }
    return (is & FBPRowUnwanted) != 0;
}

%group FBPFeedGate
%hook FBCSRWrappedModel
- (BOOL)isAvailableToVend { return %orig && !turnedAway(self); }
%end
%end

%group FBPFeedGateSafe
%hook FBCSRThreadSafeMutableWrappedModel
- (BOOL)isAvailableToVend { return %orig && !turnedAway(self); }
%end
%end

%group FBPFeedGateSection
%hook FBCSRDefaultDataSourceModelPoolSection
- (BOOL)_isWrappedModelAvailableToVend:(id)wrapped { return %orig && !turnedAway(wrapped); }
%end
%end

void FBPInitFeedGate(void) {
    if (!gModel) gModel = objc_getClass("FBMemModelObject");
    if (!gModel) return;
    // Own methods only: on an inherited one the hook would sit on top of the parent's.
    struct { const char *cls; SEL sel; } at[] = { { "FBCSRWrappedModel", @selector(isAvailableToVend) }, { "FBCSRThreadSafeMutableWrappedModel", @selector(isAvailableToVend) },
                                                  { "FBCSRDefaultDataSourceModelPoolSection", @selector(_isWrappedModelAvailableToVend:) } };
    BOOL has[3] = { NO, NO, NO };
    for (int i = 0; i < 3; i++) {
        Class cls = objc_getClass(at[i].cls);
        Method own = cls ? class_getInstanceMethod(cls,at[i].sel) : NULL;
        has[i] = own && own != class_getInstanceMethod(class_getSuperclass(cls),at[i].sel);
    }
    if (has[0]) { FBP_ONCE(gGate) {
        %init(FBPFeedGate);
        for (NSString *name in @[FBPSettingsDidChangeNotification,FBPFeedRulesChanged])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(__unused NSNotification *note) { FBPJudgeAgain(); }];
        FBPFeedRulesStart();
        FBPLogOnce(@"bảng tin: đã gắn chốt duyệt trước khi hiện");
    } }
    if (has[1]) { FBP_ONCE(gGateSafe) { %init(FBPFeedGateSafe); } }
    if (has[2]) { FBP_ONCE(gGateSection) { %init(FBPFeedGateSection); } }
}
