// Settings UI.
//
// A top-level menu of categories (each a row with a monochrome glyph, a title
// and a short summary) plus two info cards (app versions, developer / links).
// Tapping a category pushes a page holding only that category's switches: the
// iOS Settings pattern, short per screen rather than one long mixed list.
//
// The whole panel uses a fixed dark palette (FBPPanelColor / FBPCardColor),
// pinned regardless of the host app's OLED / dark / light setting.

#import "FBPSettingsController.h"
#import "FBPNotifyDiagnostics.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPAlert.h"
#import "FBPSheet.h"
#import "FBPToast.h"
#import "FBPAppIconController.h"
#import "FBPDownloadManagerController.h"
#import "FBPDownloadStore.h"
#import "FBPFontController.h"
#import "FBPBackup.h"
#import "FBPFeedWords.h"
#import "FBPPeople.h"
#import "FBPWallpaper.h"
#import "FBPHelp.h"
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPFaces.h"
#import "FBPLanguageController.h"
#import "FBPUpdateChecker.h"
#import "FBPSearchBar.h"
#import "FBPCacheCleaner.h"
#import "FBPTrace.h"
#import "FBPScreens.h"

#import <objc/runtime.h>
#import <Security/Security.h>

static UIView *FBPBrandHeaderView(CGFloat width); // Facebook VN brand header, defined below
static UIView *FBPDetailHeroView(CGFloat width, NSString *icon, NSString *title, NSString *summary);
extern void FBPLongStoryPresentPicker(UIViewController *presenter); // FBPLongStorySplitter.m
#import <Photos/Photos.h>

// The tweak's version is injected from the control file at build time
// (-DFBP_VERSION in the Makefile), so it is never hardcoded here.
#ifndef FBP_VERSION
#define FBP_VERSION @"?"
#endif

#pragma mark - Row / section model keys

static NSString *const kRowType    = @"type";
static NSString *const kRowKey     = @"key";     // pref key, action id, or link URL
static NSString *const kRowTitle   = @"title";
static NSString *const kRowDesc    = @"desc";
static NSString *const kRowIcon    = @"icon";
static NSString *const kRowValue   = @"value";   // trailing value text (info / action)
static NSString *const kRowLink    = @"link";    // tappable URL (info rows)
static NSString *const kRowDanger  = @"danger";
static NSString *const kRowCategory = @"category"; // detail sections for a menu row
static NSString *const kRowIconTint = @"iconTint";  // overrides the shared icon colour
static NSString *const kRowGlyph    = @"glyph";     // replaces the push chevron
static NSString *const kRowConfirm  = @"confirmOnEnable"; // {title,message,confirm} alert shown before a switch turns on
// Set on a row whose own switch is off upstream: it is drawn in a muted colour
// and stops responding to touch entirely, rather than offering a choice that
// changes nothing. See FBPCacheScheduleRow and FBPRowGatesOtherRows.
static NSString *const kRowDisabled = @"disabled";
static NSString *const kRowOwner    = @"owner";    // category a search result came from

// Defined with the row builders below, used by the switch handler above them.
static BOOL FBPRowGatesOtherRows(NSString *key);

// Associated-object key for a switch's confirm-on-enable payload. Its address is
// the key; the stored value is the kRowConfirm dictionary.
static const void *kFBPSwitchConfirmKey = &kFBPSwitchConfirmKey;
static const void *kFBPSliderValueLabelKey = &kFBPSliderValueLabelKey;

static NSString *const kTypeSwitch   = @"switch";
static NSString *const kTypeAction   = @"action";
static NSString *const kTypeInfo     = @"info";
static NSString *const kTypeCategory = @"catnav";
static NSString *const kTypeButton   = @"button";  // title with a trailing pill button
static NSString *const kTypeSlider   = @"slider";  // title + percentage badge + inline UISlider

static NSString *const kSecRows   = @"rows";
static NSString *const kSecFooter = @"footer";

static NSString *const kActionClearCache  = @"clearCache";
static NSString *const kActionCacheSchedule = @"cacheSchedule";
static NSString *const kActionAppIcon     = @"appIcon";
static NSString *const kActionWall = @"wallpaper";
static NSString *const kActionFaces = @"faces";
static NSString *const kActionFonts       = @"fonts";
static NSString *const kActionLongStory   = @"longStory"; // Facebook VN
static NSString *const kActionBackup      = @"backup";
static NSString *const kActionRestore     = @"restore";
static NSString *const kActionPeople      = @"people";
static NSString *const kActionFollowers   = @"followers";
static NSString *const kActionFeedWords   = @"feedWords";
static NSString *const kActionReset       = @"reset";
static NSString *const kActionLight       = @"extras.light";     // each also the key of what it sets
static NSString *const kActionSeason      = @"extras.season";
static NSString *const kActionLock        = @"extras.lock";
static NSString *const kActionLimit       = @"limit";
static NSString *const kActionSaved       = @"saved";
static NSString *const kActionPhrases     = @"phrases";
static NSString *const kActionBook        = @"book";
static NSString *const kActionHelp        = @"help";
static NSString *const kActionReport      = @"report";
static NSString *const kActionHealth      = @"health";
static NSString *const kActionTrySnow     = @"try.snow";
static NSString *const kActionTryReader   = @"try.reader";
static NSString *const kActionTryLock     = @"try.lock";
static NSString *const kActionSuspend     = @"suspend";
static NSString *const kActionLanguage    = @"language";
static NSString *const kActionCheckUpdate = @"checkUpdate";
static NSString *const kActionDownloads   = @"downloads";
static NSString *const kActionLogExport  = @"logExport";
static NSString *const kActionNotifyExport = @"notifyExport";
#if FBP_DIAG
static NSString *const kActionNotifyTest   = @"notifyTest";
#endif
static NSString *const kActionLogClear   = @"logClear";

static NSString *const kCellIdentifier = @"fbp.settings.row";

// The row follows contentView's own layout margins, the guide system cells lay
// out against, so it tracks whatever inset UIKit draws the card with. This is
// the hard floor for when those margins come back at zero.
static const CGFloat kContentFloor = 12.0;

#pragma mark - Icon loading

/// Monochrome bundled glyph by default; a few assets are solid brand / app logos
/// and are rendered in their own colours instead of flattened to white.
static UIImage *FBPSettingsIcon(NSString *name) {
    static NSSet *original;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ original = [NSSet setWithArray:@[@"facebook", @"logo", @"telegram"]]; });

    if ([original containsObject:name]) {
        return [UIImage fbp_artworkNamed:name];
    }
    UIImage *img = [UIImage fbp_imageNamed:name];
    if (!img) img = [UIImage fbp_symbolNamed:name size:20 weight:UIImageSymbolWeightRegular];
    return img;
}

static NSArray<NSDictionary *> *FBPCategories(void);
// The signs of the front page, made ready while the menu that leads there is looked at. The system
// looks up a spoken name for each the first time, and thirty of them held the page up as it opened.
void FBPSettingsWarm(void) {
    static BOOL done;
    if (done) return;
    done = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.8 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        NSMutableSet<NSString *> *names = [NSMutableSet setWithArray:@[ @"nosign",@"sparkles.rectangle.stack",@"eye.slash.fill",@"arrow.down.to.line.compact",@"pip.fill",
            @"people",@"telegram",@"github",@"logo",@"facebook",@"gear",@"iphone",@"power" ]];
        for (NSDictionary *category in FBPCategories()) if ([category[kRowIcon] isKindOfClass:NSString.class]) [names addObject:category[kRowIcon]];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            // Drawn once each: asking for the size alone left the reading of the drawing to the page.
            UIGraphicsImageRenderer *paper = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24,24)];
            for (NSString *name in names) @autoreleasepool {
                UIImage *sign = FBPSettingsIcon(name);
                if (sign) (void)[paper imageWithActions:^(__unused UIGraphicsImageRendererContext *c) { [sign drawInRect:CGRectMake(0,0,24,24)]; }];
            }
        });
    });
}

#pragma mark - Cell

@interface FBPSettingsCell : UITableViewCell
@property (nonatomic, strong) UIView *iconTile;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UIStackView *labelStack;
@property (nonatomic, strong) UIView *accessoryContainer;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) NSLayoutConstraint *iconCenterYConstraint;
@property (nonatomic, strong) NSLayoutConstraint *iconTopSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelCenterYConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelTopSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *labelBottomRegularConstraint;
@property (nonatomic, strong) NSLayoutConstraint *accessoryCenterYRegularConstraint;
@property (nonatomic, strong) NSLayoutConstraint *accessoryCenterYSliderConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sliderTopConstraint;
@property (nonatomic, strong) NSLayoutConstraint *sliderBottomConstraint;
- (void)setSliderMode:(BOOL)sliderMode;
@end

