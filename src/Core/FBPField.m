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
id FBPField(id model, NSString *key) {
    if (!model) return nil;
    uintptr_t cls = (uintptr_t)object_getClass(model), name = (uintptr_t)(__bridge void *)key;
    os_unfair_lock_lock(&lock);
    Slot *s = slotFor(cls,name,NO);
    BOOL skip = s && s->misses >= kEnough && ++s->passed < kAgain;
    if (s && !skip) s->passed = 0;
    os_unfair_lock_unlock(&lock);
    if (skip) return nil;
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
