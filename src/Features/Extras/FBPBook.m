// The comments under one's own posts, written down as they are read. A comment that is taken back
// or changed later is still here in the words it had. Only posts of the account itself: what
// people write to each other elsewhere is none of the mod's business. Kept on this phone, off
// until switched on.
//
// Verified in build 591: FBCommentStreamRootComponentModel -feedbackFromListeningController, a
// model with owningProfile; a row is laid out as a name with the identifier comment-author-name
// and the words right under it, at the same left edge.
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPField.h"
#import "FBPPrefs.h"
#import "FBPResources.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <objc/message.h>

extern id FBPCurrentSession(void);
static NSMutableDictionary<NSString *,NSMutableDictionary *> *book;       // main thread
static NSMutableDictionary<NSString *,NSNumber *> *opened;                // when a post was last looked at
static NSString *post;                                                    // the one on the screen, when it is one's own; locked
static dispatch_queue_t pen(void) { static dispatch_queue_t q; static dispatch_once_t once; dispatch_once(&once,^{ q = dispatch_queue_create("com.iosvn.pv.book",DISPATCH_QUEUE_SERIAL); }); return q; }
static NSURL *file(void) {
    NSURL *home = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    [NSFileManager.defaultManager createDirectoryAtURL:home withIntermediateDirectories:YES attributes:nil error:nil];
    return [home URLByAppendingPathComponent:@"FBPVBook.json"];
}
static void bring(void) {
    if (book) return;
    book = [NSMutableDictionary dictionary]; opened = [NSMutableDictionary dictionary];
    NSData *data = [NSData dataWithContentsOfURL:file()];
    NSDictionary *all = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    if (![all isKindOfClass:NSDictionary.class]) return;
    if ([all[@"rows"] isKindOfClass:NSDictionary.class]) book = [all[@"rows"] mutableCopy];
    if ([all[@"posts"] isKindOfClass:NSDictionary.class]) opened = [all[@"posts"] mutableCopy];
}
static void put(void) {
    if (book.count > 4000) {
        NSArray *old = [book keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"last"] compare:b[@"last"]]; }];
        [book removeObjectsForKeys:[old subarrayWithRange:NSMakeRange(0,book.count - 3500)]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{ @"rows":book, @"posts":opened } options:0 error:nil];
    NSURL *to = file();
    dispatch_async(pen(),^{ [data writeToURL:to options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]; });
}
NSUInteger FBPBookCount(void) { bring(); return book.count; }

void FBPBookModel(id model) {
    if (!FBPEnabled(FBPKeyBook)) return;
    static SEL own; static dispatch_once_t once;
    dispatch_once(&once,^{ own = NSSelectorFromString(@"loggedInAccountID"); });
    id session = FBPCurrentSession(), me = [session respondsToSelector:own] ? ((id (*)(id,SEL))objc_msgSend)(session,own) : nil;
    id feedback = FBPField(model,@"feedbackFromListeningController"), owner = FBPField(feedback,@"owningProfile");
    id who = FBPField(owner,@"graphQLID") ?: FBPField(owner,@"id"), mark = FBPField(feedback,@"graphQLID") ?: FBPField(feedback,@"id");
    BOOL mine = [who isKindOfClass:NSString.class] && [me isKindOfClass:NSString.class] && [who isEqual:me];
    if (!who) FBPHealthNote(FBPKeyBook,NO,feedback ? [@"không đọc được chủ bài ở " stringByAppendingString:NSStringFromClass([feedback class])] : @"trang bình luận không có dữ liệu bài");
    else FBPHealthNote(FBPKeyBook,YES,mine ? @"đang xem bài của mình" : @"bài của người khác, không ghi");
    @synchronized (NSURL.class) { post = mine ? ([mark isKindOfClass:NSString.class] ? [mark copy] : @"?") : nil; }
}

