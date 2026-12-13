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
@property BOOL registrationScheduled;

@end

// Retry backoff for notification registration: a busy-at-launch app answers
// a later pass instead of going event-dead forever (bail) or stalling startup
// (block). Total coverage ~15s; appDidActivate restarts an ended chain.
static const NSTimeInterval kRegistrationDelays[] = { 0.25, 1.0, 2.0, 4.0, 8.0 };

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

- (BOOL)isFullyRegistered {
    return self.registeredNotifications.count >= [[PHAXObserver notifications] count];
}

- (void)registerNotificationsAttempt:(NSNumber *)attemptNumber {
    self.registrationScheduled = NO;
    if (self.tornDown) {
        return;
    }
    NSInteger attempt = [attemptNumber integerValue];
    NSUInteger before = self.registeredNotifications.count;
    BOOL sawRetryable = NO;
    for (NSString *notification in [PHAXObserver notifications]) {
        if ([self.registeredNotifications containsObject:notification]) {
            continue;
        }
        AXError error = [self addNotification:notification];
        if (error == kAXErrorCannotComplete) {
            // App is busy right now (launching, syncing); another pass later
            // will likely succeed instead of leaving it event-dead forever.
            sawRetryable = YES;
        }
    }
    if ([self isFullyRegistered]) {
        if (attempt > 0) {
            NSLog(@"Info: Registered all notifications after %ld attempts.", (long)(attempt + 1));
        }
        return;
    }
    BOOL madeProgress = self.registeredNotifications.count > before;
    NSUInteger maxAttempts = sizeof(kRegistrationDelays) / sizeof(kRegistrationDelays[0]);
    if ((NSUInteger)attempt + 1 < maxAttempts && (sawRetryable || madeProgress)) {
        self.registrationScheduled = YES;
        [self performSelector:@selector(registerNotificationsAttempt:)
                   withObject:@(attempt + 1)
                   afterDelay:kRegistrationDelays[attempt + 1]];
    } else {
        NSLog(@"Info: Giving up notification registration after %ld attempts (%lu of %lu registered).",
              (long)(attempt + 1),
              (unsigned long)self.registeredNotifications.count,
              (unsigned long)[[PHAXObserver notifications] count]);
    }
}

- (void)retryRegistration {
    if (self.tornDown || self.registrationScheduled || [self isFullyRegistered]) {
        return;
    }
    self.registrationScheduled = YES;
    [self performSelector:@selector(registerNotificationsAttempt:)
               withObject:@(0)
               afterDelay:kRegistrationDelays[0]];
}

- (void)setup {
    CFRunLoopAddSource(CFRunLoopGetCurrent(),
                       AXObserverGetRunLoopSource((__bridge AXObserverRef)self.observer),
                       kCFRunLoopDefaultMode);

    self.registrationScheduled = YES;
    [self performSelector:@selector(registerNotificationsAttempt:)
               withObject:@(0)
               afterDelay:kRegistrationDelays[0]];
}

@end