@implementation FBPSettingsCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = FBPCardColor();
        self.clipsToBounds = YES;
        self.contentView.clipsToBounds = NO;

        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [FBPTintColor() colorWithAlphaComponent:0.10];
        self.selectedBackgroundView = selected;

        // Facebook VN (M7C10 style): an orange glyph on a soft orange tile.
        _iconTile = [[UIView alloc] init];
        // Facebook VN: a solid orange disc with a white glyph.
        _iconTile.backgroundColor = FBPTintColor();
        _iconTile.layer.cornerRadius = 16;
        _iconTile.layer.cornerCurve = kCACornerCurveContinuous;
        _iconTile.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_iconTile];

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = UIColor.whiteColor;
        _iconView.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconTile addSubview:_iconView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = FBPFont(15.5, UIFontWeightSemibold);
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.numberOfLines = 0;
        _titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _titleLabel.allowsDefaultTighteningForTruncation = YES;
        [_titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];
        [_titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                       forAxis:UILayoutConstraintAxisHorizontal];

        _descLabel = [[UILabel alloc] init];
        _descLabel.font = FBPFont(13.5, UIFontWeightRegular);
        _descLabel.textColor = UIColor.secondaryLabelColor;
        _descLabel.numberOfLines = 0;
        _descLabel.lineBreakMode = NSLineBreakByWordWrapping;
        [_descLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                    forAxis:UILayoutConstraintAxisHorizontal];
        [_descLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                      forAxis:UILayoutConstraintAxisHorizontal];

        _labelStack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _descLabel]];
        _labelStack.axis = UILayoutConstraintAxisVertical;
        // Fill, not Leading: a vertical stack aligned to its leading edge gives
        // each label its intrinsic width, which for a one-line-wide string is
        // the whole string and no wrap at all. Filling hands both labels the
        // stack's width, which is the width they must wrap inside. They still
        // read left-aligned, since that is a label's natural alignment.
        _labelStack.alignment = UIStackViewAlignmentFill;
        _labelStack.spacing = 1.5;
        _labelStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_labelStack];

        _accessoryContainer = [[UIView alloc] init];
        _accessoryContainer.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_accessoryContainer];

        _slider = [[UISlider alloc] init];
        _slider.translatesAutoresizingMaskIntoConstraints = NO;
        _slider.hidden = YES;
        [self.contentView addSubview:_slider];

        [_labelStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                     forAxis:UILayoutConstraintAxisHorizontal];
        [_accessoryContainer setContentHuggingPriority:UILayoutPriorityRequired
                                               forAxis:UILayoutConstraintAxisHorizontal];
        [_accessoryContainer setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                             forAxis:UILayoutConstraintAxisHorizontal];

        _iconCenterYConstraint = [_iconTile.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _iconTopSliderConstraint = [_iconTile.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12];

        _labelCenterYConstraint = [_labelStack.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _labelCenterYConstraint.priority = UILayoutPriorityDefaultHigh;
        _labelTopSliderConstraint = [_labelStack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:11];
        _labelBottomRegularConstraint = [self.contentView.bottomAnchor constraintGreaterThanOrEqualToAnchor:_labelStack.bottomAnchor constant:9];

        _accessoryCenterYRegularConstraint = [_accessoryContainer.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor];
        _accessoryCenterYSliderConstraint = [_accessoryContainer.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor];

        _sliderTopConstraint = [_slider.topAnchor constraintEqualToAnchor:_labelStack.bottomAnchor constant:8];
        _sliderBottomConstraint = [self.contentView.bottomAnchor constraintEqualToAnchor:_slider.bottomAnchor constant:12];
        _sliderBottomConstraint.priority = UILayoutPriorityDefaultHigh;

        NSLayoutConstraint *cvWidth = [self.contentView.widthAnchor constraintEqualToAnchor:self.widthAnchor];
        cvWidth.priority = UILayoutPriorityDefaultHigh;

        // Equal distances on both sides, from the same guide, so the icon and the
        // switch are always the same distance from the border as each other.
        // Breakable, so the floor below wins if the margins are ever zero.
        UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
        NSLayoutConstraint *iconLeadingToMargin =
            [_iconTile.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor];
        NSLayoutConstraint *accessoryTrailingToMargin =
            [_accessoryContainer.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor];
        iconLeadingToMargin.priority = UILayoutPriorityDefaultHigh;
        accessoryTrailingToMargin.priority = UILayoutPriorityDefaultHigh;

        [NSLayoutConstraint activateConstraints:@[
            cvWidth,

            iconLeadingToMargin,
            [_iconTile.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor
                                                                constant:kContentFloor],
            _iconCenterYConstraint,
            [_iconTile.widthAnchor constraintEqualToConstant:32],
            [_iconTile.heightAnchor constraintEqualToConstant:32],

            [_iconView.centerXAnchor constraintEqualToAnchor:_iconTile.centerXAnchor],
            [_iconView.centerYAnchor constraintEqualToAnchor:_iconTile.centerYAnchor],
            [_iconView.widthAnchor constraintEqualToConstant:17],
            [_iconView.heightAnchor constraintEqualToConstant:17],

            [_labelStack.leadingAnchor constraintEqualToAnchor:_iconTile.trailingAnchor constant:14],
            _labelCenterYConstraint,
            [_labelStack.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor
                                                               constant:9],
            _labelBottomRegularConstraint,
            // Equal, not at-most. This is the constraint that decides where a
            // description wraps, and so how tall the row is. At-most left the
            // width undetermined, and the wrap had to be fed in by hand as
            // preferredMaxLayoutWidth from -layoutSubviews, after the table had
            // already asked how tall the cell wanted to be. Determined here,
            // the engine knows it while it measures.
            [_labelStack.trailingAnchor constraintEqualToAnchor:_accessoryContainer.leadingAnchor
                                                      constant:-10],

            accessoryTrailingToMargin,
            [_accessoryContainer.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor
                                                                        constant:-kContentFloor],
            _accessoryCenterYRegularConstraint,
            [_slider.leadingAnchor constraintEqualToAnchor:_labelStack.leadingAnchor],
            [_slider.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
            [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:58],
        ]];
    }
    return self;
}

- (void)setSliderMode:(BOOL)sliderMode {
    self.slider.hidden = !sliderMode;
    if (sliderMode) {
        self.iconCenterYConstraint.active = NO;
        self.labelCenterYConstraint.active = NO;
        self.labelBottomRegularConstraint.active = NO;
        self.accessoryCenterYRegularConstraint.active = NO;

        self.iconTopSliderConstraint.active = YES;
        self.labelTopSliderConstraint.active = YES;
        self.accessoryCenterYSliderConstraint.active = YES;
        self.sliderTopConstraint.active = YES;
        self.sliderBottomConstraint.active = YES;
    } else {
        self.iconTopSliderConstraint.active = NO;
        self.labelTopSliderConstraint.active = NO;
        self.accessoryCenterYSliderConstraint.active = NO;
        self.sliderTopConstraint.active = NO;
        self.sliderBottomConstraint.active = NO;

        self.iconCenterYConstraint.active = YES;
        self.labelCenterYConstraint.active = YES;
        self.labelBottomRegularConstraint.active = YES;
        self.accessoryCenterYRegularConstraint.active = YES;
    }
}

- (void)layoutSubviews {
    // No preferredMaxLayoutWidth here any more. It used to be worked out from
    // accessoryContainer.frame, and that frame was wrong exactly when it
    // mattered: zero on a cell being laid out for the first time, and on a
    // reused one the width of the *previous* row's accessory, which
    // prepareForReuse empties but cannot resize. A switch stood in at 51, the
    // width it had before iOS 26 widened it.
    //
    // So a long description was measured against one width and laid out
    // against another. It re-wrapped, the row came out a line short, and the
    // text under the title shifted. It showed on the first row of General,
    // "Keep Other Apps' Audio", which carries the longest description on the
    // page, and it moved again on every reloadData, a settings reset included,
    // because which recycled cell a row was handed decided which width it had
    // been measured by.
    //
    // The stack's trailing constraint says the width now, before the table
    // asks for a height, and the labels fill it.
    [super layoutSubviews];

#if FBP_DIAG
    // The card is the cell's own background, so both gaps are measured against
    // the cell. The accessory's own subview is reported too: a switch can draw
    // itself wider than the box it was given.
    static NSInteger reported = 0;
    if (reported < 4 && self.window && self.bounds.size.width > 1) {
        reported++;
        CGRect icon = [self convertRect:self.iconTile.bounds fromView:self.iconTile];
        CGRect acc = [self convertRect:self.accessoryContainer.bounds
                              fromView:self.accessoryContainer];
        UIView *inner = self.accessoryContainer.subviews.firstObject;
        CGRect innerRect = inner ? [self convertRect:inner.bounds fromView:inner] : CGRectZero;
        UIEdgeInsets m = self.contentView.layoutMargins;
        UIEdgeInsets cm = self.layoutMargins;
        FBPDiag(@"settings",
                @"w=%.1f cv=%@ cvMargins=(%.1f,%.1f) cellMargins=(%.1f,%.1f) "
                @"icon=%@ acc=%@ inner=%@(%@) gapL=%.1f gapR=%.1f gapRInner=%.1f",
                self.bounds.size.width,
                NSStringFromCGRect(self.contentView.frame),
                m.left, m.right, cm.left, cm.right,
                NSStringFromCGRect(icon), NSStringFromCGRect(acc),
                NSStringFromCGRect(innerRect),
                inner ? NSStringFromClass(inner.class) : @"none",
                CGRectGetMinX(icon),
                self.bounds.size.width - CGRectGetMaxX(acc),
                inner ? self.bounds.size.width - CGRectGetMaxX(innerRect) : -1.0);
    }
#endif
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self setSliderMode:NO];
    [self.slider removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    objc_setAssociatedObject(self.slider, @selector(tag), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self.slider, kFBPSliderValueLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *subview in self.accessoryContainer.subviews) [subview removeFromSuperview];
    for (NSLayoutConstraint *c in self.accessoryContainer.constraints.copy) {
        [self.accessoryContainer removeConstraint:c];
    }
    self.titleLabel.text = nil;
    self.titleLabel.textColor = UIColor.labelColor;
    self.descLabel.text = nil;
    self.descLabel.hidden = YES;
    self.iconView.image = nil;
    self.iconView.tintColor = UIColor.whiteColor;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
}

@end

#pragma mark - Base table controller

@interface FBPTableController : UITableViewController
@end

// A footer that wraps. UIKit's own label sits three points under the card it
// explains, close enough to read as part of it, so this is the same text in a
// view of our own with room above it.
//
// The width matters more than it looks: an inset-grouped table insets its
// footer view again, beyond the table's own bounds, so a height worked out
// from the table width comes up short and the last line is cut off mid-word.
// The label is told its width here, where it is first known, and the table
// sizes the view from that.
static const CGFloat kFBPFooterInsetX = 32.0;
static const CGFloat kFBPFooterInsetTop = 16.0;
static const CGFloat kFBPFooterInsetBottom = 8.0;

@interface FBPFooterView : UIView
@property (nonatomic, strong) UILabel *label;
@end

@implementation FBPFooterView
- (void)layoutSubviews {
    self.label.preferredMaxLayoutWidth =
        CGRectGetWidth(self.bounds) - (kFBPFooterInsetX * 2);
    [super layoutSubviews];
}
@end

@implementation FBPTableController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    FBPStyleSettingsTable(self.tableView);
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPStyleSettingsRow(cell);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // Pin a fixed dark appearance so the host app's theme can never shift it.
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = FBPPanelColor();
    self.view.tintColor = FBPTintColor();

    // Turn off self-sizing for headers and footers. Left on, UIKit sizes a
    // footer from its own constraints before the container has a width, so the
    // label measures as one long line and the text is cut off; zero here makes
    // it ask the delegate instead, which measures the string against the real
    // table width.
    self.tableView.estimatedSectionHeaderHeight = 0;
    self.tableView.estimatedSectionFooterHeight = 44;

    // In a UITableViewController self.view *is* the table, so the panel colour has
    // to live on the table itself — setting it clear let the cards show for a
    // frame over whatever was behind during a push/present, which read as the
    // background arriving late and a janky slide. A backgroundView keeps the
    // surface solid through overscroll as well.
    self.tableView.backgroundColor = FBPPanelColor();
    UIView *panelBackground = [[UIView alloc] init];
    panelBackground.backgroundColor = FBPPanelColor();
    self.tableView.backgroundView = panelBackground;
    self.tableView.separatorInset = UIEdgeInsetsZero;      // full-width hairlines
    self.tableView.separatorColor = [UIColor colorWithRed:52.0/255.0 green:52.0/255.0 blue:60.0/255.0 alpha:0.9]; // #34343C
    if (@available(iOS 15.0, *)) self.tableView.sectionHeaderTopPadding = 0;
    [self.tableView registerClass:FBPSettingsCell.class forCellReuseIdentifier:kCellIdentifier];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;

    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = FBPPanelColor();
    appearance.shadowColor = UIColor.clearColor;
    appearance.titleTextAttributes = @{
        NSForegroundColorAttributeName : UIColor.whiteColor,
        NSFontAttributeName : FBPFont(20, UIFontWeightSemibold),
    };
    self.navigationController.navigationBar.standardAppearance = appearance;
    self.navigationController.navigationBar.scrollEdgeAppearance = appearance;
    self.navigationController.navigationBar.compactAppearance = appearance;
    self.navigationController.navigationBar.tintColor = FBPTintColor();
    FBPStyleSettingsBar(self.navigationController.navigationBar);

    // Facebook VN: brand header on the top-level page only.
    if (self.navigationController.viewControllers.firstObject == self ||
        !self.navigationController) {
        self.tableView.tableHeaderView = FBPBrandHeaderView(self.tableView.bounds.size.width);
    }

}

- (void)openRepository {
    NSURL *url = [NSURL URLWithString:[FBPUpdateChecker githubRepoURL]];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

#pragma mark Spacing (even gaps between cards)

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    // Twelve points left two cards reading as one card with a seam. The first
    // section keeps a small inset because the navigation bar is already the
    // space above it.
    return section == 0 ? 4 : 22;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return [[UIView alloc] init];
}
- (NSString *)fbp_footerTextInSection:(NSInteger)section tableView:(UITableView *)tableView {
    if (![self respondsToSelector:@selector(tableView:titleForFooterInSection:)]) return nil;
    return [(id<UITableViewDataSource>)self tableView:tableView
                              titleForFooterInSection:section];
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    NSString *footer = [self fbp_footerTextInSection:section tableView:tableView];
    return footer.length ? UITableViewAutomaticDimension : CGFLOAT_MIN;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    NSString *text = [self fbp_footerTextInSection:section tableView:tableView];
    if (!text.length) return nil;

    FBPFooterView *container = [[FBPFooterView alloc] init];
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.numberOfLines = 0;
    label.font = FBPFont(13, UIFontWeightRegular);
    label.textColor = UIColor.secondaryLabelColor;
    label.text = text;
    // Tell the label its width before the table measures the view. Left to
    // layoutSubviews alone this arrives after the height is already fixed, and
    // the label is then squeezed a line short. The table's own layout margins
    // are the inset-grouped section inset, so this is the width the label will
    // actually get rather than a guess at it.
    label.preferredMaxLayoutWidth = CGRectGetWidth(tableView.bounds)
                                  - tableView.layoutMargins.left
                                  - tableView.layoutMargins.right
                                  - (kFBPFooterInsetX * 2);
    container.label = label;
    [container addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.topAnchor constraintEqualToAnchor:container.topAnchor
                                        constant:kFBPFooterInsetTop],
        [label.bottomAnchor constraintEqualToAnchor:container.bottomAnchor
                                           constant:-kFBPFooterInsetBottom],
        [label.leadingAnchor constraintEqualToAnchor:container.leadingAnchor
                                            constant:kFBPFooterInsetX],
        [label.trailingAnchor constraintEqualToAnchor:container.trailingAnchor
                                             constant:-kFBPFooterInsetX],
    ]];
    return container;
}

#pragma mark Cell configuration (shared)

static CGFloat FBPTitleFontSize(NSString *text, CGFloat availableWidth) {
    CGFloat screenW = UIScreen.mainScreen.bounds.size.width;
    CGFloat baseSize = 16.0;
    if (screenW <= 320.0) {
        baseSize = 14.5;
    } else if (screenW <= 375.0) {
        baseSize = 15.5;
    }
    if (!text.length || availableWidth <= 0) return baseSize;

    UIFont *font = FBPFont(baseSize, UIFontWeightRegular);
    CGSize size = [text sizeWithAttributes:@{ NSFontAttributeName : font }];
    if (size.width <= availableWidth) {
        return baseSize;
    }

    // Attempt to scale down to fit on a single line
    CGFloat minSingleLineSize = screenW <= 320.0 ? 12.0 : 13.0;
    CGFloat scale = availableWidth / size.width;
    CGFloat target = baseSize * scale;
    if (target >= minSingleLineSize) {
        return floor(target * 2.0) / 2.0;
    }

    // If it cannot fit on 1 line even at minSingleLineSize, allow wrapping with a comfortable font size
    return screenW <= 320.0 ? 13.5 : 14.5;
}

