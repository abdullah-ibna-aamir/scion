/* Scion's UniformTypeIdentifiers subset is in AppKit.dylib. */
#pragma once
#import <Foundation/Foundation.h>
extern NSString *const UTTagClassFilenameExtension, *const UTTagClassMIMEType;
extern UTType *UTTypeUTF8PlainText, *UTTypeURL, *UTTypeContent, *UTTypeHTML, *UTTypeSVG;
extern UTType *UTTypeInternetShortcut, *UTTypeInternetLocation;
@interface UTType (TagLookup)
+ (nullable instancetype)typeWithMIMEType:(NSString *)mime;
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)extension conformingToType:(nullable UTType *)parent;
+ (nullable instancetype)typeWithMIMEType:(NSString *)mime conformingToType:(nullable UTType *)parent;
+ (nullable instancetype)typeWithTag:(NSString *)tag tagClass:(NSString *)kind conformingToType:(nullable UTType *)parent;
+ (NSArray *)typesWithTag:(NSString *)tag tagClass:(NSString *)kind conformingToType:(nullable UTType *)parent;
- (BOOL)conformsToType:(UTType *)other;
@property(nullable, readonly) NSString *preferredMIMEType;
@property(readonly) NSDictionary *tags;
@end
extern UTType *UTTypePNG, *UTTypeJPEG, *UTTypeTIFF, *UTTypeGIF, *UTTypeBMP, *UTTypeImage, *UTTypeData; /* set when AppKit loads */
