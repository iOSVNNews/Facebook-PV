// New notifications when no push says so.
//
// Facebook's pushes carry no text, and iOS holds them back from an app in the background as it
// sees fit: in eight logs of one phone not one arrived there. The same logs show iOS starting
// Facebook in the background all the same (on 23 December at 12:08, twenty minutes before
// it was opened), for a background task of Facebook's own. Nothing of the mod looked at the
// notifications then. Now it does: every background task and every start in the background is used
// to load Facebook's list once, and the path in FBPLocalNotify.xm shows what is new.
//
// No task of our own is asked for. iOS allows an app one refresh request at a time, and it is
// Facebook's; it is only asked for sooner.

#import <objc/runtime.h>
#import <UIKit/UIKit.h>

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"
#import "FBPNotifBackground.h"
#import "Header.h"

@interface FBBackgroundFetchManager : NSObject
+ (instancetype)sharedManager;
- (void)_scheduleBackgroundFetchTaskWithDate:(NSDate *)date;
@end

static NSString *const kSuite = @"com.iosvn.facebookpv.prefs";
static NSString *const kLeftKey = @"notifLeftAt";
static NSString *const kCheckKey = @"notifCheckedAt";

static const NSTimeInterval kSooner = 15 * 60;

static NSUserDefaults *store(void) {
	static NSUserDefaults *kept;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ kept = [[NSUserDefaults alloc] initWithSuiteName:kSuite]; });
	return kept;
}

// Facebook's own refresh task, once it has said what runs when iOS starts it. Asking iOS for a
// task nobody has registered ends the app when its turn comes.
static NSString *const kFetchTask = @"com.facebook.bgfetch";
static BOOL gFetchRegistered = NO;
static NSTimeInterval gFetchAsked;

static NSTimeInterval gChecking;    // when the running look began, 0 for none
static UIBackgroundTaskIdentifier gTask = UIBackgroundTaskInvalid;

static void letGo(void) {
	if (gTask == UIBackgroundTaskInvalid) return;
	UIBackgroundTaskIdentifier task = gTask;
	gTask = UIBackgroundTaskInvalid;
	[UIApplication.sharedApplication endBackgroundTask:task];
}

BOOL FBPNotifChecking(void) {
	return gChecking > 0 && NSDate.timeIntervalSinceReferenceDate - gChecking < 60;
}

void FBPNotifCheckBegan(void) { gChecking = NSDate.timeIntervalSinceReferenceDate; }

NSDate *FBPNotifLastCheck(void) {
	id at = [store() objectForKey:kCheckKey];
	return [at isKindOfClass:NSDate.class] ? at : nil;
}

NSTimeInterval FBPNotifWindow(void) {
	const NSTimeInterval least = 15 * 60, most = 12 * 3600;
	if (!FBPNotifChecking()) return least;
	id left = [store() objectForKey:kLeftKey];
	if (![left isKindOfClass:NSDate.class]) return least;
	return MIN(most, MAX(least, -[(NSDate *)left timeIntervalSinceNow]));
}

void FBPNotifCheckAnswered(NSUInteger shown) {
	if (!FBPNotifChecking()) return;
	[store() setObject:NSDate.date forKey:kCheckKey];
	FBPDiag(@"notify", @"background look: answered, %lu to show", (unsigned long)shown);
	// The banners are handed to iOS from the main queue, after this.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
	               dispatch_get_main_queue(), ^{ letGo(); });
}

static NSString *refreshStatus(void) {
	switch (UIApplication.sharedApplication.backgroundRefreshStatus) {
		case UIBackgroundRefreshStatusAvailable: return @"on";
		case UIBackgroundRefreshStatusDenied: return @"OFF";
		case UIBackgroundRefreshStatusRestricted: return @"restricted";
	}
	return @"unknown";
}

void FBPNotifBackgroundCheck(NSString *why) {
	dispatch_async(dispatch_get_main_queue(), ^{
		UIApplication *app = UIApplication.sharedApplication;
		if (!app || app.applicationState != UIApplicationStateBackground) return;
		if (!FBPEnabled(FBPKeyNotifClientSync)) return;

		static NSTimeInterval last;
		NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
		if (last > 0 && now - last < 120) return;
		last = now;

		FBPNotifCheckBegan();
		if (gTask == UIBackgroundTaskInvalid)
			gTask = [app beginBackgroundTaskWithName:@"FBPVNotificationLook"
			                       expirationHandler:^{
				FBPDiag(@"notify", @"background look: out of time");
				letGo();
			}];
		FBPDiag(@"notify", @"background look: %@ · refresh=%@ lowPower=%d", why, refreshStatus(),
		        NSProcessInfo.processInfo.lowPowerModeEnabled);

		// A process iOS has just started is still building its session.
		__block int tries = 0;
		__block __weak void (^again)(void);
		void (^ask)(void) = ^{
			if (app.applicationState != UIApplicationStateBackground) { letGo(); return; }
			if (FBPNotifAskList()) return;
			void (^next)(void) = again;
			if (++tries < 4 && next)
				dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)),
				               dispatch_get_main_queue(), next);
			else {
				FBPDiag(@"notify", @"background look: nothing to ask with");
				letGo();
			}
		};
		again = ask;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
		               dispatch_get_main_queue(), ask);
		// An answer that never comes must not hold the app awake until iOS ends it.
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(24 * NSEC_PER_SEC)),
		               dispatch_get_main_queue(), ^{ letGo(); });
	});
}

