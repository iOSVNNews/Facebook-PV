// Opt-in suppression affects only future incoming VoIP push registration.
// Always let the original app report calls already delivered to CallKit.
// Never acknowledge an incoming call on behalf of the provider.

#import "FBPV.h"
#import "FBPTrace.h"
#import "FBPPrefs.h"

#import <PushKit/PushKit.h>
#import <objc/runtime.h>

%group FBPCallBlocker

%hook PKPushRegistry

- (void)setDesiredPushTypes:(NSSet<PKPushType> *)desiredPushTypes {
    FBPTraceFire("calls.PKPushRegistry.setDesiredPushTypes");
    if (FBPEnabled(FBPKeyBlockCalls) && [desiredPushTypes containsObject:PKPushTypeVoIP]) {
        NSMutableSet *stripped = [desiredPushTypes mutableCopy];
        [stripped removeObject:PKPushTypeVoIP];
        desiredPushTypes = stripped;
    }
    %orig(desiredPushTypes);
}

%end

%end // FBPCallBlocker

void FBPInitCallBlocker(void) {
    FBP_ONCE(gCallBlocker) {
        if (FBPEnabled(FBPKeyBlockCalls)) { %init(FBPCallBlocker); }
    }
}
