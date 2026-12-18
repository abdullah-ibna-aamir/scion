/* Windows dictionaries supply language tags, UTF-16 error ranges and
 * suggestions. Learned and ignored words stay in this process. */
#import <Foundation/Foundation.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>

extern int scion_spelling(int, const unsigned short *, const unsigned short *, unsigned,
                          unsigned short *, unsigned) __attribute__((weak_import));

@interface NSSpellChecker : NSObject
+ (instancetype)sharedSpellChecker;
- (NSString *)language;
- (NSRange)checkSpellingOfString:(NSString *)text startingAt:(NSInteger)offset
    language:(NSString *)language wrap:(BOOL)wrap inSpellDocumentWithTag:(NSInteger)tag
    wordCount:(NSInteger *)count;
@end

static NSSpellChecker *shared;
static NSInteger nextTag, nextRequest;
static const NSRange noError = {NSNotFound, 0};

static BOOL validRange(NSString *s, NSRange range) {
    NSUInteger n = s.length;
    return range.location <= n && range.length <= n - range.location;
}
static unichar *characters(NSString *s) {
    NSUInteger n = s.length;
    if (n > INT_MAX) return NULL;
    unichar *p = malloc((n + 1) * sizeof(*p));
    if (p) {
        [s getCharacters:p range:NSMakeRange(0, n)];
        p[n] = 0;
    }
    return p;
}
static NSArray *list(int op, NSString *language, NSString *word) {
    if (!scion_spelling) return nil;
    unichar *lang = language ? characters(language) : NULL;
    unichar *input = word ? characters(word) : NULL;
    unichar *output = malloc(16384 * sizeof(*output));
    NSArray *items = nil;
    if (output && (!language || lang) && (!word || input)) {
        int n = scion_spelling(op, lang, input, (unsigned)word.length, output, 16384);
        if (n == 0) items = @[];
        if (n > 0 && n < 16384) {
            NSString *s = [[NSString alloc] initWithCharacters:output length:n];
            items = [s componentsSeparatedByString:@"\n"];
            [s release];
        }
    }
    free(output); free(input); free(lang);
    return items;
}

/* Accept an underscore locale or a bare language such as "en". A request
 * for a specific unsupported region never selects a different dictionary. */
static NSString *resolve(NSString *request, NSArray *languages) {
    if (!request.length) return nil;
    NSString *key = [[request stringByReplacingOccurrencesOfString:@"_" withString:@"-"] lowercaseString];
    NSString *prefix = [key stringByAppendingString:@"-"], *fallback = nil;
    BOOL bare = [key rangeOfString:@"-"].location == NSNotFound;
    for (NSString *language in languages) {
        NSString *tag = [[language stringByReplacingOccurrencesOfString:@"_" withString:@"-"] lowercaseString];
        if ([tag isEqualToString:key]) return language;
        if (bare && !fallback && [tag hasPrefix:prefix]) fallback = language;
    }
    return fallback;
}
static BOOL wordUnit(unichar c) {
    if (c < 128) return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
    return c >= 0xc0 && !(c >= 0x2000 && c <= 0x2fff) &&
           !(c >= 0x3000 && c <= 0x303f) && !(c >= 0xd800 && c <= 0xdfff);
}
/* The Windows checker doesn't count tokens. Keep common contractions together. */
static NSInteger countWords(const unichar *p, NSUInteger n) {
    NSInteger total = 0;
    BOOL inside = NO;
    for (NSUInteger i = 0; i < n; ++i) {
        if (wordUnit(p[i])) {
            if (!inside) ++total;
            inside = YES;
        } else if (p[i] != '\'' && p[i] != 0x2019) inside = NO;
    }
    return total;
}

/* Scion Foundation stores result ranges in its common checking-result base. */
@interface NSTextCheckingResult (ScionRangeStorage)
- (instancetype)_initWithRanges:(NSRange *)ranges count:(NSUInteger)n regex:(NSRegularExpression *)regex;
@end
enum { SpellingType = 1 << 1 };
@interface ScionSpellingResult : NSTextCheckingResult
@end
@implementation ScionSpellingResult
- (uint64_t)resultType { return SpellingType; }
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset {
    NSRange r = self.range;
    r.location += offset;
    return [[[ScionSpellingResult alloc] _initWithRanges:&r count:1 regex:nil] autorelease];
}
@end

