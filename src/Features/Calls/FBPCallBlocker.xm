// Calls belong to Messenger when it is installed.
//
// Facebook and Messenger are signed in to one account, so a call rings in both.
// Answering it in Messenger makes iOS end the other ringing call, Facebook takes
// that for "decline" and tells the server, and the call is refused everywhere.
// Two more things go wrong when both apps are signed with one certificate: iOS
// can take them for one app, and the provider that registered last then gets the
// answer meant for the other.
//
// So Facebook asks for no call pushes, shows no call of its own, and does not
// register as a call app. The three go together: iOS stops an app that gets a call
// push and reports no call, so a call is only kept quiet once the pushes are off.
// Nothing about ordinary notifications is touched. Without Messenger, Facebook
// rings as it always did.

#import "FBPV.h"
#import "FBPTrace.h"
#import "FBPPrefs.h"

#import <CallKit/CallKit.h>
#import <PushKit/PushKit.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdatomic.h>

static _Atomic(bool) gCallPushesOff;

// Asked while the app runs, never from an installer: see FBPClassDefinesSelector.
static BOOL FBPMessengerTakesCalls(void) {
    if (!FBPEnabled(FBPKeyBlockCalls)) return NO;
    static _Atomic(bool) installed;
    if (atomic_load(&installed)) return YES;
    NSURL *messenger = [NSURL URLWithString:@"fb-messenger://"];
    if (![UIApplication.sharedApplication canOpenURL:messenger]) return NO;
    atomic_store(&installed, true);
    return YES;
}

%group FBPCallPushes

%hook PKPushRegistry

- (void)setDesiredPushTypes:(NSSet<PKPushType> *)desiredPushTypes {
    if ([desiredPushTypes containsObject:PKPushTypeVoIP]) {
        BOOL off = FBPMessengerTakesCalls();
        atomic_store(&gCallPushesOff, off);
        if (off) {
            FBPTraceFire("calls.PKPushRegistry.voipRemoved");
            NSMutableSet *stripped = [desiredPushTypes mutableCopy];
            [stripped removeObject:PKPushTypeVoIP];
            desiredPushTypes = stripped;
        }
    }
    %orig(desiredPushTypes);
}

%end

%end // FBPCallPushes

%group FBPCallReports

%hook CXProvider

- (void)reportNewIncomingCallWithUUID:(NSUUID *)UUID
                               update:(CXCallUpdate *)update
                           completion:(void (^)(NSError *error))completion {
    if (atomic_load(&gCallPushesOff) && FBPMessengerTakesCalls()) {
        FBPTraceFire("calls.CXProvider.leftToMessenger");
        // Facebook waits for this answer; without it its call setup hangs.
        if (completion) completion(nil);
        return;
    }
    %orig;
}

%end

%end // FBPCallReports

%group FBPCallRegistration

%hook CXProvider

- (void)registerCurrentConfiguration {
    if (FBPMessengerTakesCalls()) {
        FBPTraceFire("calls.CXProvider.notRegistered");
        return;
    }
    %orig;
}

%end

%end // FBPCallRegistration

void FBPInitCallBlocker(void) {
    if (objc_getClass("PKPushRegistry")) {
        FBP_ONCE(gCallPushes) { %init(FBPCallPushes); }
    }
    Class provider = objc_getClass("CXProvider");
    if (FBPClassDefinesSelector(provider, @selector(reportNewIncomingCallWithUUID:update:completion:))) {
        FBP_ONCE(gCallReports) { %init(FBPCallReports); }
    }
    // CallKit's own method, not a public one: skipped where a build of iOS lacks it.
    if (FBPClassDefinesSelector(provider, @selector(registerCurrentConfiguration))) {
        FBP_ONCE(gCallRegistration) { %init(FBPCallRegistration); }
    }
}
