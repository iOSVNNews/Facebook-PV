// Names of kinds of posts, on top of those the build knows. Signed, fetched now and then.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
extern NSString *_Nonnull const FBPFeedRulesChanged;
BOOL FBPFeedRuleIsAd(NSString *_Nullable category, NSString *_Nullable unit);
BOOL FBPFeedRuleIsSuggested(NSString *_Nullable category, NSString *_Nullable unit);
NSInteger FBPFeedRulesNumber(void);                 // 0: only what is in the build
void FBPFeedRulesStart(void);
/// For the tests: what a signed file says, or nil when it is not to be trusted.
NSDictionary *_Nullable FBPFeedRulesOpen(NSData *_Nullable file, NSString *_Nonnull key);
void FBPFeedRulesTake(NSDictionary *_Nullable given);
#ifdef __cplusplus
}
#endif
