/* Public libuv-compatible framework lookup fixture, no symbol calls or addresses. */
#include <dlfcn.h>
#include <stdio.h>
static int check(const char *path, const char **names, int n) {
    void *h=dlopen(path,RTLD_LAZY|RTLD_LOCAL); if(!h){ puts("framework open failed");return n; }
    int fail=0;for(int i=0;i<n;++i){int ok=dlsym(h,names[i])!=0;printf("%s %s\n",ok?"PRESENT":"MISSING",names[i]);if(!ok)++fail;}
    dlclose(h);return fail;
}
int main(void){
 const char *cf[]={"CFArrayCreate","CFRelease","CFRunLoopAddSource","CFRunLoopGetCurrent","CFRunLoopRemoveSource","CFRunLoopRun","CFRunLoopSourceCreate","CFRunLoopSourceSignal","CFRunLoopStop","CFRunLoopWakeUp","CFStringCreateWithFileSystemRepresentation","kCFRunLoopDefaultMode"};
 const char *cs[]={"FSEventStreamCreate","FSEventStreamInvalidate","FSEventStreamRelease","FSEventStreamScheduleWithRunLoop","FSEventStreamStart","FSEventStreamStop"};
 int f=check("/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation",cf,12);
 f+=check("/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices",cs,6);
 printf("PUBLIC FRAMEWORK LOOKUPS: %d/18\n",18-f);
 void *csHandle=dlopen("/System/Library/Frameworks/CoreServices.framework/Versions/A/CoreServices",RTLD_LAZY|RTLD_LOCAL);
 void *metal=dlopen("/System/Library/Frameworks/Metal.framework/Versions/A/Metal",RTLD_LAZY|RTLD_LOCAL);
 int own=metal && dlsym(metal,"MTLCreateSystemDefaultDevice")!=0;
 int unknown=csHandle && !dlsym(csHandle,"ScionDeliberatelyUnknownPublicTestSymbol");
 int unrelated=csHandle && !dlsym(csHandle,"MTLCreateSystemDefaultDevice");
 int reverse=metal && !dlsym(metal,"FSEventStreamStart");
 printf("FRAMEWORK SCOPE: %d/4\n",own+unknown+unrelated+reverse);
 if(metal)dlclose(metal);if(csHandle)dlclose(csHandle);
 return f||!own||!unknown||!unrelated||!reverse?1:0;
}
