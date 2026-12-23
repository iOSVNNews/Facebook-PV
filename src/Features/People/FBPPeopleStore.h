#import <Foundation/Foundation.h>
typedef NSDictionary<NSString *, id> FBPPerson;          // "id", "name", and "date" for one who left
@interface FBPPeopleStore : NSObject
- (instancetype)initWithAccount:(NSString *)account;
- (NSArray<FBPPerson *> *)list:(NSString *)kind;        // "friends", "followers", "following", "former"; nil: never read
- (NSDate *)date;                                         // of the last look, whole or not
// Friends are compared with the time before. NO: too many were missing at once, the old list stays.
- (BOOL)keep:(NSArray<FBPPerson *> *)people as:(NSString *)kind;
- (NSArray<FBPPerson *> *)group:(NSString *)group;      // "notback", "fans", "mutual", "former"; nil: not known yet
// Too many followers to read: the list "followers" holds the first of them only, and of those the
// user follows each was asked about. `back`: ids that follow back, nil when it could not be told.
- (void)followersInPart:(BOOL)part back:(NSArray<NSString *> *)back unsure:(NSArray<NSString *> *)unsure;
- (BOOL)inPart;
- (NSUInteger)unsure;
- (void)erase;
@end