- (void)configureCell:(FBPSettingsCell *)cell withRow:(NSDictionary *)row {
    BOOL disabled = [row[kRowDisabled] boolValue];

    CGFloat screenW = UIScreen.mainScreen.bounds.size.width;
    if (screenW <= 0) screenW = 375.0;
    // Estimated text width: screen width minus card insets (16*2), content insets (16*2), icon (29), spacing (12+10), accessory (51)
    CGFloat estimatedTextWidth = screenW - 32.0 - 134.0;
    if (estimatedTextWidth <= 0) estimatedTextWidth = 150.0;

    NSString *title = row[kRowTitle];
    cell.titleLabel.text = title;
    CGFloat titleSize = FBPTitleFontSize(title, estimatedTextWidth);
    cell.titleLabel.font = FBPFont(titleSize, UIFontWeightRegular);
    cell.titleLabel.textColor = disabled      ? UIColor.tertiaryLabelColor
                              : [row[kRowDanger] boolValue] ? UIColor.systemRedColor
                                                            : UIColor.labelColor;
    NSString *desc = row[kRowDesc];
    cell.descLabel.text = desc;
    cell.descLabel.hidden = (desc.length == 0);
    CGFloat descSize = screenW <= 320.0 ? 12.0 : (screenW <= 375.0 ? 12.5 : 13.5);
    cell.descLabel.font = FBPFont(descSize, UIFontWeightRegular);

    UIImage *icon = FBPSettingsIcon(row[kRowIcon]);
    cell.iconView.image = icon;
    // A status glyph carries its own colour: on this page the green or red is
    // the answer, so it must not take the shared icon tint.
    UIColor *iconTint = row[kRowIconTint];
    if (iconTint) {
        UIImage *status = [UIImage fbp_symbolNamed:row[kRowIcon]
                                              size:23
                                            weight:UIImageSymbolWeightSemibold];
        if (status) cell.iconView.image = status;
    }
    // Facebook VN: white glyph on the orange disc; a status glyph keeps its own
    // colour on a soft disc of that colour instead.
    cell.iconView.tintColor = iconTint ?: UIColor.whiteColor;
    cell.iconTile.backgroundColor = iconTint ? [iconTint colorWithAlphaComponent:0.18] : FBPTintColor();

    NSString *type = row[kRowType];
    [cell setSliderMode:[type isEqualToString:kTypeSlider]];

    if ([type isEqualToString:kTypeSwitch]) {
        UISwitch *toggle = [[UISwitch alloc] init];
        toggle.onTintColor = FBPTintColor();
        toggle.on = FBPEnabled(row[kRowKey]);
        [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        objc_setAssociatedObject(toggle, @selector(tag), row[kRowKey],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (row[kRowConfirm]) {
            objc_setAssociatedObject(toggle, kFBPSwitchConfirmKey, row[kRowConfirm],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [toggle addTarget:self action:@selector(fbpToggleSwitch:)
         forControlEvents:UIControlEventValueChanged];
        [self setAccessory:toggle inCell:cell];

    } else if ([type isEqualToString:kTypeInfo]) {
        NSString *link = row[kRowLink];
        UILabel *value = [[UILabel alloc] init];
        value.text = row[kRowValue];
        value.font = FBPFont(15, link.length ? UIFontWeightMedium : UIFontWeightRegular);
        value.textColor = link.length ? FBPTintColor() : UIColor.labelColor;
        value.textAlignment = NSTextAlignmentRight;
        [self setAccessory:value inCell:cell];
        cell.selectionStyle = link.length ? UITableViewCellSelectionStyleDefault
                                          : UITableViewCellSelectionStyleNone;

    } else if ([type isEqualToString:kTypeButton]) {
        // A trailing pill: "Request" to ask for Photos access, or a green
        // "Granted" once it is on. The button is the only control — the row
        // itself does not select. Status is read live, so a reloadData (after a
        // grant, or on the next -viewWillAppear) flips the pill with no stored
        // state.
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        BOOL granted = [self fbpPhotosAddAccessGranted];

        UIButton *pill = [UIButton buttonWithType:UIButtonTypeSystem];
        [pill setTitle:(granted ? FBPL(@"download.permission.granted")
                                 : FBPL(@"download.permission.request"))
              forState:UIControlStateNormal];
        [pill setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        pill.titleLabel.font = FBPFont(14, UIFontWeightSemibold);
        pill.backgroundColor = granted ? UIColor.systemGreenColor : FBPTintColor();
        pill.layer.cornerRadius = 15.0;
        pill.layer.cornerCurve = kCACornerCurveContinuous;
        pill.contentEdgeInsets = UIEdgeInsetsMake(6, 16, 6, 16);
        [pill addTarget:self action:@selector(fbpPhotoPermissionTapped:)
       forControlEvents:UIControlEventTouchUpInside];
        [self setAccessory:pill inCell:cell];

    } else {   // action / category — value and/or chevron
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        NSMutableArray<UIView *> *pieces = [NSMutableArray array];
        NSString *value = row[kRowValue];
        if (value.length) {
            UILabel *valueLabel = [[UILabel alloc] init];
            valueLabel.font = FBPFont(15, UIFontWeightRegular);
            valueLabel.textColor = UIColor.secondaryLabelColor;
            valueLabel.text = value;
            [pieces addObject:valueLabel];
        }
        // The cache-schedule row opens an action sheet, so it gets the up/down
        // menu glyph rather than the push chevron the other rows use.
        BOOL isPicker = [row[kRowKey] isEqualToString:kActionCacheSchedule];
        BOOL showChevron = [type isEqualToString:kTypeCategory] ||
                           row[kRowCategory] != nil ||
                           isPicker ||
                           [row[kRowKey] isEqualToString:kActionAppIcon] ||
                           [row[kRowKey] isEqualToString:kActionWall] ||
                           [row[kRowKey] isEqualToString:kActionFaces] ||
                           [row[kRowKey] isEqualToString:kActionFonts] ||
                           [row[kRowKey] isEqualToString:kActionFeedWords] ||
                           [row[kRowKey] isEqualToString:kActionPeople] ||
                           [row[kRowKey] isEqualToString:kActionLanguage] ||
                           [row[kRowKey] isEqualToString:kActionDownloads];
        NSString *glyph = row[kRowGlyph];
        if (showChevron || glyph.length) {
            NSString *symbol = glyph.length ? glyph
                             : (isPicker ? @"chevron.up.chevron.down" : @"chevron.right");
            UIImageView *chevron = [[UIImageView alloc] initWithImage:
                [UIImage fbp_symbolNamed:symbol
                                    size:(glyph.length ? 18 : 13)
                                  weight:UIImageSymbolWeightSemibold]];
            // The info glyph is an invitation rather than a hint of depth, so
            // it takes the tint colour the rest of the panel uses for actions.
            chevron.tintColor = glyph.length ? FBPTintColor() : UIColor.tertiaryLabelColor;
            [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [chevron setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [pieces addObject:chevron];
        }
        if (pieces.count) {
            UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:pieces];
            stack.axis = UILayoutConstraintAxisHorizontal;
            stack.alignment = UIStackViewAlignmentCenter;
            stack.spacing = 7;
            [stack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [stack setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [self setAccessory:stack inCell:cell];
        }
    }

    // Frozen, and it has to *look* frozen. Applied last so it covers whatever
    // the branches above put in the cell — the value label, the chevron, the
    // icon — rather than being undone by them. userInteractionEnabled is what
    // actually stops the touch; the colours are what stop the user reaching for
    // it in the first place. Cells are reused, so the enabled case resets every
    // one of these explicitly.
    cell.contentView.alpha = disabled ? 0.4 : 1.0;
    cell.userInteractionEnabled = !disabled;
    if (disabled) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.iconView.tintColor = UIColor.whiteColor;
        cell.iconTile.backgroundColor = UIColor.tertiaryLabelColor;
    }
}

- (void)setAccessory:(UIView *)view inCell:(FBPSettingsCell *)cell {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.accessoryContainer addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:cell.accessoryContainer.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:cell.accessoryContainer.trailingAnchor],
        [view.centerYAnchor constraintEqualToAnchor:cell.accessoryContainer.centerYAnchor],
        [view.topAnchor constraintGreaterThanOrEqualToAnchor:cell.accessoryContainer.topAnchor],
        [view.bottomAnchor constraintLessThanOrEqualToAnchor:cell.accessoryContainer.bottomAnchor],
    ]];
    // The switch sizes the container, never a constant: iOS 26 made UISwitch
    // wider than the 51x31 it had been for years, so a fixed width is a
    // conflicting required constraint and the solver picks which one loses.
    if ([view isKindOfClass:UISwitch.class]) {
        [NSLayoutConstraint activateConstraints:@[
            [view.topAnchor constraintEqualToAnchor:cell.accessoryContainer.topAnchor],
            [view.bottomAnchor constraintEqualToAnchor:cell.accessoryContainer.bottomAnchor],
        ]];
    }
}

- (void)fbpToggleSwitch:(UISwitch *)sender {
    NSString *key = objc_getAssociatedObject(sender, @selector(tag));
    if (!key) return;

    NSDictionary *confirm = objc_getAssociatedObject(sender, kFBPSwitchConfirmKey);
    if (sender.isOn && confirm) {
        // Ask before turning this on. Snap the switch back to off first, so a
        // cancel (or a dismiss) leaves both the UI and the stored preference
        // exactly as they were; only the confirm action commits.
        [sender setOn:NO animated:NO];
        [FBPAlert showWithTitle:confirm[@"title"]
                        message:confirm[@"message"]
                    cancelTitle:FBPL(@"common.cancel")
                   confirmTitle:confirm[@"confirm"]
                    destructive:YES
                      onConfirm:^{
            [sender setOn:YES animated:YES];
            [FBPPrefs.shared setBool:YES forKey:key];
            [FBPPrefs.shared commit];
            if (FBPRowGatesOtherRows(key)) [self.tableView reloadData];
        }
                       onCancel:nil];
        return;
    }

    [FBPPrefs.shared setBool:sender.isOn forKey:key];
    [FBPPrefs.shared commit];

    // Rows this switch gates have to redraw now, not on the next time the page
    // is opened: turning Facebook VN off has to grey the unlock-method row
    // while the user is looking at it.
    if (FBPRowGatesOtherRows(key)) [self.tableView reloadData];
}

#pragma mark Photos permission

/// Add-only is all a download save needs; a full-access grant covers it too.
- (BOOL)fbpPhotosAddAccessGranted {
    if (@available(iOS 14.0, *)) {
        PHAuthorizationStatus status =
            [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
        return (status == PHAuthorizationStatusAuthorized ||
                status == PHAuthorizationStatusLimited);
    }
    return YES;
}

- (void)fbpPhotoPermissionTapped:(UIButton *)sender {
    if (@available(iOS 14.0, *)) {
        PHAuthorizationStatus status =
            [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];

        // Never asked yet: let iOS show its "Add Photos Only" prompt in place,
        // then reload so the pill flips to "Granted".
        if (status == PHAuthorizationStatusNotDetermined) {
            [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
                                                       handler:^(__unused PHAuthorizationStatus granted) {
                dispatch_async(dispatch_get_main_queue(), ^{ [self.tableView reloadData]; });
            }];
            return;
        }

        // Already granted: nothing to ask. The pill already reads "Granted".
        if (status == PHAuthorizationStatusAuthorized ||
            status == PHAuthorizationStatusLimited) {
            return;
        }
    }

    // Denied or restricted: iOS will not prompt again, so Settings is the only
    // way back on. -viewWillAppear reloads on return, flipping the pill if it
    // was changed there.
    NSURL *settings = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if (settings && [UIApplication.sharedApplication canOpenURL:settings]) {
        [UIApplication.sharedApplication openURL:settings options:@{} completionHandler:nil];
    }
}

@end

#pragma mark - Row builders (shared helpers)

static NSDictionary *FBPSwitchRow(NSString *key, NSString *title, NSString *desc, NSString *icon) {
    NSMutableDictionary *row = [@{ kRowType : kTypeSwitch, kRowKey : key,
                                   kRowTitle : title, kRowIcon : icon } mutableCopy];
    if (desc.length) row[kRowDesc] = desc;
    return row;
}
static NSDictionary *FBPActionRow(NSString *action, NSString *title, NSString *desc,
                                  NSString *icon, BOOL danger) {
    NSMutableDictionary *row = [@{ kRowType : kTypeAction, kRowKey : action,
                                   kRowTitle : title, kRowIcon : icon } mutableCopy];
    if (desc.length) row[kRowDesc] = desc;
    if (danger) row[kRowDanger] = @YES;
    return row;
}
static NSDictionary *FBPInfoRow(NSString *title, NSString *value, NSString *icon, NSString *link) {
    NSMutableDictionary *row = [@{ kRowType : kTypeInfo, kRowTitle : title,
                                   kRowValue : value, kRowIcon : icon } mutableCopy];
    if (link.length) row[kRowLink] = link;
    return row;
}
static NSDictionary *FBPSection(NSString *footer, NSArray *rows) {
    NSMutableDictionary *s = [@{ kSecRows : rows } mutableCopy];
    if (footer.length) s[kSecFooter] = footer;
    return s;
}

/// A check's own sub-checks as rows, or nil when it has none. Used for the
/// entitlement list, where the page is the breakdown rather than a repeat.
static NSArray *FBPNotifyCheckRows(FBPNotifyCheck *check) {
    if (!check.children.count) return nil;
    NSMutableArray *rows = [NSMutableArray array];
    for (FBPNotifyCheck *child in check.children) {
        NSString *icon = @"questionmark.circle.fill";
        UIColor *tint = UIColor.systemGrayColor;
        if (child.state == FBPNotifyStatePass) {
            icon = @"checkmark.seal.fill";
            tint = UIColor.systemGreenColor;
        } else if (child.state == FBPNotifyStateFail) {
            icon = @"xmark.seal.fill";
            tint = UIColor.systemRedColor;
        }
        NSMutableDictionary *row =
            [FBPInfoRow(child.title, child.value, icon, nil) mutableCopy];
        row[kRowIconTint] = tint;
        // The entitlement's own key, so the page names what it actually read.
        row[kRowDesc] = child.detail;
        [rows addObject:row];
    }
    return rows;
}

/// The notification diagnostics, one row per check. A tick or a cross for the
/// icon, so the row that is wrong is the one the eye lands on; a check that
/// could not be answered says so rather than showing either.
static NSArray *FBPNotifyDiagnosticSections(void) {
    NSArray<FBPNotifyCheck *> *checks = [FBPNotifyDiagnostics checks];
    NSMutableArray *rows = [NSMutableArray array];
    for (FBPNotifyCheck *check in checks) {
        NSString *icon = @"questionmark.circle.fill";
        UIColor *tint = UIColor.systemGrayColor;
        if (check.state == FBPNotifyStatePass) {
            icon = @"checkmark.seal.fill";
            tint = UIColor.systemGreenColor;
        } else if (check.state == FBPNotifyStateFail) {
            icon = @"xmark.seal.fill";
            tint = UIColor.systemRedColor;
        }
        // The same status, repeated at the top of its own page so the
        // explanation below it has something to be about.
        NSMutableDictionary *statusRow =
            [FBPInfoRow(check.title, check.value, icon, nil) mutableCopy];
        statusRow[kRowIconTint] = tint;

        // The value goes on the second line rather than in the accessory: a
        // group identifier is far too long to sit beside the title, and the
        // trailing space belongs to the info glyph.
        [rows addObject:@{
            kRowType : kTypeCategory,
            kRowTitle : check.title,
            kRowDesc : check.value,
            kRowIcon : icon,
            kRowIconTint : tint,
            kRowGlyph : @"info.circle.fill",
            kRowCategory : @[ FBPSection(check.detail,
                                         FBPNotifyCheckRows(check) ?: @[ statusRow ]) ],
        }];
    }
    // The card ends where the checks end. One footer carries the page, under
    // the export row, rather than a line of prose between every card.
    NSString *footer = [NSString stringWithFormat:@"%@\n\n%@",
                                 [FBPNotifyDiagnostics summaryOf:checks],
                                 FBPL(@"footer.notifyexport")];
    NSMutableArray *actions = [NSMutableArray arrayWithObject:
        FBPActionRow(kActionNotifyExport, FBPL(@"row.notifyexport.title"),
                     FBPL(@"row.notifyexport.desc"), @"square.and.arrow.up", NO)];
#if FBP_DIAG
    // Deliberately not localized: a diagnostic build is ours, and a string
    // nobody outside this room reads does not belong in seventeen catalogs.
    [actions addObject:FBPActionRow(kActionNotifyTest, @"Send Test Notification",
                                    @"Posts one through the app's own notification centre.",
                                    @"bell.badge.fill", NO)];
#endif
    return @[
        FBPSection(nil, rows),
        FBPSection(footer, actions),
    ];
}

/// The "Request Permission" row: a title with a trailing pill that asks for (or
/// reports) add-only Photos access, so a save that Photos refused can be put
/// right from the Downloads page itself.
static NSDictionary *FBPPhotoPermissionRow(void) {
    return @{ kRowType : kTypeButton,
              kRowTitle : FBPL(@"download.permission.title"),
              kRowIcon : @"photo.badge.plus" };
}

/// The download manager row, with the number of running downloads as its
/// trailing value.
///
/// Built by its own function rather than inline because the count is read at
/// build time and the category list is rebuilt in -viewWillAppear, so walking
/// back into Settings from anywhere shows a current number.
static NSDictionary *FBPDownloadManagerRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionDownloads, FBPL(@"download.manager.title"),
                      FBPL(@"download.manager.rowDesc"), @"arrow.down.circle", NO) mutableCopy];

    NSUInteger active = FBPDownloadStore.shared.activeCount;
    if (active > 0) {
        row[kRowValue] = [NSString stringWithFormat:FBPL(@"download.manager.activeCount"),
                                                    (long)active];
    }
    return row;
}

// The automatic-sweep schedule. Shows the chosen setting as its trailing value;
// tapping it opens an action sheet (see presentCacheSchedulePicker).
static NSDictionary *FBPCacheScheduleRow(void) {
    NSMutableDictionary *row =
        [FBPActionRow(kActionCacheSchedule, FBPL(@"row.cacheschedule.title"),
                      FBPL(@"row.cacheschedule.desc"), @"clock.arrow.circlepath", NO) mutableCopy];

    NSString *choice = [FBPPrefs.shared stringForKey:FBPKeyCacheSchedule];
    if ([choice isEqualToString:@"12"]) {
        row[kRowValue] = FBPL(@"row.cacheschedule.12h");
    } else if ([choice isEqualToString:@"24"]) {
        row[kRowValue] = FBPL(@"row.cacheschedule.24h");
    } else {
        row[kRowValue] = FBPL(@"row.cacheschedule.off");
    }
    // With the launch switch on, every launch already sweeps and the schedule
    // never gets a turn. Offering it there invites a change that does nothing,
    // so it is frozen instead — muted, and not tappable.
    if (FBPEnabled(FBPKeyAutoClearCache)) row[kRowDisabled] = @YES;
    return row;
}

// Something chosen from a few: the value, and the words for it.
static NSArray<NSArray<NSString *> *> *FBPChoices(NSString *key) {
    if ([key isEqualToString:kActionLight]) return @[@[@"auto",@"extras.auto"],@[@"on",@"extras.always"],@[@"off",@"extras.off"]];
    if ([key isEqualToString:kActionSeason]) return @[@[@"auto",@"extras.auto"],@[@"noel",@"faces.13"],@[@"tet",@"faces.12"],@[@"dao",@"season.peach"],@[@"off",@"extras.off"]];
    return @[@[@"off",@"extras.off"],@[@"0",@"lock.now"],@[@"60",@"lock.minute"],@[@"300",@"lock.five"]];
}
static NSDictionary *FBPChoiceRow(NSString *key, NSString *name, NSString *icon) {
    NSMutableDictionary *row = [FBPActionRow(key, FBPL(([NSString stringWithFormat:@"row.%@.title", name])), FBPL(([NSString stringWithFormat:@"row.%@.desc", name])), icon, NO) mutableCopy];
    NSString *now = [FBPPrefs.shared stringForKey:key];
    for (NSArray<NSString *> *choice in FBPChoices(key)) if ([choice[0] isEqualToString:now]) row[kRowValue] = FBPL(choice[1]);
    return row;
}
static NSDictionary *FBPCountRow(NSString *action, NSString *name, NSString *icon, NSString *value) {
    NSMutableDictionary *row = [FBPActionRow(action, FBPL(([NSString stringWithFormat:@"row.%@.title", name])), FBPL(([NSString stringWithFormat:@"row.%@.desc", name])), icon, NO) mutableCopy];
    if (value) row[kRowValue] = value;
    return row;
}

/// YES when turning this switch changes whether *other* rows are usable, so the
/// table has to be redrawn rather than just the switch moved.
static BOOL FBPRowGatesOtherRows(NSString *key) {
    return [key isEqualToString:FBPKeyAutoClearCache];
}

#pragma mark - Category definitions

/// The categories as written: each has a title, summary, menu glyph, and the
/// grouped sections shown on its own page. Read through FBPCategories(), which
/// decides the order they are shown in.
static NSArray<NSDictionary *> *FBPCategoryCatalog(void) {
    return @[
        @{ kRowTitle : FBPL(@"cat.ads.title"), kRowDesc : FBPL(@"cat.ads.summary"),
           kRowIcon : @"ads", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoAds, FBPL(@"row.noads.title"), FBPL(@"row.noads.desc"), @"nosign"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoRecs, FBPL(@"row.norecs.title"), FBPL(@"row.norecs.desc"), @"sparkles.rectangle.stack"),
                FBPSwitchRow(FBPKeyNoThreads, FBPL(@"row.nothreads.title"), FBPL(@"row.nothreads.desc"), @"at.circle.fill"),
                FBPSwitchRow(FBPKeyNoAILabels, FBPL(@"row.noailabels.title"), FBPL(@"row.noailabels.desc"), @"cpu"),
                FBPSwitchRow(FBPKeyNoSeenPosts, FBPL(@"row.noseenposts.title"), FBPL(@"row.noseenposts.desc"), @"checkmark.circle.fill"),
                FBPActionRow(kActionFeedWords, FBPL(@"row.feedwords.title"), FBPL(@"row.feedwords.desc"), @"text.badge.xmark", NO),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyKeepFeedPosition, FBPL(@"row.keepfeedposition.title"), FBPL(@"row.keepfeedposition.desc"), @"bookmark.fill"),
                FBPSwitchRow(FBPKeyNoAutoRefresh, FBPL(@"row.noautorefresh.title"), FBPL(@"row.noautorefresh.desc"), @"arrow.clockwise.circle.fill"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoPYMK, FBPL(@"row.nopymk.title"), nil, @"person.badge.plus"),
                FBPSwitchRow(FBPKeyNoGroupSuggestions, FBPL(@"row.nogroups.title"), nil, @"person.3.fill"),
                FBPSwitchRow(FBPKeyNoSuggestedPages, FBPL(@"row.nosuggestedpages.title"), nil, @"flag.fill"),
                FBPSwitchRow(FBPKeyNoSurveys, FBPL(@"row.nosurveys.title"), FBPL(@"row.nosurveys.desc"), @"questionmark.bubble.fill"),
                FBPSwitchRow(FBPKeyNoCommentProductBanner, FBPL(@"row.nocommentbanner.title"), FBPL(@"row.nocommentbanner.desc"), @"cart.badge.minus"),
                FBPSwitchRow(FBPKeyNoCommentEmojiBar, FBPL(@"row.nocommentemojibar.title"), FBPL(@"row.nocommentemojibar.desc"), @"face.smiling"),
                FBPSwitchRow(FBPKeyPublicAlias, FBPL(@"row.publicalias.title"), FBPL(@"row.publicalias.desc"), @"theatermasks.fill"),
                FBPSwitchRow(FBPKeyAllComments, FBPL(@"row.allcomments.title"), FBPL(@"row.allcomments.desc"), @"text.bubble.fill"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.reels.title"), kRowDesc : FBPL(@"cat.reels.summary"),
           kRowIcon : @"reels", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoReels, FBPL(@"row.noreels.title"), nil, @"play.rectangle.on.rectangle.fill"),
                FBPSwitchRow(FBPKeyReelsAutoScroll, FBPL(@"row.reelsautoscroll.title"), FBPL(@"row.reelsautoscroll.desc"), @"arrow.down.to.line.compact"),
                FBPSwitchRow(FBPKeyReelsKeepSpeed, FBPL(@"row.reelskeepspeed.title"), FBPL(@"row.reelskeepspeed.desc"), @"gauge"),
                FBPSwitchRow(FBPKeyNoReelsRecommended, FBPL(@"row.noreelsrecommended.title"), FBPL(@"row.noreelsrecommended.desc"), @"hand.thumbsdown.fill"),
                FBPSwitchRow(FBPKeyNoReelsSearchBar, FBPL(@"row.noreelssearchbar.title"), FBPL(@"row.noreelssearchbar.desc"), @"magnifyingglass"),
                FBPSwitchRow(FBPKeyNoReelsCards, FBPL(@"row.noreelscards.title"), FBPL(@"row.noreelscards.desc"), @"rectangle.stack.badge.minus"),
                FBPSwitchRow(FBPKeyNoReelsFollow, FBPL(@"row.noreelsfollow.title"), FBPL(@"row.noreelsfollow.desc"), @"person.crop.circle.badge.minus"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyBackgroundPlay, FBPL(@"row.bgplay.title"), FBPL(@"row.bgplay.desc"), @"pip.fill"),
                FBPSwitchRow(FBPKeyReelsPiPEnabled, FBPL(@"row.reelspip.title"), FBPL(@"row.reelspip.desc"), @"pip.enter"),
                FBPSwitchRow(FBPKeyReelsCinema, FBPL(@"row.reelscinema.title"), FBPL(@"row.reelscinema.desc"), @"arrow.up.left.and.arrow.down.right"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.confirm.title"), kRowDesc : FBPL(@"cat.confirm.summary"),
           kRowIcon : @"alert", kRowCategory : @[
            FBPSection(FBPL(@"footer.confirm"), @[
                FBPSwitchRow(FBPKeyFeedLike, FBPL(@"row.feedlike.title"), FBPL(@"row.feedlike.desc"), @"heart.fill"),
                FBPSwitchRow(FBPKeyConfirmComment, FBPL(@"row.confirmcomment.title"), FBPL(@"row.confirmcomment.desc"), @"bubble.left.and.exclamationmark.bubble.right.fill"),
                FBPSwitchRow(FBPKeyConfirmShare, FBPL(@"row.confirmshare.title"), FBPL(@"row.confirmshare.desc"), @"arrowshape.turn.up.right.fill"),
                FBPSwitchRow(FBPKeyConfirmPost, FBPL(@"row.confirmpost.title"), FBPL(@"row.confirmpost.desc"), @"square.and.pencil"),
                FBPSwitchRow(FBPKeyConfirmFriend, FBPL(@"row.confirmfriend.title"), FBPL(@"row.confirmfriend.desc"), @"person.crop.circle.badge.checkmark"),
                FBPSwitchRow(FBPKeyConfirmFollow, FBPL(@"row.confirmfollow.title"), FBPL(@"row.confirmfollow.desc"), @"bell.badge.fill"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.stories.title"), kRowDesc : FBPL(@"cat.stories.summary"),
           kRowIcon : @"incognito", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoMainStories, FBPL(@"row.nomainstories.title"), FBPL(@"row.nomainstories.desc"), @"rectangle.topthird.inset.filled"),
                FBPSwitchRow(FBPKeyNoStories, FBPL(@"row.nostories.title"), FBPL(@"row.nostories.desc"), @"circle.dashed"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAnonymousStories, FBPL(@"row.anonstories.title"), FBPL(@"row.anonstories.desc"), @"eye.slash.fill"),
                FBPSwitchRow(FBPKeyNoAutoNext, FBPL(@"row.noautonext.title"), nil, @"pause.circle.fill"),
                FBPSwitchRow(FBPKeyNoStoryPYMK, FBPL(@"row.nostorypymk.title"), FBPL(@"row.nostorypymk.desc"), @"person.2.slash.fill"),
            ]),
            FBPSection(FBPL(@"footer.longstory"), @[
                FBPActionRow(kActionLongStory, FBPL(@"row.longstory.title"), FBPL(@"row.longstory.desc"), @"film.stack", NO),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.downloads.title"), kRowDesc : FBPL(@"cat.downloads.summary"),
           kRowIcon : @"download", kRowCategory : @[
            // The manager sits at the top of the category, above the switches
            // that decide whether downloads happen at all: it is the one row
            // here the user comes back to repeatedly rather than sets once.
            FBPSection(nil, @[
                FBPDownloadManagerRow(),
                FBPPhotoPermissionRow(),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyReelsDownloaderEnabled, FBPL(@"row.downloadreels.title"), FBPL(@"row.downloadreels.desc"), @"arrow.down.circle.fill"),
                FBPSwitchRow(FBPKeyStoryDownloaderEnabled, FBPL(@"row.downloadstories.title"), FBPL(@"row.downloadstories.desc"), @"square.and.arrow.down.fill"),
                FBPSwitchRow(FBPKeyDownloadQualityPicker, FBPL(@"row.downloadquality.title"), FBPL(@"row.downloadquality.desc"), @"4k.tv.fill"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.extras.title"), kRowDesc : FBPL(@"cat.extras.summary"),
           kRowIcon : @"wand.and.stars", kRowCategory : @[
            FBPSection(FBPL(@"footer.try"), @[
                FBPActionRow(kActionTrySnow, FBPL(@"try.snow"), nil, @"snowflake", NO),
                FBPActionRow(kActionTryReader, FBPL(@"try.reader"), nil, @"character.bubble", NO),
                FBPActionRow(kActionTryLock, FBPL(@"try.lock"), nil, @"faceid", NO),
                FBPActionRow(kActionHealth, FBPL(@"row.health.title"), nil, @"stethoscope", NO),
            ]),
            FBPSection(nil, @[
                FBPChoiceRow(kActionLight, @"light", @"leaf.fill"),
                FBPChoiceRow(kActionSeason, @"season", @"snowflake"),
            ]),
            FBPSection(FBPL(@"footer.petals"), @[
                FBPSwitchRow(FBPKeyPetalsDao, FBPL(@"petals.dao"), nil, @"camera.macro"),
                FBPSwitchRow(FBPKeyPetalsMai, FBPL(@"petals.mai"), nil, @"camera.macro"),
            ]),
            FBPSection(nil, @[
                FBPChoiceRow(kActionLock, @"lock", @"faceid"),
                FBPCountRow(kActionLimit, @"limit", @"hourglass", [NSString stringWithFormat:FBPL(@"limit.minutes"), (long)(FBPUsed(0) / 60)]),
            ]),
            FBPSection(FBPL(@"footer.tapcopy"), @[
                FBPSwitchRow(FBPKeyTapCopy, FBPL(@"row.tapcopy.title"), FBPL(@"row.tapcopy.desc"), @"doc.on.doc.fill"),
            ]),
            FBPSection(FBPL(@"footer.reader"), @[
                FBPSwitchRow(FBPKeyReader, FBPL(@"row.reader.title"), FBPL(@"row.reader.desc"), @"hand.tap.fill"),
                FBPCountRow(kActionSaved, @"saved", @"tray.full.fill", [NSString stringWithFormat:@"%lu", (unsigned long)FBPSavedCount()]),
            ]),
            FBPSection(nil, @[
                FBPCountRow(kActionPhrases, @"phrases", @"text.bubble.fill", [NSString stringWithFormat:@"%lu", (unsigned long)FBPPhrases().count]),
                FBPCountRow(kActionBook, @"book", @"book.closed.fill", FBPEnabled(FBPKeyBook) ? [NSString stringWithFormat:@"%lu", (unsigned long)FBPBookCount()] : FBPL(@"extras.off")),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.people.title"), kRowDesc : FBPL(@"cat.people.summary"),
           kRowIcon : @"people", kRowCategory : @[
            FBPSection(nil, @[
                FBPActionRow(kActionPeople, FBPL(@"row.people.title"), FBPL(@"row.people.desc"), @"person.2.circle.fill", NO),
            ]),
            FBPSection(FBPL(@"footer.own"), @[
                FBPSwitchRow(FBPKeyOwnSeal, FBPL(@"row.ownseal.title"), FBPL(@"row.ownseal.desc"), @"checkmark.seal.fill"),
                FBPSwitchRow(FBPKeyOwnColour, FBPL(@"row.owncolour.title"), FBPL(@"row.owncolour.desc"), @"paintpalette.fill"),
                FBPActionRow(kActionFollowers, FBPL(@"row.ownfollowers.title"),
                             [FBPPrefs.shared stringForKey:FBPKeyOwnFollowers].length ? [NSString stringWithFormat:FBPL(@"row.ownfollowers.now"), [FBPPrefs.shared stringForKey:FBPKeyOwnFollowers]] : FBPL(@"row.ownfollowers.desc"),
                             @"number.circle.fill", NO),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.appearance.title"), kRowDesc : FBPL(@"cat.appearance.summary"),
           kRowIcon : @"magic", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyOLED, FBPL(@"row.oled.title"), FBPL(@"row.oled.desc"), @"moon.fill"),
                FBPSwitchRow(FBPKeyOLEDDividers, FBPL(@"row.oleddividers.title"), FBPL(@"row.oleddividers.desc"), @"rectangle.split.1x2"),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionWall, FBPL(@"wall.title"), FBPL(@"wall.desc"), @"photo.stack", NO),
                FBPSwitchRow(FBPKeyGlassTabBar, FBPL(@"row.glasstabbar.title"), FBPL(@"row.glasstabbar.desc"), @"circle.hexagongrid"),
                FBPActionRow(kActionFaces, FBPL(@"row.faces.title"), FBPL(@"row.faces.desc"), @"face.smiling", NO),
                FBPSwitchRow(FBPKeyDisableHDR, FBPL(@"row.disablehdr.title"), FBPL(@"row.disablehdr.desc"), @"sun.max"),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionAppIcon, FBPL(@"row.appicon.title"), FBPL(@"row.appicon.desc"), @"app.badge.fill", NO),
                FBPActionRow(kActionFonts, FBPL(@"row.fonts.title"), FBPL(@"row.fonts.desc"), @"textformat", NO),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.sidebar.title"), kRowDesc : FBPL(@"cat.sidebar.summary"),
           kRowIcon : @"line.3.horizontal", kRowCategory : @[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyHideSidebarUpgrades, FBPL(@"row.hidesidebarupgrades.title"), nil, @"crown.fill"),
                FBPSwitchRow(FBPKeyHideSidebarAlsoFromMeta, FBPL(@"row.hidesidebaralsometa.title"), nil, @"square.grid.2x2.fill"),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.general.title"), kRowDesc : FBPL(@"cat.general.summary"),
           kRowIcon : @"setting", kRowCategory : @[
            FBPSection(FBPL(@"footer.history"), @[
                FBPSwitchRow(FBPKeyNoSearchHistory, FBPL(@"row.nosearchhistory.title"), FBPL(@"row.nosearchhistory.desc"), @"magnifyingglass"),
                FBPSwitchRow(FBPKeyNoVisitHistory, FBPL(@"row.novisithistory.title"), FBPL(@"row.novisithistory.desc"), @"person.crop.circle.badge.xmark"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNoTelemetry, FBPL(@"row.notelemetry.title"), FBPL(@"row.notelemetry.desc"), @"antenna.radiowaves.left.and.right.slash"),
                FBPSwitchRow(FBPKeyNoSystemUpdate, FBPL(@"row.nosystemupdate.title"), FBPL(@"row.nosystemupdate.desc"), @"iphone.slash"),
                FBPSwitchRow(FBPKeyNoAppUpdate, FBPL(@"row.noappupdate.title"), FBPL(@"row.noappupdate.desc"), @"xmark.app.fill"),
                FBPSwitchRow(FBPKeyHideTyping, FBPL(@"row.hidetyping.title"), FBPL(@"row.hidetyping.desc"), @"ellipsis.bubble.fill"),
                FBPSwitchRow(FBPKeyHDPhotos, FBPL(@"row.hdphotos.title"), FBPL(@"row.hdphotos.desc"), @"photo.fill"),
                FBPSwitchRow(FBPKeyNoWatchHistory, FBPL(@"row.nowatchhistory.title"), FBPL(@"row.nowatchhistory.desc"), @"film"),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAudioFocus, FBPL(@"row.audiofocus.title"), FBPL(@"row.audiofocus.desc"), @"speaker.wave.2.fill"),
                FBPSwitchRow(FBPKeyBlockCalls, FBPL(@"row.blockcalls.title"), FBPL(@"row.blockcalls.desc"), @"phone.down.fill"),
                FBPSwitchRow(FBPKeyLinksInSafari, FBPL(@"row.linksinsafari.title"), FBPL(@"row.linksinsafari.desc"), @"safari.fill"),
                FBPActionRow(kActionLanguage, FBPL(@"row.language.title"), nil, @"globe", NO),
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyAutoClearCache, FBPL(@"row.autoclear.title"), nil, @"arrow.triangle.2.circlepath"),
                FBPCacheScheduleRow(),
                FBPActionRow(kActionClearCache, FBPL(@"row.clearcache.title"), nil, @"trash.fill", NO),
                FBPActionRow(kActionCheckUpdate, FBPL(@"row.checkupdate.title"), FBPL(@"row.checkupdate.desc"), @"arrow.down.circle", NO),
            ]),
            FBPSection(FBPL(@"footer.backup"), @[
                FBPActionRow(kActionBackup, FBPL(@"row.backup.title"), FBPL(@"row.backup.desc"), @"square.and.arrow.up.on.square", NO),
                FBPActionRow(kActionRestore, FBPL(@"row.restore.title"), FBPL(@"row.restore.desc"), @"square.and.arrow.down.on.square", NO),
            ]),
            FBPSection(nil, @[
                FBPActionRow(kActionReset, FBPL(@"row.reset.title"), nil, @"arrow.counterclockwise", YES),
            ]),
        ]},
        @{ kRowTitle : FBPL(@"cat.notify.title"), kRowDesc : FBPL(@"cat.notify.summary"),
           kRowIcon : @"bell.badge.fill",
           kRowCategory : [@[
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyNotifFlatList, FBPL(@"row.notifunfold.title"),
                             FBPL(@"row.notifunfold.desc"), @"list.bullet.rectangle.fill"),
                FBPSwitchRow(FBPKeyNotifNewestFirst, FBPL(@"row.notifnewest.title"),
                             FBPL(@"row.notifnewest.desc"), @"clock.arrow.circlepath"),
            ]),
           ] arrayByAddingObjectsFromArray:FBPNotifyDiagnosticSections()] },
        @{ kRowTitle : FBPL(@"cat.logs.title"), kRowDesc : FBPL(@"cat.logs.summary"),
           kRowIcon : @"ladybug.fill", kRowCategory : @[
            FBPSection(nil, @[
                FBPActionRow(kActionHelp, FBPL(@"row.help.title"), FBPL(@"row.help.desc"), @"questionmark.circle.fill", NO),
                FBPActionRow(kActionReport, FBPL(@"row.report.title"), FBPL(@"row.report.desc"), @"paperplane.fill", NO),
            ]),
            FBPSection(nil, @[
                FBPInfoRow(FBPL(@"logs.recordedlines"),
                           [NSString stringWithFormat:@"%lu", (unsigned long)FBPLogLineCount()],
                           @"doc.text", nil),
                FBPActionRow(kActionHealth, FBPL(@"row.health.title"), FBPL(@"row.health.desc"), @"stethoscope", NO),
                FBPSwitchRow(FBPKeyLogsKeep, FBPL(@"row.logskeep.title"),
                             FBPL(@"row.logskeep.desc"), @"tray.full.fill"),
#if FBP_DIAG
                FBPSwitchRow(FBPKeyOLEDGreyDiag, FBPL(@"row.oledgreydiag.title"),
                             FBPL(@"row.oledgreydiag.desc"), @"eyedropper.halffull"),
                FBPSwitchRow(FBPKeyLogFeedUnits, FBPL(@"row.logfeedunits.title"),
                             FBPL(@"row.logfeedunits.desc"), @"list.bullet.indent"),
                FBPSwitchRow(FBPKeyLogKeychain, FBPL(@"row.logkeychain.title"),
                             FBPL(@"row.logkeychain.desc"), @"key.fill"),
#endif
            ]),
            FBPSection(nil, @[
                FBPSwitchRow(FBPKeyDeepLog, FBPL(@"row.deeplog.title"), FBPL(@"row.deeplog.desc"), @"waveform.path.ecg"),
                FBPActionRow(kActionLogExport, FBPL(@"row.logexport.title"),
                             FBPL(@"row.logexport.desc"), @"square.and.arrow.up", NO),
                FBPActionRow(kActionLogClear, FBPL(@"row.logclear.title"),
                             FBPL(@"row.logclear.desc"), @"trash.fill", NO),
            ]),
        ]},
    ];
}

/// The categories in the order the menu shows them: alphabetical by the title
/// the user is actually reading, rather than the order they happen to be
/// written in above.
///
/// Ordered here and not by reordering the catalog, because the catalog is
/// written in the order the features were built. The order below is the one
/// the page should read in: what the app shows you, then what it asks and
/// tells you, then what you keep, then how it looks, and the housekeeping
/// last. Alphabetical put Appearance above Ads and Logs in the middle, which
/// is an order nobody chose.
///
/// Keyed on the glyph rather than the title, because titles are translated and
/// a fixed order must not depend on the language. A category missing from the
/// list below sorts to the end rather than disappearing.
///
/// Nothing depends on the position: a pushed page is matched back to its
/// category by glyph (see -reloadCurrentCategory), never by index.
static NSArray<NSDictionary *> *FBPCategories(void) {
    static NSArray<NSString *> *order;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        order = @[
            @"wand.and.stars",       // light mode, seasons, lock, reading
            @"ads",                  // what the feed shows you
            @"reels",
            @"incognito",            // stories
            @"alert",                // what it asks before acting
            @"bell.badge.fill",      // what it tells you
            @"download",             // what you keep
            @"people",               // the account and its people
            @"magic",                // how it looks
            @"line.3.horizontal",    // sidebar
            @"crown.fill",           // the subscription preview
            @"setting",              // general
            @"ladybug.fill",         // diagnostics, last
        ];
    });

    return [FBPCategoryCatalog() sortedArrayUsingComparator:
        ^NSComparisonResult(NSDictionary *first, NSDictionary *second) {
        NSUInteger left = [order indexOfObject:first[kRowIcon]];
        NSUInteger right = [order indexOfObject:second[kRowIcon]];
        if (left == right) return NSOrderedSame;
        return left < right ? NSOrderedAscending : NSOrderedDescending;
    }];
}

#pragma mark - What works

@interface FBPHealthController : UITableViewController
@end

// What a trace point tells of which switch. The others are known by their hooks asking for them.
static NSDictionary<NSString *, NSString *> *FBPHealthMarks(void) {
    static NSDictionary *marks;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ marks = @{
        FBPKeyNoAds:@"ads.", FBPKeyNoRecs:@"feed.recommendation", FBPKeyNoAILabels:@"feed.aiPost.unitDropped", FBPKeyNoSeenPosts:@"feed.seenPosts.modelDropped",
        FBPKeyNoThreads:@"feed.quickPromotion.threadsDropped", FBPKeyNoStories:@"feed.discoverUnit.storiesDropped", FBPKeyNoMainStories:@"story.FBSnacksTrayCollectionComponent.refused",
        FBPKeyNoSurveys:@"feed.storyBumper.", FBPKeyNoStoryPYMK:@"feed.storyBucket.suggestionDropped", FBPKeyNoCommentProductBanner:@"comments.FBCommentStreamRootComponentModel.",
        FBPKeyNoCommentEmojiBar:@"comments.FBStaticEmojiBannerController.", FBPKeyNoVisitHistory:@"history.", FBPKeyNoSearchHistory:@"history.", FBPKeyHDPhotos:@"upload.photo.raisedToHD",
        FBPKeyNoAppUpdate:@"promotion.appUpgrade", FBPKeyDisableHDR:@"hdr.", FBPKeyOLED:@"oled.", FBPKeyLinksInSafari:@"links.", FBPKeyNoTelemetry:@"telemetry.",
        FBPKeyNoWatchHistory:@"privacy.FBShortsSeenStateMutator.", FBPKeyReelsAutoScroll:@"reels.autoscroll.", FBPKeyReelsCinema:@"reels.cinema.", FBPKeyReelsKeepSpeed:@"reels.speed.",
        FBPKeyReelsDownloaderEnabled:@"downloads.reels.", FBPKeyStoryDownloaderEnabled:@"downloads.story.", FBPKeyAnonymousStories:@"story.FBSnacksUnifiedSeenStateMutator.",
        FBPKeyNoAutoNext:@"story.FBSnacksBucketViewController.mediaViewDidPlayToEnd", FBPKeyNotifFlatList:@"notif.list.unfolded", FBPKeyNotifNewestFirst:@"notif.list.sorted",
        FBPKeyBlockCalls:@"calls.", FBPKeyOwnSeal:@"profile.own.nameDressed", FBPKeyOwnColour:@"profile.own.nameDressed", FBPKeyKeepFeedPosition:@"feed.FBFeedRestoreManager.",
        FBPKeyNoAutoRefresh:@"feed.FBFeedHeadLoadDecisionManager.", FBPKeyFeedLike:@"confirm.",
    }; });
    return marks;
}
// Four groups: broken, at work, on but not met yet, off. Each entry is a name and what is known.
static NSArray<NSArray<NSArray<NSString *> *> *> *FBPHealthGroups(void) {
    NSMutableArray *broken = [NSMutableArray array], *works = [NSMutableArray array], *waits = [NSMutableArray array], *off = [NSMutableArray array];
    NSDictionary *good = FBPHealthNotes(YES), *bad = FBPHealthNotes(NO);
    NSArray<NSString *> *fires = FBPHealthFires();
    NSMutableSet *done = [NSMutableSet set];
    void (^add)(NSString *, NSString *, BOOL) = ^(NSString *name, NSString *key, BOOL on) {
        if (!name.length || [done containsObject:key]) return;
        [done addObject:key];
        NSArray *yes = good[key], *no = bad[key];
        // The last word counts: what failed once and worked since is well again.
        if (no && (!yes || [no[1] doubleValue] > [yes[1] doubleValue])) { [broken addObject:@[name, no[0]]]; return; }
        if (!on) { [off addObject:@[name, @""]]; return; }
        if (yes) { [works addObject:@[name, yes[0]]]; return; }
        NSString *mark = FBPHealthMarks()[key];
        BOOL hit = NO;
        if (mark) for (NSString *fire in fires) if ([fire hasPrefix:mark]) hit = YES;
        unsigned asked = FBPHealthCount(key);
        if (hit) [works addObject:@[name, asked ? [NSString stringWithFormat:FBPL(@"health.acted.times"), asked] : FBPL(@"health.acted")]];
        else if (asked) [works addObject:@[name, [NSString stringWithFormat:FBPL(@"health.asked"), asked]]];
        else [waits addObject:@[name, FBPL(@"health.waits")]];
    };
    add(FBPL(@"row.light.title"), kActionLight, ![[FBPPrefs.shared stringForKey:kActionLight] isEqualToString:@"off"]);
    add(FBPL(@"row.season.title"), kActionSeason, ![[FBPPrefs.shared stringForKey:kActionSeason] isEqualToString:@"off"]);
    add(FBPL(@"row.lock.title"), kActionLock, ![[FBPPrefs.shared stringForKey:kActionLock] isEqualToString:@"off"]);
    add(FBPL(@"row.limit.title"), FBPKeyLimit, YES);
    add(FBPL(@"row.reader.title"), FBPKeyReader, FBPEnabled(FBPKeyReader));
    add(FBPL(@"row.tapcopy.title"), FBPKeyTapCopy, FBPEnabled(FBPKeyTapCopy));
    add(FBPL(@"health.translate"), @"extras.translate", FBPEnabled(FBPKeyReader));
    add(FBPL(@"health.ocr"), @"extras.ocr", FBPEnabled(FBPKeyReader));
    add(FBPL(@"row.saved.title"), @"extras.saved", YES);
    add(FBPL(@"row.phrases.title"), FBPKeyPhrases, FBPPhrases().count > 0);
    add(FBPL(@"row.book.title"), FBPKeyBook, FBPEnabled(FBPKeyBook));
    for (NSDictionary *category in FBPCategories())
        for (NSDictionary *section in category[kRowCategory])
            for (NSDictionary *row in section[kSecRows])
                if ([row[kRowType] isEqualToString:kTypeSwitch]) add(row[kRowTitle], row[kRowKey], FBPEnabled(row[kRowKey]));
    return @[broken, works, waits, off];
}
NSString *FBPHealthText(void) {
    FBPHealthQuiet(YES);
    NSArray *groups = FBPHealthGroups();
    NSArray *names = @[@"health.broken", @"health.works", @"health.waiting", @"health.off"];
    NSMutableString *text = [NSMutableString stringWithFormat:@"=== Kiểm tra tính năng · bản %@ · %.0f phút từ lúc mở app ===\n", FBP_VERSION, FBPHealthMinutes()];
    NSString *crash = FBPHealthCrash();
    [text appendFormat:@"Lần văng gần nhất: %@\n", crash ?: @"chưa ghi nhận"];
    for (NSUInteger i = 0; i < groups.count; i++) {
        [text appendFormat:@"\n%@ (%lu)\n", FBPL(names[i]), (unsigned long)[groups[i] count]];
        for (NSArray<NSString *> *one in groups[i]) [text appendFormat:@"  %@ %@%@%@\n", @[@"✗", @"✓", @"·", @"–"][i], one[0], one[1].length ? @" · " : @"", FBPLogScrub(one[1])];
    }
    [text appendString:@"\n"];
    return text;
}
// The notes are written in Vietnamese, for the log. On the page they are said in the language chosen.
static NSString *FBPHealthSaid(NSString *note) {
    if ([[FBPPrefs.shared stringForKey:FBPKeyLanguage] isEqualToString:@"vi"]) return note;
    static NSArray<NSArray<NSString *> *> *pairs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ pairs = @[
        @[@"đang đếm thời gian", @"counting the time"], @[@"đang theo dõi máy, mức (\\d+)", @"watching the phone, level $1"], @[@"mức (\\d+), theo cài đặt", @"level $1, as set"], @[@"mức (\\d+), (.*)", @"level $1, $2"],
        @[@"đã gắn cử chỉ, chờ hai ngón, .*", @"ready, waiting for two fingers"], @[@"đã chép (\\d+) chữ", @"copied $1 characters"], @[@"(\\d+) đoạn chữ, (\\d+) ảnh, .*", @"$1 pieces of text, $2 pictures"],
        @[@"không thấy chữ hay ảnh ở .*", @"found no text or picture there"], @[@"đọc được (\\d+) dòng", @"read $1 lines"], @[@"bằng .*", @"works"], @[@"iOS này không có lệnh dịch sẵn", @"this iOS has no translate command of its own"],
        @[@"đã lưu, (\\d+) ảnh", @"kept, $1 pictures"], @[@"không ghi được tệp", @"the file could not be written"], @[@"đã chèn một câu", @"put in a reply"], @[@"đã đưa vào menu ô chữ", @"added to the text menu"],
        @[@"đang xem bài của mình", @"looking at your own post"], @[@"bài của người khác, không ghi", @"somebody else's post, nothing kept"], @[@"trong sổ có (\\d+) bình luận", @"$1 comments in the book"], @[@"không đọc được chủ bài ở .*", @"could not tell whose post it is"],
        @[@"trang bình luận không có dữ liệu bài", @"the comments page has no post data"], @[@"không gắn được vào trang bình luận", @"could not attach to the comments page"], @[@"không rơi vì máy bật Giảm chuyển động", @"nothing falls: Reduce Motion is on"],
        @[@"không rơi vì đang ở chế độ nhẹ", @"nothing falls: lightweight mode is on"], @[@"thiếu hình tuyết hoặc cánh hoa", @"the snow or petal picture is missing"], @[@"không thấy cửa sổ app", @"no app window found"], @[@"bộ (.*), đã rơi", @"set $1, has fallen"],
        @[@"máy chưa đặt mật mã", @"the phone has no passcode"], @[@"đã mở đúng", @"unlocked"], @[@"chưa mở, mã (-?\\d+)", @"not unlocked, code $1"], @[@"chưa có cửa sổ để che", @"no window to cover yet"],
    ]; });
    for (NSArray<NSString *> *pair in pairs) {
        NSString *whole = [NSString stringWithFormat:@"^%@$", pair[0]];
        if ([note rangeOfString:whole options:NSRegularExpressionSearch].location != NSNotFound)
            return [note stringByReplacingOccurrencesOfString:whole withString:pair[1] options:NSRegularExpressionSearch range:NSMakeRange(0, note.length)];
    }
    return note;
}
@implementation FBPHealthController {
    NSArray<NSArray<NSArray<NSString *> *> *> *_groups;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _groups = FBPHealthGroups();
    self.title = FBPL(@"row.health.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 64;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(send:)];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return (NSInteger)_groups.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_groups[section].count; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return [NSString stringWithFormat:@"%@ (%lu)", FBPL((@[@"health.broken", @"health.works", @"health.waiting", @"health.off"][section])), (unsigned long)_groups[section].count];
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section == 0 && !_groups[0].count ? FBPL(@"health.none") : section == 2 ? FBPL(@"health.note") : nil; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    NSArray<NSString *> *one = _groups[path.section][path.row];
    cell.backgroundColor = FBPCardColor(); cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = FBPFont(18, UIFontWeightSemibold); cell.textLabel.textColor = path.section == 3 ? UIColor.secondaryLabelColor : UIColor.labelColor; cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.font = FBPFont(15, UIFontWeightRegular); cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.text = one[0]; cell.detailTextLabel.text = one[1].length ? FBPHealthSaid(one[1]) : nil;
    cell.imageView.image = [UIImage fbp_symbolNamed:@[@"xmark.circle.fill", @"checkmark.circle.fill", @"clock", @"minus.circle"][path.section] size:22];
    cell.imageView.tintColor = @[UIColor.systemRedColor, UIColor.systemGreenColor, UIColor.systemYellowColor, UIColor.tertiaryLabelColor][path.section];
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)send:(UIBarButtonItem *)from {
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[FBPHealthText()] applicationActivities:nil];
    sheet.popoverPresentationController.barButtonItem = from;
    [self presentViewController:sheet animated:YES completion:nil];
}
@end

