#import "OMLocalization.h"

NSNotificationName const OMLanguageDidChangeNotification = @"OMLanguageDidChangeNotification";
NSString * const OMLanguageDefaultsKey = @"OMLanguage";

// The app switches language at runtime rather than following the system
// language, so both .lproj bundles ship and the right table is loaded directly
// from the main bundle instead of through NSLocalizedString.
static NSDictionary<NSString *, NSString *> *OMLoadStrings(OMLanguage language) {
    NSString *directory = (language == OMLanguageRussian) ? @"ru.lproj" : @"en.lproj";
    NSString *path = [[NSBundle mainBundle] pathForResource:@"Localizable"
                                                    ofType:@"strings"
                                               inDirectory:directory];
    if (!path) return @{};
    NSDictionary *table = [NSDictionary dictionaryWithContentsOfFile:path];
    return [table isKindOfClass:[NSDictionary class]] ? table : @{};
}

static NSDictionary<NSString *, NSString *> *OMStringsTable(OMLanguage language) {
    static NSDictionary<NSNumber *, NSDictionary<NSString *, NSString *> *> *tables;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tables = @{
            @(OMLanguageEnglish): OMLoadStrings(OMLanguageEnglish),
            @(OMLanguageRussian): OMLoadStrings(OMLanguageRussian),
        };
    });
    return tables[@(language)] ?: @{};
}

@implementation OMLocalization

+ (OMLocalization *)shared {
    static OMLocalization *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[OMLocalization alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSInteger stored = [[NSUserDefaults standardUserDefaults] integerForKey:OMLanguageDefaultsKey];
        _language = (stored == OMLanguageRussian) ? OMLanguageRussian : OMLanguageEnglish;
    }
    return self;
}

- (void)setLanguage:(OMLanguage)language {
    if (language != OMLanguageEnglish && language != OMLanguageRussian) {
        language = OMLanguageEnglish;
    }
    if (_language == language) return;
    _language = language;
    [[NSUserDefaults standardUserDefaults] setInteger:language forKey:OMLanguageDefaultsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    void (^notify)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:OMLanguageDidChangeNotification
                                                            object:self];
    };
    if ([NSThread isMainThread]) notify();
    else dispatch_async(dispatch_get_main_queue(), notify);
}

- (NSString *)localizedStringForKey:(NSString *)key {
    return [self localizedStringForKey:key language:self.language];
}

- (NSString *)localizedStringForKey:(NSString *)key language:(OMLanguage)language {
    return [OMLocalization localizedStringForKey:key language:language];
}

+ (NSString *)localizedStringForKey:(NSString *)key language:(OMLanguage)language {
    NSString *value = OMStringsTable(language)[key];
    if (value.length == 0 && language == OMLanguageRussian) {
        value = OMStringsTable(OMLanguageEnglish)[key];
    }
    return value.length > 0 ? value : key;
}

@end

NSString *OMLoc(NSString *key) {
    return [[OMLocalization shared] localizedStringForKey:key];
}

NSString *OMLocFormat(NSString *key, ...) {
    va_list args;
    va_start(args, key);
    NSString *format = OMLoc(key);
    NSString *result = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    return result;
}

NSString *OMLanguageShortName(OMLanguage language) {
    return language == OMLanguageRussian ? @"РУ" : @"EN";
}
