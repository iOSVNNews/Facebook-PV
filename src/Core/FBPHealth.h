// What each feature did since the app was opened: for the page "Kiểm tra tính năng" and the head
// of the log. Asked and answered on any thread.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
void FBPHealthStart(void);                                       // as early as can be: notes a crash, too
void FBPHealthAsked(NSString *key);                              // a hook looked whether its switch is on
void FBPHealthQuiet(BOOL quiet);                                 // the settings are open: they ask as well
void FBPHealthFired(NSString *name);                             // a trace point was reached
void FBPHealthNote(NSString *key, BOOL good, NSString *what);    // a feature worked, or did not and why
unsigned FBPHealthCount(NSString *key);
NSArray<NSString *> *FBPHealthFires(void);
NSDictionary<NSString *,NSArray *> *FBPHealthNotes(BOOL good);   // key: words, time, how often
NSString *FBPHealthCrash(void);                                  // of an earlier run, or nil
double FBPHealthMinutes(void);
NSString *FBPHealthText(void);                                   // the whole report; by the settings, which know every feature
#ifdef __cplusplus
}
#endif
