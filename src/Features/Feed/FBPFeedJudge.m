// The filter in FBPFeedHooks works while a model is being made. What it cannot see there: an ad
// inside a row that is not itself called one, such as the unit with several ads side by side.
// Facebook's own test (FBFeedUnitIsSponsored) looks in three places, and so does this:
// sponsoredData, adImpression, and the sponsoredData of each item in allItems.
#import "FBPFeedJudge.h"
#import "FBPFeedRules.h"
#import "FBPField.h"
#import "FBPTrace.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <pthread.h>
#import <stdatomic.h>

#pragma mark - Looking

typedef struct { int depth, paused; NSUInteger seen; } Look;
static pthread_key_t lookKey;
static Look *look(BOOL make) {
    static dispatch_once_t once;
    dispatch_once(&once,^{ pthread_key_create(&lookKey,free); });
    Look *l = pthread_getspecific(lookKey);
    if (!l && make && (l = calloc(1,sizeof(Look)))) pthread_setspecific(lookKey,l);
    return l;
}
BOOL FBPJudgeLooking(void) { Look *l = look(NO); return l && l->depth > 0 && !l->paused; }
void FBPJudgePause(BOOL yes) { Look *l = look(NO); if (l) l->paused += yes ? 1 : -1; }
void FBPJudgeNote(FBPRow what) { Look *l = look(NO); if (l) l->seen |= what; }
static id fieldSeen(id model, NSString *key, NSUInteger *seen) {
    Look *l = look(YES);
    if (!l) return nil;
    NSUInteger before = l->seen;
    l->seen = 0; l->depth++;
    id value = FBPField(model,key);
    l->depth--;
    if (seen) *seen |= l->seen;
    l->seen = before;
    return value;
}

#pragma mark - What a row is

static NSString *word(id value) { return [value isKindOfClass:NSString.class] ? value : nil; }
// A field that is there and holds something. An empty string or a plain NO is nothing.
static BOOL holds(id value) {
    if (!value || value == NSNull.null) return NO;
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value length] > 0;
    if ([value isKindOfClass:NSArray.class]) return [(NSArray *)value count] > 0;
    return ![value isKindOfClass:NSNumber.class] || [value boolValue];
}
BOOL FBPModelIsPaid(id model) { return [word(FBPField(model,@"category")) isEqualToString:@"SPONSORED"] || holds(FBPField(model,@"sponsoredData")); }
static BOOL severalAds(id unit) {
    NSUInteger seen = 0;
    NSArray *edges = fieldSeen(fieldSeen(unit,@"allItems",&seen),@"edges",&seen);
    if ([edges isKindOfClass:NSArray.class]) {
        NSUInteger n = 0;
        for (id edge in edges) {
            if (++n > 4 || (seen & FBPRowAd)) break;            // one is enough, and they come first
            id item = fieldSeen(edge,@"node",&seen);
            if (holds(FBPField(item,@"sponsoredData"))) return YES;
        }
    }
    return (seen & FBPRowAd) != 0;
}
static BOOL suggested(id story) {                               // as Facebook's own FBFeedStoryIsIFR
    id context = FBPField(story,@"recommendationContext");
    if (!context) return NO;
    id flag = FBPField(context,@"isInFeedRecommendationStoryValue") ?: FBPField(context,@"isInFeedRecommendationStory");
    return [flag respondsToSelector:@selector(boolValue)] && [flag boolValue];
}
// Which kinds come by, once each: names of Facebook's own, never what a post says.
static void tell(NSString *category, NSString *unit, NSUInteger is) {
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    static NSMutableSet *told;
    NSString *plain = category && [category rangeOfString:@"^[A-Za-z0-9_]{1,48}$" options:NSRegularExpressionSearch].location == NSNotFound ? @"?" : category ?: @"-";
    NSString *line = [NSString stringWithFormat:@"bảng tin: loại %@ · %@ · %@",plain,unit ?: @"trống",is & FBPRowAd ? @"quảng cáo" : is & FBPRowSuggested ? @"gợi ý" : is & FBPRowUnwanted ? @"đang ẩn" : @"thường"];
    os_unfair_lock_lock(&lock);
    if (!told) told = [NSMutableSet set];
    BOOL fresh = told.count < 40 && ![told containsObject:line];
    if (fresh) [told addObject:line];
    os_unfair_lock_unlock(&lock);
    if (fresh) FBPTraceLine(@"%@",line);
}
static NSUInteger judge(id row) {
    NSString *name = NSStringFromClass(object_getClass(row));
    BOOL edge = [name hasSuffix:@"FeedEdge"] || [name hasSuffix:@"FeedUnitEdge"];
    NSUInteger seen = 0;
    id unit = edge ? fieldSeen(row,@"node",&seen) : nil;
    NSString *category = word(FBPField(row,@"category")), *unitName = unit ? NSStringFromClass(object_getClass(unit)) : nil;
    id what = edge ? unit : row;
    BOOL story = [NSStringFromClass(object_getClass(what)) isEqualToString:@"FBMemStory"];
    if (FBPModelIsPaid(row) || FBPModelIsPaid(unit) || holds(FBPField(what,@"adImpression")) || FBPFeedRuleIsAd(category,unitName) ||
        [unitName hasSuffix:@"MultiAdsFeedUnit"] || [unitName hasSuffix:@"SponsoredStoryFeedUnit"] || (what && !story && severalAds(what))) seen |= FBPRowAd;
    if (edge && ([category isEqualToString:@"ENGAGEMENT"] || [category isEqualToString:@"ENGAGEMENT_QP"] || suggested(unit) || FBPFeedRuleIsSuggested(category,unitName))) seen |= FBPRowSuggested;
    if (edge) tell(category,unitName,seen);
    return seen;
}

#pragma mark - Remembered

static atomic_uint turn = 1;
void FBPJudgeAgain(void) { atomic_fetch_add_explicit(&turn,1,memory_order_relaxed); }
FBPRow FBPJudgeRow(id row) {
    static char mark;
    if (!row) return FBPRowPlain;
    unsigned now = atomic_load_explicit(&turn,memory_order_relaxed);
    NSNumber *known = objc_getAssociatedObject(row,&mark);
    if (known && known.unsignedLongLongValue >> 3 == now) return (FBPRow)(known.unsignedLongLongValue & 7);
    NSUInteger is = 0;
    @try { is = judge(row) & 7; } @catch (__unused NSException *x) { FBPTraceFire("feed.judge.threw"); }
    objc_setAssociatedObject(row,&mark,@((unsigned long long)now << 3 | is),OBJC_ASSOCIATION_RETAIN);
    return (FBPRow)is;
}
