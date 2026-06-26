#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One air-to-ground transmission in the Vostok-1 radio record. The Russian
/// text is the 1991 Izvestiya TsK KPSS transcript; the English text follows
/// the subtitles of the source video, lightly edited for readability.
@interface OMRadioTurn : NSObject

@property (nonatomic, copy, readonly) NSString *missionTime; // "07:44", Moscow time
@property (nonatomic, copy, readonly) NSString *speaker;     // "gagarin", "korolev", ...
@property (nonatomic, copy, readonly) NSString *channel;     // "VHF" or "HF"
@property (nonatomic, copy, readonly) NSString *russianText;
@property (nonatomic, copy, readonly) NSString *englishText;

- (instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary;

@end

/// Bundled, bilingual Vostok-1 radio transcript.
@interface OMRadioTranscript : NSObject

@property (nonatomic, copy, readonly) NSArray<OMRadioTurn *> *turns;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *subtitle;
@property (nonatomic, copy, readonly) NSString *russianSource;
@property (nonatomic, copy, readonly) NSString *englishSource;
@property (nonatomic, copy, readonly) NSString *videoURL;

/// Loads Resources/radio-transcript.json. Returns nil when the resource is
/// missing or contains no valid transmissions.
+ (nullable instancetype)transcriptFromBundle:(nullable NSBundle *)bundle;

/// Exposed for tests and for callers that already have the JSON object.
- (nullable instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary;

@end

NS_ASSUME_NONNULL_END
