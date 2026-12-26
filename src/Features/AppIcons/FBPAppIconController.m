#import "FBPWallpaper.h"
// Lists and applies Facebook's built-in alternate app icons.

#import "FBPAppIconController.h"
#import "FBPResources.h"
#import "FBPAlert.h"
#import "FBPToast.h"
#import "FBPUpdateChecker.h"
#import "FBPPrefs.h"
#import "FBPTrace.h"

#import <objc/runtime.h>

#pragma mark - System icon-change alert suppression

// -setAlternateIconName: makes UIKit present its own unstyled "You have changed
// the icon for …" alert. The tweak replaces it with a toast, so the stock alert
// is dropped — but only the single alert that immediately follows the tweak's own
// icon change, guarded by this flag so no other alert in the app is ever affected.
static BOOL gFBPSuppressIconAlert = NO;
static void FBPSetAppIcon(NSString *name, int tries, void (^done)(NSError *));

@implementation UIViewController (FBPIconAlert)

+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method original = class_getInstanceMethod(
            self, @selector(presentViewController:animated:completion:));
        Method replacement = class_getInstanceMethod(
            self, @selector(fbp_presentViewController:animated:completion:));
        if (original && replacement) {
            method_exchangeImplementations(original, replacement);
        }
    });
}

- (void)fbp_presentViewController:(UIViewController *)viewControllerToPresent
                        animated:(BOOL)flag
                      completion:(void (^)(void))completion {
    if (gFBPSuppressIconAlert &&
        [viewControllerToPresent isKindOfClass:UIAlertController.class]) {
        gFBPSuppressIconAlert = NO;
        if (completion) completion();
        return;   // swallow the stock icon-change alert
    }
    // Not a swizzle recursion: names are exchanged, so this calls the original.
    [self fbp_presentViewController:viewControllerToPresent
                          animated:flag
                        completion:completion];
}

@end

#pragma mark - Whether iOS will take a change at all

// With another bundle in the signature than the app's own, iOS 18.7 on an iPhone XS Max turned every
// change down with -54, and took it once both were the same. Another phone with the same kind of
// certificate is said to take it all the same. So the signature alone settles nothing: only a
// refusal that was really met is spoken of, and it is forgotten as soon as a change goes through.
static NSString *const kRefused = @"appicon.refused";   // the bundle and the iOS it was met with
static NSString *FBPHere(void) { return [NSString stringWithFormat:@"%@ %@",NSBundle.mainBundle.bundleIdentifier,UIDevice.currentDevice.systemVersion]; }
static BOOL FBPIconRefused(void) { return [[FBPPrefs.shared stringForKey:kRefused] isEqualToString:FBPHere()]; }
typedef struct CF_BRIDGED_TYPE(id) __SecTask *FBPSecTask;
extern FBPSecTask SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(FBPSecTask task, CFStringRef entitlement, CFErrorRef *error);
NSString *FBPSignedFor(void) {                          // the bundle in the signature, or nil when it is this one or unknown
    static NSString *other; static dispatch_once_t once;
    dispatch_once(&once,^{
        FBPSecTask task = SecTaskCreateFromSelf(NULL);
        if (!task) return;
        id value = CFBridgingRelease(SecTaskCopyValueForEntitlement(task,CFSTR("application-identifier"),NULL));
        CFRelease(task);
        NSString *whole = [value isKindOfClass:NSString.class] ? value : nil, *mine = NSBundle.mainBundle.bundleIdentifier;
        NSRange dot = [whole rangeOfString:@"."];
        if (!mine.length || dot.location == NSNotFound) return;
        NSString *named = [whole substringFromIndex:dot.location + 1];
        if (named.length && ![named isEqualToString:mine]) other = named;
        FBPTraceLine(@"icon app: chữ ký dành cho %@, app là %@",named,mine);
    });
    return other;
}

#pragma mark - The icon that was chosen stays

