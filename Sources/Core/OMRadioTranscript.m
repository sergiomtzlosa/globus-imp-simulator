#import "OMRadioTranscript.h"

@implementation OMRadioTurn

- (instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary {
    self = [super init];
    if (self) {
        _missionTime = [self stringForKey:@"time" inDictionary:dictionary fallback:@""];
        _speaker = [self stringForKey:@"speaker" inDictionary:dictionary fallback:@"ground"];
        _phase = [self stringForKey:@"phase" inDictionary:dictionary fallback:@""];
        _channel = [self stringForKey:@"channel" inDictionary:dictionary fallback:@"VHF"];
        _russianText = [self stringForKey:@"ru" inDictionary:dictionary fallback:@""];
        _englishText = [self stringForKey:@"en" inDictionary:dictionary fallback:@""];
    }
    return self;
}

- (NSString *)stringForKey:(NSString *)key
              inDictionary:(NSDictionary<NSString *, id> *)dictionary
                  fallback:(NSString *)fallback {
    id value = dictionary[key];
    return [value isKindOfClass:[NSString class]] ? value : fallback;
}

@end

@implementation OMRadioPhase

- (instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary {
    self = [super init];
    if (self) {
        _identifier = [self stringForKey:@"id" inDictionary:dictionary fallback:@""];
        _startTime = [self stringForKey:@"start" inDictionary:dictionary fallback:@""];
        _sourceURL = [self stringForKey:@"url" inDictionary:dictionary fallback:@""];
    }
    return self;
}

- (NSString *)stringForKey:(NSString *)key
              inDictionary:(NSDictionary<NSString *, id> *)dictionary
                  fallback:(NSString *)fallback {
    id value = dictionary[key];
    return [value isKindOfClass:[NSString class]] ? value : fallback;
}

@end

@interface OMRadioTranscript ()
@property (nonatomic, copy, readwrite, nullable) NSURL *audioURL;
@property (nonatomic, copy) NSString *audioResource;
@end

@implementation OMRadioTranscript

+ (nullable instancetype)transcriptFromBundle:(nullable NSBundle *)bundle {
    NSBundle *source = bundle ?: [NSBundle mainBundle];
    NSURL *url = [source URLForResource:@"radio-transcript" withExtension:@"json"];
    if (!url) return nil;

    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data) return nil;

    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![object isKindOfClass:[NSDictionary class]]) return nil;

    OMRadioTranscript *transcript = [[self alloc] initWithDictionary:object];
    if (transcript.audioResource.length > 0) {
        transcript.audioURL = [source URLForResource:transcript.audioResource
                                       withExtension:@"mp3"];
    }
    return transcript;
}

- (nullable instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary {
    self = [super init];
    if (!self) return nil;

    NSDictionary *meta = [dictionary[@"meta"] isKindOfClass:[NSDictionary class]]
        ? dictionary[@"meta"] : @{};
    _title = [self stringForKey:@"title" inDictionary:meta fallback:@"Vostok-1 radio communications"];
    _subtitle = [self stringForKey:@"date" inDictionary:meta fallback:@""];
    _russianSource = [self stringForKey:@"russianSource" inDictionary:meta fallback:@""];
    _englishSource = [self stringForKey:@"englishSource" inDictionary:meta fallback:@""];
    _videoURL = [self stringForKey:@"video" inDictionary:meta fallback:@""];

    NSDictionary *audio = [meta[@"audio"] isKindOfClass:[NSDictionary class]]
        ? meta[@"audio"] : @{};
    _audioResource = [self stringForKey:@"resource" inDictionary:audio fallback:@""];
    _audioSourceURL = [self stringForKey:@"source" inDictionary:audio fallback:@""];
    _audioCredit = [self stringForKey:@"credit" inDictionary:audio fallback:@""];
    _audioLicenseURL = [self stringForKey:@"license" inDictionary:audio fallback:@""];

    id rawTurns = dictionary[@"turns"];
    if (![rawTurns isKindOfClass:[NSArray class]]) return nil;

    NSMutableArray<OMRadioTurn *> *turns = [NSMutableArray array];
    for (id rawTurn in (NSArray *)rawTurns) {
        if (![rawTurn isKindOfClass:[NSDictionary class]]) continue;
        OMRadioTurn *turn = [[OMRadioTurn alloc] initWithDictionary:rawTurn];
        if (turn.missionTime.length == 0 ||
            turn.russianText.length == 0 ||
            turn.englishText.length == 0) {
            continue;
        }
        [turns addObject:turn];
    }

    if (turns.count == 0) return nil;
    _turns = [turns copy];

    NSMutableArray<OMRadioPhase *> *phases = [NSMutableArray array];
    id rawPhases = dictionary[@"phases"];
    if ([rawPhases isKindOfClass:[NSArray class]]) {
        for (id rawPhase in (NSArray *)rawPhases) {
            if (![rawPhase isKindOfClass:[NSDictionary class]]) continue;
            OMRadioPhase *phase = [[OMRadioPhase alloc] initWithDictionary:rawPhase];
            if (phase.identifier.length > 0) [phases addObject:phase];
        }
    }
    // Older transcript files may omit explicit phase metadata. Derive the
    // phase order from the turns so callers still get stable section headers.
    if (phases.count == 0) {
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        for (OMRadioTurn *turn in turns) {
            if (turn.phase.length == 0 || [seen containsObject:turn.phase]) continue;
            [seen addObject:turn.phase];
            [phases addObject:[[OMRadioPhase alloc] initWithDictionary:@{
                @"id": turn.phase,
                @"start": turn.missionTime,
            }]];
        }
    }
    _phases = [phases copy];
    return self;
}

- (NSString *)stringForKey:(NSString *)key
              inDictionary:(NSDictionary<NSString *, id> *)dictionary
                  fallback:(NSString *)fallback {
    id value = dictionary[key];
    return [value isKindOfClass:[NSString class]] ? value : fallback;
}

@end