#pragma mark - Category detail page

@interface FBPSettingsDetailController : FBPTableController
- (instancetype)initWithCategory:(NSDictionary *)category;
@end

@implementation FBPSettingsDetailController {
    NSDictionary *_category;
    NSArray<NSDictionary *> *_sections;
}

- (instancetype)initWithCategory:(NSDictionary *)category {
    if ((self = [super init])) {
        _category = category;
        _sections = category[kRowCategory];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _category[kRowTitle];
    // Facebook VN: every page opens on its own hero instead of a bare list.
    self.navigationItem.title = @"";
    self.tableView.tableHeaderView =
        FBPDetailHeroView(self.tableView.bounds.size.width, _category[kRowIcon],
                          _category[kRowTitle], _category[kRowDesc]);
}

- (NSArray<NSDictionary *> *)rowsInSection:(NSInteger)section {
    return _sections[section][kSecRows];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self rowsInSection:section].count;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return _sections[section][kSecFooter];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FBPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    [self configureCell:cell withRow:[self rowsInSection:indexPath.section][indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = [self rowsInSection:indexPath.section][indexPath.row];
    if (row[kRowCategory]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:row] animated:YES];
        return;
    }
    if (![row[kRowType] isEqualToString:kTypeAction]) return;
    // A frozen row already refuses the touch through userInteractionEnabled;
    // this is the guard for anything that reaches the delegate another way,
    // such as a keyboard or accessibility activation.
    if ([row[kRowDisabled] boolValue]) return;
    NSString *action = row[kRowKey];

    if ([action isEqualToString:kActionClearCache]) {
        [self clearCache];
    } else if ([action isEqualToString:kActionAppIcon]) {
        [self.navigationController pushViewController:[[FBPAppIconController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLongStory]) {
        FBPLongStoryPresentPicker(self);
    } else if ([action isEqualToString:kActionFaces]) {
        [self.navigationController pushViewController:[FBPFacesController new] animated:YES];
    } else if ([action isEqualToString:kActionWall]) {
        [self.navigationController pushViewController:[FBPWallpaperController new] animated:YES];
    } else if ([action isEqualToString:kActionFonts]) {
        [self.navigationController pushViewController:[[FBPFontController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionLanguage]) {
        [self.navigationController pushViewController:[[FBPLanguageController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionDownloads]) {
        [self.navigationController
            pushViewController:[[FBPDownloadManagerController alloc] init] animated:YES];
    } else if ([action isEqualToString:kActionCheckUpdate]) {
        [FBPUpdateChecker checkManuallyFromViewController:self];
    } else if ([action isEqualToString:kActionLight] || [action isEqualToString:kActionSeason] || [action isEqualToString:kActionLock]) {
        [self choose:action titled:row[kRowTitle] from:[tableView cellForRowAtIndexPath:indexPath]];
    } else if ([action isEqualToString:kActionTrySnow]) {
        FBPSeasonTry();
    } else if ([action isEqualToString:kActionTryReader]) {
        FBPReaderTry();
    } else if ([action isEqualToString:kActionTryLock]) {
        FBPLockTry();
    } else if ([action isEqualToString:kActionHelp]) {
        [self.navigationController pushViewController:[FBPHelpController new] animated:YES];
    } else if ([action isEqualToString:kActionReport]) {
        [self.navigationController pushViewController:[FBPReportController new] animated:YES];
    } else if ([action isEqualToString:kActionHealth]) {
        [self.navigationController pushViewController:[FBPHealthController new] animated:YES];
    } else if ([action isEqualToString:kActionLimit]) {
        [self.navigationController pushViewController:[FBPLimitController new] animated:YES];
    } else if ([action isEqualToString:kActionSaved]) {
        [self.navigationController pushViewController:[FBPSavedController new] animated:YES];
    } else if ([action isEqualToString:kActionPhrases]) {
        [self.navigationController pushViewController:[FBPPhrasesController new] animated:YES];
    } else if ([action isEqualToString:kActionBook]) {
        [self.navigationController pushViewController:[FBPBookController new] animated:YES];
    } else if ([action isEqualToString:kActionFeedWords]) {
        [self.navigationController pushViewController:[FBPFeedWordsController new] animated:YES];
    } else if ([action isEqualToString:kActionPeople]) {
        [self.navigationController pushViewController:[FBPPeopleController new] animated:YES];
    } else if ([action isEqualToString:kActionFollowers]) {
        [self askFollowers];
    } else if ([action isEqualToString:kActionBackup]) {
        FBPBackupShare(self, [tableView cellForRowAtIndexPath:indexPath]);
    } else if ([action isEqualToString:kActionRestore]) {
        __weak typeof(self) weakSelf = self;
        FBPBackupPick(self, ^{ [weakSelf reloadCurrentCategory]; });
    } else if ([action isEqualToString:kActionReset]) {
        [self confirmReset];
    } else if ([action isEqualToString:kActionLogExport]) {
        [self exportLogs];
    } else if ([action isEqualToString:kActionNotifyExport]) {
        [self exportNotificationReport];
#if FBP_DIAG
    } else if ([action isEqualToString:kActionNotifyTest]) {
        [FBPNotifyDiagnostics sendTestNotification:^(NSString *message, BOOL ok) {
            [FBPToastManager.shared showMessage:message success:ok];
        }];
#endif
    } else if ([action isEqualToString:kActionLogClear]) {
        FBPLogClear();
        // Rebuild the page so the "Recorded Lines" row drops to 0 at once, instead
        // of showing the pre-clear count until the user leaves and comes back.
        [self reloadCurrentCategory];
        [FBPToastManager.shared showMessage:FBPL(@"toast.logCleared") success:YES];
    } else if ([action isEqualToString:kActionCacheSchedule]) {
        [self presentCacheSchedulePicker];
    }
}

- (void)choose:(NSString *)key titled:(NSString *)title from:(UIView *)from {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);
    __weak typeof(self) weakSelf = self;
    for (NSArray<NSString *> *choice in FBPChoices(key))
        [sheet addAction:[UIAlertAction actionWithTitle:FBPL(choice[1]) style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
            if ([key isEqualToString:kActionLock]) { FBPLockChoose(choice[0], ^{ [weakSelf reloadCurrentCategory]; }); return; }
            [FBPPrefs.shared setString:choice[0] forKey:key];
            [FBPPrefs.shared commit];
            [weakSelf reloadCurrentCategory];
        }]];
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = FBPTintColor();
    sheet.popoverPresentationController.sourceView = from ?: self.view;
    sheet.popoverPresentationController.sourceRect = (from ?: self.view).bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

// Action sheet to pick how often the caches are swept automatically.
- (void)askFollowers {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:FBPL(@"row.ownfollowers.title") message:FBPL(@"ownfollowers.ask") preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [FBPPrefs.shared stringForKey:FBPKeyOwnFollowers];
        field.placeholder = FBPL(@"ownfollowers.example");
        field.clearButtonMode = UITextFieldViewModeAlways;
    }];
    __weak UIAlertController *weak = ask;
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        NSString *text = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length > 16) text = [text substringWithRange:[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 16)]];
        [FBPPrefs.shared setString:text.length ? text : nil forKey:FBPKeyOwnFollowers];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}

- (void)presentCacheSchedulePicker {
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:FBPL(@"row.cacheschedule.title")
                         message:nil
                  preferredStyle:UIAlertControllerStyleActionSheet];
    FBPCenterAlertText(sheet);

    void (^choose)(NSString *) = ^(NSString *value) {
        [FBPPrefs.shared setString:value forKey:FBPKeyCacheSchedule];
        [FBPPrefs.shared commit];
        [self reloadCurrentCategory];
    };
    NSArray<NSArray<NSString *> *> *choices = @[
        @[ @"24",  FBPL(@"row.cacheschedule.24h") ],
        @[ @"12",  FBPL(@"row.cacheschedule.12h") ],
        @[ @"off", FBPL(@"row.cacheschedule.off") ],
    ];
    for (NSArray<NSString *> *choice in choices) {
        NSString *value = choice.firstObject;
        [sheet addAction:[UIAlertAction actionWithTitle:choice.lastObject
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *a) { choose(value); }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    sheet.view.tintColor = FBPTintColor();

    // iPad: anchor the popover to the centre of the screen so it does not crash
    // for want of a source view.
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:sheet animated:YES completion:nil];
}

// Re-reads the live category (FBPCategories rebuilds each call, so dynamic row
// values like the recorded-line count are recomputed) and reloads the table.
- (void)reloadCurrentCategory {
    NSString *icon = _category[kRowIcon];
    for (NSDictionary *category in FBPCategories()) {
        if ([category[kRowIcon] isEqualToString:icon]) {
            _category = category;
            _sections = category[kRowCategory];
            break;
        }
    }
    [self.tableView reloadData];
}

// Re-localize when returning from a pushed page (e.g. the language picker).
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *icon = _category[kRowIcon];
    for (NSDictionary *category in FBPCategories()) {
        if ([category[kRowIcon] isEqualToString:icon]) {
            _category = category;
            _sections = category[kRowCategory];
            break;
        }
    }
    self.title = _category[kRowTitle];
    [self.tableView reloadData];
}

