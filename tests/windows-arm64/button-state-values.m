/* Host state normalization; detached ordinary NSButton state/value model. */
#include <stdio.h>
#include <float.h>
#include <limits.h>
#include "../../src/appkit/button_state_model.h"
#define CHECK(name,expr) do { if(!(expr)){fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static int geometry(void) {
    unsigned cases=0;
    for(int mixed=0;mixed<=1;mixed++)for(long i=-1000;i<=1000;i++){
        int expected=i==0?0:i<0&&mixed?-1:1;
        if(mw_button_state_integer(i,mixed)!=expected){fprintf(stderr,"FAIL integer state\n");return 1;}
        for(int k=-3;k<=3;k++){
            double value=i+k*.25;
            long whole=(long)value;
            int want=whole==0?0:whole<0&&mixed?-1:1;
            if(mw_button_state_numeric(value,mixed)!=want){fprintf(stderr,"FAIL fractional state\n");return 1;}cases++;
        }
    }
    CHECK("integer limits normalize without overflow",mw_button_state_integer(LONG_MIN,1)==-1&&mw_button_state_integer(LONG_MAX,1)==1&&mw_button_state_integer(LONG_MIN,0)==1);
    CHECK("large finite numeric limits normalize safely",mw_button_state_numeric(DBL_MAX,1)==1&&mw_button_state_numeric(-DBL_MAX,1)==-1);
    CHECK("non-finite input has deterministic safe model",mw_button_state_numeric(NAN,1)==0&&mw_button_state_numeric(INFINITY,1)==1&&mw_button_state_numeric(-INFINITY,1)==-1);
    CHECK("binary cycle is off/on/off",mw_button_next_state(0,0)==1&&mw_button_next_state(1,0)==0);
    CHECK("tri-state cycle is off/mixed/on/off",mw_button_next_state(0,1)==-1&&mw_button_next_state(-1,1)==1&&mw_button_next_state(1,1)==0);
    printf("PASS %u finite numeric state assignments plus integer normalization\n",cases);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static BOOL state(NSButton *button,NSInteger s) {
    return button.state==s&&button.intValue==(int)s&&button.integerValue==s&&
        button.doubleValue==(double)s&&button.floatValue==(float)s&&
        [button.objectValue isKindOfClass:[NSNumber class]]&&[button.objectValue integerValue]==s&&
        [button.stringValue intValue]==s;
}
static int guest(void) {
    NSButton *b=[NSButton checkboxWithTitle:@"Mixed selection" target:nil action:NULL];
    CHECK("initial ordinary button value is off",!b.allowsMixedState&&state(b,0));
    b.state=17;CHECK("positive binary state normalizes to on",state(b,1));
    b.state=-9;CHECK("negative binary state normalizes to on",state(b,1));
    b.integerValue=0;CHECK("integer zero normalizes to off",state(b,0));
    b.doubleValue=0.99;CHECK("fractional value converted toward zero",state(b,0));
    b.floatValue=-2.5f;CHECK("nonzero integer-converted float sets binary on",state(b,1));
    b.objectValue=nil;CHECK("nil object turns button off",state(b,0));
    NSObject *arbitrary=[[NSObject alloc] init];b.objectValue=arbitrary;[arbitrary release];
    CHECK("non-numeric nonnil object sets on",state(b,1));
    b.allowsMixedState=YES;b.objectValue=@(-25);
    CHECK("negative object sets mixed in three-state mode",state(b,-1));
    b.stringValue=@"3";CHECK("numeric string sets ordinary on state",state(b,1));
    [b setNextState];CHECK("on advances to off",state(b,0));
    [b setNextState];CHECK("off advances to mixed",state(b,-1));
    [b setNextState];CHECK("mixed advances to on",state(b,1));
    b.doubleValue=-1.2;CHECK("negative fractional double converts to mixed",state(b,-1));
    b.allowsMixedState=NO;CHECK("disabling mixed mode normalizes existing mixed to on",state(b,1));
    [b setNextState];CHECK("binary on advances to off",state(b,0));
    b.enabled=NO;b.intValue=7;CHECK("disabled button can still be changed programmatically",state(b,1));
    CHECK("changing state does not overwrite title",[b.title isEqualToString:@"Mixed selection"]);
    NSPopUpButton *popup=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,50,20) pullsDown:NO];
    popup.objectValue=@"unrelated selection value";
    CHECK("specialized popup's existing object representation is not coerced",
          [popup.objectValue isEqual:@"unrelated selection value"]);
    [popup release];return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(geometry()||guest())return 1;puts("BUTTON STATE VALUES OK"); }
#else
    if(geometry())return 1;
    puts("BUTTON STATE VALUES HOST OK");
#endif
    return 0;
}