// Facebook sells other icons with a subscription, and has a job of its own that puts the first
// one back for everybody else: what was picked here was gone after a while. The choice is kept,
// Facebook's reset is let go by, and an icon that was lost all the same is put back once.
static NSString *const kChosen = @"appicon.chosen";     // a name, or "-" for the app's own; nothing: never chosen
static BOOL gOurs;                                      // the call that is under way is the tweak's

@interface UIApplication (FBPIconKeep)
- (void)fbp_setAlternateIconName:(NSString *)name completionHandler:(void (^)(NSError *))done;
@end
@implementation UIApplication (FBPIconKeep)
+ (void)load {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method theirs = class_getInstanceMethod(self,@selector(setAlternateIconName:completionHandler:));
        Method mine = class_getInstanceMethod(self,@selector(fbp_setAlternateIconName:completionHandler:));
        if (theirs && mine) method_exchangeImplementations(theirs,mine);
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(fbp_iconCheck) name:UIApplicationDidBecomeActiveNotification object:nil];
    });
}
- (void)fbp_setAlternateIconName:(NSString *)name completionHandler:(void (^)(NSError *))done {
    if (!gOurs) {
        NSString *chosen = [FBPPrefs.shared stringForKey:kChosen];
        if (!name && chosen.length && ![chosen isEqualToString:@"-"]) {
            FBPTraceLine(@"icon app: chặn Facebook tự trả về icon mặc định");
            if (done) dispatch_async(dispatch_get_main_queue(),^{ done(nil); });
            return;
        }
        if (name) [FBPPrefs.shared setString:name forKey:kChosen];     // picked on Facebook's own page
    }
    [self fbp_setAlternateIconName:name completionHandler:done];       // names are exchanged: the original
}
+ (void)fbp_iconCheck {
    static BOOL looked;
    if (looked) return;
    looked = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(4 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIApplication *app = UIApplication.sharedApplication;
        if (!app.supportsAlternateIcons) return;
        NSString *now = app.alternateIconName, *chosen = [FBPPrefs.shared stringForKey:kChosen];
        if (!chosen.length) { if (now.length) [FBPPrefs.shared setString:now forKey:kChosen]; return; }
        NSString *want = [chosen isEqualToString:@"-"] ? nil : chosen;
        if (!want || [want isEqualToString:now] || FBPIconRefused()) return;
        // Gone after the app was put on anew without it: then there is nothing to go back to.
        if (![NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"][@"CFBundleAlternateIcons"] objectForKey:want]) { [FBPPrefs.shared setString:nil forKey:kChosen]; return; }
        if (app.applicationState != UIApplicationStateActive) { looked = NO; return; }
        FBPTraceLine(@"icon app: icon đã chọn bị mất, đặt lại");
        FBPSetAppIcon(want,3,nil);
    });
}
@end

// SpringBoard turns a change down when it is still busy with the one before ("Resource
// temporarily unavailable"): asked again a moment later it takes it. One change at a time.
static BOOL gBusy;
static NSString *gNext; static void (^gNextDone)(NSError *); static BOOL gWaiting;
static void FBPSetAppIcon(NSString *name, int tries, void (^done)(NSError *)) {
    if (gBusy) {                                        // the last one asked for wins
        gNext = [name copy]; gNextDone = [done copy]; gWaiting = YES;
        return;
    }
    gBusy = YES;
    gFBPSuppressIconAlert = YES;
    static NSUInteger turn; NSUInteger mine = ++turn;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ if (mine == turn) gFBPSuppressIconAlert = NO; });
    __block BOOL answered = NO;
    void (^after)(NSError *) = ^(NSError *error) {
        if (answered) return;
        answered = YES;
        gBusy = NO;
        if (gWaiting) {
            NSString *next = gNext; void (^nextDone)(NSError *) = gNextDone;
            gNext = nil; gNextDone = nil; gWaiting = NO;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ FBPSetAppIcon(next,3,nextDone); });
            return;
        }
        if (error && tries > 1 && !(error.code == -54 && FBPIconRefused())) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.7 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ FBPSetAppIcon(name,tries - 1,done); });
            return;
        }
        if (error.code == -54 || (!error && FBPIconRefused())) [FBPPrefs.shared setString:error ? FBPHere() : nil forKey:kRefused];
        if (error) gFBPSuppressIconAlert = NO;
        else [FBPPrefs.shared setString:name ?: @"-" forKey:kChosen];
        FBPTraceLine(@"icon app: %@ %@",name ?: @"mặc định",error ? [NSString stringWithFormat:@"lỗi %@ %ld",error.domain,(long)error.code] : @"đã đổi");
        if (done) done(error);
    };
    gOurs = YES;
    [UIApplication.sharedApplication setAlternateIconName:name completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{ after(error); });
    }];
    gOurs = NO;
    // No answer at all has been seen: the page must not stay stuck on it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(5 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        NSString *now = UIApplication.sharedApplication.alternateIconName;
        after(now == name || [now isEqualToString:name] ? nil : [NSError errorWithDomain:@"FBPIcon" code:1 userInfo:nil]);
    });
}