#pragma mark Actions

// Write the in-memory diagnostic log to a text file and hand it to the share
// sheet, so a bug report can carry it.
- (void)exportLogs {
    if (FBPLogLineCount() == 0) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.logEmpty") success:NO];
        return;
    }
    NSURL *file = FBPLogWriteExportFile();
    // What the screens are made of goes into the same file.
    NSFileHandle *more = file ? [NSFileHandle fileHandleForWritingToURL:file error:nil] : nil;
    if ([more seekToEndReturningOffset:nil error:nil]) [more writeData:[FBPScreensText() dataUsingEncoding:NSUTF8StringEncoding] error:nil];
    [more closeAndReturnError:nil];
    if (!file) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.logEmpty") success:NO];
        return;
    }
    UIActivityViewController *share =
        [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:share animated:YES completion:nil];
}

// The same checks the page shows, as a file: a bug report is easier to read
// than a screenshot, and the JSON keeps the entitlement strings exact.
- (void)exportNotificationReport {
    NSURL *file = [FBPNotifyDiagnostics writeReportFile];
    if (!file) {
        [FBPToastManager.shared showMessage:FBPL(@"toast.notifyExportFailed") success:NO];
        return;
    }
    UIActivityViewController *share =
        [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect =
        CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 0, 0);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)confirmReset {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:FBPL(@"reset.title")
                                            message:FBPL(@"reset.message")
                                     preferredStyle:UIAlertControllerStyleAlert];
    FBPCenterAlertText(alert);
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel")
                                              style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:FBPL(@"reset.confirm")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        [FBPPrefs.shared resetToDefaults];
        [self.tableView reloadData];
        [FBPToastManager.shared showMessage:FBPL(@"toast.settingsReset") success:YES];
    }]];
    alert.view.tintColor = FBPTintColor();
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearCache {
    [FBPCacheCleaner clearAllCachesWithCompletion:^(unsigned long long bytesFreed) {
        NSString *msg = bytesFreed > 0
            ? [NSString stringWithFormat:@"%@ (%@)", FBPL(@"toast.cacheCleared"), [FBPCacheCleaner formattedByteSize:bytesFreed]]
            : FBPL(@"toast.cacheCleared");
        [FBPToastManager.shared showMessage:msg success:YES];
    }];
}

