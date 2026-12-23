#import "FBPFaces.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPScreens.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <ImageIO/ImageIO.h>
#import <PhotosUI/PhotosUI.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef struct { __unsafe_unretained NSString *name, *ident; NSInteger key; } Face;
static const Face faces[] = {
    {@"like",@"1635855486666999",1},{@"love",@"1678524932434102",2},{@"wow",@"478547315650144",3},{@"haha",@"115940658764963",4},
    {@"sad",@"908563459236466",7},{@"angry",@"444813342392137",8},{@"care",@"613557422527858",16},
};
enum { kFaces = sizeof faces / sizeof *faces };

static const int kSets = 10;
// The number of a set, "own" for the person's pictures, nil for Facebook's.
static NSString *chosen(void) {
    NSString *set = [FBPPrefs.shared stringForKey:FBPFacesSet];
    if ([set isEqual:@"own"]) return set;
    return set.integerValue >= 1 && set.integerValue <= kSets ? set : nil;
}
// Where a picture of the person's own is missing, this set fills in.
static NSString *filler(void) {
    NSString *set = [FBPPrefs.shared stringForKey:FBPFacesFill];
    return set.integerValue >= 1 && set.integerValue <= kSets ? set : @"1";
}
static UIImage *art(NSString *name) {
    static NSCache<NSString *,UIImage *> *kept; static dispatch_once_t once;
    dispatch_once(&once,^{ kept = [NSCache new]; kept.countLimit = 32; });
    UIImage *image = [kept objectForKey:name];
    if (image) return image;
    // Not through imageNamed:, which would keep every one of the ten sets for good.
    NSString *path = [NSBundle.fbp_resourceBundle pathForResource:[NSString stringWithFormat:@"face_%@@3x",name] ofType:@"png"];
    image = path ? [UIImage imageWithContentsOfFile:path] : nil;
    image = [image imageByPreparingForDisplay] ?: image;
    if (image) [kept setObject:image forKey:name];
    return image;
}
// Read and unpacked before the tray is first opened.
static void ready(void) {
    NSString *set = chosen();
    if (!set) return;
    if ([set isEqual:@"own"]) set = filler();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        for (int i = 0; i < kFaces; i++) for (NSString *part in @[@"base",@"part"]) art([NSString stringWithFormat:@"%@_%@_%@",set,faces[i].name,part]);
    });
}
void FBPFacesReady(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(6 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ ready(); });
    });
}

#pragma mark - The person's own pictures

@interface FBPOwnFace : NSObject
@property(nonatomic,copy) NSArray *frames;      // CGImage
@property(nonatomic,copy) NSArray<NSNumber *> *times;
@property(nonatomic) double length;
@end
@implementation FBPOwnFace
@end
static NSMutableDictionary<NSString *,id> *ownKept;
static NSURL *ownFile(NSString *face) {
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [[base URLByAppendingPathComponent:@"FacebookPV.Faces" isDirectory:YES] URLByAppendingPathComponent:[face stringByAppendingPathExtension:@"img"]];
}
// Square, small, and round when the picture has no see-through part of its own.
static CGImageRef squared(CGImageRef image) CF_RETURNS_RETAINED;
static CGImageRef squared(CGImageRef image) {
    const size_t side = 264;
    CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGImageAlphaInfo alpha = CGImageGetAlphaInfo(image);
    BOOL solid = alpha == kCGImageAlphaNone || alpha == kCGImageAlphaNoneSkipFirst || alpha == kCGImageAlphaNoneSkipLast;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL,side,side,8,side * 4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!c || w < 1 || h < 1) { CGContextRelease(c); return NULL; }
    CGContextSetInterpolationQuality(c,kCGInterpolationHigh);
    // The disc of the drawn sets leaves the same room round itself.
    CGRect box = CGRectInset(CGRectMake(0,0,side,side),12,12);
    if (solid) { CGContextAddEllipseInRect(c,box); CGContextClip(c); }
    CGFloat scale = solid ? MAX(box.size.width / w,box.size.height / h) : MIN(box.size.width / w,box.size.height / h);
    CGContextDrawImage(c,CGRectMake((side - w * scale) / 2,(side - h * scale) / 2,w * scale,h * scale),image);
    CGImageRef out = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    return out;
}
static double stay(CGImageSourceRef source, size_t at) {
    NSDictionary *all = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,at,NULL));
    for (NSString *kind in @[(id)kCGImagePropertyGIFDictionary,(id)kCGImagePropertyPNGDictionary,@"{WebP}",@"{HEICS}"]) {
        NSDictionary *d = all[kind];
        for (NSString *key in @[@"UnclampedDelayTime",@"DelayTime"]) if ([d[key] doubleValue] > .005) return MIN(2,[d[key] doubleValue]);
    }
    return .1;
}
static FBPOwnFace *readFace(CGImageSourceRef source) {
    size_t count = source ? CGImageSourceGetCount(source) : 0;
    if (!count) return nil;
    // Moving pictures keep their movement: at most 40 frames, evenly taken.
    NSString *type = (__bridge NSString *)CGImageSourceGetType(source);
    BOOL moving = count > 1 && ([type isEqual:UTTypeGIF.identifier] || [type isEqual:UTTypePNG.identifier] || [type isEqual:UTTypeWebP.identifier] || [type containsString:@"heics"]);
    size_t want = moving ? MIN(count,(size_t)40) : 1;
    NSMutableArray *frames = [NSMutableArray array];
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    double length = 0;
    size_t passed = 0;
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@528};
    for (size_t i = 0; i < want; i++) {
        size_t at = i * count / want;
        CGImageRef raw = CGImageSourceCreateThumbnailAtIndex(source,at,(__bridge CFDictionaryRef)options);
        CGImageRef small = raw ? squared(raw) : NULL;
        CGImageRelease(raw);
        for (; moving && passed < at; passed++) length += stay(source,passed);
        if (small) { [frames addObject:(__bridge id)small]; [starts addObject:@(length)]; CGImageRelease(small); }
    }
    for (; moving && passed < count; passed++) length += stay(source,passed);
    if (!frames.count) return nil;
    FBPOwnFace *face = [FBPOwnFace new];
    face.frames = frames; face.length = length;
    NSMutableArray *times = [NSMutableArray array];
    for (NSNumber *t in starts) [times addObject:@(length > 0 ? t.doubleValue / length : 0)];
    [times addObject:@1];                      // each frame stands until the next one
    face.times = times;
    return face;
}
static FBPOwnFace *ownFace(NSString *name) {
    @synchronized (FBPOwnFace.class) {            // the small ones are drawn on Facebook's threads
    if (!ownKept) ownKept = [NSMutableDictionary dictionary];
    id known = ownKept[name];
    if (!known) {
        CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)ownFile(name),NULL);
        known = readFace(source) ?: (id)NSNull.null;
        if (source) CFRelease(source);
        ownKept[name] = known;
    }
    return known == NSNull.null ? nil : known;
    }
}
static BOOL keepOwn(NSData *data, NSString *name) {
    if (!data.length || data.length > 12 << 20) return NO;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    FBPOwnFace *face = readFace(source);
    if (source) CFRelease(source);
    NSURL *to = ownFile(name);
    if (!face || ![NSFileManager.defaultManager createDirectoryAtURL:to.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil] ||
        ![data writeToURL:to options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]) return NO;
    dispatch_async(dispatch_get_main_queue(),^{ ownKept[name] = face; });
    return YES;
}

