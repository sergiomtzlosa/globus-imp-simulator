#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, OMLanguage) {
    OMLanguageEnglish = 0,
    OMLanguageRussian = 1,
};

/// Posted on the main queue whenever the app language changes.
extern NSNotificationName const OMLanguageDidChangeNotification;

/// NSUserDefaults key holding the persisted OMLanguage value.
extern NSString * const OMLanguageDefaultsKey;

/// Source strings live in Resources/en.lproj/Localizable.strings and
/// Resources/ru.lproj/Localizable.strings; the active table is chosen in-app.
@interface OMLocalization : NSObject

@property (class, nonatomic, readonly) OMLocalization *shared;

/// Changing the language persists the choice and posts
/// OMLanguageDidChangeNotification (only when the value actually changes).
@property (nonatomic, assign) OMLanguage language;

- (NSString *)localizedStringForKey:(NSString *)key;
- (NSString *)localizedStringForKey:(NSString *)key language:(OMLanguage)language;

/// Falls back to English, then to the key itself, so a missing translation can
/// never blank out a label.
+ (NSString *)localizedStringForKey:(NSString *)key language:(OMLanguage)language;

@end

/// Convenience accessors for the current language.
NSString *OMLoc(NSString *key);
NSString *OMLocFormat(NSString *key, ...);
NSString *OMLanguageShortName(OMLanguage language);

NS_ASSUME_NONNULL_END
