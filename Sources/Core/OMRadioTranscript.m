#import "OMRadioTranscript.h"

@implementation OMRadioTurn

- (instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary {
    self = [super init];
    if (self) {
        _missionTime = [self stringForKey:@"time" inDictionary:dictionary fallback:@""];
        _speaker = [self stringForKey:@"speaker" inDictionary:dictionary fallback:@"ground"];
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

@implementation OMRadioTranscript

+ (nullable instancetype)transcriptFromBundle:(nullable NSBundle *)bundle {
    NSBundle *source = bundle ?: [NSBundle mainBundle];
    NSURL *url = [source URLForResource:@"radio-transcript" withExtension:@"json"];
    if (!url) return nil;

    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data) return nil;

    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![object isKindOfClass:[NSDictionary class]]) return nil;
    return [[self alloc] initWithDictionary:object];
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
    return self;
}

- (NSString *)stringForKey:(NSString *)key
              inDictionary:(NSDictionary<NSString *, id> *)dictionary
                  fallback:(NSString *)fallback {
    id value = dictionary[key];
    return [value isKindOfClass:[NSString class]] ? value : fallback;
}

@end
