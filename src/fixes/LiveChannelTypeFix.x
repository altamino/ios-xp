#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

//
// The "go live" button in a chat only shows once the app knows the chat's live
// channel type (NDCRTCChannel.type starts at -1 = unknown). The AltAmino
// websocket only sends that type (t=111) when a live is running, or when one
// ends, so in a quiet chat the button never appears until a live has just
// ended there. When the join reply (t=101) isn't followed by a live channel
// (t=111, or a t=102 user list with people in it), tell the app the chat has
// no live, the same t=111 the server sends when a live ends.
//

static NSMutableDictionary<NSString *, NSNumber *> *AAPendingJoins;   // threadId -> join number
static NSMutableDictionary<NSString *, NSDictionary *> *AAJoinRequests; // t=100 request id -> {threadId, ndcId}
static NSLock *AALiveTypeLock;
static NSUInteger AAJoinCounter;

static NSDictionary *AALiveFrame(id message) {
    NSData *data = [message isKindOfClass:[NSData class]] ? message
                 : [message isKindOfClass:[NSString class]] ? [message dataUsingEncoding:NSUTF8StringEncoding] : nil;
    if (!data || data.length > 512 * 1024) return nil;
    NSDictionary *frame = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![frame isKindOfClass:[NSDictionary class]] || ![frame[@"t"] isKindOfClass:[NSNumber class]] || ![frame[@"o"] isKindOfClass:[NSDictionary class]]) return nil;
    return frame;
}

static NSString *AAString(id value) {
    return [value isKindOfClass:[NSString class]] && [value length] ? value : nil;
}

static void AAClearPending(NSString *threadId) {
    if (!threadId) return;
    [AALiveTypeLock lock];
    [AAPendingJoins removeObjectForKey:threadId];
    [AALiveTypeLock unlock];
}

// the server reported a live (or the end of one) for this chat; nothing to add
static void AANoteServerFrame(NSDictionary *frame) {
    NSInteger t = [frame[@"t"] integerValue];
    NSDictionary *o = frame[@"o"];
    NSString *threadId = AAString(o[@"threadId"]);
    if (t == 111 || t == 115) {
        AAClearPending(threadId);
    } else if (t == 102) {
        NSArray *users = [o[@"userList"] isKindOfClass:[NSArray class]] ? o[@"userList"] : nil;
        if (users.count) AAClearPending(threadId);
    }
}

static void AAScheduleNoLive(id engine, id socket, id joinReply, NSString *threadId, NSNumber *ndcId) {
    [AALiveTypeLock lock];
    NSUInteger join = ++AAJoinCounter;
    AAPendingJoins[threadId] = @(join);
    [AALiveTypeLock unlock];

    BOOL asData = [joinReply isKindOfClass:[NSData class]];
    // deliver on the queue the app reads the socket on
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    dispatch_queue_t queue = NSThread.isMainThread ? dispatch_get_main_queue() : dispatch_get_current_queue();
#pragma clang diagnostic pop
    __weak id weakEngine = engine;
    __weak id weakSocket = socket;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), queue, ^{
        [AALiveTypeLock lock];
        BOOL stillPending = [AAPendingJoins[threadId] isEqualToNumber:@(join)];
        if (stillPending) [AAPendingJoins removeObjectForKey:threadId];
        [AALiveTypeLock unlock];
        id strongEngine = weakEngine;
        SEL receive = @selector(webSocket:didReceiveMessage:);
        if (!stillPending || !strongEngine || ![strongEngine respondsToSelector:receive]) return;

        NSMutableDictionary *o = [@{ @"threadId": threadId, @"channelType": @0, @"status": @0 } mutableCopy];
        if (ndcId) o[@"ndcId"] = ndcId;
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{ @"t": @111, @"o": o } options:0 error:nil];
        if (!data) return;
        id message = asData ? data : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        ((void (*)(id, SEL, id, id))objc_msgSend)(strongEngine, receive, weakSocket, message);
    });
}

%group LiveChannelType

%hook _TtC4Main12NDCRTCEngine

- (void)webSocket:(id)socket didReceiveMessage:(id)message {
    NSDictionary *frame = nil;
    @try {
        frame = AALiveFrame(message);
        if (frame) AANoteServerFrame(frame);
    } @catch (__unused NSException *e) {
        frame = nil;
    }
    %orig(socket, message);

    if ([frame[@"t"] integerValue] != 101) return;
    @try {
        NSDictionary *o = frame[@"o"];
        NSString *threadId = AAString(o[@"threadId"]);
        NSNumber *ndcId = [o[@"ndcId"] isKindOfClass:[NSNumber class]] ? o[@"ndcId"] : nil;
        NSString *requestId = AAString(o[@"id"]);
        if (requestId) {
            [AALiveTypeLock lock];
            NSDictionary *request = AAJoinRequests[requestId];
            [AAJoinRequests removeObjectForKey:requestId];
            [AALiveTypeLock unlock];
            if (!threadId) threadId = request[@"threadId"];
            if (!ndcId) ndcId = request[@"ndcId"];
        }
        if (threadId) AAScheduleNoLive(self, socket, message, threadId, ndcId);
    } @catch (__unused NSException *e) {
    }
}

%end

// remember which chat each join request (t=100) was for, in case the reply leaves it out
%hook NDCSRWebSocket

- (void)writeWithText:(id)text {
    @try {
        NSDictionary *frame = AALiveFrame(text);
        NSDictionary *o = frame[@"o"];
        NSString *requestId = AAString(o[@"id"]), *threadId = AAString(o[@"threadId"]);
        if ([frame[@"t"] integerValue] == 100 && requestId && threadId) {
            NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:threadId forKey:@"threadId"];
            if ([o[@"ndcId"] isKindOfClass:[NSNumber class]]) request[@"ndcId"] = o[@"ndcId"];
            [AALiveTypeLock lock];
            if (AAJoinRequests.count > 64) [AAJoinRequests removeAllObjects];
            AAJoinRequests[requestId] = request;
            [AALiveTypeLock unlock];
        }
    } @catch (__unused NSException *e) {
    }
    %orig(text);
}

%end

%end

%ctor {
    AAPendingJoins = [NSMutableDictionary dictionary];
    AAJoinRequests = [NSMutableDictionary dictionary];
    AALiveTypeLock = [NSLock new];
    if (objc_getClass("_TtC4Main12NDCRTCEngine") && objc_getClass("NDCSRWebSocket")) {
        %init(LiveChannelType);
    }
}
