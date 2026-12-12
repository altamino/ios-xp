#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>

#import "AASettings.h"

//
// Faster Discover on launch.
//
// Discover waits on several 300-400 KB feed responses every time the app
// starts. The first request for each of these URLs in an app session is
// answered from disk (when a copy younger than its TTL exists) and refreshed in
// the background for next time. Every later request in the same session (pull
// to refresh, paging) goes to the network as usual.
//
static NSString *const AAFeedCacheHandledKey = @"AAFeedCacheHandled";

static NSMutableSet<NSString *> *AAServedKeys;
static NSURLSession *AAInnerSession;
static NSString *AACacheDirectory;

static BOOL AAFeedCacheable(NSURLRequest *request) {
    if (![(request.HTTPMethod ?: @"GET") isEqualToString:@"GET"]) return NO;

    NSString *domain = [[AASettings shared] effectiveBaseDomain];
    NSString *host = request.URL.host.lowercaseString;
    if (domain.length == 0 || !([host isEqualToString:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]])) return NO;

    NSString *path = request.URL.path ?: @"";
    NSString *query = request.URL.query ?: @"";
    if ([query containsString:@"pageToken="] || ([query containsString:@"start="] && ![query containsString:@"start=0"])) return NO;

    return [path hasPrefix:@"/api/v1/g/s/topic/0/feed/"] ||
           [path isEqualToString:@"/api/v1/g/s/home/discover/content-modules"] ||
           [path hasPrefix:@"/api/v1/g/s/client-config/"] ||
           [path isEqualToString:@"/api/v1/g/s/community/configuration"];
}

static NSTimeInterval AAFeedTTL(NSURL *url) {
    NSString *path = url.path ?: @"";
    if ([path hasPrefix:@"/api/v1/g/s/topic/0/feed/chat"]) return 10 * 60; // "live now" chats go stale fast
    if ([path hasPrefix:@"/api/v1/g/s/topic/0/feed/"]) return 6 * 3600;
    return 12 * 3600;
}

// one entry per URL and account
static NSString *AAFeedCacheKey(NSURLRequest *request) {
    NSString *source = [NSString stringWithFormat:@"%@|%@|%@", request.URL.absoluteString,
                        [request valueForHTTPHeaderField:@"NDCAUTH"] ?: @"",
                        [request valueForHTTPHeaderField:@"AUID"] ?: @""];
    NSData *data = [source dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);

    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < 16; i++) [hex appendFormat:@"%02x", hash[i]];
    return hex;
}

static void AAFeedStore(NSString *key, NSHTTPURLResponse *response, NSData *data) {
    if (response.statusCode != 200 || data.length < 2) return;

    NSData *head = [data subdataWithRange:NSMakeRange(0, MIN((NSUInteger)64, data.length))];
    NSString *headString = [[NSString alloc] initWithData:head encoding:NSUTF8StringEncoding];
    if (![headString containsString:@"\"api:statuscode\":0"]) return;

    // the body we hand back later is already decoded
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    [response.allHeaderFields enumerateKeysAndObjectsUsingBlock:^(id name, id value, BOOL *stop) {
        NSString *lower = [[name description] lowercaseString];
        if (![lower isEqualToString:@"content-encoding"] && ![lower isEqualToString:@"content-length"]) headers[name] = value;
    }];

    NSDictionary *entry = @{
        @"t": @([NSDate date].timeIntervalSince1970),
        @"ttl": @(AAFeedTTL(response.URL)),
        @"h": headers,
        @"d": data,
    };
    NSData *blob = [NSKeyedArchiver archivedDataWithRootObject:entry requiringSecureCoding:NO error:nil];
    [blob writeToFile:[AACacheDirectory stringByAppendingPathComponent:key] atomically:YES];
}

static NSDictionary *AAFeedLoad(NSString *key) {
    NSData *blob = [NSData dataWithContentsOfFile:[AACacheDirectory stringByAppendingPathComponent:key]];
    if (!blob) return nil;

    NSSet *classes = [NSSet setWithObjects:[NSDictionary class], [NSString class], [NSNumber class], [NSData class], nil];
    NSDictionary *entry = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:blob error:nil];
    if (![entry isKindOfClass:[NSDictionary class]] || ![entry[@"d"] isKindOfClass:[NSData class]]) return nil;
    if ([NSDate date].timeIntervalSince1970 - [entry[@"t"] doubleValue] > [entry[@"ttl"] doubleValue]) return nil;
    return entry;
}

