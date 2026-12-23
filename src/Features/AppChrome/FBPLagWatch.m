#import "FBPLagWatch.h"
#import "FBPTrace.h"
#import "FBPPrefs.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <os/lock.h>
#import <pthread.h>
#import <stdatomic.h>
#import <sys/sysctl.h>

#define FRAMES 40
typedef struct { int count; uintptr_t pc[FRAMES]; } Stack;

static _Atomic double began;                 // when the main thread's present turn started; 0 while it rests
static _Atomic bool scrolling, active;
static mach_port_t mainThread;
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static NSString *place = @"-";

void FBPLagTurnBegan(double when) { atomic_store_explicit(&began,when,memory_order_relaxed); }
void FBPLagTurnEnded(void) { atomic_store_explicit(&began,0,memory_order_relaxed); }
void FBPLagPlace(NSString *screen, BOOL moving) {
    atomic_store(&scrolling,moving);
    os_unfair_lock_lock(&lock); place = screen; os_unfair_lock_unlock(&lock);
}
static NSString *placeNow(void) { os_unfair_lock_lock(&lock); NSString *p = place; os_unfair_lock_unlock(&lock); return p; }

#pragma mark - Reading the main thread

static uintptr_t plain(uintptr_t p) { return p & 0x0000007FFFFFFFFFULL; }   // without the signature bits
static BOOL readTwo(uintptr_t at, uintptr_t out[2]) {
    vm_size_t got = 0;
    return vm_read_overwrite(mach_task_self(),at,sizeof(uintptr_t) * 2,(vm_address_t)out,&got) == KERN_SUCCESS && got == sizeof(uintptr_t) * 2;
}
// Between suspend and resume nothing may allocate or take a lock: the stopped thread could
// be holding it.
static void readMain(Stack *s) {
    s->count = 0;
#if defined(__arm64__)
    if (thread_suspend(mainThread) != KERN_SUCCESS) return;
    arm_thread_state64_t st;
    mach_msg_type_number_t n = ARM_THREAD_STATE64_COUNT;
    if (thread_get_state(mainThread,ARM_THREAD_STATE64,(thread_state_t)&st,&n) == KERN_SUCCESS) {
        s->pc[s->count++] = plain((uintptr_t)arm_thread_state64_get_pc(st));
        s->pc[s->count++] = plain((uintptr_t)arm_thread_state64_get_lr(st));
        uintptr_t fp = plain((uintptr_t)arm_thread_state64_get_fp(st)), pair[2];
        while (s->count < FRAMES && fp && !(fp & 7) && readTwo(fp,pair)) {
            uintptr_t next = plain(pair[0]), back = plain(pair[1]);
            if (!back) break;
            s->pc[s->count++] = back;
            if (next <= fp) break;
            fp = next;
        }
    }
    thread_resume(mainThread);
#endif
}

#pragma mark - Whose code it is

typedef struct { const char *image; uintptr_t offset; const char *symbol; BOOL app, ours; } Spot;
static Spot spotAt(uintptr_t pc) {
    Spot spot = {"?",0,NULL,NO,NO};
    Dl_info info;
    if (!dladdr((const void *)pc,&info) || !info.dli_fname) return spot;
    const char *slash = strrchr(info.dli_fname,'/');
    spot.image = slash ? slash + 1 : info.dli_fname;
    spot.offset = pc - (uintptr_t)info.dli_fbase;
    spot.ours = !strncmp(spot.image,"FacebookPV",10);
    spot.app = spot.ours || strstr(info.dli_fname,".app/") != NULL;
    if (!spot.app) spot.symbol = info.dli_sname;
    return spot;
}
static NSString *named(Spot s) {
    return s.symbol ? [NSString stringWithFormat:@"%s:%.70s",s.image,s.symbol] : [NSString stringWithFormat:@"%s+0x%lx",s.image,(unsigned long)s.offset];
}
static NSString *stackText(const Stack *s) {
    NSMutableString *line = [NSMutableString string];
    for (int i = 0; i < s->count; i++) [line appendFormat:@" < %@",named(spotAt(s->pc[i]))];
    return line;
}

