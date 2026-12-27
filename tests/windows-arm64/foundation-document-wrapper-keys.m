/* In-memory package child names and identities. No I/O or serialization. */
#include <stdio.h>
#include <stdint.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL wrapper key line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
#import <Foundation/Foundation.h>
static NSFileWrapper *child(NSString *name,NSString *text){
    NSFileWrapper *c=[[[NSFileWrapper alloc]initRegularFileWithContents:[text dataUsingEncoding:NSUTF8StringEncoding]]autorelease];
    c.preferredFilename=name;return c;
}
int main(void){@autoreleasepool{
    NSFileWrapper *seed=child(nil,@"first");
    NSMutableDictionary *initial=[NSMutableDictionary dictionaryWithObject:seed forKey:@"title.txt"];
    NSFileWrapper *root=[[[NSFileWrapper alloc]initDirectoryWithFileWrappers:initial]autorelease];
    [initial removeAllObjects];
    CHECK(root.directory&&root.fileWrappers.count==1&&[seed.preferredFilename isEqual:@"title.txt"]);
    CHECK([[root keyForFileWrapper:seed]isEqual:@"title.txt"]&&seed.filename==nil);
    NSFileWrapper *second=child(@"title.txt",@"second"),*third=child(@"title.txt",@"third");
    NSString *k2=[root addFileWrapper:second],*k3=[root addFileWrapper:third];
    CHECK(![k2 isEqual:@"title.txt"]&&![k3 isEqual:k2]&&![k3 isEqual:@"title.txt"]);
    CHECK(root.fileWrappers.count==3&&root.fileWrappers[k2]==second&&root.fileWrappers[k3]==third&&root.fileWrappers[@"title.txt"]==seed);
    CHECK([second.preferredFilename isEqual:@"title.txt"]&&[third.preferredFilename isEqual:@"title.txt"]);
    CHECK([[root keyForFileWrapper:second]isEqual:k2]);
    CHECK([[root addFileWrapper:second]isEqual:k2]&&root.fileWrappers.count==3);
    // Per-directory name assignment, even when the same child is shared.
    NSFileWrapper *another=[[[NSFileWrapper alloc]initDirectoryWithFileWrappers:@{}]autorelease];
    CHECK([[another addFileWrapper:second]isEqual:@"title.txt"]);
    CHECK([[another keyForFileWrapper:second]isEqual:@"title.txt"]&&[[root keyForFileWrapper:second]isEqual:k2]);
    NSDictionary *snapshot=root.fileWrappers;
    [root removeFileWrapper:second];
    CHECK(root.fileWrappers.count==2&&[root keyForFileWrapper:second]==nil&&snapshot[k2]==second&&another.fileWrappers[@"title.txt"]==second);
    NSString *next=[root addRegularFileWithContents:[@"next" dataUsingEncoding:NSUTF8StringEncoding] preferredFilename:@"title.txt"];
    CHECK(next&&root.fileWrappers.count==3&&[root.fileWrappers[next]isRegularFile]);
    CHECK(root.fileWrappers[@"title.txt"]==seed);
    another.preferredFilename=@"nested";[root addFileWrapper:another];
    root.preferredFilename=@"root";
    BOOL rejected=NO;
    @try{[another addFileWrapper:root];}@catch(NSException *e){rejected=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(rejected);
    rejected=NO;
    @try{[seed keyForFileWrapper:third];}@catch(NSException *e){rejected=[e.name isEqual:NSInternalInconsistencyException];}CHECK(rejected);
    rejected=NO;
    @try{[root addFileWrapper:child(nil,@"unnamed")];}@catch(NSException *e){rejected=[e.name isEqual:NSInvalidArgumentException];}CHECK(rejected);
    CHECK([root keyForFileWrapper:child(@"title.txt",@"first")]==nil); // identity, not contents
    puts("PASS foundation-document-wrapper-keys");return 0;
}}
#else
#include "../../src/foundation/wrapperkeys.h"
typedef struct{uint32_t mask;unsigned calls;bool ordered;} Slots;
static bool occupied(void *ctx,size_t index){Slots *s=ctx;if(index!=s->calls)s->ordered=false;++s->calls;return index<32&&((s->mask>>index)&1u)!=0;}
int main(void){
    unsigned long n=0;
    for(uint32_t mask=0;mask<65536;++mask){
        unsigned count=0,first=0;
        for(unsigned i=0;i<16;++i)count+=(mask>>i)&1u;
        while((mask>>first)&1u)++first;
        Slots slots={mask,0,true};size_t selected=mw_wrapper_first_free(count,occupied,&slots);
        CHECK(selected==first&&selected<=count&&slots.ordered&&slots.calls==selected+1);++n;
    }
    Slots s={0,0,true};CHECK(mw_wrapper_first_free(SIZE_MAX,occupied,&s)==SIZE_MAX&&s.calls==0);
    printf("PASS foundation-document-wrapper-keys host: %lu exhaustive occupied-key probes and bounded free-key choices\n",n);return 0;
}
#endif