// name  : the value passed to -setAlternateIconName: (nil = the default icon)
// title : what the row shows
// image : the icon file in Facebook's own bundle used for the preview
static NSString *const kName  = @"name";
static NSString *const kTitle = @"title";
static NSString *const kImage = @"image";

static NSString *const kCell = @"fbp.appicon.gridrow";

#pragma mark - Tiles

static const CGFloat kTileSpacing = 12.0;
static const CGFloat kTileInset   = 4.0;
static const CGFloat kTileArt     = 84.0;

static UIColor *FBPTileFill(void)   { return [UIColor colorWithWhite:1.0 alpha:0.06]; }
static UIColor *FBPTileBorder(void) { return [UIColor colorWithWhite:1.0 alpha:0.09]; }

/// One icon's own card: the artwork, its name under it, and a tick in the
/// corner when it is the one in use. A control rather than a view, so the whole
/// square is the tap target and the highlight comes for free.
@interface FBPAppIconTile : UIButton
@property (nonatomic, strong) UIImageView *art;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UIImageView *tick;
@end

@implementation FBPAppIconTile

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        FBPStyleSettingsTile(self,16,FBPTileFill());
        self.layer.borderColor = FBPTileBorder().CGColor;

        _art = [[UIImageView alloc] init];
        _art.contentMode = UIViewContentModeScaleAspectFill;
        _art.clipsToBounds = YES;
        // The home screen's own corner on a 84pt icon.
        _art.layer.cornerRadius = 19.0;
        _art.layer.cornerCurve = kCACornerCurveContinuous;
        _art.userInteractionEnabled = NO;
        _art.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_art];

        _name = [[UILabel alloc] init];
        _name.font = FBPFont(13, UIFontWeightMedium);
        _name.textColor = UIColor.labelColor;
        _name.textAlignment = NSTextAlignmentCenter;
        _name.numberOfLines = 1;
        _name.adjustsFontSizeToFitWidth = YES;
        _name.minimumScaleFactor = 0.75;
        _name.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_name];

        _tick = [[UIImageView alloc] initWithImage:
            [UIImage fbp_symbolNamed:@"checkmark.circle.fill" size:21]];
        _tick.tintColor = FBPTintColor();
        _tick.hidden = YES;
        _tick.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_tick];

        [NSLayoutConstraint activateConstraints:@[
            [_art.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_art.widthAnchor constraintEqualToConstant:kTileArt],
            [_art.heightAnchor constraintEqualToConstant:kTileArt],
            [_art.topAnchor constraintEqualToAnchor:self.topAnchor constant:14],

            [_name.topAnchor constraintEqualToAnchor:_art.bottomAnchor constant:10],
            [_name.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8],
            [_name.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8],
            // The card ends under the name. It used to be squared off instead,
            // which left a band of nothing below every icon.
            [self.bottomAnchor constraintEqualToAnchor:_name.bottomAnchor constant:14],

            [_tick.topAnchor constraintEqualToAnchor:self.topAnchor constant:8],
            [_tick.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8],
        ]];
    }
    return self;
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    self.tick.hidden = !selected;
    // The tick says it. A coloured frame lay beside the pane's own edge and looked like a mistake.
    self.layer.borderWidth = self.configuration ? 0 : 1.0;
    self.layer.borderColor = FBPTileBorder().CGColor;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.6 : 1.0;
}

