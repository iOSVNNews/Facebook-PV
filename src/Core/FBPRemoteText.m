#import "FBPRemoteText.h"

static NSDictionary<NSString *,NSDictionary *> *words;      // language: { key: text }
static NSArray<NSDictionary *> *questions;
static NSObject *guard(void) { static NSObject *o; static dispatch_once_t once; dispatch_once(&once,^{ o = [NSObject new]; }); return o; }
static NSString *text(id value, NSUInteger most) { return [value isKindOfClass:NSString.class] && [value length] && [value length] <= most ? value : nil; }

void FBPRemoteTextTake(NSDictionary *given) {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    NSDictionary *said = [given[@"chu"] isKindOfClass:NSDictionary.class] ? given[@"chu"] : nil;
    for (id language in said) {
        if (![language isKindOfClass:NSString.class] || [language length] > 10) continue;
        NSMutableDictionary *kept = [NSMutableDictionary dictionary];
        NSDictionary *from = [said[language] isKindOfClass:NSDictionary.class] ? said[language] : nil;
        for (id key in from) if ([key isKindOfClass:NSString.class] && text(from[key],900)) kept[key] = from[key];
        if (kept.count) all[language] = [kept copy];
    }
    NSMutableArray *asked = [NSMutableArray array];
    for (id one in [given[@"hoi_dap"] isKindOfClass:NSArray.class] ? given[@"hoi_dap"] : @[]) {
        if (![one isKindOfClass:NSDictionary.class] || asked.count >= 80) continue;
        BOOL whole = YES;
        for (NSString *key in @[@"nhom",@"hoi",@"dap",@"group",@"ask",@"answer"]) whole &= text(one[key],1500) != nil;
        for (NSString *key in @[@"tu",@"find",@"trang"]) whole &= !one[key] || text(one[key],200) != nil;
        if (whole) [asked addObject:one];
    }
    @synchronized (guard()) { words = all.count ? [all copy] : nil; questions = asked.count ? [asked copy] : nil; }
}

// "%@" and "%lu" and the like, in the order they come. A sentence with others in it than the code
// hands over would read memory that is not its own.
static NSArray<NSString *> *holes(NSString *sentence) {
    static NSRegularExpression *shape; static dispatch_once_t once;
    dispatch_once(&once,^{ shape = [NSRegularExpression regularExpressionWithPattern:@"%[^@%A-Za-z]*(?:hh|h|ll|l|q|z|t|j|L)?[@%A-Za-z]?" options:0 error:nil]; });
    NSMutableArray *out = [NSMutableArray array];
    for (NSTextCheckingResult *one in [shape matchesInString:sentence options:0 range:NSMakeRange(0,sentence.length)]) [out addObject:[sentence substringWithRange:one.range]];
    return out;
}
NSString *FBPRemoteText(NSString *language, NSString *key, NSString *built) {
    NSString *better;
    @synchronized (guard()) { better = words[language][key]; }
    return better && built && [holes(better) isEqualToArray:holes(built)] ? better : nil;
}
NSArray<NSDictionary *> *FBPRemoteAnswers(NSArray<NSDictionary *> *built) {
    NSArray<NSDictionary *> *later;
    @synchronized (guard()) { later = questions; }
    if (!later) return built;
    NSMutableArray *all = [built mutableCopy];
    for (NSDictionary *one in later) {
        NSUInteger at = [all indexOfObjectPassingTest:^BOOL(NSDictionary *old, __unused NSUInteger i, __unused BOOL *stop) { return [old[@"hoi"] isEqual:one[@"hoi"]]; }];
        if (at == NSNotFound) [all addObject:one]; else all[at] = one;
    }
    return all;
}