// Every reply's "api:timestamp" re-syncs the app's server clock
// (NDCServerTimeSynchronizer), and POST bodies are stamped with that clock. A
// cached reply carries the time it was saved, so the clock would go back by
// the age of the copy and the server would reject the next POSTs as expired
// until a fresh reply arrives. Hand cached replies out with the current time.
static NSData *AAWithCurrentTimestamp(NSData *data) {
    NSData *marker = [@"\"api:timestamp\":\"" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange head = NSMakeRange(0, MIN((NSUInteger)512, data.length));
    NSRange found = [data rangeOfData:marker options:0 range:head];
    if (found.location == NSNotFound) return data;

    NSUInteger start = NSMaxRange(found);
    NSRange end = [data rangeOfData:[@"\"" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(start, data.length - start)];
    if (end.location == NSNotFound) return data;

    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
    });
    NSData *now = [[formatter stringFromDate:[NSDate date]] dataUsingEncoding:NSUTF8StringEncoding];

    NSMutableData *fixed = [data mutableCopy];
    [fixed replaceBytesInRange:NSMakeRange(start, end.location - start) withBytes:now.bytes length:now.length];
    return fixed;
}

@interface AAFeedCacheProtocol : NSURLProtocol
@property (nonatomic, strong) NSURLSessionDataTask *innerTask;
@property (nonatomic, strong) NSThread *clientThread;
@property (nonatomic, copy) NSArray *modes;
@property (atomic) BOOL stopped;
@end

@implementation AAFeedCacheProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return AAFeedCacheable(request) && ![NSURLProtocol propertyForKey:AAFeedCacheHandledKey inRequest:request];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)runBlock:(dispatch_block_t)block {
    block();
}

- (void)onClientThread:(dispatch_block_t)block {
    [self performSelector:@selector(runBlock:) onThread:self.clientThread withObject:[block copy] waitUntilDone:NO modes:self.modes];
}

- (void)startLoading {
    self.clientThread = [NSThread currentThread];
    NSString *mode = [[NSRunLoop currentRunLoop] currentMode];
    self.modes = (mode && ![mode isEqualToString:NSDefaultRunLoopMode]) ? @[NSDefaultRunLoopMode, mode] : @[NSDefaultRunLoopMode];

    NSMutableURLRequest *request = [self.request mutableCopy];
    [NSURLProtocol setProperty:@YES forKey:AAFeedCacheHandledKey inRequest:request];

    NSString *key = AAFeedCacheKey(self.request);
    BOOL first;
    @synchronized (AAServedKeys) {
        first = ![AAServedKeys containsObject:key];
        [AAServedKeys addObject:key];
    }

    NSDictionary *entry = first ? AAFeedLoad(key) : nil;
    if (entry) {
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:200 HTTPVersion:@"HTTP/2" headerFields:entry[@"h"]];
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocol:self didLoadData:AAWithCurrentTimestamp(entry[@"d"])];
        [self.client URLProtocolDidFinishLoading:self];

        // refresh for next launch
        [[AAInnerSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *r, NSError *error) {
            if (!error && [r isKindOfClass:[NSHTTPURLResponse class]]) AAFeedStore(key, (NSHTTPURLResponse *)r, data);
        }] resume];
        return;
    }

    __weak typeof(self) weakSelf = self;
    self.innerTask = [AAInnerSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (!error && [response isKindOfClass:[NSHTTPURLResponse class]]) AAFeedStore(key, (NSHTTPURLResponse *)response, data);

        [strongSelf onClientThread:^{
            if (strongSelf.stopped) return;
            if (error) {
                [strongSelf.client URLProtocol:strongSelf didFailWithError:error];
                return;
            }
            [strongSelf.client URLProtocol:strongSelf didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
            if (data.length) [strongSelf.client URLProtocol:strongSelf didLoadData:data];
            [strongSelf.client URLProtocolDidFinishLoading:strongSelf];
        }];
    }];
    [self.innerTask resume];
}

- (void)stopLoading {
    self.stopped = YES;
    [self.innerTask cancel];
    self.innerTask = nil;
}

@end

// The app makes its own NSURLSessions, which don't see protocols registered
// with +[NSURLProtocol registerClass:]; add ours to their configuration.
%hook NSURLSession

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate delegateQueue:(NSOperationQueue *)queue {
    if (configuration && ![configuration.protocolClasses containsObject:[AAFeedCacheProtocol class]]) {
        configuration = [configuration copy];
        configuration.protocolClasses = [@[[AAFeedCacheProtocol class]] arrayByAddingObjectsFromArray:configuration.protocolClasses ?: @[]];
    }
    return %orig(configuration, delegate, queue);
}

%end

%ctor {
    AAServedKeys = [NSMutableSet new];

    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    AACacheDirectory = [caches stringByAppendingPathComponent:@"AAFeedCache"];
    [[NSFileManager defaultManager] createDirectoryAtPath:AACacheDirectory withIntermediateDirectories:YES attributes:nil error:nil];

    // created before the hook below is installed, so it doesn't go through AAFeedCacheProtocol
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration defaultSessionConfiguration];
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    AAInnerSession = [NSURLSession sessionWithConfiguration:configuration];

    [NSURLProtocol registerClass:[AAFeedCacheProtocol class]]; // +sharedSession
    %init;
}