@end

/// Two tiles abreast. The grid is a table of these rather than a collection
/// view: the page is already a table, and the card behind it, the dark override
/// and the navigation chrome all come with that.
@interface FBPAppIconRowCell : UITableViewCell
@property (nonatomic, copy) NSArray<FBPAppIconTile *> *tiles;
@end

@implementation FBPAppIconRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:UITableViewCellStyleDefault
                     reuseIdentifier:reuseIdentifier])) {
        // No card behind the grid. A card around a row of cards was a frame
        // around a frame, and the one that carries meaning is the tile.
        self.backgroundColor = UIColor.clearColor;
        self.backgroundView = [[UIView alloc] init];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _tiles = @[[[FBPAppIconTile alloc] init], [[FBPAppIconTile alloc] init]];

        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:_tiles];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.distribution = UIStackViewDistributionFillEqually;
        row.spacing = kTileSpacing;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:row];

        [NSLayoutConstraint activateConstraints:@[
            [row.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor
                                              constant:kTileInset],
            [row.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor
                                               constant:-kTileInset],
            [row.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [row.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor
                                             constant:-kTileSpacing],
        ]];
    }
    return self;
}

@end

@interface FBPAppIconController ()
@property (nonatomic, copy) NSArray<NSDictionary *> *icons;
// The applied icon name (nil = default), tracked locally so the checkmark
// updates the instant a row is tapped instead of waiting on -alternateIconName,
// which does not reliably reflect the change inside the completion handler.
@property (nonatomic, copy, nullable) NSString *selectedName;
@end

// The IPA carries the mod's own icon as the app's first one, so "no name" is no longer Facebook's
// blue. That one is an alternate there, made of the files Facebook itself ships. Where the mod
// was injected into an untouched app the entry is missing and nil still means Facebook's.
static NSString *const kOriginal = @"FBPVOriginal";
static NSString *const kOurs = @"fbpv_Facebook-PV";
static BOOL FBPHasOriginalEntry(void) {
    NSDictionary *icons = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"];
    return icons[@"CFBundleAlternateIcons"][kOriginal] != nil;
}

@implementation FBPAppIconController

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        // The default icon carries no name; every other entry matches a key in
        // Facebook's CFBundleAlternateIcons and a PNG shipped in the app bundle.
        NSMutableArray<NSDictionary *> *icons = [@[
            FBPHasOriginalEntry()
                ? @{ kName : kOriginal, kTitle : FBPL(@"appicon.default"), kImage : @"Icon-Production60x60" }
                : @{ kTitle : FBPL(@"appicon.default"), kImage : @"Icon-Production60x60" },
            @{ kName : @"AltAppIconChill",     kTitle : @"Chill",     kImage : @"AltAppIconChill@2x" },
            @{ kName : @"AltAppIconDreamy",    kTitle : @"Dreamy",    kImage : @"AltAppIconDreamy@2x" },
            @{ kName : @"AltAppIconFab",       kTitle : @"Fab",       kImage : @"AltAppIconFab@2x" },
            @{ kName : @"AltAppIconFierce",    kTitle : @"Fierce",    kImage : @"AltAppIconFierce@2x" },
            @{ kName : @"AltAppIconLovey",     kTitle : @"Lovey",     kImage : @"AltAppIconLovey@2x" },
            @{ kName : @"AltAppIconVaporwave", kTitle : @"Vaporwave", kImage : @"AltAppIconVaporwave@2x" },
        ] mutableCopy];

        // Custom logos injected by build.py (its cyan step) show up as extra
        // "fbpv_" entries in the app's own CFBundleAlternateIcons; discover them
        // at runtime so they only appear when actually present in the bundle.
        [icons addObjectsFromArray:[self customIconEntries]];

        _icons = icons;
    }
    return self;
}

