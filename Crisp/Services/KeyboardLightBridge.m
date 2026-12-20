#import "KeyboardLightBridge.h"
#import <dlfcn.h>
#import <math.h>
#import <string.h>

@interface NSObject (CrispKeyboardLight)
- (NSArray *)copyKeyboardBacklightIDs;
- (BOOL)isKeyboardBuiltIn:(uint64_t)keyboard;
- (float)brightnessForKeyboard:(uint64_t)keyboard;
- (BOOL)isAutoBrightnessEnabledForKeyboard:(uint64_t)keyboard;
- (BOOL)isBacklightSuppressedOnKeyboard:(uint64_t)keyboard;
- (BOOL)isBacklightDimmedOnKeyboard:(uint64_t)keyboard;
- (void)registerNotificationForKeys:(NSArray *)keys keyboardID:(uint64_t)keyboard block:(id)block;
- (BOOL)setProperty:(id)value withKey:(NSString *)key keyboardID:(uint64_t)keyboard;
- (BOOL)activateWithError:(NSError **)error;
- (void)cancel;
@end

static BOOL TypeMatches(const char *actual, const char *expected) {
    while (*actual && strchr("rnNoORV", *actual)) actual++;
    // ObjC BOOL is signed char on Intel, bool on Apple Silicon.
    if (!strcmp(expected, "B")) return !strcmp(actual, "B") || !strcmp(actual, "c");
    if (!strcmp(expected, "Q")) return !strcmp(actual, @encode(uint64_t));
    return !strcmp(actual, expected);
}

static BOOL HasSignature(id object, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    if (![object respondsToSelector:selector]) return NO;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != arguments.count + 2
        || !TypeMatches(signature.methodReturnType, result)) return NO;
    for (NSUInteger i = 0; i < arguments.count; i++) {
        if (!TypeMatches([signature getArgumentTypeAtIndex:i + 2], arguments[i].UTF8String)) return NO;
    }
    return YES;
}

@implementation KeyboardLightBridge {
    id _reader;
    id _writer;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    // Never unloaded: that would pull the ObjC classes out from under their instances.
    if (!dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY | RTLD_LOCAL)) return self;
    @try {
        _reader = [[NSClassFromString(@"KeyboardBrightnessClient") alloc] init];
        _available = HasSignature(_reader, @selector(copyKeyboardBacklightIDs), "@", @[])
            && HasSignature(_reader, @selector(isKeyboardBuiltIn:), "B", @[@"Q"])
            && HasSignature(_reader, @selector(brightnessForKeyboard:), "f", @[@"Q"])
            && HasSignature(_reader, @selector(isAutoBrightnessEnabledForKeyboard:), "B", @[@"Q"])
            && HasSignature(_reader, @selector(isBacklightSuppressedOnKeyboard:), "B", @[@"Q"])
            && HasSignature(_reader, @selector(isBacklightDimmedOnKeyboard:), "B", @[@"Q"])
            && HasSignature(_reader, @selector(registerNotificationForKeys:keyboardID:block:), "v", @[@"@", @"Q", @"@?"])
            && [NSClassFromString(@"BrightnessSystemClient") instancesRespondToSelector:
                @selector(setProperty:withKey:keyboardID:)];
    } @catch (NSException *exception) { _available = NO; }
    return self;
}

- (NSNumber *)builtInKeyboardID {
    if (!_available) return nil;
    @try {
        NSArray *ids = [_reader copyKeyboardBacklightIDs];
        if (![ids isKindOfClass:NSArray.class]) return nil;
        for (id item in ids) {
            if ([item isKindOfClass:NSNumber.class] && [_reader isKeyboardBuiltIn:[item unsignedLongLongValue]]) return item;
        }
    } @catch (NSException *exception) { }
    return nil;
}

- (float)brightness:(uint64_t)keyboard {
    if (!_available) return -1;
    @try { return [_reader brightnessForKeyboard:keyboard]; } @catch (NSException *exception) { return -1; }
}

- (BOOL)automatic:(uint64_t)keyboard {
    if (!_available) return NO;
    @try { return [_reader isAutoBrightnessEnabledForKeyboard:keyboard]; } @catch (NSException *exception) { return NO; }
}

- (BOOL)suppressed:(uint64_t)keyboard {
    if (!_available) return NO;
    @try { return [_reader isBacklightSuppressedOnKeyboard:keyboard]; } @catch (NSException *exception) { return NO; }
}

- (BOOL)idleDimmed:(uint64_t)keyboard {
    if (!_available) return NO;
    @try { return [_reader isBacklightDimmedOnKeyboard:keyboard]; } @catch (NSException *exception) { return NO; }
}

- (BOOL)write:(id)value key:(NSString *)key keyboard:(uint64_t)keyboard {
    if (!_available) return NO;
    @try {
        if (!_writer) {
            id writer = [[NSClassFromString(@"BrightnessSystemClient") alloc] init];
            if (!HasSignature(writer, @selector(setProperty:withKey:keyboardID:), "B", @[@"@", @"@", @"Q"])) return NO;
            if (HasSignature(writer, @selector(activateWithError:), "B", @[@"^@"])) {
                NSError *error = nil;
                if (![writer activateWithError:&error]) return NO;
            }
            _writer = writer;
        }
        return [_writer setProperty:value withKey:key keyboardID:keyboard];
    } @catch (NSException *exception) { return NO; }
}

- (BOOL)setAutomatic:(BOOL)enabled keyboard:(uint64_t)keyboard {
    return [self write:@(enabled) key:@"KeyboardBacklightABEnabled" keyboard:keyboard];
}

- (BOOL)setBrightness:(float)value keyboard:(uint64_t)keyboard {
    if (!isfinite(value) || value < 0 || value > 1) return NO;
    return [self write:@(value) key:@"KeyboardBacklightBrightness" keyboard:keyboard];
}

- (BOOL)fadeTo:(float)value milliseconds:(int)milliseconds keyboard:(uint64_t)keyboard {
    if (!isfinite(value) || value < 0 || value > 1 || milliseconds < 0 || milliseconds > 60000) return NO;
    // Commit YES stays off the commit=false path, which suspends automatic brightness.
    return [self write:@{@"Brightness": @(value), @"FadeSpeed": @(milliseconds), @"Commit": @YES}
                   key:@"KeyboardBacklightBrightness" keyboard:keyboard];
}

- (BOOL)observe:(uint64_t)keyboard handler:(void (^)(void))handler {
    if (!_available) return NO;
    // The arguments are undocumented and not all objects: declared as raw pointers so
    // ARC never retains them (doing that crashes), and never looked at.
    void (^block)(void *, void *) = ^(void *key, void *value) {
        dispatch_async(dispatch_get_main_queue(), handler);
    };
    @try {
        [_reader registerNotificationForKeys:@[@"KeyboardBacklightBrightness", @"KeyboardBacklightIdleDimActive",
                                               @"KeyboardBacklightSuppressed"]
                                  keyboardID:keyboard block:block];
        return YES;
    } @catch (NSException *exception) { return NO; }
}

- (void)releaseControl {
    if (HasSignature(_writer, @selector(cancel), "v", @[])) {
        @try { [_writer cancel]; } @catch (NSException *exception) { }
    }
    _writer = nil;
}
@end
