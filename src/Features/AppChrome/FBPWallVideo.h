// A moving wallpaper plays all day under glass that is drawn anew for each of its frames.
// Whatever the phone recorded is made small, 30 frames a second and without sound, once.
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
// Takes the time of a short export: not on the main thread. YES when the file was replaced.
BOOL FBPWallVideoLighten(NSURL *file);
#ifdef __cplusplus
}
#endif
