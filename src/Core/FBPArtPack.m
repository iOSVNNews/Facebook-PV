// The pictures of the reaction sets, carried by the dylib itself. Someone who injects only
// FacebookPV.dylib (TrollFools) has no FacebookPV.bundle, and every set was an empty row.
#import "FBPResources.h"

__asm__(".section __DATA,__fbpart\n.p2align 4\n.globl _fbp_art\n_fbp_art:\n.incbin \"" FBP_ART "\"\n.globl _fbp_art_end\n_fbp_art_end:\n.byte 0\n.text\n");
extern const unsigned char fbp_art[], fbp_art_end[];

typedef struct { char name[48]; uint32_t at, length; } FBPArtEntry;

NSData *FBPArtData(NSString *file) {
    if (!file.length) return nil;
    // The bundle first: what somebody put there in place of a picture still counts.
    if (NSBundle.fbp_hasResourceBundle) {
        NSString *path = [NSBundle.fbp_resourceBundle.resourcePath stringByAppendingPathComponent:file];
        NSData *data = path ? [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil] : nil;
        if (data.length) return data;
    }
    NSUInteger all = (NSUInteger)(fbp_art_end - fbp_art);
    if (all < 8 || memcmp(fbp_art,"FBPA",4)) return nil;
    uint32_t count = *(const uint32_t *)(fbp_art + 4);
    const FBPArtEntry *entries = (const FBPArtEntry *)(fbp_art + 8);
    if (8 + (NSUInteger)count * sizeof(FBPArtEntry) > all) return nil;
    const char *wanted = file.UTF8String;
    for (uint32_t i = 0; i < count; i++) {
        if (strncmp(entries[i].name,wanted,sizeof entries[i].name)) continue;
        if ((NSUInteger)entries[i].at + entries[i].length > all) return nil;
        return [NSData dataWithBytesNoCopy:(void *)(fbp_art + entries[i].at) length:entries[i].length freeWhenDone:NO];
    }
    return nil;
}
UIImage *FBPArtImage(NSString *name) {
    NSData *data = FBPArtData([name stringByAppendingString:@"@3x.png"]) ?: FBPArtData([name stringByAppendingString:@".webp"]);
    return data ? [UIImage imageWithData:data scale:3] : nil;
}