@end

#pragma mark - A page by its name, for the answers of "Hỏi đáp"

UIViewController *FBPSettingsPage(NSString *name, NSString **title) {
    NSDictionary<NSString *, NSArray *> *own = @{
        @"wall" : @[ @"wall.title", FBPWallpaperController.class ], @"faces" : @[ @"row.faces.title", FBPFacesController.class ],
        @"appicon" : @[ @"row.appicon.title", FBPAppIconController.class ], @"fonts" : @[ @"row.fonts.title", FBPFontController.class ],
        @"feedwords" : @[ @"row.feedwords.title", FBPFeedWordsController.class ], @"book" : @[ @"row.book.title", FBPBookController.class ],
        @"health" : @[ @"row.health.title", FBPHealthController.class ], @"bao-loi" : @[ @"row.report.title", FBPReportController.class ],
    };
    NSArray *one = own[name];
    if (one) { if (title) *title = FBPL(one[0]); return [[one[1] alloc] init]; }
    for (NSDictionary *category in FBPCategories()) {
        if (![category[kRowIcon] isEqualToString:name]) continue;
        if (title) *title = category[kRowTitle];
        return [[FBPSettingsDetailController alloc] initWithCategory:category];
    }
    return nil;
}

#pragma mark - Facebook VN category grid

