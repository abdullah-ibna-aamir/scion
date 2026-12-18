// Exercise actual Clang-emitted Objective-C++ .cxx_construct/.cxx_destruct methods.
#import <objc/runtime.h>
#import <objc/NSObject.h>
#include <stdio.h>
#include <stdlib.h>

static int order;
struct ParentState {
    ParentState *self;
    ParentState() : self(this) { order = order * 10 + 1; }
    ~ParentState() { order = order * 10 + 4; }
};
struct ChildState {
    ChildState *self;
    ChildState() : self(this) { order = order * 10 + 2; }
    ~ChildState() { order = order * 10 + 3; }
};
@interface Parent : NSObject { @public ParentState parent; }
@end
@implementation Parent
@end
@interface Child : Parent { @public ChildState child; }
@end
@implementation Child
@end
@interface Leaf : Child
@end
@implementation Leaf
@end
static bool valid(Leaf *o) {
    return o && order == 12 && o->parent.self == &o->parent && o->child.self == &o->child;
}
int main() {
    Leaf *o = [[Leaf alloc] init];
    if (!valid(o)) return 1;
    [o release];
    if (order != 1234) return 2;
    order = 0;
    Class cls = [Leaf class];
    void *storage = calloc(1, class_getInstanceSize(cls));
    Leaf *placed = (Leaf *)objc_constructInstance(cls, storage);
    if (!valid(placed)) return 3;
    if (objc_destructInstance(placed) != storage || order != 1234) return 4;
    free(storage);
    puts("CONSTRUCT OK: inherited Objective-C++ members in allocated and placement objects");
    return 0;
}
