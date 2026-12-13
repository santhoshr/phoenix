/*
 * Phoenix is released under the MIT License. Refer to https://github.com/kasper/phoenix/blob/master/LICENSE.md
 */

@import Cocoa;

#import "PHAccessibilityObserver.h"
#import "PHAXObserver.h"

@interface PHAccessibilityObserver ()

@property NSMutableDictionary<NSNumber *, PHAXObserver *> *observers;

@end

@implementation PHAccessibilityObserver

static NSString *const NSWorkspaceRunningApplicationsKeyPath = @"runningApplications";

#pragma mark - Initialising

- (instancetype)init {
    if (self = [super init]) {
        self.observers = [NSMutableDictionary dictionary];

        // Initialise observers for currently running GUI applications only
        [self observeApps:[NSWorkspace sharedWorkspace].runningApplications];

        // Observe changes in running applications
        [[NSWorkspace sharedWorkspace] addObserver:self
                                        forKeyPath:NSWorkspaceRunningApplicationsKeyPath
                                           options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld
                                           context:NULL];

        // Fallback: lazily observe apps that later become Regular or activate
        [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                               selector:@selector(appDidActivate:)
                                                                   name:NSWorkspaceDidActivateApplicationNotification
                                                                 object:nil];
    }

    return self;
}

+ (instancetype)observer {
    return [[self alloc] init];
}

#pragma mark - Deallocing

- (void)dealloc {
    [[NSWorkspace sharedWorkspace] removeObserver:self forKeyPath:NSWorkspaceRunningApplicationsKeyPath];
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
}

#pragma mark - Observing

- (BOOL)shouldObserveApp:(NSRunningApplication *)app {
    if (!app || app.terminated || app.processIdentifier <= 0) {
        return NO;
    }
    if (app.processIdentifier == getpid()) {
        return NO;
    }
    // Skip background daemons (Prohibited) and menu-bar agents (Accessory) that freeze AX IPC
    return app.activationPolicy == NSApplicationActivationPolicyRegular;
}

- (void)observeApp:(NSRunningApplication *)app {
    if (![self shouldObserveApp:app]) {
        return;
    }
    NSNumber *pidKey = @(app.processIdentifier);
    PHAXObserver *existing = self.observers[pidKey];
    if (existing) {
        // Heal observers whose registration chain gave up while the app was
        // busy: activating the app means it is responsive now. No-op when
        // fully registered or a chain is already scheduled.
        [existing retryRegistration];
        return;
    }
    PHAXObserver *observer = [[PHAXObserver alloc] initWithApp:app];
    if (observer) {
        self.observers[pidKey] = observer;
    }
}

- (void)observeApps:(NSArray<NSRunningApplication *> *)apps {
    for (NSRunningApplication *app in apps) {
        [self observeApp:app];
    }
}

- (void)appDidActivate:(NSNotification *)notification {
    NSRunningApplication *app = notification.userInfo[NSWorkspaceApplicationKey];
    if (app) {
        [self observeApp:app];
    }
}

- (void)removeApps:(NSArray<NSRunningApplication *> *)apps {
    for (NSRunningApplication *app in apps) {
        [self.observers removeObjectForKey:@(app.processIdentifier)];
    }
}

#pragma mark - KVO

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)__unused object
                        change:(NSDictionary<NSString *, id> *)change
                       context:(void *)__unused context {
    if ([keyPath isEqualToString:NSWorkspaceRunningApplicationsKeyPath]) {
        NSUInteger kind = [change[NSKeyValueChangeKindKey] unsignedIntegerValue];

        // Observe new apps
        if (kind == NSKeyValueChangeInsertion) {
            [self observeApps:change[NSKeyValueChangeNewKey]];
            return;
        }

        // Remove old apps
        if (kind == NSKeyValueChangeRemoval) {
            [self removeApps:change[NSKeyValueChangeOldKey]];
        }
    }
}

@end