// The tally: how often each piece of code was the one at work. Only the watcher writes.
static NSMutableDictionary<NSString *,NSNumber *> *owners, *spots, *leaves;
static NSUInteger samples, moving;
static void add(NSMutableDictionary<NSString *,NSNumber *> *to, NSString *key) {
    if (!to[key] && to.count >= 4000) return;
    to[key] = @(to[key].unsignedIntegerValue + 1);
}
// The nearest code of the app, or of the mod, that was waiting for what the thread did.
// A hook lies under most stacks without costing anything, so the nearest one is the one to blame.
static void tally(const Stack *s, BOOL whileMoving) {
    if (s->count < 1) return;
    NSString *who = @"iOS", *where = nil;
    for (int i = 0; i < s->count; i++) {
        if (i == 1 && s->count > 2 && s->pc[1] == s->pc[2]) continue;
        Spot spot = spotAt(s->pc[i]);
        if (!spot.app) continue;
        who = spot.ours ? @"Facebook PV" : [NSString stringWithUTF8String:spot.image] ?: @"?"; where = named(spot);
        break;
    }
    NSString *leaf = named(spotAt(s->pc[0]));
    os_unfair_lock_lock(&lock);
    samples++; if (whileMoving) moving++;
    add(owners,who); if (where) add(spots,where); add(leaves,leaf);
    if (whileMoving) add(owners,[@"cuộn/" stringByAppendingString:who]);
    os_unfair_lock_unlock(&lock);
}
static NSString *most(NSDictionary<NSString *,NSNumber *> *from, NSUInteger count, NSString *only) {
    NSMutableString *out = [NSMutableString string];
    NSUInteger at = 0;
    for (NSString *key in [from keysSortedByValueUsingComparator:^(NSNumber *a, NSNumber *b){ return [b compare:a]; }]) {
        if (only && ![key hasPrefix:only]) continue;
        if (at++ >= count) break;
        [out appendFormat:@"  %5lu  %@\n",from[key].unsignedLongValue,key];
    }
    return out;
}
NSString *FBPLagText(void) {
    os_unfair_lock_lock(&lock);
    NSDictionary *a = [owners copy], *b = [spots copy], *c = [leaves copy];
    NSUInteger all = samples, slid = moving;
    [owners removeAllObjects]; [spots removeAllObjects]; [leaves removeAllObjects]; samples = moving = 0;
    os_unfair_lock_unlock(&lock);
    if (!all) return @"";
    return [NSString stringWithFormat:@"\n\n=== Mã nào chiếm luồng chính: %lu mẫu lúc app bận, %lu mẫu khi đang cuộn ===\nCủa ai:\n%@Đoạn mã của Facebook PV:\n%@Đoạn mã đứng tên nhiều nhất:\n%@Việc đang làm lúc đó:\n%@",
        (unsigned long)all,(unsigned long)slid,most(a,16,nil),most(b,60,@"FacebookPV"),most(b,60,nil),most(c,60,nil)];
}

#pragma mark - Once a minute

static double cpuTime(void) {
    struct task_thread_times_info live; mach_msg_type_number_t n = TASK_THREAD_TIMES_INFO_COUNT;
    struct mach_task_basic_info gone; mach_msg_type_number_t m = MACH_TASK_BASIC_INFO_COUNT;
    double t = 0;
    if (task_info(mach_task_self(),TASK_THREAD_TIMES_INFO,(task_info_t)&live,&n) == KERN_SUCCESS)
        t += live.user_time.seconds + live.system_time.seconds + (live.user_time.microseconds + live.system_time.microseconds) / 1e6;
    if (task_info(mach_task_self(),MACH_TASK_BASIC_INFO,(task_info_t)&gone,&m) == KERN_SUCCESS)
        t += gone.user_time.seconds + gone.system_time.seconds + (gone.user_time.microseconds + gone.system_time.microseconds) / 1e6;
    return t;
}
static double memoryMB(void) {
    task_vm_info_data_t vm; mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&vm,&n) == KERN_SUCCESS ? vm.phys_footprint / 1048576.0 : 0;
}
static double sinceLaunch(void) {
    struct kinfo_proc proc; size_t size = sizeof proc;
    int mib[4] = {CTL_KERN,KERN_PROC,KERN_PROC_PID,getpid()};
    if (sysctl(mib,4,&proc,&size,NULL,0) != 0) return 0;
    return NSDate.date.timeIntervalSince1970 - proc.kp_proc.p_starttime.tv_sec - proc.kp_proc.p_starttime.tv_usec / 1e6;
}

