#import <Foundation/Foundation.h>
#import <objc/runtime.h>

//
// Before signed actions (sending a chat message included) the app asks App
// Attest for a key and then POSTs it to service.aminoapps.com/.../security/public_key.
// On a sideloaded, re-signed app App Attest can never succeed, so every send
// waits on it before giving up. Fail it straight away with
// DCErrorFeatureUnsupported so the app takes its fallback path at once.
//
@interface DCAppAttestService : NSObject
@end

@interface AAAttestationTask : NSObject
- (id)initWithTask:(NSURLSessionTask *)task session:(id)session streamData:(id)data completionHandler:(id)handler;
@end

static NSError *AAAppAttestUnsupportedError(void) {
    return [NSError errorWithDomain:@"com.apple.devicecheck.error"
                               code:1 // DCErrorFeatureUnsupported
                           userInfo:@{NSLocalizedDescriptionKey: @"App Attest is unavailable in sideloaded builds"}];
}

%group AppAttest

%hook DCAppAttestService

- (void)generateKeyWithCompletionHandler:(void (^)(NSString *, NSError *))completionHandler {
    if (!completionHandler) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        completionHandler(nil, AAAppAttestUnsupportedError());
    });
}

- (void)attestKey:(NSString *)keyId clientDataHash:(NSData *)clientDataHash completionHandler:(void (^)(NSData *, NSError *))completionHandler {
    if (!completionHandler) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        completionHandler(nil, AAAppAttestUnsupportedError());
    });
}

- (void)generateAssertion:(NSString *)keyId clientDataHash:(NSData *)clientDataHash completionHandler:(void (^)(NSData *, NSError *))completionHandler {
    if (!completionHandler) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        completionHandler(nil, AAAppAttestUnsupportedError());
    });
}

%end

%end

//
// Every request that isn't a GET is wrapped in an AttestationTask. It asks for a
// key (one request at a time, with retries) and only sends the real request once
// that has succeeded or failed. The key only means something to the original
// servers, so start the real request at once, like the app does for a GET and
// after a failed attestation.
//
%group AttestationTask

%hook AAAttestationTask

- (id)initWithTask:(NSURLSessionTask *)task session:(id)session streamData:(id)data completionHandler:(id)handler {
    id wrapper = %orig;
    objc_setAssociatedObject(wrapper, @selector(initWithTask:session:streamData:completionHandler:), task, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return wrapper;
}

- (void)resume {
    NSURLSessionTask *task = objc_getAssociatedObject(self, @selector(initWithTask:session:streamData:completionHandler:));
    if (task) [task resume];
    else %orig;
}

%end

%end

%ctor {
    if (objc_getClass("DCAppAttestService")) {
        %init(AppAttest);
    }
    Class wrapper = objc_getClass("_TtC6ndckit15AttestationTask");
    if (wrapper) {
        %init(AttestationTask, AAAttestationTask = wrapper);
    }
}
