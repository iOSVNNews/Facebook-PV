// Facebook renames kinds of posts from its server, without a new version of the app. A kind that
// came up after the build can be named from afar: names only, no code, and only to hide. Words of
// the tweak can be put right the same way (FBPRemoteText). The file
// is signed with the key that Zalỏ's content is signed with, and an older one is never taken.
#import "FBPFeedRules.h"
#import "FBPPrefs.h"
#import "FBPRemoteText.h"
#import "FBPV.h"
#import "FBPTrace.h"
#import <Security/Security.h>

NSString *const FBPFeedRulesChanged = @"FBPFeedRulesChanged";
static NSString *const kWhere = @"https://raw.githubusercontent.com/iOSVNNews/Facebook-PV/main/remote/luat.txt";
#ifndef FBP_RULES_KEY
#define FBP_RULES_KEY @"04f48f6e07a268a765167a77002da7bed022ff88f9838fa687216d5a485cd686952ecb564bf02f147e3135aa0a72731401824f5ebbd027d2687c83ec91f5b641f6"
#endif
static NSString *const kNext = @"fbpv.rules.next";
static const NSUInteger kMostBytes = 64 * 1024, kMostNames = 60;

#pragma mark - Reading

static id kind(id thing, Class wanted) { return [thing isKindOfClass:wanted] ? thing : nil; }
static NSData *unhex(NSString *hex) {
    NSMutableData *out = [NSMutableData data];
    for (NSUInteger i = 0; i + 2 <= hex.length; i += 2) {
        unsigned byte = 0;
        if (![[NSScanner scannerWithString:[hex substringWithRange:NSMakeRange(i,2)]] scanHexInt:&byte]) return nil;
        uint8_t b = (uint8_t)byte;
        [out appendBytes:&b length:1];
    }
    return out;
}
// "iOSVN1 <signature>", a line break, then the JSON that was signed (ECDSA P-256 over SHA-256).
NSDictionary *FBPFeedRulesOpen(NSData *file, NSString *key) {
    NSData *point = unhex(key);
    if (point.length != 65 || file.length < 16 || file.length > kMostBytes) return nil;
    NSRange line = [file rangeOfData:[NSData dataWithBytes:"\n" length:1] options:0 range:NSMakeRange(0,MIN(file.length,(NSUInteger)256))];
    if (line.location == NSNotFound) return nil;
    NSString *head = [[NSString alloc] initWithData:[file subdataWithRange:NSMakeRange(0,line.location)] encoding:NSUTF8StringEncoding];
    if (![head hasPrefix:@"iOSVN1 "]) return nil;
    NSData *sign = [[NSData alloc] initWithBase64EncodedString:[head substringFromIndex:7] options:NSDataBase64DecodingIgnoreUnknownCharacters];
    NSData *json = [file subdataWithRange:NSMakeRange(NSMaxRange(line),file.length - NSMaxRange(line))];
    if (!sign.length || !json.length) return nil;
    SecKeyRef open = SecKeyCreateWithData((__bridge CFDataRef)point,(__bridge CFDictionaryRef)@{
        (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
        (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic },NULL);
    if (!open) return nil;
    BOOL good = SecKeyVerifySignature(open,kSecKeyAlgorithmECDSASignatureMessageX962SHA256,(__bridge CFDataRef)json,(__bridge CFDataRef)sign,NULL);
    CFRelease(open);
    if (!good) return nil;
    NSDictionary *root = kind([NSJSONSerialization JSONObjectWithData:json options:0 error:nil],NSDictionary.class);
    return [root[@"app"] isEqual:@"facebook"] && kind(root[@"so"],NSNumber.class) ? root : nil;     // not Zalỏ's, signed though it is
}
// Whole names, and none that ordinary posts go by: a slip must not empty anybody's feed.
static NSSet<NSString *> *names(NSDictionary *root, NSString *group, NSString *key, NSString *shape) {
    NSMutableSet *out = [NSMutableSet set];
    for (id one in kind(kind(root[group],NSDictionary.class)[key],NSArray.class)) {
        if (![one isKindOfClass:NSString.class] || out.count >= kMostNames || [one isEqual:@"ORGANIC"]) continue;
        if ([one rangeOfString:shape options:NSRegularExpressionSearch].location != NSNotFound) [out addObject:one];
    }
    return out;
}

#pragma mark - The copy in use

static NSArray<NSSet *> *current;          // the four, in that order; swapped whole
static NSInteger number;
static NSObject *guard(void) { static NSObject *o; static dispatch_once_t once; dispatch_once(&once,^{ o = [NSObject new]; }); return o; }
void FBPFeedRulesTake(NSDictionary *given) {
    NSString *kindShape = @"^[A-Z][A-Z0-9_]{3,59}$", *unitShape = @"^FBMem[A-Za-z0-9_]{4,80}FeedUnit$";
    NSArray *new = given ? @[names(given,@"quang_cao",@"loai",kindShape),names(given,@"quang_cao",@"lop",unitShape),
                             names(given,@"goi_y",@"loai",kindShape),names(given,@"goi_y",@"lop",unitShape)] : nil;
    @synchronized (guard()) { current = new; number = [given[@"so"] integerValue]; }
    FBPRemoteTextTake(given);
}
NSInteger FBPFeedRulesNumber(void) { @synchronized (guard()) { return number; } }
static BOOL named(int at, NSString *category, NSString *unit) {
    NSArray<NSSet *> *sets;
    @synchronized (guard()) { sets = current; }
    return sets && ((category && [sets[at] containsObject:category]) || (unit && [sets[at + 1] containsObject:unit]));
}
BOOL FBPFeedRuleIsAd(NSString *category, NSString *unit) { return named(0,category,unit); }
BOOL FBPFeedRuleIsSuggested(NSString *category, NSString *unit) { return named(2,category,unit); }

#ifdef __APPLE__
#pragma mark - Fetching

static NSURL *keptFile(void) {
    NSURL *home = [NSFileManager.defaultManager URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask appropriateForURL:nil create:YES error:nil];
    return [home URLByAppendingPathComponent:@"fbpvrules.txt"];
}
static void fetch(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    double next = [prefs doubleForKey:kNext], now = NSDate.date.timeIntervalSince1970;
    if (next > now && next < now + 86400 * 2) return;
    [prefs setDouble:now + 3600 forKey:kNext];
    NSURLSessionConfiguration *plain = NSURLSessionConfiguration.ephemeralSessionConfiguration;     // no cookies, nothing kept
    plain.timeoutIntervalForResource = 20;
    NSMutableURLRequest *ask = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kWhere] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
    [ask setValue:@"Facebook-VN" forHTTPHeaderField:@"User-Agent"];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:plain];
    [[session dataTaskWithRequest:ask completionHandler:^(NSData *data, NSURLResponse *response, __unused NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSDictionary *new = status == 200 ? FBPFeedRulesOpen(data,FBP_RULES_KEY) : nil;
        BOOL fresh = [new[@"so"] integerValue] > FBPFeedRulesNumber();                              // an older one is not taken
        if (fresh) {
            [data writeToURL:keptFile() options:NSDataWritingAtomic error:nil];
            FBPFeedRulesTake(new);
            [NSNotificationCenter.defaultCenter postNotificationName:FBPFeedRulesChanged object:nil];
        }
        [NSUserDefaults.standardUserDefaults setDouble:NSDate.date.timeIntervalSince1970 + (new || status == 404 ? 12 : 1) * 3600 forKey:kNext];
        FBPTraceLine(@"luật bảng tin: máy chủ %ld, đang dùng số %ld%@",(long)status,(long)FBPFeedRulesNumber(),status == 200 && !new ? @", sai chữ ký nên bỏ" : @"");
    }] resume];
    [session finishTasksAndInvalidate];
}
void FBPFeedRulesStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSDictionary *kept = FBPFeedRulesOpen([NSData dataWithContentsOfURL:keptFile()],FBP_RULES_KEY);
        if (kept) FBPFeedRulesTake(kept);
        [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidBecomeActiveNotification" object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(10 * NSEC_PER_SEC)),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ fetch(); });
        }];
    });
}
#endif