@implementation NSSpellChecker {
    NSArray *_languages, *_preferred;
    NSString *_language;
    NSMutableDictionary *_ignored;
    NSMutableSet *_learned;
}
+ (instancetype)sharedSpellChecker {
    @synchronized([NSSpellChecker class]) {
        if (!shared) shared = [self new];
        return shared;
    }
}
+ (BOOL)sharedSpellCheckerExists {
    @synchronized([NSSpellChecker class]) { return shared != nil; }
}
+ (NSInteger)uniqueSpellDocumentTag { return __atomic_add_fetch(&nextTag, 1, __ATOMIC_RELAXED); }
- (instancetype)init {
    if ((self = [super init])) {
        _languages = [(list(0, nil, nil) ?: @[]) copy];
        NSMutableArray *preferred = [NSMutableArray array];
        NSString *local = resolve([[NSLocale currentLocale] localeIdentifier], _languages);
        if (local) [preferred addObject:local];
        for (NSString *code in [NSLocale preferredLanguages]) {
            NSString *tag = resolve(code, _languages);
            if (tag && ![preferred containsObject:tag]) [preferred addObject:tag];
        }
        _preferred = [preferred copy];
        _language = [(_preferred.firstObject ?: _languages.firstObject) copy];
        _ignored = [NSMutableDictionary new];
        _learned = [NSMutableSet new];
    }
    return self;
}
- (void)dealloc {
    [_languages release]; [_preferred release]; [_language release];
    [_ignored release]; [_learned release];
    [super dealloc];
}
- (NSArray *)availableLanguages { return _languages; }
- (NSArray *)userPreferredLanguages { return _preferred; }
- (NSString *)language { @synchronized(self) { return [[_language retain] autorelease]; } }
- (BOOL)setLanguage:(NSString *)language {
    NSString *tag = resolve(language, _languages);
    if (!tag) return NO;
    @synchronized(self) { [_language release]; _language = [tag copy]; }
    return YES;
}
- (void)ignoreWord:(NSString *)word inSpellDocumentWithTag:(NSInteger)tag {
    if (!word.length) return;
    @synchronized(self) {
        NSMutableArray *items = _ignored[@(tag)];
        if (!items) _ignored[@(tag)] = items = [NSMutableArray array];
        if (![items containsObject:word]) [items addObject:[[word copy] autorelease]];
    }
}
- (void)setIgnoredWords:(NSArray *)words inSpellDocumentWithTag:(NSInteger)tag {
    @synchronized(self) {
        [_ignored removeObjectForKey:@(tag)];
        for (NSString *word in words) [self ignoreWord:word inSpellDocumentWithTag:tag];
    }
}
- (NSArray *)ignoredWordsInSpellDocumentWithTag:(NSInteger)tag {
    @synchronized(self) { return [[_ignored[@(tag)] copy] autorelease]; }
}
- (void)closeSpellDocumentWithTag:(NSInteger)tag {
    @synchronized(self) { [_ignored removeObjectForKey:@(tag)]; }
}
- (void)learnWord:(NSString *)word {
    if (word.length) @synchronized(self) { [_learned addObject:[[word copy] autorelease]]; }
}
- (void)unlearnWord:(NSString *)word {
    if (word.length) @synchronized(self) { [_learned removeObject:word]; }
}
- (void)forgetWord:(NSString *)word { [self unlearnWord:word]; }
- (BOOL)hasLearnedWord:(NSString *)word { @synchronized(self) { return [_learned containsObject:word]; } }
- (BOOL)_skipWord:(NSString *)word tag:(NSInteger)tag {
    @synchronized(self) { return [_learned containsObject:word] || [_ignored[@(tag)] containsObject:word]; }
}
- (NSInteger)countWordsInString:(NSString *)text language:(NSString *)language {
    unichar *input = characters(text);
    NSInteger result = input ? countWords(input, text.length) : -1;
    free(input);
    return result;
}

/* Always compare ranges in UTF-16. An ignored error must advance the
 * search even if the provider returns a range beginning at offset zero. */