static NSArray<NSString *> *order(void);
// For the backup: every own picture as it was given, and back again. An empty set takes them all away.
NSDictionary<NSString *,NSData *> *FBPOwnFacesData(void) {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    for (NSString *face in order()) all[face] = [NSData dataWithContentsOfURL:ownFile(face)];
    return all;
}
void FBPOwnFacesReplace(NSDictionary<NSString *,NSData *> *faces) {
    for (NSString *face in order()) {
        NSData *data = faces[face];
        if ([data isKindOfClass:NSData.class] && keepOwn(data,face)) continue;
        [NSFileManager.defaultManager removeItemAtURL:ownFile(face) error:nil];
        dispatch_async(dispatch_get_main_queue(),^{ @synchronized (FBPOwnFace.class) { [ownKept removeObjectForKey:face]; } });
    }
}

#pragma mark - One face

@interface FBPFaceLayer : CALayer
@property(nonatomic,strong) CALayer *base, *part;
@end
@implementation FBPFaceLayer
@end

static CAKeyframeAnimation *move(NSString *path, NSArray<NSNumber *> *values, double seconds) {
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:path];
    a.values = values; a.duration = seconds; a.repeatCount = HUGE_VALF; a.removedOnCompletion = NO;
    a.calculationMode = kCAAnimationCubic;
    return a;
}
static void enliven(FBPFaceLayer *f, NSString *name, CGFloat side) {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CALayer *b = f.base, *p = f.part;
    if ([name isEqual:@"like"]) {
        [p addAnimation:move(@"transform.rotation.z",@[@0,@-.30,@.10,@-.05,@0,@0],1.7) forKey:@"a"];
        [p addAnimation:move(@"transform.scale",@[@1,@1.12,@1.02,@1,@1,@1],1.7) forKey:@"b"];
    } else if ([name isEqual:@"love"]) [p addAnimation:move(@"transform.scale",@[@1,@1.2,@.96,@1.12,@1,@1],1.25) forKey:@"a"];
    else if ([name isEqual:@"care"]) {
        [f addAnimation:move(@"transform.rotation.z",@[@-.09,@.09,@-.09],2.2) forKey:@"a"];
        [p addAnimation:move(@"transform.scale",@[@1,@1.09,@1,@1.09,@1],2.2) forKey:@"b"];
    } else if ([name isEqual:@"haha"]) {
        [f addAnimation:move(@"transform.rotation.z",@[@0,@-.12,@.10,@-.08,@.06,@0,@0],1.5) forKey:@"a"];
        [p addAnimation:move(@"transform.scale.y",@[@1,@1.13,@.95,@1.1,@1,@1],1.5) forKey:@"b"];
    } else if ([name isEqual:@"wow"]) {
        [p addAnimation:move(@"transform.scale",@[@.9,@1.1,@1.06,@.9],1.9) forKey:@"a"];
        [f addAnimation:move(@"transform.translation.y",@[@0,@(-side * .05),@0],1.9) forKey:@"b"];
    } else if ([name isEqual:@"sad"]) {
        [b addAnimation:move(@"transform.rotation.z",@[@-.06,@.06,@-.06],2.8) forKey:@"a"];
        [p addAnimation:move(@"transform.translation.y",@[@(-side * .06),@(side * .08),@(side * .16)],1.8) forKey:@"b"];
        [p addAnimation:move(@"opacity",@[@0,@1,@1,@0],1.8) forKey:@"c"];
    } else if ([name isEqual:@"angry"]) {
        [f addAnimation:move(@"transform.translation.x",@[@0,@(-side * .03),@(side * .03),@(-side * .03),@(side * .02),@0,@0,@0],1.1) forKey:@"a"];
        [p addAnimation:move(@"transform.translation.y",@[@0,@(side * .025),@0,@0],1.1) forKey:@"b"];
    }
}

