#import "FBPFaces.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPScreens.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

typedef struct { __unsafe_unretained NSString *name, *ident; NSInteger key; } Face;
static const Face faces[] = {
    {@"like",@"1635855486666999",1},{@"love",@"1678524932434102",2},{@"wow",@"478547315650144",3},{@"haha",@"115940658764963",4},
    {@"sad",@"908563459236466",7},{@"angry",@"444813342392137",8},{@"care",@"613557422527858",16},
};
enum { kFaces = sizeof faces / sizeof *faces };

static NSString *chosen(void) {
    NSString *set = [FBPPrefs.shared stringForKey:FBPFacesSet];
    return set.length == 1 && [@"1234" containsString:set] ? set : nil;
}
static UIImage *art(NSString *name) {
    static NSMutableDictionary<NSString *,UIImage *> *kept;
    if (!kept) kept = [NSMutableDictionary dictionary];
    UIImage *image = kept[name];
    if (!image && (image = [UIImage fbp_imageNamed:[@"face_" stringByAppendingString:name]])) kept[name] = image;
    return image;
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
    name = [name substringFromIndex:2];      // without the number of the set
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
        UIImage *base = art([name stringByAppendingString:@"_base"]), *part = art([name stringByAppendingString:@"_part"]);
        if (!base || !part) return NO;
        mine = [FBPFaceLayer layer];
        mine.name = name; mine.zPosition = 1000;
        mine.base = [CALayer layer]; mine.part = [CALayer layer];
        mine.base.contents = (id)base.CGImage; mine.part.contents = (id)part.CGImage;
        for (CALayer *l in @[mine.base,mine.part]) { l.contentsGravity = kCAGravityResizeAspect; l.minificationFilter = kCAFilterTrilinear; [mine addSublayer:l]; }
        objc_setAssociatedObject(host,&mineKey,mine,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        enliven(mine,name,side);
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

#pragma mark - Choosing

// A row of the seven faces of a set, as they stand in the tray.
static UIImage *strip(NSString *set, CGFloat width) {
    static NSString *const order[] = {@"like",@"love",@"care",@"haha",@"wow",@"sad",@"angry"};
    CGFloat step = floor(width / 7), side = step * .94;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(step * 7,step)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        for (int i = 0; i < 7; i++)
            for (NSString *part in @[@"base",@"part"])
                [[art([NSString stringWithFormat:@"%@_%@_%@",set,order[i],part]) imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]
                    drawInRect:CGRectMake(i * step + (step - side) / 2,(step - side) / 2,side,side)];
    }];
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
    CGFloat width = self.contentView.bounds.size.width - 32;
    _name.frame = CGRectMake(16,12,width,24);
    _strip.frame = CGRectMake(16,44,width,MAX(0,self.contentView.bounds.size.height - 54));
}
@end

@implementation FBPFacesController {
    NSMutableDictionary<NSString *,UIImage *> *_strips;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
+ (NSArray<NSArray<NSString *> *> *)sets {
    return @[@[@"1",@"faces.candy"],@[@"2",@"faces.mochi"],@[@"3",@"faces.glass"],@[@"4",@"faces.cat"],@[@"off",@"faces.off"]];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _strips = [NSMutableDictionary dictionary];
    self.title = FBPL(@"row.faces.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    [self.tableView registerClass:FBPFacesCell.class forCellReuseIdentifier:@"set"];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.class.sets.count; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return FBPL(@"faces.note"); }
- (CGFloat)rowWidth { return self.tableView.bounds.size.width - 40 - 32 - 40; }   // card margins, its own, the tick
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    return [self.class.sets[path.row][0] isEqual:@"off"] ? 50 : 58 + MAX(20,floor(self.rowWidth / 7));
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    FBPFacesCell *cell = [table dequeueReusableCellWithIdentifier:@"set" forIndexPath:path];
    NSArray<NSString *> *set = self.class.sets[path.row];
    BOOL off = [set[0] isEqual:@"off"];
    if (!off && !_strips[set[0]] && self.rowWidth > 100) _strips[set[0]] = strip(set[0],self.rowWidth);
    cell.name.text = FBPL(set[1]);
    cell.strip.image = off ? nil : _strips[set[0]];
    cell.accessoryType = [chosen() ?: @"off" isEqual:set[0]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    [FBPPrefs.shared setString:self.class.sets[path.row][0] forKey:FBPFacesSet];
    [FBPPrefs.shared commit];
    [table reloadData];
}
@end
