#import <Foundation/Foundation.h>

static NSURLRequest *blockedRequest;
static NSArray<NSString *> *trackersURLs;

%hook NSURLSession

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData * _Nullable data, NSURLResponse * _Nullable response, NSError * _Nullable error))completionHandler {
    NSURL *url = request.URL;
    NSString *host = url.host;

    if (host) {
        for (NSString *tracker in trackersURLs) {
            if ([host containsString:tracker]) {
                return %orig(blockedRequest, completionHandler);
            }
        }
    }

    return %orig;
}

%end

%hook NDCRTCEngine

- (id)initWithURLs:(NSArray<NSURL *> *)urls {
    NSURL *firstURL = urls.firstObject;
    if (firstURL.host && [firstURL.host containsString:@"ws-log"]) {
        return nil;
    }
    return %orig;
}

%end

%hook Tapjoy

+ (id)connect:(NSString *)sdkKey {
    return nil;
}

%end

%hook NDCRTCAnalzyerWritter

- (id)initWithEngine:(id)engine {
    return nil;
}

%end

%hook APMMeasurement

- (BOOL)isEnabled {
    return NO;
}

%end

// Firebase's GoogleDataTransport can never upload (firebaselogging is blocked above), so it kept
// every event on disk and retried forever: each upload attempt moved the whole backlog (15k files
// after a few days) into a batch and back, burning about half a CPU core and heating the phone.
// Drop the events instead and switch the uploader off.
%group GoogleDataTransport

%hook GDTCORTransport

- (void)sendDataEvent:(id)event {
}

- (void)sendTelemetryEvent:(id)event {
}

- (void)sendDataEvent:(id)event onComplete:(void (^)(BOOL wasWritten, NSError *error))completion {
    if (completion) completion(NO, nil);
}

- (void)sendTelemetryEvent:(id)event onComplete:(void (^)(BOOL wasWritten, NSError *error))completion {
    if (completion) completion(NO, nil);
}

%end

%hook GDTCORUploadCoordinator

- (void)startTimer {
}

- (void)forceUploadForTarget:(NSInteger)target {
}

- (void)uploadTargets:(id)targets conditions:(NSInteger)conditions {
}

%end

%end

// remove the events GoogleDataTransport saved before this fix
static void AARemoveGoogleEventBacklog(void) {
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    NSFileManager *files = [NSFileManager defaultManager];
    for (NSString *root in @[caches ?: @"", support ?: @""]) {
        if (!root.length) continue;
        NSString *storage = [root stringByAppendingPathComponent:@"google-sdks-events/GDTCORFlatFileStorage"];
        for (NSString *name in @[@"gdt_event_data", @"gdt_batch_data"]) {
            NSString *path = [storage stringByAppendingPathComponent:name];
            if ([files fileExistsAtPath:path]) [files removeItemAtPath:path error:nil];
        }
    }
}


%ctor {
    blockedRequest = [NSURLRequest requestWithURL:[NSURL URLWithString:@"http://localhost"]];
    trackersURLs = @[
        @"assemblyexchange.com",
        @"amazon-adsystem.com",
        @"media-lab.ai",
        @"scorecardresearch.com",
        @"applovin.com",
        @"applvn.com",
        @"facebook.com",
        @"whisper.sh",
        @"vungle.com",
        @"doubleclick.net",
        @"fundingchoicesmessages",
        @"firebaselogging"
    ];


    if (objc_getClass("GDTCORTransport") && objc_getClass("GDTCORUploadCoordinator")) {
        %init(GoogleDataTransport);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            AARemoveGoogleEventBacklog();
        });
    }

    // Required to hook Swift classes with module prefixes (e.g., "Main.ClassName")
    %init(
        NDCRTCEngine = objc_getClass("Main.NDCRTCEngine"),
        NDCRTCAnalzyerWritter = objc_getClass("Main.NDCRTCAnalzyerWritter")
    );
}