static char mineKey, blankKey;
static NSHashTable<CALayer *> *blanked;
// Facebook's own drawing goes on underneath, unseen, so nothing that waits for it is upset.
static void blank(CALayer *layer) {
    if (objc_getAssociatedObject(layer,&blankKey)) { if (!layer.hidden) layer.hidden = YES; return; }
    CALayer *empty = [CALayer layer];
    objc_setAssociatedObject(layer,&blankKey,@[layer.mask ?: (id)NSNull.null,empty],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    layer.mask = empty; layer.hidden = YES;
    if (!blanked) blanked = NSHashTable.weakObjectsHashTable;
    [blanked addObject:layer];
}
static void unblank(CALayer *layer) {
    NSArray *was = objc_getAssociatedObject(layer,&blankKey);
    if (!was) return;
    if (layer.mask == was[1]) layer.mask = was[0] == NSNull.null ? nil : was[0];
    layer.hidden = NO;
    objc_setAssociatedObject(layer,&blankKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [blanked removeObject:layer];
}
static void undress(CALayer *host) {
    FBPFaceLayer *mine = objc_getAssociatedObject(host,&mineKey);
    if (!mine) return;
    [mine removeFromSuperlayer];
    objc_setAssociatedObject(host,&mineKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (CALayer *sub in host.sublayers.copy) unblank(sub);
}
static BOOL dress(CALayer *host, NSString *name) {
    CGSize size = host.bounds.size;
    CGFloat side = MIN(size.width,size.height) * 1.1;        // the drawing leaves room round the disc
    if (side < 8) return NO;
    FBPFaceLayer *mine = objc_getAssociatedObject(host,&mineKey);
    if (mine && ![mine.name isEqual:name]) { undress(host); mine = nil; }
    if (!mine) {
        NSString *set = [name componentsSeparatedByString:@"_"].firstObject, *face = [name componentsSeparatedByString:@"_"].lastObject;
        FBPOwnFace *own = [set isEqual:@"own"] ? ownFace(face) : nil;
        if ([set isEqual:@"own"]) set = filler();
        UIImage *base = own ? nil : art([NSString stringWithFormat:@"%@_%@_base",set,face]), *part = own ? nil : art([NSString stringWithFormat:@"%@_%@_part",set,face]);
        if (!own && (!base || !part)) return NO;
        mine = [FBPFaceLayer layer];
        mine.name = name; mine.zPosition = 1000;
        mine.base = [CALayer layer]; mine.part = [CALayer layer];
        mine.base.contents = own ? own.frames.firstObject : (id)base.CGImage; mine.part.contents = (id)part.CGImage;
        for (CALayer *l in @[mine.base,mine.part]) { l.contentsGravity = kCAGravityResizeAspect; l.minificationFilter = kCAFilterTrilinear; [mine addSublayer:l]; }
        objc_setAssociatedObject(host,&mineKey,mine,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([set isEqual:@"gem"]) {
            if (!UIAccessibilityIsReduceMotionEnabled()) {
                [mine addAnimation:move(@"transform.scale",@[@1,@1.08,@1,@1.05,@1,@1],1.6) forKey:@"a"];
                [mine.part addAnimation:move(@"opacity",@[@1,@.15,@1,@.5,@1],1.9) forKey:@"b"];
            }
        }
        else if (!own) enliven(mine,face,side);
        else if (own.frames.count > 1 && own.length > 0) {
            CAKeyframeAnimation *film = [CAKeyframeAnimation animationWithKeyPath:@"contents"];
            film.values = own.frames; film.keyTimes = own.times; film.calculationMode = kCAAnimationDiscrete;
            film.duration = own.length; film.repeatCount = HUGE_VALF; film.removedOnCompletion = NO;
            [mine.base addAnimation:film forKey:@"a"];
        } else if (!UIAccessibilityIsReduceMotionEnabled()) [mine.base addAnimation:move(@"transform.scale",@[@1,@1.07,@1],1.6) forKey:@"a"];
    }
    if (mine.superlayer != host) [host addSublayer:mine];
    CGRect box = CGRectMake(0,0,side,side);
    CGPoint middle = CGPointMake(CGRectGetMidX(host.bounds),CGRectGetMidY(host.bounds));
    if (!CGRectEqualToRect(mine.bounds,box) || !CGPointEqualToPoint(mine.position,middle)) {
        mine.bounds = box; mine.position = middle;
        for (CALayer *l in @[mine.base,mine.part]) { l.bounds = box; l.position = CGPointMake(side / 2,side / 2); }
    }
    for (CALayer *sub in host.sublayers.copy) if (sub != mine) blank(sub);
    return YES;
}

static void drawFace(NSString *set, NSString *face, CGRect box);

#pragma mark - The tray

@interface FBPFaceWatch : NSObject
@property(nonatomic,weak) id presenter;
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic) CFTimeInterval began, seen;
@property(nonatomic) BOOL told;
@end
static CALayer *faceOf(id presenter, const Face *face) {
    static SEL byKey, byIdent; static dispatch_once_t once;
    dispatch_once(&once,^{ byKey = NSSelectorFromString(@"faceLayerFromReactionKey:"); byIdent = NSSelectorFromString(@"faceLayerFromReactionID:"); });
    id found = [presenter respondsToSelector:byKey] ? ((id (*)(id,SEL,NSInteger))objc_msgSend)(presenter,byKey,face->key) : nil;
    if (!found && [presenter respondsToSelector:byIdent]) found = ((id (*)(id,SEL,id))objc_msgSend)(presenter,byIdent,face->ident);
    if ([found isKindOfClass:UIView.class]) found = ((UIView *)found).layer;
    return [found isKindOfClass:CALayer.class] ? found : nil;
}
@implementation FBPFaceWatch
- (void)tick {
    CFTimeInterval now = CACurrentMediaTime();
    id presenter = self.presenter;
    NSMutableString *line = [NSMutableString string];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL any = NO;
    NSString *set = chosen();
    if (presenter && set) for (int i = 0; i < kFaces; i++) {
        CALayer *host = faceOf(presenter,&faces[i]);
        if (!host || !host.superlayer) continue;
        any = YES;
        BOOL done = dress(host,[NSString stringWithFormat:@"%@_%@",set,faces[i].name]);
        [line appendFormat:@" %@=%@ %.0fx%.0f%@",faces[i].name,NSStringFromClass(host.class),host.bounds.size.width,host.bounds.size.height,done ? @"" : @" chưa vẽ"];
    }
    // One that Facebook took out of the tray, to fly to the post perhaps, is seen again.
    for (CALayer *layer in blanked.allObjects) if (!objc_getAssociatedObject(layer.superlayer,&mineKey)) unblank(layer);
    [CATransaction commit];
    if (any) self.seen = now;
    if (!self.told && (any || now - self.began > 1.5)) {
        self.told = YES;
        FBPTraceLine(@"khay cảm xúc: %@%@",NSStringFromClass([presenter class]) ?: @"-",any ? line : @" không tìm thấy mặt nào");
    }
    if ((!presenter || now - self.seen > 1.5 || now - self.began > 120) && now - self.began > 2) { [self.link invalidate]; self.link = nil; }
}
@end

void FBPFacesShow(id presenter) {
    if (!presenter || !NSThread.isMainThread) return;
    FBPScreensNote(@"khay cảm xúc");
    if (!chosen()) {
        for (int i = 0; i < kFaces; i++) { CALayer *host = faceOf(presenter,&faces[i]); if (host) undress(host); }
        return;
    }
    static FBPFaceWatch *watch;
    [watch.link invalidate];
    watch = [FBPFaceWatch new];
    watch.presenter = presenter;
    watch.began = watch.seen = CACurrentMediaTime();
    [watch tick];
    watch.link = [CADisplayLink displayLinkWithTarget:watch selector:@selector(tick)];
    [watch.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

#pragma mark - Under a story

static id slot(id thing, const char *name) {
    Ivar ivar = thing ? class_getInstanceVariable(object_getClass(thing),name) : NULL;
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    return type && type[0] == '@' ? object_getIvar(thing,ivar) : nil;
}
static NSInteger number(id thing, const char *name, char kind, NSInteger none) {
    Ivar ivar = thing ? class_getInstanceVariable(object_getClass(thing),name) : NULL;
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type || type[0] != kind) return none;
    const char *at = (const char *)(__bridge const void *)thing + ivar_getOffset(ivar);
    return kind == 'B' ? *(const BOOL *)at : (NSInteger)*(const NSUInteger *)at;
}
// FBSnacksFeedbackLightweightReaction is a union. Its numbers are read off its class methods, build 591.
// The hearts of other colours, the paid like and a free choice of emoji mean something else and stay.
static NSString *faceOfStory(id reaction) {
    switch (number(reaction,"_subtype",'Q',-1)) {
        case 2: case 4: return @"haha";
        case 3: return @"wow";
        case 8: case 9: return @"sad";
        case 10: case 11: return @"angry";
        case 12: return @"like";
        case 13: case 14: return @"love";
        case 15: return @"care";
    }
    return nil;
}
static NSString *storyArt(NSString *face) {                            // "set_face", or nil for Facebook's
    if (!face) return nil;
    if ([face isEqual:@"love"] && FBPEnabled(FBPFacesGem)) return @"gem_love";
    NSString *set = chosen();
    return set ? [NSString stringWithFormat:@"%@_%@",set,face] : nil;
}
static NSString *storyArtOf(UIView *view) {
    id bundle = slot(view,"_animationBundle") ?: slot(slot(view,"_viewModel"),"_animationBundle");
    id reaction = slot(bundle,"_reaction");
    NSString *face = faceOfStory(reaction);
    static NSMutableSet<NSNumber *> *told;
    NSNumber *kind = @(number(reaction,"_subtype",'Q',-1));
    if (!told) told = [NSMutableSet set];
    if (told.count < 24 && ![told containsObject:kind]) {
        [told addObject:kind];
        FBPTraceLine(@"tin: cảm xúc số %@ %.0fx%.0f, %@",kind,view.bounds.size.width,view.bounds.size.height,storyArt(face) ?: @"để nguyên");
    }
    return storyArt(face);
}
void FBPStoryFace(UIView *view) {
    if (!NSThread.isMainThread) return;
    CALayer *host = view.layer;
    // Those that only play a flight show nothing at rest, and are left empty.
    NSString *name = number(view,"_shouldOmitIconView",'B',0) ? nil : storyArtOf(view);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!name || !dress(host,name)) undress(host);
    [CATransaction commit];
}
void FBPStoryFlight(UIView *view, CALayer *theirs) {
    // It runs on unseen: the story waits for its end before it goes on.
    if ([theirs isKindOfClass:CALayer.class] && storyArtOf(view)) theirs.mask = [CALayer layer];
}
static UIImage *flyer(NSString *name) {
    static NSCache<NSString *,UIImage *> *kept; static dispatch_once_t once;
    dispatch_once(&once,^{ kept = [NSCache new]; kept.countLimit = 8; });
    BOOL own = [name hasPrefix:@"own_"];
    UIImage *image = own ? nil : [kept objectForKey:name];
    if (image) return image;
    NSArray<NSString *> *half = [name componentsSeparatedByString:@"_"];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 3; format.opaque = NO;
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(72,72) format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) { drawFace(half.firstObject,half.lastObject,CGRectMake(0,0,72,72)); }];
    if (!own) [kept setObject:image forKey:name];
    return image;
}
static double between(double low, double high) { return low + (high - low) * arc4random_uniform(10001) / 10000.; }
void FBPStoryTapped(UIView *view) {
    static int flying;
    UIWindow *window = view.window;
    NSString *name = window && flying < 8 ? storyArtOf(view) : nil;
    if (!name) return;
    // Seen again on somebody's story, the answers are many small views, each with a flight of its own.
    BOOL many = NO;
    for (UIView *up = view.superview; up; up = up.superview) if ([NSStringFromClass(up.class) hasSuffix:@"ReactionsAnimationView"]) { many = YES; break; }
    BOOL calm = UIAccessibilityIsReduceMotionEnabled();
    int count = calm ? 1 : many ? 2 : 14;
    CGSize screen = window.bounds.size;
    CGPoint from = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds),CGRectGetMidY(view.bounds)) toView:window];
    UIView *sky = [[UIView alloc] initWithFrame:window.bounds];
    sky.userInteractionEnabled = NO; sky.isAccessibilityElement = NO; sky.accessibilityElementsHidden = YES;
    [window addSubview:sky];
    id picture = (id)flyer(name).CGImage;
    CFTimeInterval now = [sky.layer convertTime:CACurrentMediaTime() fromLayer:nil], last = 0;
    for (int i = 0; i < count; i++) {
        CGFloat side = i % 5 == 0 ? between(66,88) : between(28,58);
        CALayer *one = [CALayer layer];
        one.contents = picture; one.contentsGravity = kCAGravityResizeAspect; one.minificationFilter = kCAFilterTrilinear;
        one.bounds = CGRectMake(0,0,side,side); one.opacity = 0;
        CGFloat x = many ? from.x + between(-40,40) : between(.10,.90) * screen.width, top = many ? from.y - between(120,260) : between(.04,.30) * screen.height;
        CGFloat sway = between(14,38) * (i % 2 ? 1 : -1);
        UIBezierPath *way = [UIBezierPath bezierPath];
        [way moveToPoint:from];
        CGPoint middle = CGPointMake(x + sway,from.y + (top - from.y) * .5);
        [way addCurveToPoint:middle controlPoint1:CGPointMake(from.x,from.y - 70) controlPoint2:CGPointMake(x + sway,from.y + (top - from.y) * .3)];
        [way addCurveToPoint:CGPointMake(x - sway * .4,top) controlPoint1:CGPointMake(x + sway,from.y + (top - from.y) * .7) controlPoint2:CGPointMake(x - sway * .6,top + 60)];
        CAKeyframeAnimation *path = [CAKeyframeAnimation animationWithKeyPath:@"position"];
        path.path = way.CGPath; path.calculationMode = kCAAnimationPaced;
        CAKeyframeAnimation *size = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
        size.values = @[@.3,@1.12,@1,@1.05,@.9]; size.keyTimes = @[@0,@.18,@.35,@.75,@1];
        CAKeyframeAnimation *turn = [CAKeyframeAnimation animationWithKeyPath:@"transform.rotation.z"];
        double lean = between(.10,.30) * (i % 2 ? 1 : -1);
        turn.values = @[@0,@(lean),@(-lean),@(lean * .5)];
        CAKeyframeAnimation *see = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        see.values = @[@0,@1,@1,@0]; see.keyTimes = @[@0,@.10,@.72,@1];
        CAAnimationGroup *all = [CAAnimationGroup animation];
        all.animations = calm ? @[path,see] : @[path,size,turn,see];
        all.duration = between(1.9,2.9);
        double wait = i == 0 ? 0 : between(0,.85);
        all.beginTime = now + wait; all.fillMode = kCAFillModeBackwards;
        all.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [sky.layer addSublayer:one];
        [one addAnimation:all forKey:@"fly"];
        last = MAX(last,wait + all.duration);
    }
    flying++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((last + .1) * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ flying--; [sky removeFromSuperview]; });
}

