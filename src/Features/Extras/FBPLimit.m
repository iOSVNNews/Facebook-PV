// How long Facebook was open today, and a word when the time set for a day is over. Counted on this
// phone only, while the app is in front.
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPWallpaper.h"

static NSString *const kUse = @"FBPVUse";
static double since, unsaved;
static NSString *freeOn;                          // the day somebody said "not today" on
static double more;                               // seconds added today
static NSString *moreOn;

static NSString *dayName(NSInteger ago) {
    static NSDateFormatter *form;
    if (!form) { form = [NSDateFormatter new]; form.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; form.dateFormat = @"yyyyMMdd"; }
    NSDate *date = [NSCalendar.currentCalendar dateByAddingUnit:NSCalendarUnitDay value:-ago toDate:NSDate.date options:0];
    return [form stringFromDate:date];
}
double FBPUsed(NSInteger ago) {
    double kept = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kUse][dayName(ago)] doubleValue];
    return ago ? kept : kept + unsaved + (since > 0 ? CACurrentMediaTime() - since : 0);
}
static void keep(void) {
    if (since > 0) { unsaved += CACurrentMediaTime() - since; since = CACurrentMediaTime(); }
    if (unsaved < 1) return;
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kUse] ?: @{} mutableCopy];
    NSString *today = dayName(0);
    all[today] = @([all[today] doubleValue] + unsaved);
    unsaved = 0;
    if (all.count > 40) for (NSString *day in [[all.allKeys sortedArrayUsingSelector:@selector(compare:)] subarrayWithRange:NSMakeRange(0,all.count - 30)]) [all removeObjectForKey:day];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kUse];
}
static NSString *spoken(double seconds) {
    NSInteger minutes = (NSInteger)(seconds / 60);
    return minutes < 60 ? [NSString stringWithFormat:FBPL(@"limit.minutes"),(long)minutes] : [NSString stringWithFormat:FBPL(@"limit.hours"),(long)(minutes / 60),(long)(minutes % 60)];
}
static void check(void) {
    NSInteger minutes = [FBPPrefs.shared stringForKey:FBPKeyLimit].integerValue;
    NSString *today = dayName(0);
    if (minutes <= 0 || [freeOn isEqual:today] || FBPLocked() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (![moreOn isEqual:today]) more = 0;
    double used = FBPUsed(0);
    if (used < minutes * 60 + more) return;
    UIViewController *page = FBPTopPage();
    if (!page || [page isKindOfClass:UIAlertController.class] || page.isBeingPresented || page.isBeingDismissed) return;      // at the next look
    UIAlertController *word = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:FBPL(@"limit.over"),spoken(used)] message:FBPL(@"limit.over.note") preferredStyle:UIAlertControllerStyleAlert];
    [word addAction:[UIAlertAction actionWithTitle:FBPL(@"limit.leave") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
        moreOn = today; more = MAX(0,FBPUsed(0) - minutes * 60) + 60;        // it says so again a minute into the next visit
        SEL suspend = NSSelectorFromString(@"suspend");
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
        if ([UIApplication.sharedApplication respondsToSelector:suspend]) [UIApplication.sharedApplication performSelector:suspend];
#pragma clang diagnostic pop
    }]];
    [word addAction:[UIAlertAction actionWithTitle:FBPL(@"limit.more") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) { moreOn = today; more = MAX(0,FBPUsed(0) - minutes * 60) + 600; }]];
    [word addAction:[UIAlertAction actionWithTitle:FBPL(@"limit.free") style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *x) { freeOn = today; }]];
    [page presentViewController:word animated:YES completion:nil];
}
void FBPLimitStart(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { if (since <= 0) since = CACurrentMediaTime(); }];
    [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { keep(); since = 0; }];
    NSTimer *clock = [NSTimer timerWithTimeInterval:20 repeats:YES block:^(__unused NSTimer *t) { if (since > 0) { keep(); check(); FBPHealthNote(FBPKeyLimit,YES,@"đang đếm thời gian"); } }];
    clock.tolerance = 5;
    [NSRunLoop.mainRunLoop addTimer:clock forMode:NSRunLoopCommonModes];
}

@implementation FBPLimitController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
+ (NSArray<NSString *> *)choices { return @[@"off",@"15",@"30",@"45",@"60",@"90",@"120",@"180"]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.limit.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = 56;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? (NSInteger)self.class.choices.count : 7; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return FBPL(section ? @"limit.note" : @"limit.counted"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"row"];
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.font = FBPFont(18,path.section || path.row ? UIFontWeightRegular : UIFontWeightSemibold); cell.textLabel.textColor = UIColor.labelColor;
    cell.detailTextLabel.font = FBPFont(18,UIFontWeightRegular); cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.text = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = path.section ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    if (path.section == 0) {
        static NSDateFormatter *form;
        if (!form) form = [NSDateFormatter new];
        NSString *language = [FBPPrefs.shared stringForKey:FBPKeyLanguage];
        form.locale = [NSLocale localeWithLocaleIdentifier:language.length ? language : @"en"];
        [form setLocalizedDateFormatFromTemplate:@"EEEEdM"];
        cell.textLabel.text = path.row ? [form stringFromDate:[NSCalendar.currentCalendar dateByAddingUnit:NSCalendarUnitDay value:-path.row toDate:NSDate.date options:0]] : FBPL(@"limit.today");
        cell.detailTextLabel.text = spoken(FBPUsed(path.row));
        return cell;
    }
    NSString *choice = self.class.choices[path.row], *now = [FBPPrefs.shared stringForKey:FBPKeyLimit] ?: @"off";
    cell.textLabel.text = [choice isEqual:@"off"] ? FBPL(@"extras.off") : spoken(choice.integerValue * 60);
    cell.accessoryType = [choice isEqual:now] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!path.section) return;
    [FBPPrefs.shared setString:self.class.choices[path.row] forKey:FBPKeyLimit];
    [FBPPrefs.shared commit];
    freeOn = nil;
    [table reloadData];
}
@end
