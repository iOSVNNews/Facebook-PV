// The set of faces, in the row under a story and in what flies up on a tap there.
//
// Verified in FBSharedFramework 591 (selector, type encoding):
//   FBSnacksFeedbackComposerAnimatedReactionView  -playTapAnimation  v16@0:8,  -setViewModel:  v24@0:8@16,
//       -_createAndPlayTapAnimationWithLayer:  v24@0:8@16; ivars _animationBundle, _viewModel, _shouldOmitIconView
//   FBSnacksFeedbackLightweightReactionAnimationBundle  _reaction,  FBSnacksFeedbackLightweightReaction  _subtype Q
//   FBLikeButtonTapLogger  -didSelectReactionInDock:  v24@0:8q16,  -didSelectReactionInDockWithReactionID:  v24@0:8@16
//   FBSnacksFeedbackLightweightReactionDataProvider  -imageForReaction:withSize:  @32@0:8@16Q24

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "FBPFaces.h"
#import "FBPTrace.h"

%group FBPFinger
%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) for (UITouch *touch in event.allTouches)
        if (touch.phase == UITouchPhaseBegan || touch.phase == UITouchPhaseEnded) FBPFacesTouched([touch locationInView:nil]);
    %orig;
}
%end
%end

%group FBPStoryRow
%hook FBSnacksFeedbackComposerAnimatedReactionView
- (void)layoutSubviews { %orig; FBPStoryFace((UIView *)self); }
- (void)setViewModel:(id)model { %orig; FBPStoryFace((UIView *)self); }
- (void)playTapAnimation { %orig; FBPStoryTapped((UIView *)self); }
- (void)_createAndPlayTapAnimationWithLayer:(CALayer *)layer { %orig; FBPStoryFlight((UIView *)self,layer); }
%end
%end

%group FBPStoryPictures
%hook FBSnacksFeedbackLightweightReactionDataProvider
- (id)imageForReaction:(id)reaction withSize:(NSUInteger)size {
    id theirs = %orig;
    return [theirs isKindOfClass:UIImage.class] ? FBPStoryPicture(reaction,theirs) : theirs;
}
%end
%end

// What is picked in the tray over a post is told to a log of Facebook's, with its number or its id.
%group FBPTrayPicked
%hook FBLikeButtonTapLogger
- (void)didSelectReactionInDock:(NSInteger)key { %orig; FBPFacesPicked(key,nil); }
- (void)didSelectReactionInDockWithReactionID:(NSString *)ident { %orig; FBPFacesPicked(0,[ident isKindOfClass:NSString.class] ? ident : nil); }
%end
%end

static BOOL has(Class cls, const char *name, const char *types) {
    Method method = cls ? class_getInstanceMethod(cls,sel_registerName(name)) : NULL;
    const char *have = method ? method_getTypeEncoding(method) : NULL;
    return have && !strcmp(have,types);
}
%ctor {
    Class row = objc_getClass("FBSnacksFeedbackComposerAnimatedReactionView"), pictures = objc_getClass("FBSnacksFeedbackLightweightReactionDataProvider");
    BOOL a = has(row,"playTapAnimation","v16@0:8") && has(row,"setViewModel:","v24@0:8@16") && has(row,"_createAndPlayTapAnimationWithLayer:","v24@0:8@16");
    BOOL b = has(pictures,"imageForReaction:withSize:","@32@0:8@16Q24");
    if (a) { %init(FBPStoryRow); %init(FBPFinger); }
    if (b) { %init(FBPStoryPictures); }
    Class picked = objc_getClass("FBLikeButtonTapLogger");
    BOOL c = has(picked,"didSelectReactionInDock:","v24@0:8q16") && has(picked,"didSelectReactionInDockWithReactionID:","v24@0:8@16");
    if (c) { %init(FBPTrayPicked); }
    if (!a || !b || !c) FBPTraceLine(@"tin: bộ cảm xúc không gắn được, hàng=%d hình=%d khay=%d",a,b,c);
}
