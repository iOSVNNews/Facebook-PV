// Hide posts by word or by name.
//
// The list is one entry a line: a word or a few words looked for in what a post says, or, with
// an @ in front, the name of a person, page or group. Whole words only, capitals do not matter,
// Vietnamese accents do: "ma" must not take "má" with it.
//
// Read off the row's own wrapper: its story, and the story shared inside it. The fields are the
// app's own, resolved by name, as for the posts made with AI beside this.

#import "FBPFeedWords.h"
#import "FBPV.h"
#import "FBPPrefs.h"
#import "FBPField.h"
#import "FBPTrace.h"
#import "FBPResources.h"
#import "FBPWallpaper.h"
#import "FBPToast.h"
#import <objc/message.h>
#import <stdatomic.h>

static atomic_bool any = false;
static NSRegularExpression *inText, *inNames;     // guarded by the lock below
static NSObject *lock(void) { static NSObject *o; static dispatch_once_t once; dispatch_once(&once,^{ o = [NSObject new]; }); return o; }

static NSArray<NSString *> *entries(void) {
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *line in [[FBPPrefs.shared stringForKey:FBPKeyFeedWords] componentsSeparatedByString:@"\n"])
        if (line.length) [list addObject:line];
    return list;
}
static NSString *plain(NSString *s) {
    return [s.precomposedStringWithCanonicalMapping stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "];
}
static NSRegularExpression *wordsOf(NSArray<NSString *> *list) {
    if (!list.count) return nil;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *word in list) [parts addObject:[NSRegularExpression escapedPatternForString:plain(word)]];
    NSString *pattern = [NSString stringWithFormat:@"(?<![\\p{L}\\p{M}\\p{N}])(?:%@)(?![\\p{L}\\p{M}\\p{N}])",[parts componentsJoinedByString:@"|"]];
    return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
}
static void readList(void) {
    NSMutableArray *texts = [NSMutableArray array], *names = [NSMutableArray array];
    for (NSString *entry in entries()) {
        if ([entry hasPrefix:@"@"]) { if (entry.length > 1) [names addObject:[entry substringFromIndex:1]]; }
        else [texts addObject:entry];
    }
    NSRegularExpression *t = wordsOf(texts), *n = wordsOf(names);
    @synchronized (lock()) { inText = t; inNames = n; }
    atomic_store_explicit(&any,t || n,memory_order_relaxed);
}
BOOL FBPFeedWordsAny(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        readList();
        [NSNotificationCenter.defaultCenter addObserverForName:FBPSettingsDidChangeNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) { readList(); }];
    });
    return atomic_load_explicit(&any,memory_order_relaxed);
}
NSUInteger FBPFeedWordsCount(void) { return entries().count; }

static BOOL says(NSRegularExpression *what, id text) {
    if (!what || ![text isKindOfClass:NSString.class] || ![text length]) return NO;
    NSString *s = plain([text length] > 6000 ? [text substringToIndex:6000] : text);
    return [what rangeOfFirstMatchInString:s options:0 range:NSMakeRange(0,s.length)].location != NSNotFound;
}
static BOOL storyHit(id story, NSRegularExpression *texts, NSRegularExpression *names) {
    if (!story) return NO;
    if (texts) {
        for (NSString *key in @[@"message",@"title"]) {
            id held = FBPField(story,key);
            if (says(texts,[held isKindOfClass:NSString.class] ? held : FBPField(held,@"text"))) return YES;
        }
        if (says(texts,FBPField(story,@"messageText"))) return YES;
    }
    if (names) {
        id actors = FBPField(story,@"actors");
        if ([actors isKindOfClass:NSArray.class]) for (id actor in actors) if (says(names,FBPField(actor,@"name"))) return YES;
        id to = FBPField(story,@"to");                  // the group it is posted in
        if (to && ![to isKindOfClass:NSArray.class] && says(names,FBPField(to,@"name"))) return YES;
    }
    return NO;
}
extern id FBPCurrentSession(void);
// One's own post stays, whatever it says.
static BOOL ownPost(id story) {
    static SEL own; static dispatch_once_t once;
    dispatch_once(&once,^{ own = NSSelectorFromString(@"loggedInAccountID"); });
    id session = FBPCurrentSession(), me = [session respondsToSelector:own] ? ((id (*)(id,SEL))objc_msgSend)(session,own) : nil;
    id actors = me ? FBPField(story,@"actors") : nil;
    if (![actors isKindOfClass:NSArray.class] || ![actors count]) return NO;
    id first = [actors firstObject];
    return [(FBPField(first,@"graphQLID") ?: FBPField(first,@"id")) isEqual:me];
}
BOOL FBPFeedWordsHit(id edge) {
    NSRegularExpression *texts, *names;
    @synchronized (lock()) { texts = inText; names = inNames; }
    if (!texts && !names) return NO;
    id story = FBPField(edge,@"node");
    if (!story) return NO;
    // Whether the fields answer at all is worth knowing: the log says so once, without the words.
    if (FBPField(story,@"message")) FBPTraceFire("feed.words.messageAnswered");
    if (FBPField(story,@"actors")) FBPTraceFire("feed.words.actorsAnswered");
    if (ownPost(story)) return NO;
    if (!storyHit(story,texts,names) && !storyHit(FBPField(story,@"attachedStory"),texts,names)) return NO;
    static atomic_int hidden;
    int n = atomic_fetch_add(&hidden,1) + 1;
    if (n == 1 || n % 20 == 0) FBPTraceLine(@"feed words: %d posts left out",n);
    return YES;
}

