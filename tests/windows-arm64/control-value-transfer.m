// Ordinary value transfer calls. No window, focus, event dispatch or editor.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdint.h>
#include <math.h>
#define CHECK(c) do {if(!(c)){fprintf(stderr,"CONTROL VALUE TRANSFER FAIL %d: %s\n",__LINE__,#c);return 1;}printf("PASS %d: %s\n",__LINE__,#c);}while(0)
@interface ValueSource:NSObject
@property NSInteger integerValue;
@property float floatValue;
@property(retain) id objectValue;
@end
@implementation ValueSource
- (void)dealloc { [_objectValue release]; [super dealloc]; }
@end
@interface ValueTarget:NSObject
@property int calls;
- (void)changed:(id)sender;
@end
@implementation ValueTarget
- (void)changed:(id)sender {(void)sender;_calls++;}
@end
int main(void){@autoreleasepool{
 ValueSource *s=[[ValueSource new] autorelease]; ValueTarget *t=[[ValueTarget new] autorelease];
 NSTextField *field=[[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease]; field.target=t;field.action=@selector(changed:);
 s.integerValue=(NSInteger)UINT64_C(4294967297);s.floatValue=12.5f;s.objectValue=@{@"synthetic":@"value"};
 [field takeIntegerValueFrom:s];CHECK(field.integerValue==s.integerValue && [field.stringValue isEqualToString:@"4294967297"]);
 [field takeFloatValueFrom:s];CHECK(fabsf(field.floatValue-12.5f)<1.e-6f);
 [field takeObjectValueFrom:s];CHECK([field.objectValue isKindOfClass:[NSDictionary class]] && [field.objectValue isEqual:s.objectValue]);
 s.integerValue=-17;s.floatValue=-.75f;s.objectValue=@"plain synthetic text";
 [field takeIntegerValueFrom:s];CHECK(field.integerValue==-17);
 [field takeFloatValueFrom:s];CHECK(fabsf(field.floatValue+.75f)<1.e-6f);
 [field takeObjectValueFrom:s];CHECK([field.stringValue isEqualToString:@"plain synthetic text"] && [field.objectValue isEqual:s.objectValue]);
 CHECK(t.calls==0);puts("CONTROL VALUE TRANSFER OK");return 0;
}}