static void *watch(void *unused) {
    @autoreleasepool { pthread_setname_np("com.iosvn.pv.lag"); }
    static Stack s;
    double turn = 0, minute = CACurrentMediaTime(), cpu = cpuTime(), awake = 0;
    int noted = 0, written = 0;
    while (awake < 25 * 60) {                // long enough to find what is slow, then no more
        if (!atomic_load(&active)) { usleep(400000); minute = CACurrentMediaTime(); cpu = cpuTime(); continue; }
        usleep(10000); awake += .01;
        double now = CACurrentMediaTime(), start = atomic_load_explicit(&began,memory_order_relaxed);
        if (start != turn) { turn = start; noted = 0; }
        if (start > 0 && now - start > .006) @autoreleasepool {
            double held = now - start;
            readMain(&s);
            tally(&s,atomic_load(&scrolling));
            // Held up for long: where it stands, in full. Three looks at most for one stall.
            static const double marks[] = {.12,.35,.9};
            if (noted < 3 && held > marks[noted] && written < 90) {
                while (noted < 3 && held > marks[noted]) noted++;
                written++;
                FBPTraceLine(@"lag: đang khựng %.0f ms ở %@%@%@",held * 1000,placeNow(),atomic_load(&scrolling) ? @", đang cuộn" : @"",stackText(&s));
            }
        }
        if (now - minute >= 60) @autoreleasepool {
            double used = cpuTime();
            FBPTraceLine(@"máy: 1 phút · CPU %.0f%% · RAM %.0f MB · nóng mức %ld%@ · %@",(used - cpu) / (now - minute) * 100,memoryMB(),
                (long)NSProcessInfo.processInfo.thermalState,NSProcessInfo.processInfo.lowPowerModeEnabled ? @" · tiết kiệm pin" : @"",placeNow());
            cpu = used; minute = now;
        }
    }
    return NULL;
}

// Left behind while the app is on the screen: found at the next start, it was cut short.
static NSURL *openMark(void) {
    return [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"facebook-pv-open.txt"];
}
void FBPLagWatchStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        owners = [NSMutableDictionary dictionary]; spots = [NSMutableDictionary dictionary]; leaves = [NSMutableDictionary dictionary];
        mainThread = pthread_mach_thread_np(pthread_self());
        NSString *left = [NSString stringWithContentsOfURL:openMark() encoding:NSUTF8StringEncoding error:nil];
        if (left.length) FBPTraceLine(@"máy: lần trước app tắt đột ngột khi đang mở, ở %@",left);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        void (^on)(NSNotification *) = ^(NSNotification *note) {
            static BOOL told;
            if (!told) { told = YES; FBPTraceLine(@"máy: mở app mất %.1f s, RAM %.0f MB",sinceLaunch(),memoryMB()); }
            atomic_store(&active,true);
            [placeNow() writeToURL:openMark() atomically:NO encoding:NSUTF8StringEncoding error:nil];
        };
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:on];
        for (NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationWillTerminateNotification])
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                atomic_store(&active,false);
                [NSFileManager.defaultManager removeItemAtURL:openMark() error:nil];
            }];
        [center addObserverForName:UIApplicationDidReceiveMemoryWarningNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            FBPTraceLine(@"máy: iOS báo thiếu bộ nhớ, app đang dùng %.0f MB, ở %@",memoryMB(),placeNow());
        }];
        if (!FBPEnabled(FBPKeyDeepLog)) return;
        pthread_attr_t attr; pthread_attr_init(&attr);
        pthread_attr_set_qos_class_np(&attr,QOS_CLASS_USER_INITIATED,0);
        pthread_attr_setdetachstate(&attr,PTHREAD_CREATE_DETACHED);
        pthread_t thread;
        pthread_create(&thread,&attr,watch,NULL);
        pthread_attr_destroy(&attr);
    });
}
