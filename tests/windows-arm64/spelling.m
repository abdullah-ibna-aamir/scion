/* Synthetic text only. The test never changes a Windows dictionary. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

@interface NSSpellChecker : NSObject
+ (instancetype)sharedSpellChecker;
+ (BOOL)sharedSpellCheckerExists;
+ (NSInteger)uniqueSpellDocumentTag;
- (NSArray *)availableLanguages;
- (NSArray *)userPreferredLanguages;
- (NSString *)language;
- (BOOL)setLanguage:(NSString *)language;
- (NSInteger)countWordsInString:(NSString *)text language:(NSString *)language;
- (NSRange)checkSpellingOfString:(NSString *)text startingAt:(NSInteger)offset;
- (NSRange)checkSpellingOfString:(NSString *)text startingAt:(NSInteger)offset
    language:(NSString *)language wrap:(BOOL)wrap inSpellDocumentWithTag:(NSInteger)tag wordCount:(NSInteger *)count;
- (void)ignoreWord:(NSString *)word inSpellDocumentWithTag:(NSInteger)tag;
- (NSArray *)ignoredWordsInSpellDocumentWithTag:(NSInteger)tag;
- (void)setIgnoredWords:(NSArray *)words inSpellDocumentWithTag:(NSInteger)tag;
- (void)closeSpellDocumentWithTag:(NSInteger)tag;
- (void)learnWord:(NSString *)word;
- (BOOL)hasLearnedWord:(NSString *)word;
- (void)unlearnWord:(NSString *)word;
- (NSArray *)guessesForWord:(NSString *)word;
- (void)showCorrectionIndicatorOfType:(NSInteger)type primaryString:(NSString *)primary
    alternativeStrings:(NSArray *)choices forStringInRect:(NSRect)rect view:(id)view
    completionHandler:(void (^)(NSString *))completion;
- (void)dismissCorrectionIndicatorForView:(id)view;
- (NSArray *)guessesForWordRange:(NSRange)range inString:(NSString *)text
    language:(NSString *)language inSpellDocumentWithTag:(NSInteger)tag;
- (NSArray *)checkString:(NSString *)text range:(NSRange)range types:(uint64_t)types
    options:(NSDictionary *)options inSpellDocumentWithTag:(NSInteger)tag
    orthography:(NSOrthography **)orthography wordCount:(NSInteger *)count;
- (NSInteger)requestCheckingOfString:(NSString *)text range:(NSRange)range types:(uint64_t)types
    options:(NSDictionary *)options inSpellDocumentWithTag:(NSInteger)tag
    completionHandler:(void (^)(NSInteger, NSArray *, NSOrthography *, NSInteger))completion;
@end
@interface NSTextCheckingResult (SpellTest)
- (uint64_t)resultType;
@end

static NSInteger completed;
static int checkEnglish(NSSpellChecker *checker, NSString *english, NSInteger tag) {
    CHECK([checker setLanguage:[english stringByReplacingOccurrencesOfString:@"-" withString:@"_"]]);
    CHECK([[checker language] isEqualToString:english]);
    NSString *bad = @"qzxvqzxv", *text = @"😀 hello qzxvqzxv world";
    NSRange target = [text rangeOfString:bad];
    CHECK(target.location == 9); // UTF-16 including the surrogate pair
    NSInteger total = -1;
    NSRange found = [checker checkSpellingOfString:text startingAt:3 language:english wrap:NO
                       inSpellDocumentWithTag:tag wordCount:&total];
    CHECK(NSEqualRanges(found,target) && total == 3);
    CHECK([checker checkSpellingOfString:text startingAt:NSMaxRange(target) language:nil wrap:NO
           inSpellDocumentWithTag:tag wordCount:NULL].location == NSNotFound);
    found = [checker checkSpellingOfString:text startingAt:text.length language:nil wrap:YES
             inSpellDocumentWithTag:tag wordCount:NULL];
    CHECK(NSEqualRanges(found,target));
    [checker ignoreWord:bad inSpellDocumentWithTag:tag];
    CHECK([checker checkSpellingOfString:bad startingAt:0 language:nil wrap:NO
           inSpellDocumentWithTag:tag wordCount:NULL].location == NSNotFound);
    CHECK([checker checkSpellingOfString:bad startingAt:0].location == 0);
    [checker closeSpellDocumentWithTag:tag];
    CHECK([checker checkSpellingOfString:bad startingAt:0 language:nil wrap:NO
           inSpellDocumentWithTag:tag wordCount:NULL].location == 0);
    [checker learnWord:bad];
    CHECK([checker checkSpellingOfString:bad startingAt:0].location == NSNotFound);
    [checker unlearnWord:bad];
    NSArray *guesses = [checker guessesForWordRange:NSMakeRange(2,7) inString:@"a speling"
                        language:english inSpellDocumentWithTag:tag];
    CHECK(guesses && [guesses isEqualToArray:[checker guessesForWord:@"speling"]]);
    for (NSString *suggestion in guesses) CHECK(suggestion.length > 0);
    NSRange part = NSMakeRange(3, text.length - 3);
    NSArray *results = [checker checkString:text range:part types:2 options:nil
                        inSpellDocumentWithTag:tag orthography:NULL wordCount:&total];
    CHECK(results.count == 1 && total == 3);
    NSTextCheckingResult *result = results.firstObject;
    CHECK(result.resultType == 2 && NSEqualRanges(result.range, target));
    NSInteger token = [checker requestCheckingOfString:text range:part types:2 options:nil
                       inSpellDocumentWithTag:tag completionHandler:^(NSInteger number, NSArray *items,
                           NSOrthography *orthography, NSInteger count) {
        NSTextCheckingResult *item = items.firstObject;
        BOOL ok = !orthography && items.count == 1 && NSEqualRanges(item.range, target) && count == 3;
        __atomic_store_n(&completed, ok ? number : -1, __ATOMIC_RELEASE);
    }];
    for (int i=0; i<500 && !__atomic_load_n(&completed, __ATOMIC_ACQUIRE); ++i) usleep(10000);
    CHECK(token > 0 && __atomic_load_n(&completed, __ATOMIC_ACQUIRE) == token);
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSSpellChecker *checker = [NSSpellChecker sharedSpellChecker];
        CHECK(checker && [NSSpellChecker sharedSpellCheckerExists]);
        CHECK(checker == [NSSpellChecker sharedSpellChecker]);
        __block NSInteger dismissed = 0;
        [checker showCorrectionIndicatorOfType:0 primaryString:@"spelling" alternativeStrings:@[]
            forStringInRect:NSMakeRect(0,0,10,10) view:nil completionHandler:^(NSString *accepted) {
                dismissed += accepted ? -1 : 1;
            }];
        [checker dismissCorrectionIndicatorForView:nil];
        [checker dismissCorrectionIndicatorForView:nil];
        CHECK(dismissed == 1);
        NSArray *available = [checker availableLanguages];
        CHECK(available && [checker userPreferredLanguages]);
        for (NSString *preferred in [checker userPreferredLanguages]) CHECK([available containsObject:preferred]);
        if (available.count) CHECK([available containsObject:[checker language]]);
        else CHECK(![checker language]);
        CHECK(![checker setLanguage:@"xx-Invalid-1234"]);
        CHECK([checker countWordsInString:@"one, two don't." language:nil] == 3);
        CHECK([checker checkSpellingOfString:@"" startingAt:0].location == NSNotFound);
        CHECK([checker checkSpellingOfString:@"abc" startingAt:-1].location == NSNotFound);
        CHECK(![checker guessesForWordRange:NSMakeRange(2,NSUIntegerMax) inString:@"abc"
                language:nil inSpellDocumentWithTag:0]);
        NSInteger tag = [NSSpellChecker uniqueSpellDocumentTag], other = [NSSpellChecker uniqueSpellDocumentTag];
        CHECK(tag > 0 && other != tag);
        [checker setIgnoredWords:@[@"abc"] inSpellDocumentWithTag:tag];
        [checker ignoreWord:@"abc" inSpellDocumentWithTag:tag];
        CHECK([checker ignoredWordsInSpellDocumentWithTag:tag].count == 1);
        CHECK(![checker ignoredWordsInSpellDocumentWithTag:other].count);
        [checker closeSpellDocumentWithTag:tag];
        CHECK(![checker ignoredWordsInSpellDocumentWithTag:tag].count);
        [checker learnWord:@"qzxvqzxv"];
        CHECK([checker hasLearnedWord:@"qzxvqzxv"]);
        [checker unlearnWord:@"qzxvqzxv"];
        CHECK(![checker hasLearnedWord:@"qzxvqzxv"]);
        NSString *english = nil;
        for (NSString *tagName in available) {
            if ([tagName.lowercaseString hasPrefix:@"en-"]) { english = tagName; break; }
        }
        if (english) {
            CHECK(!checkEnglish(checker, english, tag));
            puts("SPELLING OK: native dictionary, UTF-16 ranges, suggestions, exclusions and callbacks");
        } else puts("SPELLING OK: language availability and local state, English dictionary unavailable");
    }
    return 0;
}
