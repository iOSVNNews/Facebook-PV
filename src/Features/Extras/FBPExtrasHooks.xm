// Where the extras touch Facebook: the menu of a text field, and the rows of a list of comments.
#import "FBPExtras.h"
#import "FBPResources.h"
#import "FBPTrace.h"
#import <objc/runtime.h>

%group FBPPhraseMenu
%hook UITextView
- (void)buildMenuWithBuilder:(id<UIMenuBuilder>)builder {
    %orig;
    if (!self.isEditable || builder.system != UIMenuSystem.contextSystem) return;
    NSArray<NSString *> *phrases = FBPPhrases();
    if (!phrases.count) return;
    __weak UITextView *weak = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *phrase in phrases) {
        NSString *line = [phrase stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        if (line.length > 44) line = [[line substringWithRange:[line rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,42)]] stringByAppendingString:@"…"];
        [rows addObject:[UIAction actionWithTitle:line image:nil identifier:nil handler:^(__unused UIAction *x) { [weak insertText:phrase]; }]];
    }
    UIMenu *menu = [UIMenu menuWithTitle:FBPL(@"phrases.menu") image:[UIImage systemImageNamed:@"text.bubble"] identifier:@"com.iosvn.pv.phrases" options:0 children:rows];
    if (![builder menuForIdentifier:@"com.iosvn.pv.phrases"]) [builder insertSiblingMenu:menu beforeMenuForIdentifier:UIMenuStandardEdit];
}
%end
%end

%group FBPCommentRows
%hook FBCommentStreamViewController
- (void)commentStreamCommentRowDidMount:(id)row { %orig; FBPBookRows((UIViewController *)self); }
%end
%end

void FBPExtrasStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        FBPLightStart();
        FBPLockStart();
        FBPSeasonStart();
        FBPLimitStart();
        FBPReaderStart();
        %init(FBPPhraseMenu);
        Class page = objc_getClass("FBCommentStreamViewController");
        Method row = page ? class_getInstanceMethod(page,@selector(commentStreamCommentRowDidMount:)) : NULL;
        if (row && method_getNumberOfArguments(row) == 3) { %init(FBPCommentRows); }
        else FBPTraceLine(@"sổ bình luận: không gắn được");
    });
}
