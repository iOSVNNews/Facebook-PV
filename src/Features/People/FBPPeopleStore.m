#import "FBPPeopleStore.h"

@implementation FBPPeopleStore {
    NSURL *_file;
    NSMutableDictionary *_all;
}
- (instancetype)initWithAccount:(NSString *)account {
    if (!(self = [super init])) return nil;
    NSCharacterSet *odd = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    if (!account.length || [account rangeOfCharacterFromSet:odd].location != NSNotFound) return nil;
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [base URLByAppendingPathComponent:@"FacebookPV.People" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [folder setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    _file = [folder URLByAppendingPathComponent:[account stringByAppendingPathExtension:@"plist"]];
    NSData *data = [NSData dataWithContentsOfURL:_file];
    id read = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:nil] : nil;
    _all = [read isKindOfClass:NSMutableDictionary.class] ? read : [NSMutableDictionary dictionary];
    return self;
}
- (void)write {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:_all format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    [data writeToURL:_file options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:nil];
}
- (NSArray<FBPPerson *> *)list:(NSString *)kind { NSArray *l = _all[kind]; return [l isKindOfClass:NSArray.class] ? l : nil; }
- (NSDate *)date { NSDate *d = _all[@"date"]; return [d isKindOfClass:NSDate.class] ? d : nil; }

static NSSet<NSString *> *ids(NSArray<FBPPerson *> *people) {
    NSMutableSet *set = [NSMutableSet set];
    for (FBPPerson *p in people) if (p[@"id"]) [set addObject:p[@"id"]];
    return set;
}
- (BOOL)keep:(NSArray<FBPPerson *> *)people as:(NSString *)kind {
    _all[@"date"] = NSDate.date;
    NSArray<FBPPerson *> *before = [self list:kind];
    if ([kind isEqualToString:@"friends"]) {
        NSSet *now = ids(people);
        if (before) {
            NSMutableArray<FBPPerson *> *gone = [NSMutableArray array];
            for (FBPPerson *p in before) if (![now containsObject:p[@"id"]]) [gone addObject:p];
            // A list that stopped short looks like a crowd leaving. It is believed the second time.
            if (gone.count > MAX((NSUInteger)10,before.count / 10)) {
                NSSet *doubt = [NSSet setWithArray:[_all[@"doubt"] isKindOfClass:NSArray.class] ? _all[@"doubt"] : @[]];
                NSMutableSet *both = [ids(gone) mutableCopy];
                [both intersectSet:doubt];
                if (both.count < .8 * gone.count) {
                    _all[@"doubt"] = ids(gone).allObjects;
                    [self write];
                    return NO;
                }
            }
            NSMutableArray *former = [NSMutableArray array];
            for (FBPPerson *p in gone) [former addObject:@{@"id":p[@"id"],@"name":p[@"name"] ?: @"",@"date":NSDate.date}];
            NSSet *fresh = ids(former);
            for (FBPPerson *p in [self list:@"former"]) if (![now containsObject:p[@"id"]] && ![fresh containsObject:p[@"id"]]) [former addObject:p];
            _all[@"former"] = former;
        }
        [_all removeObjectForKey:@"doubt"];
    }
    _all[kind] = people;
    [self write];
    return YES;
}
- (void)followersInPart:(BOOL)part back:(NSArray<NSString *> *)back unsure:(NSArray<NSString *> *)unsure {
    _all[@"part"] = @(part);
    [_all removeObjectsForKeys:@[@"back",@"unsure",@"asked"]];
    if (part && back) {
        _all[@"back"] = back;
        _all[@"unsure"] = unsure ?: @[];
        _all[@"asked"] = ids([self list:@"following"]).allObjects;     // those followed since were not asked about
    }
    [self write];
}
- (BOOL)inPart { id part = _all[@"part"]; return [part isKindOfClass:NSNumber.class] && [part boolValue]; }
- (NSUInteger)unsure { return self.inPart ? [self list:@"unsure"].count : 0; }
- (NSArray<FBPPerson *> *)group:(NSString *)group {
    if ([group isEqualToString:@"former"]) return [self list:@"former"];
    NSArray<FBPPerson *> *followers = [self list:@"followers"], *following = [self list:@"following"];
    if (!followers || !following) return nil;
    NSSet *up = ids(followers), *down = ids(following), *friends = ids([self list:@"friends"]);
    BOOL fans = [group isEqualToString:@"fans"], mutual = [group isEqualToString:@"mutual"];
    NSMutableSet *told = nil;                                          // nil: known of everybody
    if (self.inPart && !fans) {
        NSArray *back = [self list:@"back"];
        if (!back) return nil;
        up = [NSSet setWithArray:back];
        told = [NSMutableSet setWithArray:[self list:@"asked"] ?: @[]];
        [told minusSet:[NSSet setWithArray:[self list:@"unsure"] ?: @[]]];
    }
    NSMutableArray *out = [NSMutableArray array];
    for (FBPPerson *p in fans ? followers : following) {
        NSString *who = p[@"id"];
        if (told && ![told containsObject:who]) continue;
        BOOL other = [(fans ? down : up) containsObject:who];
        // Friends follow each other unless one of them said otherwise, and the lists leave them out.
        if (mutual ? other : (!other && ![friends containsObject:who])) [out addObject:p];
    }
    return out;
}
- (void)erase {
    [NSFileManager.defaultManager removeItemAtURL:_file error:nil];
    _all = [NSMutableDictionary dictionary];
}
@end