#pragma mark - Under a post

static NSCache<NSString *,id> *smallKept(void) {
    static NSCache *kept; static dispatch_once_t once;
    dispatch_once(&once,^{
        kept = [NSCache new];
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) { [kept removeAllObjects]; }];
    });
    return kept;
}
static void drawFace(NSString *set, NSString *face, CGRect box);
// The paid like somebody else gave. Beside the set's own like, Facebook's drawing of it was taken
// for the same one shown twice: it is that like with a rim of gold and a star.
static void goldRim(CGFloat side) {
    UIColor *gold = [UIColor colorWithRed:1 green:.78 blue:.2 alpha:1];
    CGFloat line = MAX(1.2,side * .085);
    UIBezierPath *rim = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(CGRectMake(0,0,side,side),line / 2,line / 2)];
    rim.lineWidth = line;
    [gold setStroke]; [rim stroke];
    CGPoint at = CGPointMake(side * .8,side * .2);
    UIBezierPath *star = [UIBezierPath bezierPath];
    for (int i = 0; i < 8; i++) {
        CGFloat far = side * (i % 2 ? .085 : .235), turn = i * M_PI / 4 - M_PI / 2;
        CGPoint p = CGPointMake(at.x + far * cos(turn),at.y + far * sin(turn));
        i ? [star addLineToPoint:p] : [star moveToPoint:p];
    }
    [star closePath];
    [UIColor.whiteColor setFill]; [star fill];
    [[UIColor colorWithRed:.8 green:.5 blue:0 alpha:1] setStroke]; star.lineWidth = MAX(.5,side * .03); [star stroke];
}
static UIImage *smallFace(NSString *face, CGFloat side) {
    NSString *set = chosen();
    if (!set) return nil;
    NSString *name = [NSString stringWithFormat:@"%@_%@_%.0f",set,face,side];
    UIImage *image = [smallKept() objectForKey:name];
    if (image) return image;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 3; format.opaque = NO;
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side,side) format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        BOOL special = [face isEqual:@"super"];
        drawFace(set,special ? @"like" : face,CGRectMake(-side * .05,-side * .05,side * 1.1,side * 1.1));     // the drawing leaves room round the disc
        if (special) goldRim(side);
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if (image) [smallKept() setObject:image forKey:name];
    return image;
}
// The small picture of a story's reaction, in the list of who has seen it.
UIImage *FBPStoryPicture(id reaction, UIImage *theirs) {
    NSString *name = storyArt(faceOfStory(reaction));
    CGFloat side = MIN(theirs.size.width,theirs.size.height);
    if (!name || side < 6 || side > 200) return theirs;
    NSString *kept = [NSString stringWithFormat:@"t_%@_%.0f",name,side];
    UIImage *image = [smallKept() objectForKey:kept];
    if (image) return image;
    NSArray<NSString *> *half = [name componentsSeparatedByString:@"_"];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 3; format.opaque = NO;
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:theirs.size format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        drawFace(half.firstObject,half.lastObject,CGRectMake((theirs.size.width - side * 1.1) / 2,(theirs.size.height - side * 1.1) / 2,side * 1.1,side * 1.1));
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if (image) [smallKept() setObject:image forKey:kept];
    return image ?: theirs;
}
id FBPFacesWrapped(NSInteger key, NSString *called, CGFloat side) {
    NSString *set = chosen();
    if (!set) return nil;
    NSString *face = nil;
    for (int i = 0; i < kFaces; i++) if (faces[i].key == key) face = faces[i].name;
    if (!face) {
        if ([called isKindOfClass:NSString.class] && [called rangeOfString:@"super" options:NSCaseInsensitiveSearch].location != NSNotFound) face = @"super";
        static NSMutableSet *told; static dispatch_once_t once;
        dispatch_once(&once,^{ told = [NSMutableSet set]; });
        @synchronized (told) {
            if (told.count < 12 && ![told containsObject:@(key)]) { [told addObject:@(key)]; FBPTraceLine(@"cảm xúc ngoài bộ: số %ld, %@%@",(long)key,called,face ? @", vẽ viền vàng" : @""); }
        }
        if (!face) return nil;                        // drawn as Facebook has it
    }
    NSString *name = [NSString stringWithFormat:@"w_%@_%@_%.0f",set,face,side];
    id wrapped = [smallKept() objectForKey:name];
    if (wrapped) return wrapped;
    Class cls = objc_getClass("FBLocalFeedbackReactionImageWrapper");
    UIImage *image = [cls instancesRespondToSelector:@selector(initWithImage:)] ? smallFace(face,side) : nil;
    if (!image) return nil;
    wrapped = ((id (*)(id,SEL,id))objc_msgSend)([cls alloc],@selector(initWithImage:),image);
    if (wrapped) [smallKept() setObject:wrapped forKey:name];
    return wrapped;
}

