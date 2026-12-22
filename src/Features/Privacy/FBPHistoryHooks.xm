// Keep searches, and the profiles opened from them, out of "Recent".
//
// Facebook writes an entry in two places. The list on the phone gets it through
// -[FBSearchDefaultScopedRecentSearchService addRecentSearch:]. The account gets it
// through the "add recent search" mutation, whose builder is made by one function
// only; that function sends nothing when it gets no builder.

#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <objc/message.h>
#import <objc/runtime.h>

static id FBPInputValue(id input, NSString *camel, NSString *snake) {
    // The input answers its own field names; the store behind them is the way round
    // for a build that names them differently.
    SEL named = NSSelectorFromString(camel);
    if ([input respondsToSelector:named])
        return ((id (*)(id, SEL))objc_msgSend)(input, named);
    SEL read = NSSelectorFromString(@"getPropertyValueForKey:");
    if (![input respondsToSelector:read]) return nil;
    id (*get)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;
    return get(input, read, camel) ?: get(input, read, snake);
}

static BOOL FBPFilled(id value) {
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value length] > 0;
    return value && value != NSNull.null;
}

%group FBPHistoryAccount

%hook FBSearchTypeaheadAddRecentSearchMutationBuilder

+ (id)builderWithInput:(id)input {
    BOOL searches = FBPEnabled(FBPKeyNoSearchHistory);
    BOOL visits = FBPEnabled(FBPKeyNoVisitHistory);
    if (searches || visits) {
        // A person, page or group has an id; words that were typed do not.
        BOOL page = FBPFilled(FBPInputValue(input, @"selectedId", @"selected_id"));
        // Some suggestions wait for the answer to know what to open.
        BOOL needed = FBPFilled(FBPInputValue(input, @"ntContext", @"nt_context"));
        if ((searches || page) && !needed) {
            FBPTraceFire("history.mutation.dropped");
            return nil;
        }
        if (needed) FBPTraceFire("history.mutation.neededByFacebook");
    }
    return %orig;
}

%end

%end // FBPHistoryAccount

%group FBPHistoryPhone

%hook FBSearchDefaultScopedRecentSearchService

- (void)addRecentSearch:(id)entry {
    if (FBPEnabled(FBPKeyNoSearchHistory)) {
        FBPTraceFire("history.phone.dropped");
        return;
    }
    if (FBPEnabled(FBPKeyNoVisitHistory) &&
        ![NSStringFromClass([entry class]) containsString:@"Keyword"]) return;
    %orig;
}

%end

%hook FBSearchRecentSearchData

// What Facebook's servers list as recently visited is not shown either.
- (id)initWithRecentActivity:(id)activity
             recentlyVisited:(id)visited
              recentSearches:(id)searches
    hasEditableSearchHistory:(BOOL)editable {
    if ([visited isKindOfClass:NSArray.class] && FBPEnabled(FBPKeyNoVisitHistory)) visited = @[];
    return %orig(activity, visited, searches, editable);
}

%end

%end // FBPHistoryPhone

void FBPInitHistoryHooks(void) {
    Class builder = objc_getClass("FBSearchTypeaheadAddRecentSearchMutationBuilder");
    if (builder && [builder respondsToSelector:@selector(builderWithInput:)]) {
        FBP_ONCE(gHistoryAccount) { %init(FBPHistoryAccount); }
    }
    Class service = objc_getClass("FBSearchDefaultScopedRecentSearchService");
    Class data = objc_getClass("FBSearchRecentSearchData");
    if (service && data && [service instancesRespondToSelector:@selector(addRecentSearch:)] &&
        [data instancesRespondToSelector:@selector(initWithRecentActivity:recentlyVisited:recentSearches:hasEditableSearchHistory:)]) {
        FBP_ONCE(gHistoryPhone) { %init(FBPHistoryPhone); }
    }
}
