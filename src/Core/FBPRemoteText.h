// Words of the tweak that were put right after the build. They come in the signed file that
// FBPFeedRules fetches, and only ever take the place of words that are there already.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
NS_ASSUME_NONNULL_BEGIN
void FBPRemoteTextTake(NSDictionary *_Nullable given);
/// Better words for `key`, or nil. `built` is what the build says: what is filled into it has to match.
NSString *_Nullable FBPRemoteText(NSString *language, NSString *key, NSString *_Nullable built);
/// The questions of Hỏi đáp with those that came later put in.
NSArray<NSDictionary *> *FBPRemoteAnswers(NSArray<NSDictionary *> *built);
NS_ASSUME_NONNULL_END
#ifdef __cplusplus
}
#endif
