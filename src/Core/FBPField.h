// A field of one of Facebook's models, or nil when that kind of model has none.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
/// The same as -valueForKey:, but a field that a class turned out not to have is not asked
/// for again. Each such question raises an exception, and unwinding it takes far longer than
/// anything else in the feed filter: thousands of them held the main thread for most of a
/// second as a page of the feed came in. `key` has to be a literal.
id _Nullable FBPField(id _Nullable model, NSString *_Nonnull key);
#ifdef __cplusplus
}
#endif