static NSString *const kTypeGrid = @"pvgrid";
static NSString *const kGridCellIdentifier = @"FBPCategoryGridCell";

static UIColor *FBPGridColor(uint32_t hex, CGFloat alpha) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0 green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0 alpha:alpha];
}

/// One category as a square-ish card: orange icon tile, title, one-line summary.
@interface FBPCategoryTile : UIButton
@property (nonatomic, strong) NSDictionary *category;
@end

@implementation FBPCategoryTile
- (instancetype)initWithCategory:(NSDictionary *)category {
    if ((self = [super initWithFrame:CGRectZero])) {
        _category = category;
        FBPStyleSettingsTile(self,18,FBPGridColor(0x1B1B1F, 1));
        self.layer.cornerRadius = 18;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderColor = FBPGridColor(0x34343C, 1).CGColor;
        self.accessibilityLabel = category[kRowTitle];
        self.accessibilityTraits = UIAccessibilityTraitButton;

        UIView *tile = [[UIView alloc] init];
        tile.userInteractionEnabled = NO;
        tile.translatesAutoresizingMaskIntoConstraints = NO;
        tile.backgroundColor = [FBPTintColor() colorWithAlphaComponent:0.16];
        tile.layer.cornerRadius = 11;
        tile.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:tile];

        UIImageView *glyph = [[UIImageView alloc] initWithImage:FBPSettingsIcon(category[kRowIcon])];
        glyph.translatesAutoresizingMaskIntoConstraints = NO;
        glyph.contentMode = UIViewContentModeScaleAspectFit;
        glyph.tintColor = FBPTintColor();
        [tile addSubview:glyph];

        UILabel *title = [[UILabel alloc] init];
        title.translatesAutoresizingMaskIntoConstraints = NO;
        title.text = category[kRowTitle];
        title.font = FBPFont(15, UIFontWeightSemibold);
        title.textColor = UIColor.whiteColor;
        title.numberOfLines = 2;
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = 0.8;
        [self addSubview:title];

        UILabel *desc = [[UILabel alloc] init];
        desc.translatesAutoresizingMaskIntoConstraints = NO;
        desc.text = category[kRowDesc];
        desc.font = FBPFont(13, UIFontWeightRegular);
        desc.textColor = FBPGridColor(0xA8A8B3, 1);
        desc.numberOfLines = 2;
        [self addSubview:desc];

        [NSLayoutConstraint activateConstraints:@[
            [tile.topAnchor constraintEqualToAnchor:self.topAnchor constant:14],
            [tile.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
            [tile.widthAnchor constraintEqualToConstant:38],
            [tile.heightAnchor constraintEqualToConstant:38],
            [glyph.centerXAnchor constraintEqualToAnchor:tile.centerXAnchor],
            [glyph.centerYAnchor constraintEqualToAnchor:tile.centerYAnchor],
            [glyph.widthAnchor constraintEqualToConstant:20],
            [glyph.heightAnchor constraintEqualToConstant:20],
            [title.topAnchor constraintEqualToAnchor:tile.bottomAnchor constant:12],
            [title.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
            [title.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
            [desc.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3],
            [desc.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
            [desc.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],
            [desc.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-14],
            [self.heightAnchor constraintGreaterThanOrEqualToConstant:136],
        ]];
    }
    return self;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    // A soft spring: in quickly on touch, back with a little bounce on release.
    UIViewPropertyAnimator *spring = [[UIViewPropertyAnimator alloc]
        initWithDuration:highlighted ? 0.18 : 0.42
            dampingRatio:highlighted ? 1.0 : 0.62
              animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.955, 0.955) : CGAffineTransformIdentity;
        if (!self.configuration) self.backgroundColor = highlighted ? FBPGridColor(0x26262C, 1) : FBPGridColor(0x1B1B1F, 1);
    }];
    [spring startAnimation];
    self.layer.borderColor = (highlighted ? [FBPTintColor() colorWithAlphaComponent:0.6]
                                          : FBPGridColor(0x34343C, 1)).CGColor;
}
@end

/// Every category as a two-column grid of tiles, in one table row.
@interface FBPCategoryGridCell : UITableViewCell
@property (nonatomic, copy) void (^onSelect)(NSDictionary *category);
- (void)playEntrance;
- (void)setCategories:(NSArray<NSDictionary *> *)categories;
@end

@implementation FBPCategoryGridCell {
    UIStackView *_rows;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.backgroundView = [[UIView alloc] init];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _rows = [[UIStackView alloc] init];
        _rows.axis = UILayoutConstraintAxisVertical;
        _rows.spacing = 12;
        _rows.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_rows];
        [NSLayoutConstraint activateConstraints:@[
            [_rows.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_rows.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
            [_rows.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_rows.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        ]];
    }
    return self;
}
- (void)setCategories:(NSArray<NSDictionary *> *)categories {
    // Coming back from a page asks for the list again: the same tiles stay, with their glass.
    NSMutableArray<FBPCategoryTile *> *tiles = [NSMutableArray array];
    for (UIStackView *line in _rows.arrangedSubviews)
        for (UIView *tile in line.arrangedSubviews) if ([tile isKindOfClass:FBPCategoryTile.class]) [tiles addObject:(FBPCategoryTile *)tile];
    BOOL same = tiles.count && tiles.count == categories.count;
    for (NSUInteger i = 0; same && i < tiles.count; i++)
        for (NSString *key in @[ kRowTitle, kRowDesc, kRowIcon ]) {
            id was = tiles[i].category[key], now = categories[i][key];
            if (was != now && ![was isEqual:now]) same = NO;
        }
    if (same) {
        for (NSUInteger i = 0; i < tiles.count; i++) [tiles[i] setValue:categories[i] forKey:@"category"];
        return;
    }
    for (UIView *v in _rows.arrangedSubviews) { [_rows removeArrangedSubview:v]; [v removeFromSuperview]; }
    for (NSUInteger i = 0; i < categories.count; i += 2) {
        UIStackView *line = [[UIStackView alloc] init];
        line.axis = UILayoutConstraintAxisHorizontal;
        line.spacing = 12;
        line.distribution = UIStackViewDistributionFillEqually;
        line.alignment = UIStackViewAlignmentFill;
        for (NSUInteger j = i; j < MIN(i + 2, categories.count); j++) {
            FBPCategoryTile *tile = [[FBPCategoryTile alloc] initWithCategory:categories[j]];
            [tile addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
            [line addArrangedSubview:tile];
        }
        if (line.arrangedSubviews.count == 1) [line addArrangedSubview:[[UIView alloc] init]];
        [_rows addArrangedSubview:line];
    }
}
- (void)playEntrance {
    NSUInteger index = 0;
    for (UIStackView *line in _rows.arrangedSubviews) {
        for (UIView *tile in line.arrangedSubviews) {
            if (![tile isKindOfClass:FBPCategoryTile.class]) continue;
            tile.alpha = 0;
            tile.transform = CGAffineTransformMakeTranslation(0, 18);
            [UIView animateWithDuration:0.55 delay:0.05 + 0.045 * index
                 usingSpringWithDamping:0.82 initialSpringVelocity:0.4
                                options:UIViewAnimationOptionAllowUserInteraction
                             animations:^{ tile.alpha = 1; tile.transform = CGAffineTransformIdentity; }
                             completion:nil];
            index++;
        }
    }
}
- (void)tileTapped:(FBPCategoryTile *)tile {
    if (self.onSelect) self.onSelect(tile.category);
}
@end

#pragma mark - Top-level menu

@interface FBPSettingsMenuController : FBPTableController
@end

@implementation FBPSettingsMenuController {
    NSArray<NSDictionary *> *_categories;
    NSArray<NSArray<NSDictionary *> *> *_sections;  // menu sections of rows
    NSString *_query;                               // live search text, empty when idle
    FBPSearchBar *_search;                          // floats over the list, not inside it
    NSArray<NSString *> *_sectionTitles;            // Facebook VN group headers (root only)
    BOOL _gridAnimated;                             // entrance plays once per presentation
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"nav.settings");
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.left"]
                                         style:UIBarButtonItemStylePlain
                                        target:self action:@selector(dismissSettings)];
    self.navigationItem.leftBarButtonItem.tintColor = FBPTintColor();

    UIEdgeInsets insets = self.tableView.contentInset;
    insets.bottom += FBPSearchBar.reservedHeight;
    self.tableView.contentInset = insets;
    self.tableView.verticalScrollIndicatorInsets = insets;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    [self rebuild];
}

/// The bar belongs to the navigation view, not to this screen: a table
/// controller's own view is the table, where a pinned subview is content and
/// scrolls away with it. Installed once the navigation stack exists.
- (void)installSearchBar {
    if (_search) return;
    UIView *host = self.navigationController.view ?: self.view;
    __weak __typeof(self) weakSelf = self;
    _search = [FBPSearchBar barInView:host placeholder:FBPL(@"search.placeholder")];
    _search.onChange = ^(NSString *query) { [weakSelf searchFor:query]; };
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _search.hidden = YES;
}

- (void)dealloc {
    FBPHealthQuiet(NO);                                          // however the page went away, the hooks are counted again
    [_search removeFromSuperview];
}

- (void)searchFor:(NSString *)query {
    if ([query isEqualToString:_query ?: @""]) return;
    _query = query;
    [self rebuild];
    [self.tableView reloadData];
    if (self.tableView.numberOfSections) {
        [self.tableView scrollRectToVisible:CGRectMake(0, 0, 1, 1) animated:NO];
    }
}

/// Every row of every category whose title or description carries the query,
/// each tagged with the page it came from so a tap can land there.
- (void)rebuildSearchResults {
    _sectionTitles = nil;
    NSStringCompareOptions options = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    NSMutableArray *results = [NSMutableArray array];

    for (NSDictionary *category in FBPCategories()) {
        NSString *name = category[kRowTitle];
        if (name.length &&
            [name rangeOfString:_query options:options].location != NSNotFound) {
            [results addObject:@{
                kRowType : kTypeCategory,
                kRowTitle : name,
                kRowDesc : category[kRowDesc] ?: @"",
                kRowIcon : category[kRowIcon] ?: @"gear",
                kRowCategory : category[kRowCategory],
            }];
        }
        for (NSDictionary *section in category[kRowCategory]) {
            for (NSDictionary *row in section[kSecRows]) {
                NSString *title = row[kRowTitle];
                NSString *desc = row[kRowDesc];
                BOOL hit = (title.length &&
                            [title rangeOfString:_query options:options].location != NSNotFound) ||
                           (desc.length &&
                            [desc rangeOfString:_query options:options].location != NSNotFound);
                if (!hit) continue;
                NSMutableDictionary *result = [row mutableCopy];
                result[kRowOwner] = category;
                [results addObject:result];
            }
        }
    }

    _sections = results.count
                    ? @[ results ]
                    : @[ @[ FBPInfoRow(FBPL(@"search.empty"), @"", @"magnifyingglass", nil) ] ];
}