static NSString *said(UIView *v) {
    static SEL rich; static dispatch_once_t once;
    dispatch_once(&once,^{ rich = NSSelectorFromString(@"attributedString"); });
    id text = [v respondsToSelector:rich] ? ((id (*)(id,SEL))objc_msgSend)(v,rich) : nil;
    if ([text isKindOfClass:NSAttributedString.class]) text = [text string];
    if (![text isKindOfClass:NSString.class]) return nil;
    NSString *clean = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return clean.length ? clean : nil;
}
static void find(UIView *v, NSMutableArray<UIView *> *names, NSMutableArray<UIView *> *texts, int depth) {
    if (v.hidden || depth > 60) return;
    if ([NSStringFromClass(v.class) containsString:@"RichText"]) { [[v.accessibilityIdentifier isEqual:@"comment-author-name"] ? names : texts addObject:v]; return; }
    for (UIView *sub in v.subviews) find(sub,names,texts,depth + 1);
}
static void readRows(UIView *root) {
    NSString *now; @synchronized (NSURL.class) { now = post; }
    if (!now || !root.window) return;
    bring();
    NSMutableArray<UIView *> *names = [NSMutableArray array], *texts = [NSMutableArray array];
    find(root,names,texts,0);
    double time = floor(NSDate.date.timeIntervalSince1970);
    for (UIView *name in names) {
        CGRect at = [name convertRect:name.bounds toView:root];
        NSString *who = said(name), *what = nil;
        for (UIView *text in texts) {
            CGRect box = [text convertRect:text.bounds toView:root];
            if (fabs(box.origin.x - at.origin.x) < 2.5 && box.origin.y >= CGRectGetMaxY(at) - 2 && box.origin.y <= CGRectGetMaxY(at) + 6) { what = said(text); break; }
        }
        if (!who || !what || what.length > 8000) continue;
        NSString *key = [NSString stringWithFormat:@"%@|%@|%@",now,who,what];
        NSMutableDictionary *row = book[key];
        if (!row) { row = book[key] = [@{ @"post":now, @"who":who, @"what":what, @"first":@(time) } mutableCopy]; }
        row[@"last"] = @(time);
    }
    if (!names.count) return;
    FBPHealthNote(FBPKeyBook,YES,[NSString stringWithFormat:@"trong sổ có %lu bình luận",(unsigned long)book.count]);
    opened[now] = @(time);
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ waiting = NO; put(); });
}
void FBPBookRows(UIViewController *page) {
    if (!FBPEnabled(FBPKeyBook) || !NSThread.isMainThread) return;
    { NSString *now; @synchronized (NSURL.class) { now = post; } if (!now) return; }
    static BOOL waiting;
    if (waiting) return;
    waiting = YES;
    __weak UIViewController *weak = page;
    // Many rows come at once, and their words a moment after them.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.7 * NSEC_PER_SEC)),dispatch_get_main_queue(),^{ waiting = NO; if (weak.viewIfLoaded) readRows(weak.view); });
}

@implementation FBPBookController {
    NSArray<NSDictionary *> *_list;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)refill {
    bring();
    _list = [book.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL p = [self gone:a], q = [self gone:b];
        return p != q ? (p ? NSOrderedAscending : NSOrderedDescending) : [b[@"first"] compare:a[@"first"]];
    }];
    [self.tableView reloadData];
}
// The post was opened again later and this one did not come up. It may be gone, or only further down.
- (BOOL)gone:(NSDictionary *)row { return [opened[row[@"post"]] doubleValue] - [row[@"last"] doubleValue] > 120; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.book.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 84;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemTrash target:self action:@selector(askToEmpty)];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); [self refill]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? (NSInteger)_list.count : 1; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section ? (_list.count ? nil : FBPL(@"book.empty")) : FBPL(@"book.note"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    cell.backgroundColor = FBPCardColor(); cell.accessoryView = nil;
    cell.textLabel.font = FBPFont(18,path.section ? UIFontWeightRegular : UIFontWeightSemibold); cell.textLabel.textColor = UIColor.labelColor; cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.font = FBPFont(15,UIFontWeightRegular); cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.numberOfLines = 2; cell.detailTextLabel.text = nil;
    cell.selectionStyle = path.section ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    if (!path.section) {
        cell.textLabel.text = FBPL(@"book.on");
        UISwitch *on = [UISwitch new];
        on.onTintColor = FBPTintColor(); on.on = FBPEnabled(FBPKeyBook); on.accessibilityLabel = cell.textLabel.text;
        [on addTarget:self action:@selector(turn:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = on;
        return cell;
    }
    NSDictionary *row = _list[path.row];
    static NSDateFormatter *form;
    if (!form) { form = [NSDateFormatter new]; form.dateFormat = @"HH:mm d/M"; }
    NSString *when = [form stringFromDate:[NSDate dateWithTimeIntervalSince1970:[row[@"first"] doubleValue]]];
    cell.textLabel.text = [NSString stringWithFormat:@"%@: %@",row[@"who"],row[@"what"]];
    BOOL gone = [self gone:row];
    cell.detailTextLabel.text = [NSString stringWithFormat:FBPL(gone ? @"book.gone" : @"book.seen"),when];
    if (gone) cell.detailTextLabel.textColor = FBPTintColor();
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)turn:(UISwitch *)on { [FBPPrefs.shared setBool:on.on forKey:FBPKeyBook]; [FBPPrefs.shared commit]; }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!path.section) return;
    UIPasteboard.generalPasteboard.string = _list[path.row][@"what"];
    [FBPToastManager.shared showMessage:FBPL(@"reader.copied") success:YES];
}
- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return path.section == 1; }
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || !path.section) return;
    NSDictionary *row = _list[path.row];
    [book removeObjectsForKeys:[book allKeysForObject:(NSMutableDictionary *)row]];
    put(); [self refill];
}
- (void)askToEmpty {
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:FBPL(@"book.clear") message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"book.clear.yes") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) { [book removeAllObjects]; [opened removeAllObjects]; put(); [self refill]; }]];
    [self presentViewController:ask animated:YES completion:nil];
}
@end