#pragma mark - The page

@implementation FBPFeedWordsController {
    NSMutableArray<NSString *> *_list;
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _list = entries().mutableCopy;
    self.title = FBPL(@"row.feedwords.title");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.tintColor = FBPTintColor();
    self.tableView.backgroundColor = FBPPanelColor();
    self.tableView.rowHeight = 56;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; FBPStyleSettingsTable(self.tableView); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section ? (NSInteger)_list.count : 2; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section { return section ? (_list.count ? FBPL(@"feedwords.remove") : nil) : FBPL(@"feedwords.note"); }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"word"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"word"];
    cell.backgroundColor = FBPCardColor();
    cell.textLabel.font = FBPFont(18,path.section ? UIFontWeightRegular : UIFontWeightSemibold);
    cell.textLabel.textColor = UIColor.labelColor;
    cell.textLabel.numberOfLines = 2;
    NSString *entry = path.section ? _list[path.row] : nil;
    BOOL name = path.section ? [entry hasPrefix:@"@"] : path.row == 1;
    cell.textLabel.text = path.section ? (name ? [entry substringFromIndex:1] : entry) : FBPL(name ? @"feedwords.addname" : @"feedwords.addword");
    cell.imageView.image = [UIImage fbp_symbolNamed:path.section ? (name ? @"person.crop.circle" : @"text.quote") : @"plus.circle.fill" size:22];
    cell.imageView.tintColor = path.section ? UIColor.secondaryLabelColor : FBPTintColor();
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path { FBPStyleSettingsRow(cell); }
- (void)keep {
    [FBPPrefs.shared setString:_list.count ? [_list componentsJoinedByString:@"\n"] : nil forKey:FBPKeyFeedWords];
    [FBPPrefs.shared commit];
    [self.tableView reloadData];
}
- (void)add:(NSString *)typed name:(BOOL)name {
    BOOL full = NO;
    // Several at once, with commas between them. A name may hold no comma either.
    for (NSString *part in [typed componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",\n"]]) {
        NSString *word = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        while ([word hasPrefix:@"@"]) word = [word substringFromIndex:1];
        if (word.length < 2) continue;                                  // one letter would take half the feed
        if (word.length > 80) word = [word substringWithRange:[word rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,80)]];
        if (name) word = [@"@" stringByAppendingString:word];
        BOOL known = NO;
        for (NSString *old in _list) if ([old localizedCaseInsensitiveCompare:word] == NSOrderedSame) known = YES;
        if (known) continue;
        if (_list.count >= 200) { full = YES; break; }
        [_list insertObject:word atIndex:0];
    }
    if (full) [FBPToastManager.shared showMessage:FBPL(@"feedwords.full") success:NO];
    [self keep];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section) { [self askToRemove:_list[path.row]]; return; }
    BOOL name = path.row == 1;
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:FBPL(name ? @"feedwords.addname" : @"feedwords.addword") message:FBPL(name ? @"feedwords.askname" : @"feedwords.askword") preferredStyle:UIAlertControllerStyleAlert];
    [ask addTextFieldWithConfigurationHandler:^(UITextField *field) { field.clearButtonMode = UITextFieldViewModeWhileEditing; field.returnKeyType = UIReturnKeyDone; }];
    __weak UIAlertController *weak = ask;
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"feedwords.add") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) { [self add:weak.textFields.firstObject.text ?: @"" name:name]; }]];
    [self presentViewController:ask animated:YES completion:nil];
}
- (void)askToRemove:(NSString *)entry {
    NSString *shown = [entry hasPrefix:@"@"] ? [entry substringFromIndex:1] : entry;
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:shown message:nil preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:FBPL(@"feedwords.drop") style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *x) { [self->_list removeObject:entry]; [self keep]; }]];
    [self presentViewController:ask animated:YES completion:nil];
}
- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return path.section == 1; }
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || path.section != 1) return;
    [_list removeObjectAtIndex:path.row];
    [self keep];
}
@end
