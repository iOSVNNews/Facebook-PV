#import "FBPField.h"
#import <objc/runtime.h>
#import <os/lock.h>

// Whether a class answers for a key is settled by the class (+resolveInstanceMethod:), not by
// the object. All the same it is given a few chances, and one again now and then.
typedef struct { uintptr_t cls, key; uint16_t misses, passed; } Slot;
enum { kSlots = 16384, kProbe = 8, kEnough = 3, kAgain = 2000 };
static Slot *slots;
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;

static Slot *slotFor(uintptr_t cls, uintptr_t key, BOOL make) {      // with the lock held
    if (!slots) slots = calloc(kSlots,sizeof(Slot));
    if (!slots) return NULL;
    size_t at = ((cls >> 4) * 31 + (key >> 4) * 2654435761u) % kSlots;
    for (int i = 0; i < kProbe; i++) {
        Slot *s = &slots[(at + i) % kSlots];
        if (s->cls == cls && s->key == key) return s;
        if (!s->cls) {
            if (!make) return NULL;
            *s = (Slot){cls,key,0,0};
            return s;
        }
    }
    if (!make) return NULL;
    slots[at] = (Slot){cls,key,0,0};         // crowded: the oldest gives way
    return &slots[at];
}
// Asking for a key nobody has ends in an exception, and catching one cost up to a third of a
// second while a screen opened. What -valueForKey: looks for can be looked for without it: the
// accessors, then the variables, in its own order. A class that answers for unknown keys by
// itself is still asked.
static BOOL lacks(id model, NSString *key) {
    Class cls = object_getClass(model);
    static IMP ask, unknown; static SEL unknownSel;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        unknownSel = NSSelectorFromString(@"valueForUndefinedKey:");
        ask = class_getMethodImplementation(NSObject.class,@selector(valueForKey:));
        unknown = class_getMethodImplementation(NSObject.class,unknownSel);
    });
    if (![model isKindOfClass:NSObject.class] || !key.length || class_getMethodImplementation(cls,@selector(valueForKey:)) != ask ||
        class_getMethodImplementation(cls,unknownSel) != unknown) return NO;
    NSString *big = [[key substringToIndex:1].uppercaseString stringByAppendingString:[key substringFromIndex:1]];
    for (NSString *name in @[[@"get" stringByAppendingString:big],key,[@"is" stringByAppendingString:big],[@"_get" stringByAppendingString:big],
                             [@"_" stringByAppendingString:key],[@"_is" stringByAppendingString:big],[@"countOf" stringByAppendingString:big]])
        if ([model respondsToSelector:NSSelectorFromString(name)]) return NO;
    if (![cls accessInstanceVariablesDirectly]) return YES;
    for (NSString *name in @[[@"_" stringByAppendingString:key],[@"_is" stringByAppendingString:big],key,[@"is" stringByAppendingString:big]])
        if (class_getInstanceVariable(cls,name.UTF8String)) return NO;
    return YES;
}
id FBPField(id model, NSString *key) {
    if (!model) return nil;
    uintptr_t cls = (uintptr_t)object_getClass(model), name = (uintptr_t)(__bridge void *)key;
    os_unfair_lock_lock(&lock);
    Slot *s = slotFor(cls,name,NO);
    BOOL skip = s && s->misses >= kEnough && ++s->passed < kAgain;
    BOOL again = s && !skip && s->misses >= kEnough;
    if (s && !skip) s->passed = 0;
    os_unfair_lock_unlock(&lock);
    if (skip) return nil;
    if ((!s || again) && lacks(model,key)) {
        // Settled by the class, so once is enough to know.
        os_unfair_lock_lock(&lock);
        if ((s = slotFor(cls,name,YES))) s->misses = kEnough;
        os_unfair_lock_unlock(&lock);
        return nil;
    }
    @try {
        id value = [model valueForKey:key];
        if (s) {
            os_unfair_lock_lock(&lock);
            if ((s = slotFor(cls,name,NO))) s->misses = 0;
            os_unfair_lock_unlock(&lock);
        }
        return value;
    } @catch (__unused NSException *exception) {
        os_unfair_lock_lock(&lock);
        if ((s = slotFor(cls,name,YES)) && s->misses < kEnough) s->misses++;
        os_unfair_lock_unlock(&lock);
        return nil;
    }
}
