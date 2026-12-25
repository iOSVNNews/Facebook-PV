#import "FBPHelp.h"
#import "FBPExtras.h"
#import "FBPHealth.h"
#import "FBPPrefs.h"
#import "FBPRemoteText.h"
#import "FBPV.h"
#import "FBPResources.h"
#import "FBPScreens.h"
#import "FBPToast.h"
#import "FBPTrace.h"
#import "FBPWallpaper.h"
#import <sys/utsname.h>

__asm__(".section __DATA,__fbphelp\n.p2align 4\n.globl _fbp_help\n_fbp_help:\n.incbin \"" FBP_HELP "\"\n.globl _fbp_help_end\n_fbp_help_end:\n.byte 0\n.text\n");
extern const unsigned char fbp_help[], fbp_help_end[];

static NSString *const kReportTo = @"https://v.iosvn.com.vn/bao-loi";
static NSString *const kChannel = @"https://t.me/ioscrackvn";

static NSArray<NSDictionary *> *answers(void) {
    static NSArray *all; static dispatch_once_t once;
    dispatch_once(&once,^{
        NSData *data = [NSData dataWithBytesNoCopy:(void *)fbp_help length:(NSUInteger)(fbp_help_end - fbp_help) freeWhenDone:NO];
        id list = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        all = [list isKindOfClass:NSArray.class] ? list : @[];
    });
    if ([[FBPPrefs.shared stringForKey:FBPKeyLanguage] isEqualToString:@"vi"]) return FBPRemoteAnswers(all);
    NSMutableArray *english = [NSMutableArray array];
    for (NSDictionary *one in FBPRemoteAnswers(all)) {
        NSMutableDictionary *turned = [one mutableCopy];
        turned[@"nhom"] = one[@"group"] ?: one[@"nhom"]; turned[@"hoi"] = one[@"ask"] ?: one[@"hoi"]; turned[@"dap"] = one[@"answer"] ?: one[@"dap"]; turned[@"tu"] = one[@"find"] ?: @"";
        [english addObject:turned];
    }
    return english;
}
// "Đứng máy" is found by "dung may".
static NSString *fold(NSString *text) {
    NSString *flat = [(text ?: @"").lowercaseString stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSCaseInsensitiveSearch locale:[NSLocale localeWithLocaleIdentifier:@"vi"]];
    return [flat stringByReplacingOccurrencesOfString:@"đ" withString:@"d"];
}
static void dress(UITableViewController *page) {
    page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    page.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    page.view.tintColor = FBPTintColor();
    page.tableView.backgroundColor = FBPPanelColor();
    page.tableView.rowHeight = UITableViewAutomaticDimension; page.tableView.estimatedRowHeight = 60;
    page.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
}
static UITableViewCell *rowIn(UITableView *table, NSString *title, NSString *detail, NSString *sign, UIColor *tint) {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"row"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.font = FBPFont(18,UIFontWeightSemibold); cell.textLabel.textColor = UIColor.labelColor; cell.textLabel.numberOfLines = 0; cell.textLabel.text = title;
    cell.detailTextLabel.font = FBPFont(17,UIFontWeightRegular); cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.numberOfLines = 0; cell.detailTextLabel.text = detail;
    cell.imageView.image = [UIImage fbp_symbolNamed:sign size:22]; cell.imageView.tintColor = tint ?: FBPTintColor();
    cell.accessoryType = UITableViewCellAccessoryNone;
    return cell;
}

#pragma mark - Hỏi đáp

