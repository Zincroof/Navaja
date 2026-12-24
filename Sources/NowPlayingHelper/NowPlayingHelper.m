// Tells the app what is playing, and passes its buttons on.
//
// Since macOS 15.4 only Apple's own programs may ask the system what is playing, so this
// library is loaded by /usr/bin/perl, as mediaremote-adapter does (BSD 3-Clause, see
// ACKNOWLEDGMENTS.md). It prints one line of JSON per change and reads commands, one per
// line, from standard input. It ends when the app does, because the input closes then.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>

typedef void (*RegisterFunction)(dispatch_queue_t);
typedef void (*InfoFunction)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*PlayingFunction)(dispatch_queue_t, void (^)(Boolean));
typedef void (*PIDFunction)(dispatch_queue_t, void (^)(int));
typedef Boolean (*SendFunction)(int, CFDictionaryRef);
typedef void (*SeekFunction)(double);
typedef void (*QueueFunction)(id, id, dispatch_queue_t, void (^)(id, id));

static InfoFunction getInfo;
static PlayingFunction getPlaying;
static PIDFunction getPID;
static SendFunction sendCommand;
static SeekFunction setElapsed;
static QueueFunction getQueue;
static BOOL wantsQueue;
static NSString *lastQueue;
static NSData *lastArtwork;
static NSString *lastLine;
static BOOL isWaiting;

static void print(NSDictionary *info, BOOL playing, int pid) {
    NSString *(^key)(NSString *) = ^(NSString *name) { return [@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]; };
    NSMutableDictionary *out = [@{ @"playing" : @(playing), @"pid" : @(pid) } mutableCopy];
    for (NSString *name in @[ @"Title", @"Artist", @"Album" ]) {
        id value = info[key(name)];
        if ([value isKindOfClass:NSString.class]) out[name.lowercaseString] = value;
    }
    for (NSString *name in @[ @"Duration", @"ElapsedTime", @"PlaybackRate" ]) {
        id value = info[key(name)];
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) out[name.lowercaseString] = value;
    }
    id time = info[key(@"Timestamp")];
    if ([time isKindOfClass:NSDate.class]) out[@"timestamp"] = @([time timeIntervalSince1970]);
    // A picture is large and rarely new, so it is sent once.
    id artwork = info[key(@"ArtworkData")];
    if (![artwork isKindOfClass:NSData.class] || [artwork length] > 12 << 20) artwork = nil;
    if (artwork ? ![artwork isEqual:lastArtwork] : lastArtwork != nil) {
        lastArtwork = artwork;
        out[@"artwork"] = artwork ? [artwork base64EncodedStringWithOptions:0] : @"";
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingSortedKeys error:nil];
    NSString *line = json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
    if (!line || [line isEqual:lastLine]) return;
    lastLine = line;
    puts(line.UTF8String);
    fflush(stdout);
}

static id value(id object, NSString *name, Class kind) {
    if (![object respondsToSelector:NSSelectorFromString(name)]) return nil;
    id found = [object valueForKey:name];
    return !kind || [found isKindOfClass:kind] ? found : nil;
}

// The song that plays and the next ones, from players that share their list.
static void printQueue(void) {
    Class kind = NSClassFromString(@"MRPlaybackQueueRequest");
    SEL make = NSSelectorFromString(@"defaultPlaybackQueueRequestWithRange:"), include = NSSelectorFromString(@"setIncludeMetadata:");
    if (!wantsQueue || !getQueue || ![kind respondsToSelector:make]) return;
    id request = ((id (*)(id, SEL, NSRange))objc_msgSend)(kind, make, NSMakeRange(0, 12));
    if (![request respondsToSelector:include]) return;
    ((void (*)(id, SEL, BOOL))objc_msgSend)(request, include, YES);
    getQueue(request, nil, dispatch_get_main_queue(), ^(id queue, id error) {
        NSMutableArray *songs = [NSMutableArray array];
        for (id item in value(queue, @"contentItems", NSArray.class)) {
            id facts = value(item, @"metadata", nil);
            [songs addObject:@[ value(facts, @"title", NSString.class) ?: @"", value(facts, @"trackArtistName", NSString.class) ?: @"" ]];
        }
        NSData *json = [NSJSONSerialization dataWithJSONObject:@{ @"queue" : songs } options:0 error:nil];
        NSString *line = json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
        if (!wantsQueue || !line || [line isEqual:lastQueue]) return;
        lastQueue = line;
        puts(line.UTF8String);
        fflush(stdout);
    });
}

static void update(void) {
    if (isWaiting) return;
    isWaiting = YES;
    // Changes come in bursts; the last one counts.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        isWaiting = NO;
        printQueue();
        getInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
            NSDictionary *copy = info ? [(__bridge NSDictionary *)info copy] : @{};
            getPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
                getPID(dispatch_get_main_queue(), ^(int pid) { print(copy, playing, pid); });
            });
        });
    });
}

static void run(NSString *line) {
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    NSNumber *command = @{ @"toggle" : @2, @"next" : @4, @"previous" : @5 }[words.firstObject];
    if (command) sendCommand(command.intValue, NULL);
    if (words.count == 2 && [words[0] isEqual:@"queue"]) {
        wantsQueue = [words[1] isEqual:@"1"];
        lastQueue = nil;
        printQueue();
    }
    if (setElapsed && words.count == 2 && [words[0] isEqual:@"seek"]) setElapsed(words[1].doubleValue);
}

__attribute__((visibility("default"))) void now_playing_run(void) {
    void *library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!library) exit(2);
    RegisterFunction listen = dlsym(library, "MRMediaRemoteRegisterForNowPlayingNotifications");
    getInfo = dlsym(library, "MRMediaRemoteGetNowPlayingInfo");
    getPlaying = dlsym(library, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    getPID = dlsym(library, "MRMediaRemoteGetNowPlayingApplicationPID");
    sendCommand = dlsym(library, "MRMediaRemoteSendCommand");
    setElapsed = dlsym(library, "MRMediaRemoteSetElapsedTime");
    getQueue = dlsym(library, "MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer");
    if (!listen || !getInfo || !getPlaying || !getPID || !sendCommand) exit(2);

    listen(dispatch_get_main_queue());
    for (NSString *name in @[ @"InfoDidChange", @"ApplicationDidChange", @"ApplicationIsPlayingDidChange", @"PlaybackQueueDidChange" ]) {
        [NSNotificationCenter.defaultCenter addObserverForName:[@"kMRMediaRemoteNowPlaying" stringByAppendingFormat:@"%@Notification", name]
                                                        object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { update(); }];
    }
    update();

    NSThread *reader = [[NSThread alloc] initWithBlock:^{
        char line[128];
        while (fgets(line, sizeof line, stdin)) {
            NSString *text = [@(line) stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
            if (text) dispatch_async(dispatch_get_main_queue(), ^{ run(text); });
        }
        exit(0);
    }];
    [reader start];
    CFRunLoopRun();
}