static char wasKey, putKey;
static BOOL likeNamed(UIView *v, int depth) {
    if ([v.accessibilityIdentifier hasSuffix:@"ufi-like-button"]) return YES;
    if (depth < 3) for (UIView *sub in v.subviews) if (likeNamed(sub,depth + 1)) return YES;
    return NO;
}
static UIImageView *signIn(UIView *v, int depth) {
    for (UIView *sub in v.subviews) {
        CGSize size = sub.bounds.size;
        if ([sub isKindOfClass:UIImageView.class] && ((UIImageView *)sub).image && size.width >= 14 && size.width <= 28 && fabs(size.width - size.height) < 2) return (UIImageView *)sub;
        if (depth < 5) { UIImageView *found = signIn(sub,depth + 1); if (found) return found; }
    }
    return nil;
}
// One strong colour all over: the filled thumb. Not liked, it is grey; another face has several.
static BOOL oneColour(UIImage *image, UIView *v) {
    static char toneKey;
    if (!image) return NO;
    NSArray *seen = objc_getAssociatedObject(v,&toneKey);
    if (seen && [seen[0] pointerValue] == (__bridge void *)image) return [seen[1] boolValue];
    CGImageRef cg = [image.imageAsset imageWithTraitCollection:v.traitCollection].CGImage ?: image.CGImage;
    enum { side = 20 };
    unsigned char px[side * side * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,side,side,8,side * 4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (c && cg) CGContextDrawImage(c,CGRectMake(0,0,side,side),cg);
    CGContextRelease(c); CGColorSpaceRelease(space);
    int count = 0, lo[3] = {255,255,255}, hi[3] = {0};
    for (int i = 0; i < side * side; i++) if (px[4 * i + 3] > 240) {
        count++;
        for (int k = 0; k < 3; k++) { lo[k] = MIN(lo[k],px[4 * i + k]); hi[k] = MAX(hi[k],px[4 * i + k]); }
    }
    BOOL one = count > 40 && hi[0] - lo[0] < 34 && hi[1] - lo[1] < 34 && hi[2] - lo[2] < 34 &&
        MAX(hi[0],MAX(hi[1],hi[2])) - MIN(lo[0],MIN(lo[1],lo[2])) > 90;
    objc_setAssociatedObject(v,&toneKey,@[[NSValue valueWithPointer:(__bridge void *)image],@(one)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return one;
}
// The empty thumb of a post nobody has liked: an outline without colour.
static BOOL greyAll(UIImage *image, UIView *v) {
    CGImageRef cg = image ? ([image.imageAsset imageWithTraitCollection:v.traitCollection].CGImage ?: image.CGImage) : NULL;
    if (!cg) return NO;
    enum { side = 20 };
    unsigned char px[side * side * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px,side,side,8,side * 4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (c) CGContextDrawImage(c,CGRectMake(0,0,side,side),cg);
    CGContextRelease(c); CGColorSpaceRelease(space);
    int count = 0;
    for (int i = 0; i < side * side; i++) if (px[4 * i + 3] > 60) {
        unsigned char *p = px + 4 * i;
        if (MAX(p[0],MAX(p[1],p[2])) - MIN(p[0],MIN(p[1],p[2])) > 40) return NO;
        count++;
    }
    return count > 20;
}
void FBPFacesLikeButton(UIView *control) {
    CGSize size = control.bounds.size;
    if (size.height < 24 || size.height > 60 || size.width < 28) return;
    BOOL named = likeNamed(control,0);
    int level = 0;
    for (UIView *up = control.superview; !named && up && level < 4 && up.bounds.size.width <= size.width + 24 && up.bounds.size.height <= size.height + 24; up = up.superview, level++)
        named = [up.accessibilityIdentifier hasSuffix:@"ufi-like-button"];
    if (!named) return;
    UIImageView *sign = signIn(control,0);
    if (!sign) return;
    UIImage *put = objc_getAssociatedObject(sign,&putKey), *was = objc_getAssociatedObject(sign,&wasKey);
    BOOL ours = put && sign.image == put;
    UIImage *theirs = ours ? was : sign.image;
    BOOL liked = theirs.renderingMode == UIImageRenderingModeAlwaysTemplate ? FBPAccentPainted(sign.tintColor,sign) : oneColour(theirs,sign);
    UIImage *face = liked ? smallFace(@"like",round(sign.bounds.size.width)) : nil;
    if (face && sign.image != face) {
        objc_setAssociatedObject(sign,&wasKey,theirs,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(sign,&putKey,face,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sign.image = face;
    } else if (!face && ours) {
        sign.image = was;
        objc_setAssociatedObject(sign,&putKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    static BOOL told;
    if (!told) {
        told = YES;
        FBPTraceLine(@"nút Thích: ảnh %.0fx%.0f %@ %@",sign.bounds.size.width,sign.bounds.size.height,theirs.renderingMode == UIImageRenderingModeAlwaysTemplate ? @"nhuộm" : @"thường",liked ? @"đã thích" : @"chưa thích");
    }
}

// Facebook changes the picture some time after the tap, or puts a new button in its place. Looked
// for at three set moments, the mod's own thumb came in late, after Facebook's was seen.
@interface FBPLikeWatch : NSObject
@property(nonatomic,weak) UIView *control, *row;
@property(nonatomic) CGPoint at;
@property(nonatomic) CFTimeInterval until;
@property(nonatomic,strong) CADisplayLink *link;
// A like on its way: ours stands there from the first moment, and Facebook's own does not show.
@property(nonatomic) BOOL forced;
@property(nonatomic) CFTimeInterval began;
@property(nonatomic) int frame;
@property(nonatomic,strong) UIImageView *front;
@property(nonatomic,strong) NSHashTable<UIView *> *dimmed;
@end
static FBPLikeWatch *likeWatch;
static UIView *likeAt(UIView *v, CGPoint at, int depth) {
    if (v.hidden || depth > 40) return nil;
    for (UIView *sub in v.subviews.reverseObjectEnumerator) {
        CGPoint in = [v convertPoint:at toView:sub];
        if (sub.hidden || !CGRectContainsPoint(CGRectInset(sub.bounds,-2,-2),in)) continue;
        UIView *found = likeAt(sub,in,depth + 1);
        if (found) return found;
        if ([sub isKindOfClass:UIControl.class] && sub.bounds.size.height <= 60 && sub.bounds.size.height >= 24) return sub;
    }
    return nil;
}
// Facebook's thumb, and whatever moves in its place for a second after the tap.
static void dimAround(UIView *v, UIView *root, CGPoint centre, UIView *front, NSHashTable *into, int depth, int *left) {
    if (--*left < 0 || depth > 40) return;
    for (UIView *sub in v.subviews) {
        if (sub == front || sub.hidden) continue;
        CGRect box = [sub convertRect:sub.bounds toView:root];
        if (!CGRectContainsPoint(CGRectInset(box,-6,-6),centre)) continue;
        CGSize size = box.size;
        if (size.width >= 10 && size.width <= 72 && size.height >= 10 && size.height <= 72 && fabs(CGRectGetMidX(box) - centre.x) < 9 && fabs(CGRectGetMidY(box) - centre.y) < 14 &&
            ![sub isKindOfClass:UIControl.class] && ![NSStringFromClass(sub.class) containsString:@"Text"]) {
            if (sub.alpha > .02) { [into addObject:sub]; sub.alpha = .011; }
            continue;
        }
        dimAround(sub,root,centre,front,into,depth + 1,left);
    }
}
@implementation FBPLikeWatch
- (void)finish {
    [self.link invalidate]; self.link = nil;
    [self.front removeFromSuperview]; self.front = nil;
    for (UIView *v in self.dimmed.allObjects) if (v.alpha < .02) v.alpha = 1;
    self.dimmed = nil;
    if (likeWatch == self) likeWatch = nil;
}
- (void)step {
    UIView *row = self.row, *control = self.control;
    CFTimeInterval now = CACurrentMediaTime();
    if (now > self.until || !row.window) { [self finish]; return; }
    if (!control.window) self.control = control = likeAt(row,self.at,0);
    if (!control) return;
    FBPFacesLikeButton(control);
    if (!self.forced) return;
    UIImageView *sign = signIn(control,0);
    if (!sign) return;
    // It is taken away once Facebook's button carries our picture itself.
    UIImage *put = objc_getAssociatedObject(sign,&putKey);
    if (now - self.began > 1.1 && put && sign.image == put) { [self finish]; return; }
    CGPoint centre = [sign convertPoint:CGPointMake(CGRectGetMidX(sign.bounds),CGRectGetMidY(sign.bounds)) toView:row];
    CGFloat side = round(sign.bounds.size.width);
    [UIView performWithoutAnimation:^{
        if (!self.front) {
            self.front = [[UIImageView alloc] initWithImage:smallFace(@"like",side)];
            self.front.bounds = CGRectMake(0,0,side,side);
            self.front.layer.zPosition = 60;
            CASpringAnimation *pop = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
            pop.fromValue = @.6; pop.toValue = @1; pop.damping = 9; pop.stiffness = 260; pop.duration = pop.settlingDuration;
            [self.front.layer addAnimation:pop forKey:@"pop"];
        }
        if (self.front.superview != row) [row addSubview:self.front];
        self.front.center = centre;
        if (self.frame++ % 2 == 0) { int left = 260; dimAround(control,row,centre,self.front,self.dimmed,0,&left); left = 260; dimAround(row,row,centre,self.front,self.dimmed,0,&left); }
    }];
}
@end
static UIView *rowOf(UIView *control, BOOL *named) {
    UIView *row = control;
    *named = likeNamed(control,0);
    for (int level = 0; row.superview && level < 40 && row.bounds.size.width < .9 * control.window.bounds.size.width; level++) {
        if (!*named && level < 5) *named = [row.accessibilityIdentifier hasSuffix:@"ufi-like-button"];
        row = row.superview;
    }
    return row;
}
static void watchLike(UIView *control, UIView *row, BOOL forced) {
    CGSize size = control.bounds.size;
    [likeWatch finish];
    likeWatch = [FBPLikeWatch new];
    likeWatch.control = control; likeWatch.row = row; likeWatch.forced = forced;
    likeWatch.dimmed = NSHashTable.weakObjectsHashTable;
    likeWatch.at = [control convertPoint:CGPointMake(size.width / 2,size.height / 2) toView:row];
    likeWatch.began = CACurrentMediaTime();
    likeWatch.until = likeWatch.began + (forced ? 2.6 : 1.6);
    if (forced) [likeWatch step];
    likeWatch.link = [CADisplayLink displayLinkWithTarget:likeWatch selector:@selector(step)];
    [likeWatch.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
// The tap goes through to Facebook now, after the question if there was one.
void FBPFacesLikeGoing(id sender) {
    if (![sender isKindOfClass:UIView.class] || !NSThread.isMainThread || !chosen()) return;
    UIView *control = sender;
    CGSize size = control.bounds.size;
    if (!control.window || size.height < 24 || size.height > 60 || size.width < 28) return;
    BOOL named = NO;
    UIView *row = rowOf(control,&named);
    UIImageView *sign = named ? signIn(control,0) : nil;
    if (!sign) return;
    UIImage *put = objc_getAssociatedObject(sign,&putKey), *was = objc_getAssociatedObject(sign,&wasKey);
    UIImage *theirs = put && sign.image == put ? was : sign.image;
    // Liked with another face, or liked already: the tap takes it away, and Facebook's own picture is right.
    BOOL plain = theirs.renderingMode == UIImageRenderingModeAlwaysTemplate ? !FBPAccentPainted(sign.tintColor,sign) : greyAll(theirs,sign);
    watchLike(control,row,plain);
}
void FBPFacesLikeTapped(UIView *control) {
    CGSize size = control.bounds.size;
    if (likeWatch.forced || !control.window || size.height < 24 || size.height > 60 || size.width < 28 || !chosen()) return;
    BOOL named = NO;
    UIView *row = rowOf(control,&named);
    if (named) watchLike(control,row,NO);
}

#pragma mark - Choosing

static NSArray<NSString *> *order(void) { return @[@"like",@"love",@"care",@"haha",@"wow",@"sad",@"angry"]; }
static void drawFace(NSString *set, NSString *face, CGRect box) {
    if ([set isEqual:@"own"]) {
        FBPOwnFace *own = ownFace(face);
        if (own) { [[UIImage imageWithCGImage:(__bridge CGImageRef)own.frames.firstObject] drawInRect:box]; return; }
        set = filler();
    }
    for (NSString *part in @[@"base",@"part"])
        [[art([NSString stringWithFormat:@"%@_%@_%@",set,face,part]) imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] drawInRect:box];
}
// The seven faces of a set, as they stand in the tray.
static UIImage *strip(NSString *set, CGFloat width) {
    CGFloat step = floor(width / 7), side = step * .96;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(step * 7,step)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        for (int i = 0; i < 7; i++) drawFace(set,order()[i],CGRectMake(i * step + (step - side) / 2,(step - side) / 2,side,side));
    }];
}
static UIImage *blankStrip(CGFloat width) {
    CGFloat step = floor(width / 7);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(step * 7,step)] imageWithActions:^(UIGraphicsImageRendererContext *context) {}];
}
@interface FBPFacesCell : UITableViewCell
@property(nonatomic,strong) UIImageView *strip;
@property(nonatomic,strong) UILabel *name;
@end
@implementation FBPFacesCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.backgroundColor = FBPCardColor();
    _name = [UILabel new]; _name.font = FBPFont(18,UIFontWeightSemibold); _name.textColor = UIColor.labelColor;
    _strip = [UIImageView new]; _strip.contentMode = UIViewContentModeLeft;
    [self.contentView addSubview:_name]; [self.contentView addSubview:_strip];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.contentView.bounds.size;
    CGFloat width = size.width - 32;
    if (!_strip.image) { _name.frame = CGRectMake(16,0,width,size.height); return; }
    if (_strip.image.size.width < 100) {        // one face, with its name beside it
        _strip.frame = CGRectMake(16,(size.height - 56) / 2,56,56);
        _name.frame = CGRectMake(88,0,size.width - 104,size.height);
        return;
    }
    _name.frame = CGRectMake(16,12,width,24);
    _strip.frame = CGRectMake(16,42,width,MAX(0,size.height - 52));
}
@end

static void look(UITableViewController *page, NSString *title) {
    page.title = title;
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    page.view.tintColor = FBPTintColor();
    page.tableView.backgroundColor = FBPPanelColor();
    [page.tableView registerClass:FBPFacesCell.class forCellReuseIdentifier:@"set"];
}

// One picture for each of the seven.
@interface FBPOwnFacesController : UITableViewController <PHPickerViewControllerDelegate,UIDocumentPickerDelegate>
@end
@implementation FBPOwnFacesController {
    NSString *_face;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; look(self,FBPL(@"faces.own")); self.tableView.rowHeight = 72; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 7; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return FBPL(@"faces.own.note"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    FBPFacesCell *cell = [table dequeueReusableCellWithIdentifier:@"set" forIndexPath:path];
    NSString *face = order()[path.row];
    cell.name.text = FBPL([@"faces.is." stringByAppendingString:face]);
    cell.strip.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(56,56)] imageWithActions:^(UIGraphicsImageRendererContext *context) { drawFace(@"own",face,CGRectMake(0,0,56,56)); }];
    cell.accessoryType = ownFace(face) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    _face = order()[path.row];
    NSString *face = _face;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:FBPL([@"faces.is." stringByAppendingString:face]) message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"faces.photo") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        PHPickerConfiguration *options = [PHPickerConfiguration new];
        options.selectionLimit = 1; options.filter = PHPickerFilter.imagesFilter;
        options.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:options];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"faces.file") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    }]];
    if (ownFace(face)) [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"faces.remove") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) {
        [NSFileManager.defaultManager removeItemAtURL:ownFile(face) error:nil];
        [ownKept removeObjectForKey:face];
        [self.tableView reloadData];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    UIView *from = [table cellForRowAtIndexPath:path];
    sheet.popoverPresentationController.sourceView = from;
    sheet.popoverPresentationController.sourceRect = from.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)take:(NSData *)data for:(NSString *)face {      // on any thread
    BOOL done = keepOwn(data,face);
    dispatch_async(dispatch_get_main_queue(),^{
        if (done) { [FBPPrefs.shared setString:@"own" forKey:FBPFacesSet]; [FBPPrefs.shared commit]; [self.tableView reloadData]; return; }
        UIAlertController *sorry = [UIAlertController alertControllerWithTitle:FBPL(@"faces.bad") message:FBPL(@"faces.bad.note") preferredStyle:UIAlertControllerStyleAlert];
        [sorry addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:sorry animated:YES completion:nil];
    });
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSString *face = _face;
    NSItemProvider *item = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!item) return;
        // A moving picture is asked for as such, or a still one comes in its place.
        NSString *type = UTTypeImage.identifier;
        for (UTType *t in @[UTTypeGIF,UTTypeWebP,UTTypePNG]) if ([item.registeredTypeIdentifiers containsObject:t.identifier]) { type = t.identifier; break; }
        [item loadDataRepresentationForTypeIdentifier:type completionHandler:^(NSData *data, NSError *error) { [self take:data for:face]; }];
    }];
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    NSString *face = _face;
    if (!url) return;
    BOOL open = [url startAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (open) [url stopAccessingSecurityScopedResource];
        [self take:data for:face];
    });
}
@end