- (void)viewWillAppear:(BOOL)animated {
    FBPHealthQuiet(YES);
    [super viewWillAppear:animated];
    [self installSearchBar];
    _search.hidden = NO;
    [self rebuild];
    [self.tableView reloadData];
}

- (void)rebuild {
    if (_query.length) {
        [self rebuildSearchResults];
        return;
    }
    _categories = FBPCategories();

    NSMutableArray *categoryRows = [NSMutableArray array];
    for (NSDictionary *category in _categories) {
        [categoryRows addObject:@{
            kRowType : kTypeCategory,
            kRowTitle : category[kRowTitle],
            kRowDesc : category[kRowDesc],
            kRowIcon : category[kRowIcon],
            kRowCategory : category[kRowCategory],
        }];
    }

    // Both versions are auto-detected, never hardcoded: Facebook's from the host
    // app's Info.plist (its full FBAppVersion, falling back to the short version),
    // ours from the control file (via the FBP_VERSION macro).
    NSString *fbVersion =
        [NSBundle.mainBundle objectForInfoDictionaryKey:@"FBAppVersion"]
        ?: [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]
        ?: FBPL(@"common.unknown");
    NSString *pvVersion = FBP_VERSION;

    // The system names itself: iOS, iPadOS, visionOS, tvOS. Taking the name
    // from the device rather than writing one in means the row is right on
    // every platform the app runs on, and the value stays just the number
    // instead of repeating the name beside it.
    NSString *osName = UIDevice.currentDevice.systemName ?: FBPL(@"common.unknown");
    NSString *osTitle = [NSString stringWithFormat:FBPL(@"info.osVersion"), osName];
    NSString *osVersion = UIDevice.currentDevice.systemVersion ?: @"";

    _sectionTitles = @[FBPL(@"menu.help"), FBPL(@"menu.new"), FBPL(@"menu.quick"), FBPL(@"menu.features"), FBPL(@"menu.about"), @""];
    NSMutableArray *fresh = [NSMutableArray array];                    // on the front page as a row of its own
    for (NSDictionary *row in categoryRows) if ([row[kRowIcon] isEqualToString:@"wand.and.stars"]) [fresh addObject:row];
    _sections = @[
        // Nobody looks for help at the bottom of a list.
        @[
            FBPActionRow(kActionHelp, FBPL(@"row.help.title"), FBPL(@"row.help.desc"), @"questionmark.circle.fill", NO),
            FBPActionRow(kActionReport, FBPL(@"row.report.title"), FBPL(@"row.report.desc"), @"paperplane.fill", NO),
        ],
        fresh,
        // Facebook VN: the switches people reach for most, right on the front page.
        @[
            FBPSwitchRow(FBPKeyNoAds, FBPL(@"row.noads.title"), nil, @"nosign"),
            FBPSwitchRow(FBPKeyNoRecs, FBPL(@"row.norecs.title"), nil, @"sparkles.rectangle.stack"),
            FBPSwitchRow(FBPKeyAnonymousStories, FBPL(@"row.anonstories.title"), nil, @"eye.slash.fill"),
            FBPSwitchRow(FBPKeyReelsAutoScroll, FBPL(@"row.reelsautoscroll.title"), nil, @"arrow.down.to.line.compact"),
            FBPSwitchRow(FBPKeyBackgroundPlay, FBPL(@"row.bgplay.title"), nil, @"pip.fill"),
        ],
        // Every category as a grid of tiles instead of a list.
        @[ @{ kRowType : kTypeGrid } ],
        // One about card: who made it, where to reach it, and the versions and
        // device a bug report needs.
        @[
            FBPInfoRow(FBPL(@"info.developer"), @"iOSVN", @"people", nil),
            FBPInfoRow(FBPL(@"info.telegramGroup"), @"@ioscrackvn", @"telegram", @"https://t.me/ioscrackvn"),
            // Credit: Facebook VN is a remake of S. SHAJON's Facebook Plus (GPLv3).
            FBPInfoRow(FBPL(@"info.credit"), @"S. SHAJON", @"github", @"https://github.com/shajon-dev/Facebook-Plus"),
            FBPInfoRow(FBPL(@"info.fbPVVersion"), pvVersion, @"logo", nil),
            FBPInfoRow(FBPL(@"info.fbVersion"), fbVersion, @"facebook", nil),
            FBPInfoRow(osTitle, osVersion, @"gear", nil),
            FBPInfoRow(FBPL(@"info.deviceName"), FBPDeviceDisplayName(), @"iphone", nil),
        ],
        // Several options only take effect on a fresh launch, so this sits right
        // under the info cards as the one-tap way to force-close the app.
        @[
            FBPActionRow(kActionSuspend, FBPL(@"row.suspend.title"), FBPL(@"row.suspend.desc"),
                         @"power", NO),
        ],
    ];
}

- (void)dismissSettings {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return (NSInteger)_sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_sections[section].count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = _sections[indexPath.section][indexPath.row];
    if ([row[kRowType] isEqualToString:kTypeGrid]) {
        FBPCategoryGridCell *grid = [tableView dequeueReusableCellWithIdentifier:kGridCellIdentifier];
        if (!grid) grid = [[FBPCategoryGridCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                     reuseIdentifier:kGridCellIdentifier];
        [grid setCategories:_categories];
        __weak __typeof(self) weakSelf = self;
        grid.onSelect = ^(NSDictionary *category) {
            NSDictionary *nav = @{ kRowType : kTypeCategory, kRowTitle : category[kRowTitle],
                                   kRowDesc : category[kRowDesc] ?: @"", kRowIcon : category[kRowIcon],
                                   kRowCategory : category[kRowCategory] };
            [weakSelf.navigationController pushViewController:
                [[FBPSettingsDetailController alloc] initWithCategory:nav] animated:YES];
        };
        if (!_gridAnimated && !UIAccessibilityIsReduceMotionEnabled()) {
            _gridAnimated = YES;
            [grid layoutIfNeeded];
            [grid playEntrance];
        }
        return grid;
    }
    FBPSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellIdentifier forIndexPath:indexPath];
    [self configureCell:cell withRow:row];
    return cell;
}

// Facebook VN: a small title over each group on the front page.
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    NSString *title = section < (NSInteger)_sectionTitles.count ? _sectionTitles[section] : nil;
    if (title.length) return 36;
    return [super tableView:tableView heightForHeaderInSection:section];
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *title = section < (NSInteger)_sectionTitles.count ? _sectionTitles[section] : nil;
    if (!title.length) return [super tableView:tableView viewForHeaderInSection:section];
    UIView *header = [[UIView alloc] init];
    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = title.uppercaseString;
    label.font = FBPFont(13, UIFontWeightBold);
    label.textColor = FBPTintColor();
    [header addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.leadingAnchor constant:4],
        [label.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-8],
    ]];
    return header;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = _sections[indexPath.section][indexPath.row];
    if ([row[kRowType] isEqualToString:kTypeGrid]) return;

    if ([row[kRowType] isEqualToString:kTypeCategory]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:row] animated:YES];
        return;
    }
    // A result that is not a switch is reached on its own page, where the rest
    // of its section gives it context.
    NSDictionary *owner = row[kRowOwner];
    if (owner && ![row[kRowType] isEqualToString:kTypeSwitch]) {
        [self.navigationController pushViewController:
            [[FBPSettingsDetailController alloc] initWithCategory:owner] animated:YES];
        return;
    }
    if ([row[kRowKey] isEqualToString:kActionHelp] || [row[kRowKey] isEqualToString:kActionReport]) {
        [self.navigationController pushViewController:[row[kRowKey] isEqualToString:kActionHelp] ? [FBPHelpController new] : [FBPReportController new] animated:YES];
        return;
    }
    if ([row[kRowKey] isEqualToString:kActionSuspend]) {
        [self suspendApp];
        return;
    }
    NSString *link = row[kRowLink];
    if (link.length) {
        NSURL *url = [NSURL URLWithString:link];
        if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

/// Force-closes Facebook: suspends it to the background (so it animates away
/// like a normal home-button exit rather than vanishing), then terminates the
/// process. Reopening the app from the home screen gives a clean, fresh launch
/// that applies any options which only take effect at startup.
- (void)suspendApp {
    UIApplication *app = UIApplication.sharedApplication;
    if ([app respondsToSelector:@selector(suspend)]) {
        [app performSelector:@selector(suspend)];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ exit(0); });
}

@end

#pragma mark - Public entry

#pragma mark - Facebook VN brand header

/// Logo, name and "Made in Vietnam" line, in the M7C10 / iOSVN palette.
static UIView *FBPBrandHeaderView(CGFloat width) {
    if (width <= 0) width = UIScreen.mainScreen.bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 176)];

    UIImageView *logo = [[UIImageView alloc] initWithImage:
        [[UIImage fbp_imageNamed:@"logo"] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]];
    logo.translatesAutoresizingMaskIntoConstraints = NO;
    logo.contentMode = UIViewContentModeScaleAspectFill;
    logo.layer.cornerRadius = 18;
    logo.layer.cornerCurve = kCACornerCurveContinuous;
    logo.clipsToBounds = YES;
    [header addSubview:logo];

    UILabel *name = [[UILabel alloc] init];
    name.translatesAutoresizingMaskIntoConstraints = NO;
    name.text = @"Facebook VN";
    name.font = FBPFont(24, UIFontWeightBold);
    name.textColor = UIColor.whiteColor;
    [header addSubview:name];

    UILabel *tagline = [[UILabel alloc] init];
    tagline.translatesAutoresizingMaskIntoConstraints = NO;
    tagline.text = FBPL(@"info.tagline");
    tagline.font = FBPFont(13, UIFontWeightMedium);
    tagline.textColor = [UIColor colorWithRed:168.0/255.0 green:168.0/255.0 blue:179.0/255.0 alpha:1.0]; // #A8A8B3
    [header addSubview:tagline];

    // A short orange bar under the name, the M7C10 accent stroke.
    UIView *bar = [[UIView alloc] init];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[(id)[UIColor colorWithRed:1.0 green:163.0/255.0 blue:26.0/255.0 alpha:1.0].CGColor,   // #FFA31A
                        (id)[UIColor colorWithRed:1.0 green:77.0/255.0 blue:0.0 alpha:1.0].CGColor];          // #FF4D00
    gradient.startPoint = CGPointMake(0, 0.5);
    gradient.endPoint = CGPointMake(1, 0.5);
    gradient.frame = CGRectMake(0, 0, 44, 4);
    gradient.cornerRadius = 2;
    [bar.layer addSublayer:gradient];
    [header addSubview:bar];

    [NSLayoutConstraint activateConstraints:@[
        [logo.topAnchor constraintEqualToAnchor:header.topAnchor constant:14],
        [logo.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [logo.widthAnchor constraintEqualToConstant:76],
        [logo.heightAnchor constraintEqualToConstant:76],
        [name.topAnchor constraintEqualToAnchor:logo.bottomAnchor constant:12],
        [name.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [bar.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:6],
        [bar.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [bar.widthAnchor constraintEqualToConstant:44],
        [bar.heightAnchor constraintEqualToConstant:4],
        [tagline.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:8],
        [tagline.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
    ]];
    return header;
}

@implementation FBPSettingsController

+ (void)presentFromViewController:(UIViewController *)viewController {
    UIViewController *host = viewController ?: [FBPSheetPresenter topViewController];
    while (host.presentedViewController) host = host.presentedViewController;
    if (!host) return;

    FBPSettingsMenuController *menu = [[FBPSettingsMenuController alloc] init];
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:menu];
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    // Paint the container black up front so the panel slides in already-dark —
    // otherwise the cards appear a frame before the background fills in.
    navigation.view.backgroundColor = FBPPanelColor();
    FBPHealthQuiet(YES);
    [host presentViewController:navigation animated:YES completion:nil];
}

@end


/// Facebook VN: the hero at the top of each settings page — a large orange
/// disc, the page name in big type and one line on what lives there.
static UIView *FBPDetailHeroView(CGFloat width, NSString *icon, NSString *title, NSString *summary) {
    if (width <= 0) width = UIScreen.mainScreen.bounds.size.width;
    UIView *hero = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 150)];

    UIView *disc = [[UIView alloc] init];
    disc.translatesAutoresizingMaskIntoConstraints = NO;
    disc.layer.cornerRadius = 28;
    CAGradientLayer *g = [CAGradientLayer layer];
    g.frame = CGRectMake(0, 0, 56, 56);
    g.cornerRadius = 28;
    g.colors = @[ (id)[UIColor colorWithRed:1.0 green:0.55 blue:0.20 alpha:1].CGColor,
                  (id)[UIColor colorWithRed:0.93 green:0.30 blue:0.05 alpha:1].CGColor ];
    g.startPoint = CGPointMake(0, 0);
    g.endPoint = CGPointMake(1, 1);
    [disc.layer addSublayer:g];
    disc.layer.shadowColor = FBPTintColor().CGColor;
    disc.layer.shadowOpacity = 0.35;
    disc.layer.shadowRadius = 14;
    disc.layer.shadowOffset = CGSizeMake(0, 6);
    [hero addSubview:disc];

    UIImageView *glyph = [[UIImageView alloc] initWithImage:
        [FBPSettingsIcon(icon ?: @"setting") imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    glyph.tintColor = UIColor.whiteColor;
    glyph.contentMode = UIViewContentModeScaleAspectFit;
    glyph.translatesAutoresizingMaskIntoConstraints = NO;
    [disc addSubview:glyph];

    UILabel *name = [[UILabel alloc] init];
    name.text = title;
    name.font = FBPFont(26, UIFontWeightBold);
    name.textColor = UIColor.whiteColor;
    name.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:name];

    UILabel *line = [[UILabel alloc] init];
    line.text = summary;
    line.font = FBPFont(14, UIFontWeightRegular);
    line.textColor = UIColor.secondaryLabelColor;
    line.numberOfLines = 2;
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [hero addSubview:line];

    [NSLayoutConstraint activateConstraints:@[
        [disc.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:22],
        [disc.topAnchor constraintEqualToAnchor:hero.topAnchor constant:14],
        [disc.widthAnchor constraintEqualToConstant:56],
        [disc.heightAnchor constraintEqualToConstant:56],
        [glyph.centerXAnchor constraintEqualToAnchor:disc.centerXAnchor],
        [glyph.centerYAnchor constraintEqualToAnchor:disc.centerYAnchor],
        [glyph.widthAnchor constraintEqualToConstant:26],
        [glyph.heightAnchor constraintEqualToConstant:26],
        [name.leadingAnchor constraintEqualToAnchor:disc.leadingAnchor],
        [name.trailingAnchor constraintLessThanOrEqualToAnchor:hero.trailingAnchor constant:-22],
        [name.topAnchor constraintEqualToAnchor:disc.bottomAnchor constant:12],
        [line.leadingAnchor constraintEqualToAnchor:disc.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-22],
        [line.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:4],
    ]];
    return hero;
}
