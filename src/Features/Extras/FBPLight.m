// Light mode. A film as the wallpaper, live glass and faces that move all cost the graphics chip;
// a phone that is hot or nearly empty is better off without them. What was set stays set.
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import "FBPV.h"
#import <stdatomic.h>

static _Atomic int level;
int FBPLight(void) { return atomic_load_explicit(&level,memory_order_relaxed); }

static int wanted(NSString **why) {
    NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLight];
    if ([mode isEqual:@"off"]) return 0;
    if ([mode isEqual:@"on"]) return 2;
    NSProcessInfo *phone = NSProcessInfo.processInfo;
    if (phone.thermalState >= NSProcessInfoThermalStateSerious) { *why = @"light.hot"; return 2; }
    if (phone.lowPowerModeEnabled) { *why = @"light.saving"; return 1; }
    UIDevice *device = UIDevice.currentDevice;
    if (device.batteryLevel >= 0 && device.batteryLevel <= .2 && device.batteryState == UIDeviceBatteryStateUnplugged) { *why = @"light.empty"; return 1; }
    return 0;
}
static void look(BOOL chosen) {
    NSString *why = nil;
    int now = FBPLight(), next = wanted(&why);
    if (now == next) return;
    // A phone at the edge of warm would switch to and fro: it is eased off only after a while.
    static int easing;
    if (next < now && !chosen) {
        int mine = ++easing;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(90 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            NSString *still = nil;
            if (mine == easing && wanted(&still) < FBPLight()) look(YES);
        });
        return;
    }
    easing++;
    atomic_store(&level,next);
    FBPHealthNote(FBPKeyLight,YES,[NSString stringWithFormat:@"mức %d, %@",next,why ? FBPL(why) : @"theo cài đặt"]);
    [NSNotificationCenter.defaultCenter postNotificationName:FBPSettingsDidChangeNotification object:nil];
    if (why && next > now && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [FBPToastManager.shared showMessage:FBPL(why) success:YES];
}
void FBPLightStart(void) {
    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    NSString *why = nil;
    atomic_store(&level,wanted(&why));
    FBPHealthNote(FBPKeyLight,YES,[NSString stringWithFormat:@"đang theo dõi máy, mức %d",FBPLight()]);
    for (NSString *name in @[NSProcessInfoThermalStateDidChangeNotification,NSProcessInfoPowerStateDidChangeNotification,UIDeviceBatteryLevelDidChangeNotification,UIDeviceBatteryStateDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { look(NO); }];
    __block NSString *mode = [FBPPrefs.shared stringForKey:FBPKeyLight];
    [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        NSString *next = [FBPPrefs.shared stringForKey:FBPKeyLight];
        if ([next isEqual:mode]) return;
        mode = next;
        dispatch_async(dispatch_get_main_queue(),^{ look(YES); });
    }];
}
