#import "FBPHealth.h"
#import "FBPTrace.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <stdatomic.h>

// Switches are looked at thousands of times a second: a count is one step in a small table. Only
// literal keys are kept, which live as long as the app does.
typedef struct { _Atomic(uintptr_t) key; _Atomic unsigned count; } Slot;
static Slot slots[512];
static _Atomic bool quiet;
static Class literal;
static NSTimeInterval began;
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static NSMutableSet<NSString *> *fires;
static NSMutableDictionary<NSString *,NSMutableArray *> *good, *bad;

void FBPHealthAsked(NSString *key) {
    if (!literal) literal = object_getClass(@"literal");               // asked before the app has started, too
    if (atomic_load_explicit(&quiet,memory_order_relaxed) || object_getClass(key) != literal) return;
    uintptr_t mark = (uintptr_t)(__bridge void *)key;
    size_t at = (mark >> 5) % 512;
    for (int i = 0; i < 8; i++) {
        Slot *s = &slots[(at + i) % 512];
        uintptr_t held = atomic_load_explicit(&s->key,memory_order_relaxed);
        if (!held && !atomic_compare_exchange_strong(&s->key,&held,mark) && held != mark) continue;
        if (held && held != mark) continue;
        atomic_fetch_add_explicit(&s->count,1,memory_order_relaxed);
        return;
    }
}
unsigned FBPHealthCount(NSString *key) {
    unsigned all = 0;
    for (int i = 0; i < 512; i++) {
        uintptr_t held = atomic_load(&slots[i].key);
        if (held && [(__bridge NSString *)(void *)held isEqualToString:key]) all += atomic_load(&slots[i].count);
    }
    return all;
}
void FBPHealthQuiet(BOOL now) { atomic_store(&quiet,now); }
void FBPHealthFired(NSString *name) { os_unfair_lock_lock(&lock); if (!fires) fires = [NSMutableSet set]; [fires addObject:name]; os_unfair_lock_unlock(&lock); }
NSArray<NSString *> *FBPHealthFires(void) { os_unfair_lock_lock(&lock); NSArray *all = fires.allObjects; os_unfair_lock_unlock(&lock); return all ?: @[]; }
void FBPHealthNote(NSString *key, BOOL yes, NSString *what) {
    BOOL first = NO;
    os_unfair_lock_lock(&lock);
    if (!good) { good = [NSMutableDictionary dictionary]; bad = [NSMutableDictionary dictionary]; }
    NSMutableDictionary *into = yes ? good : bad;
    NSArray *before = into[key];
    first = !before || ![before[0] isEqual:what];
    into[key] = [@[what,@(NSDate.date.timeIntervalSince1970),@([before[2] unsignedIntegerValue] + 1)] mutableCopy];
    os_unfair_lock_unlock(&lock);
    if (first) FBPTraceLine(@"tính năng %@ · %@ · %@",key,yes ? @"chạy" : @"LỖI",what);
}
NSDictionary<NSString *,NSArray *> *FBPHealthNotes(BOOL yes) { os_unfair_lock_lock(&lock); NSDictionary *all = [(yes ? good : bad) copy]; os_unfair_lock_unlock(&lock); return all ?: @{}; }
double FBPHealthMinutes(void) { return began > 0 ? (NSDate.date.timeIntervalSince1970 - began) / 60 : 0; }

#pragma mark - A crash

static NSString *crashFile(void) { return [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"Caches/FBPVCrash.txt"]; }
static NSUncaughtExceptionHandler *theirs;
static BOOL noting;
static void noted(NSException *fault) {
    if (!noting) {
        noting = YES;
        @try {
            NSMutableString *way = [NSMutableString string];
            int n = 0;
            for (NSNumber *step in fault.callStackReturnAddresses) {
                Dl_info at;
                if (!dladdr((void *)step.unsignedLongValue,&at) || !at.dli_fname) continue;
                const char *file = strrchr(at.dli_fname,'/');
                [way appendFormat:@" < %s+0x%lx",file ? file + 1 : at.dli_fname,(unsigned long)(step.unsignedLongValue - (uintptr_t)at.dli_fbase)];
                if (++n > 14) break;
            }
            NSDateFormatter *form = [NSDateFormatter new];
            form.dateFormat = @"HH:mm dd/MM/yy";
            [[NSString stringWithFormat:@"%@ · bản %@ · %@: %@%@",[form stringFromDate:NSDate.date],FBP_VERSION,fault.name,fault.reason.length > 180 ? [fault.reason substringToIndex:180] : fault.reason ?: @"",way] writeToFile:crashFile() atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } @catch (__unused NSException *x) {}
    }
    if (theirs) theirs(fault);
}
NSString *FBPHealthCrash(void) {
    NSString *text = [NSString stringWithContentsOfFile:crashFile() encoding:NSUTF8StringEncoding error:nil];
    return text.length ? FBPLogScrub(text) : nil;
}
void FBPHealthStart(void) {
    began = NSDate.date.timeIntervalSince1970;
    literal = object_getClass(@"literal");
    // After Facebook has put its own in place, which is called on from here.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(6 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        NSUncaughtExceptionHandler *now = NSGetUncaughtExceptionHandler();
        if (now == noted) return;
        theirs = now;
        NSSetUncaughtExceptionHandler(noted);
    });
}