/// The fbpv_* alternate icons declared in the app's Info.plist, as row models.
/// Empty on any build where no custom logo was injected.
- (NSArray<NSDictionary *> *)customIconEntries {
    NSDictionary *bundleIcons = NSBundle.mainBundle.infoDictionary[@"CFBundleIcons"];
    NSDictionary *alternates = bundleIcons[@"CFBundleAlternateIcons"];
    if (![alternates isKindOfClass:NSDictionary.class]) return @[];

    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    for (NSString *name in alternates) {
        if (![name hasPrefix:@"fbpv_"]) continue;
        if ([name isEqualToString:kOurs] && FBPHasOriginalEntry()) {
            entries[entries.count] = @{ kImage : name, kTitle : [self displayNameForIcon:name] };
            continue;
        }
        entries[entries.count] = @{ kName : name, kImage : name,
                                    kTitle : [self displayNameForIcon:name] };
    }
    // Stable, alphabetical order by display name.
    [entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[kTitle] localizedCaseInsensitiveCompare:b[kTitle]];
    }];
    return entries;
}

/// "fbpv_neon_glow" -> "Neon Glow".
- (NSString *)displayNameForIcon:(NSString *)name {
    if ([name isEqualToString:@"fbpv_Facebook-PV"]) return @"Facebook VN";
    NSString *own = @{ @"fbpv_Liquid_Glass":@"Liquid Glass", @"fbpv_Neon":@"Neon", @"fbpv_Noel":@"Noel", @"fbpv_Sakura":@"Sakura", @"fbpv_Cyber":@"Cyber",
        @"fbpv_Graffiti":@"Graffiti", @"fbpv_Hologram":@"Hologram", @"fbpv_Retro_Wave":@"Retro wave" }[name];
    if (own) return own;
    NSString *key = [@"icon." stringByAppendingString:name], *said = FBPL(key);
    if (![said isEqualToString:key]) return said;
    NSString *base = [name substringFromIndex:@"fbpv_".length];
    base = [base stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    base = [base stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    return base.localizedCapitalizedString;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    FBPStyleSettingsTable(self.tableView);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.appicon.title");
    NSString *applied = [UIApplication.sharedApplication alternateIconName];
    // The same picture under two names: as the app's own icon and as an alternate.
    self.selectedName = [applied isEqualToString:kOurs] && FBPHasOriginalEntry() ? nil : applied;

    // Match the main settings screen: a fixed dark panel that never shifts with
    // the host app's OLED / dark / light state.
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;

    [self.tableView registerClass:FBPAppIconRowCell.class forCellReuseIdentifier:kCell];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 210.0;
    // The same mark every other page of the tweak carries. It used to be a
    // Done item, which on a pushed page sat where the mark does everywhere
    // else and dismissed the whole settings sheet rather than going back.
    self.navigationItem.rightBarButtonItem =
        FBPRepositoryBarButtonItem(self, @selector(openRepository));
    [self applyNavigationChrome];
}

/// A black, opaque navigation bar with a white rounded title, so the pushed page
/// reads as part of the same tweak UI in every theme.
- (void)applyNavigationChrome {
    UINavigationBar *bar = self.navigationController.navigationBar;
    if (!bar) return;
    self.navigationController.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    bar.tintColor = FBPTintColor();
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = FBPPanelColor();
        appearance.shadowColor = UIColor.clearColor;
        appearance.titleTextAttributes = @{
            NSForegroundColorAttributeName : FBPIconColor(),
            NSFontAttributeName : FBPFont(17, UIFontWeightSemibold),
        };
        bar.standardAppearance = appearance;
        bar.scrollEdgeAppearance = appearance;
        bar.compactAppearance = appearance;
        FBPStyleSettingsBar(bar);
    }
}

- (void)openRepository {
    NSURL *url = [NSURL URLWithString:[FBPUpdateChecker githubRepoURL]];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

/// The value -setAlternateIconName: expects for the currently applied icon, or
/// nil for the default. Read from the controller's own optimistic state.
- (nullable NSString *)currentIconName {
    return self.selectedName;
}

#pragma mark - Table

// One section, so the inset-grouped style draws one card, and the tiles are
// the cards inside it.
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)((self.icons.count + 1) / 2);
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 4.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return [[UIView alloc] init];
}

