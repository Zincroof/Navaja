#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runtime-checked access to CoreBrightness's private keyboard interface. Every
/// selector's signature is verified before use; `available` is NO when Apple changed
/// any of them, and every call is then a no-op.
/// Adapted from Nighty Keyboard's KeyboardBridge (MIT, see ACKNOWLEDGMENTS.md).
@interface KeyboardLightBridge : NSObject
@property (nonatomic, readonly) BOOL available;
/// The built-in keyboard's current id, or nil with none (desktop Mac, no backlight).
- (nullable NSNumber *)builtInKeyboardID;
/// -1 when unreadable.
- (float)brightness:(uint64_t)keyboard;
- (BOOL)automatic:(uint64_t)keyboard;
- (BOOL)suppressed:(uint64_t)keyboard;
- (BOOL)idleDimmed:(uint64_t)keyboard;
- (BOOL)setAutomatic:(BOOL)enabled keyboard:(uint64_t)keyboard;
- (BOOL)setBrightness:(float)value keyboard:(uint64_t)keyboard;
- (BOOL)fadeTo:(float)value milliseconds:(int)milliseconds keyboard:(uint64_t)keyboard;
/// Calls `handler` on the main queue when brightness, idle dimming or suppression changes.
- (BOOL)observe:(uint64_t)keyboard handler:(void (^)(void))handler;
/// Drops the writing connection, which returns control to macOS.
- (void)releaseControl;
@end

NS_ASSUME_NONNULL_END