%group FBPBackgroundTasks
%hook BGTaskScheduler
- (BOOL)registerForTaskWithIdentifier:(NSString *)identifier
                           usingQueue:(dispatch_queue_t)queue
                        launchHandler:(void (^)(id task))handler {
	if (!handler) return %orig;
	void (^theirs)(id) = [handler copy];
	NSString *name = [identifier copy];
	BOOL taken = %orig(identifier, queue, ^(id task) {
		FBPNotifBackgroundCheck([NSString stringWithFormat:@"task %@", name]);
		theirs(task);
	});
	if (taken && [name isEqualToString:kFetchTask]) gFetchRegistered = YES;
	return taken;
}
%end
%end

%group FBPBackgroundSooner
%hook FBBackgroundFetchManager
- (void)_scheduleBackgroundFetchTaskWithDate:(NSDate *)date {
	gFetchAsked = NSDate.timeIntervalSinceReferenceDate;
	NSDate *when = date;
	if (FBPEnabled(FBPKeyNotifClientSync) && [date isKindOfClass:NSDate.class] &&
	    date.timeIntervalSinceNow > kSooner)
		when = [NSDate dateWithTimeIntervalSinceNow:kSooner];
	FBPDiag(@"notify", @"background fetch asked for in %.0f min, was %.0f",
	        when.timeIntervalSinceNow / 60, date.timeIntervalSinceNow / 60);
	%orig(when);
}
%end
%end


// Facebook asks for its next turn as it is left. Where it did not, it is made to.
static void askForTurn(void) {
	if (!FBPEnabled(FBPKeyNotifClientSync) || !gFetchRegistered) return;
	NSTimeInterval left = NSDate.timeIntervalSinceReferenceDate;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
	               dispatch_get_main_queue(), ^{
		if (gFetchAsked > left - 3 ||
		    UIApplication.sharedApplication.applicationState != UIApplicationStateBackground) return;
		Class cls = objc_getClass("FBBackgroundFetchManager");
		if (![cls respondsToSelector:@selector(sharedManager)]) return;
		@try {
			[[cls sharedManager] _scheduleBackgroundFetchTaskWithDate:
			    [NSDate dateWithTimeIntervalSinceNow:kSooner]];
		} @catch (NSException *exception) {
			FBPDiagFail(@"notify", @"background fetch: threw %@", exception.name);
		}
	});
}

static BOOL shaped(Class cls, SEL sel, const char *types) {
	Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
	const char *have = method ? method_getTypeEncoding(method) : NULL;
	return have && strcmp(have, types) == 0;
}

%ctor {
	Class scheduler = objc_getClass("BGTaskScheduler");
	BOOL tasks = scheduler && class_getInstanceMethod(
		scheduler, @selector(registerForTaskWithIdentifier:usingQueue:launchHandler:));
	if (tasks) { %init(FBPBackgroundTasks); }
	BOOL sooner = shaped(objc_getClass("FBBackgroundFetchManager"),
	                     @selector(_scheduleBackgroundFetchTaskWithDate:), "v24@0:8@16");
	if (sooner) { %init(FBPBackgroundSooner); }

	NSNotificationCenter *centre = NSNotificationCenter.defaultCenter;
	[centre addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
	                     queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
		[store() setObject:NSDate.date forKey:kLeftKey];
		FBPDiag(@"notify", @"app left · background refresh=%@ lowPower=%d", refreshStatus(),
		        NSProcessInfo.processInfo.lowPowerModeEnabled);
		if (sooner) askForTurn();
	}];
	[centre addObserverForName:UIApplicationWillEnterForegroundNotification object:nil
	                     queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
		gChecking = 0;
		letGo();
	}];
	// Started by iOS with nobody looking. Ten seconds tell it from a launch by hand.
	[centre addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil
	                     queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)),
		               dispatch_get_main_queue(), ^{
			FBPDiag(@"notify", @"background look installed: tasks=%d sooner=%d registered=%d refresh=%@", tasks,
			        sooner, gFetchRegistered, refreshStatus());
			FBPNotifBackgroundCheck(@"started in the background");
		});
	}];
}
