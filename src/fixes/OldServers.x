#import <Foundation/Foundation.h>

#import "../settings/AASettings.h"

//
// Keeps the app away from the original company's servers.
//
// Redirection.x rewrites addresses made through NSURL, but Swift's URL(string:)
// and URL components don't pass through it. Whatever still points at an old
// domain is refused here, before a connection is made.
//
static BOOL AAIsOldHost(NSString *host) {
    host = host.lowercaseString;
    if (!host.length) return NO;
    NSString *target = [AASettings shared].effectiveBaseDomain.lowercaseString;
    for (NSString *domain in @[@"aminoapps.com", @"narvii.com", @"narvii.atlassian.net"]) {
        if (![host isEqualToString:domain] && ![host hasSuffix:[@"." stringByAppendingString:domain]]) continue;
        return ![domain isEqualToString:target]; // a custom server set to this domain is allowed
    }
    return NO;
}

@interface AAOldServerBlock : NSURLProtocol
@end

@implementation AAOldServerBlock

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return AAIsOldHost(request.URL.host);
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSLog(@"[aa-xp] refused a request to %@", self.request.URL.host);
    [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotFindHost userInfo:nil]];
}

- (void)stopLoading {
}

@end

static NSURLSessionConfiguration *AAGuarded(NSURLSessionConfiguration *configuration) {
    if (!configuration || [configuration.protocolClasses containsObject:AAOldServerBlock.class]) return configuration;
    configuration = [configuration copy];
    configuration.protocolClasses = [@[AAOldServerBlock.class] arrayByAddingObjectsFromArray:configuration.protocolClasses ?: @[]];
    return configuration;
}

%hook NSURLSession

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration {
    return %orig(AAGuarded(configuration));
}

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate delegateQueue:(NSOperationQueue *)queue {
    return %orig(AAGuarded(configuration), delegate, queue);
}

%end

// web pages opened inside the app
%hook NDCWebViewController

- (id)initWithURL:(NSURL *)url sourceObject:(id)object {
    if (AAIsOldHost(url.host)) url = [NSURL URLWithString:url.absoluteString]; // goes through Redirection.x
    return %orig(url, object);
}

%end

// the developers' own bug reporter, which posts to the old company's Jira or mails it
%hook DTKJira

- (void)reportIssue:(id)issue appendsAboutInfo:(BOOL)info fromVC:(id)controller {
}

- (void)reportIssueViaMail:(id)issue appendsAboutInfo:(BOOL)info fromVC:(id)controller {
}

%end

%ctor {
    [NSURLProtocol registerClass:AAOldServerBlock.class]; // +sharedSession
    %init;
}