@implementation FBPFacesController {
    NSMutableDictionary<NSString *,UIImage *> *_strips;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _strips = [NSMutableDictionary dictionary];
    look(self,FBPL(@"row.faces.title"));
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    FBPStyleSettingsTable(self.tableView);
    [_strips removeObjectForKey:@"own"];
    [self.tableView reloadData];
}
// First Facebook's and the person's own, then the sets.
- (NSString *)setAt:(NSIndexPath *)path { return path.section ? [NSString stringWithFormat:@"%ld",(long)path.row + 1] : path.row == 2 ? @"gem" : path.row ? @"own" : @"off"; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? kSets : 3; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section ? FBPL(@"faces.note") : nil; }
- (CGFloat)rowWidth { return self.tableView.bounds.size.width - 40 - 32 - 44; }   // card margins, its own, the tick
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    if ([[self setAt:path] isEqual:@"gem"]) return 76;
    return [[self setAt:path] isEqual:@"off"] ? 52 : 54 + MAX(20,floor(self.rowWidth / 7));
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    FBPFacesCell *cell = [table dequeueReusableCellWithIdentifier:@"set" forIndexPath:path];
    NSString *set = [self setAt:path];
    cell.accessoryView = nil;
    if ([set isEqual:@"gem"]) {
        cell.name.text = FBPL(@"faces.gem"); cell.name.numberOfLines = 2;
        cell.strip.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(56,56)] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) { drawFace(@"gem",@"love",CGRectMake(0,0,56,56)); }];
        UISwitch *on = [UISwitch new];
        on.onTintColor = FBPTintColor(); on.on = FBPEnabled(FBPFacesGem); on.accessibilityLabel = cell.name.text;
        [on addTarget:self action:@selector(gem:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryType = UITableViewCellAccessoryNone; cell.accessoryView = on;
        return cell;
    }
    BOOL off = [set isEqual:@"off"], own = [set isEqual:@"own"], now = [chosen() ?: @"off" isEqual:set];
    CGFloat width = self.rowWidth;
    if (own && !_strips[set] && width > 110) _strips[set] = strip(set,width);
    else if (!off && !_strips[set] && width > 110) {
        // Twenty-eight pictures a row: unpacked off the main thread, or the page is slow to open.
        _strips[set] = blankStrip(width);
        static dispatch_queue_t queue; static dispatch_once_t once;
        dispatch_once(&once,^{ queue = dispatch_queue_create("com.iosvn.pv.faces",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0)); });
        NSInteger row = path.row;
        __weak FBPFacesController *page = self;
        dispatch_async(queue,^{
            UIImage *drawn = strip(set,width);
            dispatch_async(dispatch_get_main_queue(),^{
                FBPFacesController *here = page;
                if (!here) return;
                here->_strips[set] = drawn;
                FBPFacesCell *shown = (FBPFacesCell *)[here.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:1]];
                if ([shown isKindOfClass:FBPFacesCell.class]) shown.strip.image = drawn;
            });
        });
    }
    NSString *name = FBPL([@"faces." stringByAppendingString:set]);
    cell.name.text = path.section ? [NSString stringWithFormat:@"%@ · %@",set,name] : name;
    cell.strip.image = off ? nil : _strips[set];
    cell.accessoryType = now ? UITableViewCellAccessoryCheckmark : own ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return cell;
}
- (void)gem:(UISwitch *)on { [FBPPrefs.shared setBool:on.on forKey:FBPFacesGem]; [FBPPrefs.shared commit]; }
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *set = [self setAt:path];
    if ([set isEqual:@"gem"]) {
        UISwitch *on = (UISwitch *)[table cellForRowAtIndexPath:path].accessoryView;
        if ([on isKindOfClass:UISwitch.class]) { [on setOn:!on.on animated:YES]; [self gem:on]; }
        return;
    }
    BOOL own = [set isEqual:@"own"], any = NO;
    if (own) for (NSString *face in order()) if (ownFace(face)) any = YES;
    if (!own || any) {
        [FBPPrefs.shared setString:set forKey:FBPFacesSet];
        if (path.section) [FBPPrefs.shared setString:set forKey:FBPFacesFill];
        [FBPPrefs.shared commit];
        [_strips removeObjectForKey:@"own"];
        [table reloadData];
        ready();
    }
    if (own) [self.navigationController pushViewController:[FBPOwnFacesController new] animated:YES];
}
@end
