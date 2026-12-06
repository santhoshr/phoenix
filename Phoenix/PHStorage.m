/*
 * Phoenix is released under the MIT License. Refer to https://github.com/kasper/phoenix/blob/master/LICENSE.md
 */

#import "PHStorage.h"

@interface PHStorage ()

@property(copy) NSString *path;
@property NSMutableDictionary<NSString *, id> *storage;
@property dispatch_queue_t persistQueue;
@property(getter=isPersisting) BOOL persisting;

@end

@implementation PHStorage

#if DEBUG
static NSString *const PHStoragePath = @"~/Library/Application Support/Phoenix/storage.debug.json";
#else
static NSString *const PHStoragePath = @"~/Library/Application Support/Phoenix/storage.json";
#endif

#pragma mark - Initialising

- (instancetype)init {
    if (self = [super init]) {
        self.path = PHStoragePath.stringByExpandingTildeInPath;
        self.storage = [NSMutableDictionary dictionary];
        self.persistQueue = dispatch_queue_create("org.khirviko.Phoenix.storage", DISPATCH_QUEUE_SERIAL);
        [self load];
    }

    return self;
}

+ (instancetype)storage {
    return [[self alloc] init];
}

#pragma mark - Loading

- (void)load {
    // No storage file to load
    if (![[NSFileManager defaultManager] fileExistsAtPath:self.path]) {
        return;
    }

    NSError *error;
    NSInputStream *stream = [NSInputStream inputStreamWithFileAtPath:self.path];

    [stream open];
    id data = [NSJSONSerialization JSONObjectWithStream:stream options:0 error:&error];
    [stream close];

    if (error) {
        NSLog(@"Error: Loading storage failed. (%@)", error);
        return;
    }

    [self.storage addEntriesFromDictionary:data];
}

#pragma mark - Persisting

- (BOOL)ensureStorageDirectory {
    NSError *error;
    NSString *directory = self.path.stringByDeletingLastPathComponent;

    // Ensure storage directory exists
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:&error];
    if (error) {
        NSLog(@"Error: Could not create storage directory to path “%@”. (%@)", directory, error);
        return NO;
    }

    return YES;
}

- (void)persistSnapshot:(NSDictionary<NSString *, id> *)snapshot {
    self.persisting = YES;

    if (![self ensureStorageDirectory]) {
        self.persisting = NO;
        return;
    }

    NSError *error;
    NSOutputStream *stream = [NSOutputStream outputStreamToFileAtPath:self.path append:NO];

    [stream open];
    [NSJSONSerialization writeJSONObject:snapshot toStream:stream options:NSJSONWritingPrettyPrinted error:&error];
    [stream close];

    if (error) {
        NSLog(@"Error: Persisting storage failed. (%@)", error);
    }

    self.persisting = NO;
    [[NSNotificationCenter defaultCenter] postNotificationName:PHStorageDidPersistNotification object:nil];
}

- (void)schedulePersist {
    NSDictionary<NSString *, id> *snapshot = [self.storage copy];
    dispatch_async(self.persistQueue, ^{
        [self persistSnapshot:snapshot];
    });
}

#pragma mark - Storing

- (void)forKey:(NSString *)key setObject:(id)object {
    if (![NSJSONSerialization isValidJSONObject:@[object]]) {
        NSLog(@"Error: Value for key “%@” is not a valid JSON-object.", key);
        return;
    }

    self.storage[key] = object;
    [self schedulePersist];
}

- (id)objectForKey:(NSString *)key {
    return self.storage[key];
}

- (void)removeObjectForKey:(NSString *)key {
    [self.storage removeObjectForKey:key];
    [self schedulePersist];
}

@end