/// Only the dylib was injected: the tweak's own icons are not in the app, and iOS lets nobody
/// add one while it runs. Say so, or the page looks as if something had failed to load.
- (BOOL)ownIconsMissing {
    for (NSDictionary *entry in self.icons) if ([entry[kImage] hasPrefix:@"fbpv_"]) return NO;
    return YES;
}
- (NSString *)note { return FBPIconRefused() && FBPSignedFor() ? FBPL(@"appicon.error.signed") : [self ownIconsMissing] ? FBPL(@"appicon.missing") : nil; }
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return [self note] ? UITableViewAutomaticDimension : 8.0;
}
- (CGFloat)tableView:(UITableView *)tableView estimatedHeightForFooterInSection:(NSInteger)section {
    return [self note] ? 60.0 : 8.0;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return [self note];
}
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    return [self note] ? nil : [[UIView alloc] init];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPAppIconRowCell *cell = [tableView dequeueReusableCellWithIdentifier:kCell
                                                             forIndexPath:indexPath];
    NSString *current = [self currentIconName];

    for (NSUInteger slot = 0; slot < cell.tiles.count; slot++) {
        FBPAppIconTile *tile = cell.tiles[slot];
        [tile removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];

        NSUInteger index = (NSUInteger)indexPath.row * cell.tiles.count + slot;
        if (index >= self.icons.count) {
            // Emptied rather than hidden: a hidden view leaves the stack, and
            // the one tile left would then stretch across the whole row.
            tile.alpha = 0.0;
            tile.userInteractionEnabled = NO;
            tile.art.image = nil;
            tile.name.text = nil;
            tile.selected = NO;
            continue;
        }

        NSDictionary *entry = self.icons[index];
        NSString *name = entry[kName];   // nil for the app's own icon
        tile.alpha = 1.0;
        tile.userInteractionEnabled = YES;
        tile.tag = (NSInteger)index;
        tile.name.text = entry[kTitle];
        tile.art.image = [UIImage imageNamed:entry[kImage]];
        tile.selected = name ? [name isEqualToString:current] : (current == nil);
        [tile addTarget:self action:@selector(tileTapped:)
       forControlEvents:UIControlEventTouchUpInside];
    }
    return cell;
}

- (void)tileTapped:(FBPAppIconTile *)tile {
    NSUInteger index = (NSUInteger)tile.tag;
    if (index >= self.icons.count) return;

    NSString *name = self.icons[index][kName];   // nil = the app's own icon
    if (![UIApplication.sharedApplication supportsAlternateIcons]) {
        [self showError:FBPL(@"appicon.error.unsupported")];
        return;
    }

    NSString *title = self.icons[index][kTitle];
    NSString *previous = self.selectedName;
    if (previous == name || [previous isEqualToString:name]) return;   // already applied

    // Move the tick immediately, then apply. Suppress the stock alert; a toast
    // confirms the change instead.
    self.selectedName = name;
    [self.tableView reloadData];

    __weak FBPAppIconController *weak = self;
    FBPSetAppIcon(name,3,^(NSError *error) {
        FBPAppIconController *page = weak;
        if (error) {
            if (page) {
                NSString *now = UIApplication.sharedApplication.alternateIconName;
                page.selectedName = [now isEqualToString:kOurs] && FBPHasOriginalEntry() ? nil : now;     // what is really there
                [page.tableView reloadData];
                [page showError:error.code == -54 && FBPSignedFor() ? FBPL(@"appicon.error.signed") : FBPL(@"appicon.error.failed")];
            }
            return;
        }
        [FBPToastManager.shared showMessage:[NSString stringWithFormat:FBPL(@"appicon.applied"), title] success:YES];
    });
}

#pragma mark - Helpers

- (void)showError:(NSString *)message {
    [FBPAlert showWithTitle:FBPL(@"row.appicon.title")
                    message:message
                cancelTitle:nil
               confirmTitle:FBPL(@"common.ok")
                destructive:NO
                  onConfirm:nil
                   onCancel:nil];
}

@end
