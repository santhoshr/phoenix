/*
 * Phoenix is released under the MIT License. Refer to https://github.com/kasper/phoenix/blob/master/LICENSE.md
 */

#import "PHAXObserver.h"
#import "PHWindow.h"

@interface PHAXObserver ()

@property id element;

// AXObserverRef
@property id observer;
@property NSMutableSet<NSString *> *registeredNotifications;
@property BOOL tornDown;

@end

@implementation PHAXObserver

#pragma mark - AXObserverCallback

static void PHAXObserverCallback(__unused AXObserverRef observer,
                                 AXUIElementRef element,
                                 CFStringRef notification,
                                 __unused void *data) {
    @autoreleasepool {
        PHWindow *window = [[PHWindow alloc] initWithElement:CFBridgingRelease(CFRetain(element))];

        [[NSNotificationCenter defaultCenter] postNotificationName:(__bridge NSString *)notification
                                                            object:nil
                                                          userInfo:@{PHAXObserverWindowKey: window}];
    }
}

#pragma mark - Initialising

- (instancetype)initWithApp:(NSRunningApplication *)app {
    if (self = [super initWithElement:CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier))]) {
        AXObserverRef observer = NULL;
        AXError error = AXObserverCreate(app.processIdentifier, PHAXObserverCallback, &observer);

        if (error != kAXErrorSuccess) {
            NSLog(@"Error: Could not create accessibility observer for app %@. (%d)", app, error);
            return nil;
        }

        self.observer = CFBridgingRelease(observer);
        self.registeredNotifications = [NSMutableSet set];
        self.tornDown = NO;
        [self setup];
    }

    return self;
}

#pragma mark - Deallocing

- (void)dealloc {
    self.tornDown = YES;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];

    for (NSString *notification in self.registeredNotifications) {
        [self removeNotification:notification];
    }
    if (self.observer) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(),
                              AXObserverGetRunLoopSource((__bridge AXObserverRef)self.observer),
                              kCFRunLoopDefaultMode);
    }
}

#pragma mark - Notifications

+ (NSArray<NSString *> *)notifications {
    static NSArray<NSString *> *notifications;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        notifications = @[
            NSAccessibilityWindowCreatedNotification,
            NSAccessibilityUIElementDestroyedNotification,
            NSAccessibilityFocusedWindowChangedNotification,
            NSAccessibilityWindowMovedNotification,
            NSAccessibilityWindowResizedNotification,
            NSAccessibilityWindowMiniaturizedNotification,
            NSAccessibilityWindowDeminiaturizedNotification
        ];
    });

    return notifications;
}

#pragma mark - Observing

- (AXError)addNotification:(NSString *)notification {
    AXError error = AXObserverAddNotification((__bridge AXObserverRef)self.observer,
                                              (__bridge AXUIElementRef)self.element,
                                              (__bridge CFStringRef)notification,
                                              NULL);
    if (error == kAXErrorSuccess || error == kAXErrorNotificationAlreadyRegistered) {
        [self.registeredNotifications addObject:notification];
    } else {
        NSLog(@"Info: Could not add notification “%@” for element %@. (%d)", notification, self.element, error);
    }
    return error;
}

- (void)removeNotification:(NSString *)notification {
    AXError error = AXObserverRemoveNotification((__bridge AXObserverRef)self.observer,
                                                 (__bridge AXUIElementRef)self.element,
                                                 (__bridge CFStringRef)notification);
    if (error != kAXErrorSuccess) {
        NSLog(@"Info: Could not remove notification “%@” for element %@. (%d)", notification, self.element, error);
    }
}

#pragma mark - Setting up

- (void)registerNotifications {
    if (self.tornDown) {
        return;
    }
    for (NSString *notification in [PHAXObserver notifications]) {
        AXError error = [self addNotification:notification];
        // Bail early if this app is unresponsive/timed out instead of blocking on all remaining notifications
        if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled || error == kAXErrorInvalidUIElement) {
            break;
        }
    }
}

- (void)setup {
    CFRunLoopAddSource(CFRunLoopGetCurrent(),
                       AXObserverGetRunLoopSource((__bridge AXObserverRef)self.observer),
                       kCFRunLoopDefaultMode);

    [self performSelector:@selector(registerNotifications) withObject:nil afterDelay:0.25];
}

@end
