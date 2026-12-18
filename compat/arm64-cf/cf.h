#pragma once
#import <Foundation/Foundation.h>
CFIndex CFStringGetBytes(CFStringRef, CFRange, CFStringEncoding, UInt8, Boolean, UInt8 *, CFIndex, CFIndex *);
CFIndex CFStringGetMaximumSizeForEncoding(CFIndex, CFStringEncoding);
CFIndex CFStringGetMaximumSizeOfFileSystemRepresentation(CFStringRef);
UniChar CFStringGetCharacterAtIndex(CFStringRef, CFIndex);
void CFStringGetCharacters(CFStringRef, CFRange, UniChar *);
CFStringRef CFStringCreateCopy(CFAllocatorRef, CFStringRef);
CFStringRef CFStringCreateWithFileSystemRepresentation(CFAllocatorRef, const char *);
Boolean CFStringHasSuffix(CFStringRef, CFStringRef);
Boolean CFStringFindWithOptions(CFStringRef, CFStringRef, CFRange, CFOptionFlags, CFRange *);
CFRange CFStringFind(CFStringRef, CFStringRef, CFOptionFlags);
CFNumberRef CFNumberCreate(CFAllocatorRef, CFIndex, const void *);
Boolean CFNumberGetValue(CFNumberRef, CFIndex, void *);
Boolean CFNumberIsFloatType(CFNumberRef);
CFAbsoluteTime CFDateGetAbsoluteTime(CFDateRef);
extern const CFAbsoluteTime kCFAbsoluteTimeIntervalSince1970;
NSBundle *CFBundleGetMainBundle(void);
CFStringRef CFBundleGetIdentifier(NSBundle *);
void CFBundleGetPackageInfo(NSBundle *, uint32_t *, uint32_t *);

CFStringRef CFStringCreateWithCharacters(CFAllocatorRef, const UniChar *, CFIndex);
CFRange CFStringGetRangeOfCharacterClusterAtIndex(CFStringRef, CFIndex, CFIndex);
CFMutableDataRef CFDataCreateMutable(CFAllocatorRef, CFIndex);
void CFDataAppendBytes(CFMutableDataRef, const UInt8 *, CFIndex);
void CFDataGetBytes(CFDataRef, CFRange, UInt8 *);
CFDataRef CFDataCreateWithBytesNoCopy(CFAllocatorRef, const UInt8 *, CFIndex, CFAllocatorRef);
void CFArrayApplyFunction(CFArrayRef, CFRange, void (*)(const void *, void *), void *);
void CFDictionaryApplyFunction(CFDictionaryRef, void (*)(const void *, const void *, void *), void *);
CFSetRef CFSetCreate(CFAllocatorRef, const void **, CFIndex, const void *);
CFMutableSetRef CFSetCreateMutable(CFAllocatorRef, CFIndex, const void *);
void CFSetAddValue(CFMutableSetRef, const void *);
CFLocaleRef CFLocaleCreate(CFAllocatorRef, CFStringRef);
CFLocaleRef CFLocaleCopyCurrent(void);
CFTypeRef CFLocaleGetValue(CFLocaleRef, CFStringRef);
CFTypeRef CFPropertyListCreateWithData(CFAllocatorRef, CFDataRef, CFOptionFlags, CFIndex *, CFErrorRef *);
typedef struct { UInt8 bytes[16]; } UUIDBytes;
UUIDBytes CFUUIDGetUUIDBytes(const void *);
const void *CFUUIDGetConstantUUIDWithBytes(CFAllocatorRef, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8);

typedef NSNotificationCenter *SCNotificationCenter;
typedef void (*SCNotificationCallback)(SCNotificationCenter, void *, CFStringRef, const void *, CFDictionaryRef);
SCNotificationCenter CFNotificationCenterGetLocalCenter(void);
SCNotificationCenter CFNotificationCenterGetDistributedCenter(void);
SCNotificationCenter CFNotificationCenterGetDarwinNotifyCenter(void);
void CFNotificationCenterAddObserver(SCNotificationCenter, const void *, SCNotificationCallback, CFStringRef, const void *, CFIndex);
void CFNotificationCenterRemoveObserver(SCNotificationCenter, const void *, CFStringRef, const void *);
void CFNotificationCenterRemoveEveryObserver(SCNotificationCenter, const void *);
void CFNotificationCenterPostNotification(SCNotificationCenter, CFStringRef, const void *, CFDictionaryRef, Boolean);
void CFNotificationCenterPostNotificationWithOptions(SCNotificationCenter, CFStringRef, const void *, CFDictionaryRef, CFOptionFlags);