@interface FBPHelpController () <UISearchResultsUpdating>
@end
@implementation FBPHelpController {
    UISearchController *_search;
    NSArray<NSString *> *_groups;
    NSArray<NSArray<NSDictionary *> *> *_rows;    // a question, or @{ @"page": … } right under the open one
    NSString *_open;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.help.title");
    dress(self);
    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.obscuresBackgroundDuringPresentation = NO; _search.searchResultsUpdater = self;
    _search.searchBar.placeholder = FBPL(@"help.search");
    self.navigationItem.searchController = _search; self.navigationItem.hidesSearchBarWhenScrolling = NO;
    [self refill];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (void)updateSearchResultsForSearchController:(UISearchController *)search { [self refill]; [self.tableView reloadData]; }
- (void)refill {
    NSMutableArray *words = [[fold(_search.searchBar.text) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet] mutableCopy];
    [words removeObject:@""];
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    NSMutableArray<NSMutableArray *> *rows = [NSMutableArray array];
    NSMutableArray *best = [NSMutableArray array], *rest = [NSMutableArray array];
    for (NSDictionary *one in answers()) {
        NSString *title = fold([NSString stringWithFormat:@"%@ %@",one[@"hoi"],one[@"tu"] ?: @""]), *all = [title stringByAppendingString:fold(one[@"dap"])];
        BOOL inTitle = YES, inAll = YES;
        for (NSString *word in words) { inTitle &= [title containsString:word]; inAll &= [all containsString:word]; }
        if (inTitle) [best addObject:one]; else if (inAll) [rest addObject:one];
    }
    for (NSDictionary *one in [best arrayByAddingObjectsFromArray:rest]) {
        NSString *group = words.count ? @"" : one[@"nhom"];
        NSUInteger at = [groups indexOfObject:group];
        if (at == NSNotFound) { at = groups.count; [groups addObject:group]; [rows addObject:[NSMutableArray array]]; }
        [rows[at] addObject:one];
        NSString *title = nil;
        if ([one[@"hoi"] isEqual:_open] && one[@"trang"] && FBPSettingsPage(one[@"trang"],&title)) [rows[at] addObject:@{ @"page":one[@"trang"], @"title":title ?: @"" }];
    }
    _groups = groups; _rows = rows;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return (NSInteger)_groups.count + 1; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section < (NSInteger)_rows.count ? (NSInteger)_rows[section].count : 2; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return section < (NSInteger)_groups.count ? (_groups[section].length ? _groups[section] : nil) : FBPL(_groups.count ? @"help.still" : @"help.none"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section >= (NSInteger)_rows.count) {
        UITableViewCell *cell = path.row ? rowIn(table,FBPL(@"help.telegram"),nil,@"bubble.left.and.bubble.right.fill",nil) : rowIn(table,FBPL(@"row.report.title"),FBPL(@"row.report.desc"),@"paperplane.fill",nil);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    NSDictionary *one = _rows[path.section][path.row];
    if (one[@"page"]) {
        UITableViewCell *cell = rowIn(table,[NSString stringWithFormat:FBPL(@"help.open"),one[@"title"]],nil,@"arrow.right.circle.fill",UIColor.systemGreenColor);
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    BOOL open = [one[@"hoi"] isEqual:_open];
    return rowIn(table,one[@"hoi"],open ? one[@"dap"] : nil,open ? @"chevron.down.circle.fill" : @"questionmark.circle",open ? nil : UIColor.secondaryLabelColor);
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section >= (NSInteger)_rows.count) {
        if (path.row) [UIApplication.sharedApplication openURL:[NSURL URLWithString:kChannel] options:@{} completionHandler:nil];
        else [self.navigationController pushViewController:[FBPReportController new] animated:YES];
        return;
    }
    NSDictionary *one = _rows[path.section][path.row];
    if (one[@"page"]) {
        UIViewController *page = FBPSettingsPage(one[@"page"],NULL);
        if (page) [self.navigationController pushViewController:page animated:YES];
        return;
    }
    _open = [one[@"hoi"] isEqual:_open] ? nil : one[@"hoi"];
    [self refill];
    [table reloadData];
}
@end

#pragma mark - Báo lỗi

@interface FBPReportReadPage : UIViewController
@property(nonatomic,copy) NSString *words;
@end
@implementation FBPReportReadPage
- (void)loadView {
    UITextView *text = [UITextView new];
    text.editable = NO; text.backgroundColor = FBPPanelColor(); text.textColor = UIColor.whiteColor;
    text.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular]; text.textContainerInset = UIEdgeInsetsMake(16,12,16,12);
    text.text = _words;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view = text;
}
@end

static NSString *lastOf(NSString *text, NSUInteger most) {
    return text.length <= most ? text : [text substringFromIndex:[text rangeOfComposedCharacterSequenceAtIndex:text.length - most].location];
}
static NSString *firstOf(NSString *text, NSUInteger most) {
    return text.length <= most ? text : [text substringToIndex:[text rangeOfComposedCharacterSequenceAtIndex:most].location];
}

// Asking for them starts them afresh, and somebody may open this page twice before sending.
static NSString *screensSoFar(void) {
    static NSString *kept;
    kept = lastOf([kept ?: @"" stringByAppendingString:FBPScreensText() ?: @""],30000);
    return kept;
}

@interface FBPReportController () <UITextViewDelegate>
@end
@implementation FBPReportController {
    NSArray<NSString *> *_kinds;                 // one tap says what is wrong
    NSMutableIndexSet *_picked;
    UITableViewCell *_wordsCell, *_contactCell;
    UITextView *_words;
    UILabel *_hint;
    UITextField *_contact;
    NSString *_log;
    BOOL _busy;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = FBPL(@"row.report.title");
    dress(self);
    _kinds = [FBPL(@"report.kinds") componentsSeparatedByString:@"|"];
    _picked = [NSMutableIndexSet indexSet];

    _wordsCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    _wordsCell.selectionStyle = UITableViewCellSelectionStyleNone; _wordsCell.backgroundColor = FBPCardColor();
    _words = [UITextView new];
    _words.backgroundColor = UIColor.clearColor; _words.textColor = UIColor.whiteColor; _words.font = FBPFont(18,UIFontWeightRegular); _words.delegate = self;
    _words.translatesAutoresizingMaskIntoConstraints = NO;
    _hint = [UILabel new];
    _hint.text = FBPL(@"report.hint"); _hint.font = _words.font; _hint.textColor = UIColor.tertiaryLabelColor; _hint.numberOfLines = 0; _hint.translatesAutoresizingMaskIntoConstraints = NO;
    [_wordsCell.contentView addSubview:_words]; [_wordsCell.contentView addSubview:_hint];
    UIView *in = _wordsCell.contentView;
    [NSLayoutConstraint activateConstraints:@[[_words.topAnchor constraintEqualToAnchor:in.topAnchor constant:6],[_words.bottomAnchor constraintEqualToAnchor:in.bottomAnchor constant:-6],
        [_words.leadingAnchor constraintEqualToAnchor:in.leadingAnchor constant:12],[_words.trailingAnchor constraintEqualToAnchor:in.trailingAnchor constant:-12],[_words.heightAnchor constraintEqualToConstant:110],
        [_hint.topAnchor constraintEqualToAnchor:_words.topAnchor constant:8],[_hint.leadingAnchor constraintEqualToAnchor:_words.leadingAnchor constant:5],[_hint.trailingAnchor constraintEqualToAnchor:_words.trailingAnchor constant:-5]]];

    _contactCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    _contactCell.selectionStyle = UITableViewCellSelectionStyleNone; _contactCell.backgroundColor = FBPCardColor();
    _contact = [UITextField new];
    _contact.textColor = UIColor.whiteColor; _contact.font = FBPFont(18,UIFontWeightRegular); _contact.placeholder = FBPL(@"report.contact");
    _contact.autocorrectionType = UITextAutocorrectionTypeNo; _contact.autocapitalizationType = UITextAutocapitalizationTypeNone; _contact.returnKeyType = UIReturnKeyDone;
    [_contact addTarget:_contact action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    _contact.translatesAutoresizingMaskIntoConstraints = NO;
    [_contactCell.contentView addSubview:_contact];
    in = _contactCell.contentView;
    [NSLayoutConstraint activateConstraints:@[[_contact.topAnchor constraintEqualToAnchor:in.topAnchor],[_contact.bottomAnchor constraintEqualToAnchor:in.bottomAnchor],
        [_contact.leadingAnchor constraintEqualToAnchor:in.leadingAnchor constant:17],[_contact.trailingAnchor constraintEqualToAnchor:in.trailingAnchor constant:-17],[_contact.heightAnchor constraintGreaterThanOrEqualToConstant:52]]];

    // What each feature did comes from the settings, on this thread; the long log is read aside.
    NSString *health = lastOf(FBPHealthText() ?: @"",20000), *screens = screensSoFar();
    __weak FBPReportController *weak = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSString *all = nil;
        @autoreleasepool { all = [NSString stringWithFormat:@"%@\n%@\n%@",health,lastOf(FBPLogExportText() ?: @"",70000),screens]; }
        dispatch_async(dispatch_get_main_queue(),^{ FBPReportController *me = weak; if (me) { me->_log = all; [me again]; } });
    });
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (void)again { [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationNone]; }
- (void)textViewDidChange:(UITextView *)view { _hint.hidden = view.text.length > 0; }
- (NSString *)said {
    NSMutableArray *all = [NSMutableArray array];
    [_picked enumerateIndexesUsingBlock:^(NSUInteger i, __unused BOOL *stop) { [all addObject:self->_kinds[i]]; }];
    NSString *own = [_words.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet], *kinds = [all componentsJoinedByString:@", "];
    return firstOf(!own.length ? kinds : !kinds.length ? own : [NSString stringWithFormat:@"%@\n%@",kinds,own],1500);
}
// All of it, as it goes out: shown before sending, nothing is added afterwards.
- (NSDictionary *)report {
    struct utsname name;
    return @{ @"app":@"facebook", @"ban":FBP_VERSION, @"may":uname(&name) ? @"?" : (@(name.machine) ?: @"?"), @"ios":UIDevice.currentDevice.systemVersion ?: @"?",
        @"goc":[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?", @"mo_ta":[self said],
        @"lien_he":firstOf([_contact.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"",60), @"nhat_ky":_log ?: @"" };
}
- (NSString *)readable {
    NSDictionary *r = [self report];
    return [NSString stringWithFormat:@"Facebook VN %@ · Facebook %@ · iOS %@ · %@\n\nMô tả: %@\nLiên hệ: %@\n\n%@",r[@"ban"],r[@"goc"],r[@"ios"],r[@"may"],
        [r[@"mo_ta"] length] ? r[@"mo_ta"] : @"(trống)",[r[@"lien_he"] length] ? r[@"lien_he"] : @"(không để lại)",r[@"nhat_ky"]];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? 2 : (NSInteger)_kinds.count; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return FBPL((@[@"report.what",@"report.more",@"report.go"][section])); }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section == 2 ? FBPL(@"report.note") : nil; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) {
        BOOL on = [_picked containsIndex:(NSUInteger)path.row];
        return rowIn(table,_kinds[path.row],nil,on ? @"checkmark.circle.fill" : @"circle",on ? nil : UIColor.tertiaryLabelColor);
    }
    if (path.section == 1) return path.row ? _contactCell : _wordsCell;
    if (path.row) return rowIn(table,FBPL(_busy ? @"report.sending" : @"report.send"),nil,@"paperplane.fill",nil);
    return rowIn(table,FBPL(@"report.look"),_log ? nil : FBPL(@"report.reading"),@"eye.fill",UIColor.secondaryLabelColor);
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        NSUInteger i = (NSUInteger)path.row;
        if ([_picked containsIndex:i]) [_picked removeIndex:i]; else [_picked addIndex:i];
        [table reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    if (path.section != 2) return;
    [self.view endEditing:YES];
    if (!_log) { [FBPToastManager.shared showMessage:FBPL(@"report.reading") success:NO]; return; }
    if (path.row) { [self send]; return; }
    FBPReportReadPage *page = [FBPReportReadPage new];
    page.title = FBPL(@"report.look"); page.words = [self readable];
    [self.navigationController pushViewController:page animated:YES];
}
- (void)send {
    if (_busy) return;
    if ([self said].length < 5) { [FBPToastManager.shared showMessage:FBPL(@"report.empty") success:NO]; return; }
    NSData *body = [NSJSONSerialization dataWithJSONObject:[self report] options:0 error:nil];
    if (!body) return;
    _busy = YES; [self again];
    NSMutableURLRequest *ask = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kReportTo] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30];
    ask.HTTPMethod = @"POST";
    [ask setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [ask setValue:@"Facebook-iOSVN" forHTTPHeaderField:@"User-Agent"];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    [[session uploadTaskWithRequest:ask fromData:body completionHandler:^(NSData *data, NSURLResponse *response, __unused NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id answer = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *code = [answer isKindOfClass:NSDictionary.class] && [answer[@"ma"] isKindOfClass:NSString.class] ? answer[@"ma"] : nil;
        dispatch_async(dispatch_get_main_queue(),^{ [self sent:status code:code]; });
    }] resume];
    [session finishTasksAndInvalidate];
}
- (void)sent:(NSInteger)status code:(NSString *)code {
    _busy = NO;
    BOOL good = status == 200 && code.length && code.length < 20;
    FBPDiag(@"report",@"status %ld",(long)status);
    if (good) { [_picked removeAllIndexes]; _words.text = nil; _hint.hidden = NO; [self.tableView reloadData]; } else [self again];
    if (!self.viewIfLoaded.window || self.presentedViewController) { [FBPToastManager.shared showMessage:good ? [NSString stringWithFormat:FBPL(@"report.code"),code] : FBPL(@"report.failed") success:good]; return; }
    UIAlertController *say = [UIAlertController alertControllerWithTitle:FBPL(good ? @"report.done" : @"report.failed")
        message:good ? [NSString stringWithFormat:FBPL(@"report.code"),code] : FBPL(status == 429 ? @"report.often" : status == 400 ? @"report.closed" : @"report.net") preferredStyle:UIAlertControllerStyleAlert];
    say.view.tintColor = FBPTintColor();
    __weak FBPReportController *weak = self;
    if (good) [say addAction:[UIAlertAction actionWithTitle:FBPL(@"report.copycode") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) { UIPasteboard.generalPasteboard.string = code; }]];
    else [say addAction:[UIAlertAction actionWithTitle:FBPL(@"report.share") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) { dispatch_async(dispatch_get_main_queue(),^{ [weak share]; }); }]];
    [say addAction:[UIAlertAction actionWithTitle:FBPL(@"report.close") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:say animated:YES completion:nil];
}
- (void)share {
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"Facebook-VN-bao-loi.txt"]];
    if (![[self readable] writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]) return;
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = self.view; sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),0,0);
    [self presentViewController:sheet animated:YES completion:nil];
}
@end