- (NSRange)_scan:(NSString *)text language:(NSString *)language tag:(NSInteger)tag
          within:(NSRange)range start:(NSUInteger)start wrap:(BOOL)wrap
           count:(NSInteger *)count results:(NSMutableArray *)results {
    if (count) *count = -1;
    if (!validRange(text, range) || start > range.length) return noError;
    NSString *selected = language ? resolve(language, _languages) : [self language];
    NSString *part = range.length == text.length ? text : [text substringWithRange:range];
    unichar *input = characters(part);
    unichar *lang = selected ? characters(selected) : NULL;
    NSUInteger n = range.length;
    NSRange result = noError;
    if (input && count) *count = countWords(input, n);
    if (input && lang && scion_spelling) {
        NSUInteger pos = start;
        if (pos && pos < n && wordUnit(input[pos-1]))
            while (pos < n && wordUnit(input[pos])) ++pos;
        for (int pass = 0; pass < (wrap && start ? 2 : 1); ++pass, pos = 0) {
            while (pos < n) {
                uint32_t found[2] = {0};
                if (scion_spelling(1, lang, input + pos, (unsigned)(n - pos), (unichar *)found, 4) != 1 ||
                    !found[1] || found[0] >= n - pos || found[1] > n - pos - found[0]) break;
                pos += found[0];
                if (pass && pos >= start) break;
                NSRange r = NSMakeRange(range.location + pos, found[1]);
                pos += found[1];
                if ([self _skipWord:[text substringWithRange:r] tag:tag]) continue;
                result = r;
                if (!results) goto done;
                [results addObject:[[[ScionSpellingResult alloc] _initWithRanges:&r count:1 regex:nil] autorelease]];
            }
        }
    }
done:
    free(lang); free(input);
    return result;
}
- (NSRange)checkSpellingOfString:(NSString *)text startingAt:(NSInteger)offset
    language:(NSString *)language wrap:(BOOL)wrap inSpellDocumentWithTag:(NSInteger)tag
    wordCount:(NSInteger *)count {
    return [self _scan:text language:language tag:tag within:NSMakeRange(0, text.length)
                 start:(NSUInteger)offset wrap:wrap count:count results:nil];
}
- (NSRange)checkSpellingOfString:(NSString *)text startingAt:(NSInteger)offset {
    return [self checkSpellingOfString:text startingAt:offset language:nil wrap:YES
                inSpellDocumentWithTag:0 wordCount:NULL];
}
- (NSArray *)guessesForWordRange:(NSRange)range inString:(NSString *)text
    language:(NSString *)language inSpellDocumentWithTag:(NSInteger)tag {
    if (!range.length || !validRange(text, range)) return nil;
    NSString *word = [text substringWithRange:range];
    NSString *selected = language ? resolve(language, _languages) : [self language];
    if (!selected) return nil;
    if ([self _skipWord:word tag:tag]) return @[];
    return list(2, selected, word);
}
- (NSArray *)guessesForWord:(NSString *)word {
    return [self guessesForWordRange:NSMakeRange(0, word.length) inString:word language:nil inSpellDocumentWithTag:0];
}
- (NSString *)correctionForWordRange:(NSRange)range inString:(NSString *)text
    language:(NSString *)language inSpellDocumentWithTag:(NSInteger)tag {
    return [self guessesForWordRange:range inString:text language:language inSpellDocumentWithTag:tag].firstObject;
}
/* There is no correction popover in this AppKit port. Resolve requests
 * immediately as dismissed, never accepting a replacement on the user's behalf. */
+ (BOOL)isAutomaticSpellingCorrectionEnabled { return NO; }
- (void)showCorrectionIndicatorOfType:(NSInteger)type primaryString:(NSString *)primary
    alternativeStrings:(NSArray *)choices forStringInRect:(NSRect)rect view:(id)view
    completionHandler:(void (^)(NSString *))completion {
    if (completion) completion(nil);
}
- (void)dismissCorrectionIndicatorForView:(id)view {}
- (void)recordResponse:(NSInteger)response toCorrection:(NSString *)correction forWord:(NSString *)word
    language:(NSString *)language inSpellDocumentWithTag:(NSInteger)tag {
    /* The Windows dictionary bridge is read-only. */
}
- (NSArray *)checkString:(NSString *)text range:(NSRange)range types:(uint64_t)types
    options:(NSDictionary *)options inSpellDocumentWithTag:(NSInteger)tag
    orthography:(NSOrthography **)orthography wordCount:(NSInteger *)count {
    if (orthography) *orthography = nil;
    if (count) *count = -1;
    if (!validRange(text, range)) return @[];
    NSMutableArray *results = [NSMutableArray array];
    if (types & SpellingType)
        [self _scan:text language:nil tag:tag within:range start:0 wrap:NO count:count results:results];
    else if (count) *count = [self countWordsInString:[text substringWithRange:range] language:nil];
    return results;
}
- (NSInteger)requestCheckingOfString:(NSString *)text range:(NSRange)range types:(uint64_t)types
    options:(NSDictionary *)options inSpellDocumentWithTag:(NSInteger)tag
    completionHandler:(void (^)(NSInteger, NSArray *, NSOrthography *, NSInteger))completion {
    NSInteger token = __atomic_add_fetch(&nextRequest, 1, __ATOMIC_RELAXED);
    if (completion) {
        NSString *snapshot = [text copy];
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            @autoreleasepool {
                NSInteger count;
                NSArray *results = [self checkString:snapshot range:range types:types options:options
                    inSpellDocumentWithTag:tag orthography:NULL wordCount:&count];
                completion(token, results, nil, count);
            }
        });
        [snapshot release];
    }
    return token;
}
@end
