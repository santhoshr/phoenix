/*
 * Phoenix is released under the MIT License. Refer to https://github.com/kasper/phoenix/blob/master/LICENSE.md
 */

@import Cocoa;

#import "PHAXUIElement.h"

static NSString *const PHAXObserverWindowKey = @"PHAXObserverWindow";

@interface PHAXObserver : PHAXUIElement

#pragma mark - Initialising

- (instancetype)initWithApp:(NSRunningApplication *)app;

#pragma mark - Registration repair

// YES once every notification in +notifications is registered.
- (BOOL)isFullyRegistered;

// Restarts the registration chain when a previous chain gave up early.
// Called when the app activates, so a busy-at-launch app heals as soon as
// the user reaches it instead of staying event-dead until relaunch.
- (void)retryRegistration;

@end
