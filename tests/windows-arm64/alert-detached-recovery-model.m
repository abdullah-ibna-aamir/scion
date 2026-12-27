#include "../../src/appkit/alert_controller_model.h"
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int host(void){
 static const MWAlertKey first[4]={MWAlertReturnKey,MWAlertEscapeKey,MWAlertReturnKey,MWAlertEscapeKey};
 static const MWAlertKey later[4]={MWAlertNoKey,MWAlertEscapeKey,MWAlertDiscardKey,MWAlertEscapeKey};
 unsigned cases=0;
 for(size_t i=0;i<256;i++)for(unsigned bits=0;bits<4;bits++){
    CHECK(mw_alert_key(i,bits&1,bits&2)==(i?later[bits]:first[bits]));cases++;
 }
 CHECK(mw_alert_key((size_t)-1,0,1)==MWAlertDiscardKey);
 printf("PASS %u alert button default-key role combinations and size boundary\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static int guest(void){
 NSError *e=[NSError errorWithDomain:@"SyntheticDocumentError" code:7 userInfo:@{
    NSLocalizedDescriptionKey:@"Document unavailable",
    NSLocalizedRecoverySuggestionErrorKey:@"Restore the document and try again.",
    NSLocalizedRecoveryOptionsErrorKey:@[@"Try Again",@"Cancel",@"Don't Save"]}];
 NSAlert *a=[NSAlert alertWithError:e];CHECK(a&&[a.messageText isEqual:@"Document unavailable"]&&[a.informativeText isEqual:@"Restore the document and try again."]);
 CHECK(a.buttons.count==3&&a.alertStyle==NSAlertStyleCritical&&!a.showsSuppressionButton&&a.suppressionButton==nil);
 NSButton *retry=a.buttons[0],*cancel=a.buttons[1],*discard=a.buttons[2];
 CHECK([retry.title isEqual:@"Try Again"]&&retry.tag==NSAlertFirstButtonReturn&&[retry.keyEquivalent isEqual:@"\r"]&&retry.keyEquivalentModifierMask==0);
 CHECK([cancel.title isEqual:@"Cancel"]&&cancel.tag==NSAlertSecondButtonReturn&&[cancel.keyEquivalent isEqual:@"\033"]&&cancel.keyEquivalentModifierMask==0);
 CHECK([discard.title isEqual:@"Don't Save"]&&discard.tag==NSAlertThirdButtonReturn&&[discard.keyEquivalent isEqual:@"d"]&&discard.keyEquivalentModifierMask==NSEventModifierFlagCommand);
 NSArray *snapshot=a.buttons;
 NSButton *later=[a addButtonWithTitle:@"Inspect"];CHECK(a.buttons.count==4&&later.tag==1003&&later.keyEquivalent.length==0&&snapshot.count==3);
 a.showsSuppressionButton=YES;NSButton *check=a.suppressionButton;
 CHECK(check&&[check.title isEqual:@"Do not ask again"]&&check.state==NSControlStateValueOff);
 check.title=@"Keep asking elsewhere";check.state=NSControlStateValueOn;
 a.showsSuppressionButton=NO;CHECK(a.suppressionButton==nil);
 a.showsSuppressionButton=YES;CHECK(a.suppressionButton==check&&check.state==NSControlStateValueOn&&[check.title isEqual:@"Keep asking elsewhere"]);
 NSAlert *plain=[[NSAlert alloc]init];CHECK(plain.alertStyle==NSAlertStyleWarning);
 plain.showsSuppressionButton=YES;CHECK([plain.suppressionButton.title isEqual:@"Do not show this message again"]);
 [plain addButtonWithTitle:@"OK"];[plain addButtonWithTitle:@"Cancel"];
 CHECK([plain.suppressionButton.title isEqual:@"Do not ask again"]);
 plain.suppressionButton.title=@"Custom";[plain addButtonWithTitle:@"Don’t Save"];
 CHECK([plain.suppressionButton.title isEqual:@"Custom"]&&[((NSButton *)plain.buttons[2]).keyEquivalent isEqual:@"d"]);
 NSString *nilTitle=[@{} objectForKey:@"absent"];
 BOOL raised=NO;@try{[plain addButtonWithTitle:nilTitle];}@catch(NSException *ex){raised=[ex.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&plain.buttons.count==3);
 NSAlert *fallback=[NSAlert alertWithError:[NSError errorWithDomain:@"Synthetic" code:1 userInfo:@{}]];
 CHECK(fallback.buttons.count==1&&[((NSButton *)fallback.buttons[0]).title isEqual:@"OK"]&&fallback.informativeText.length==0);
 [plain release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("ALERT DETACHED RECOVERY MODEL OK");}
#endif
 return 0;}
