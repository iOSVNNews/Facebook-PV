// The fixture does not link the on-device log.
#import "FBPTrace.h"
void FBPTraceEmit(NSString *line) { NSLog(@"%@", line); }
