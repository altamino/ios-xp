#import <UIKit/UIKit.h>
#import "AAChatUI.h"
#import "AAProfile.h"

// YouTube through the AltAmino server, like Android's AltYoutube. XCDYouTubeKit reads stream
// URLs from youtube.com itself; here the server downloads the video once and serves it as an
// mp4 (GET /g/s/media/youtube/{id}), answering "pending" until it's ready. Posts, chats and
// screening rooms all get their video through -getVideoWithIdentifier:completionHandler:.

@interface XCDYouTubeClient : NSObject
@end

@interface AAYouTubeOperation : NSObject
@property(atomic) BOOL cancelled;
- (void)cancel;
@end

@implementation AAYouTubeOperation
- (void)cancel { self.cancelled = YES; }
@end

static NSError *AAYouTubeError(NSString *message) {
  NSString *text = message.length ? message : AAT(@"This YouTube video can’t be played right now.",
                                                  @"Это видео с YouTube сейчас нельзя воспроизвести.");
  return [NSError errorWithDomain:@"AAYouTube" code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

static void AAYouTubeSet(id object, NSString *key, id value) {
  @try {
    [object setValue:value forKey:key];
  } @catch (NSException *e) {
  }
}

// An XCDYouTubeVideo whose streams all point at the server's mp4 (itags the app asks for).
static id AAYouTubeVideo(NSString *videoID, NSDictionary *info) {
  Class type = NSClassFromString(@"XCDYouTubeVideo");
  NSURL *url = [NSURL URLWithString:AAStr(info[@"url"])];
  if (!type || ![url.scheme.lowercaseString isEqual:@"https"]) return nil;
  id video = [type alloc];
  NSMutableDictionary *streams = [NSMutableDictionary dictionary];
  for (NSNumber *itag in @[@18, @22, @36, @37]) streams[itag] = url;
  AAYouTubeSet(video, @"identifier", videoID);
  AAYouTubeSet(video, @"streamURLs", streams);
  AAYouTubeSet(video, @"duration", @([info[@"duration"] doubleValue]));
  AAYouTubeSet(video, @"expirationDate", [NSDate dateWithTimeIntervalSinceNow:6 * 3600]);
  AAYouTubeSet(video, @"thumbnailURL", [NSURL URLWithString:[NSString stringWithFormat:@"https://i.ytimg.com/vi/%@/hqdefault.jpg", videoID]]);
  return video;
}

static void AAYouTubeAsk(NSString *videoID, AAYouTubeOperation *operation, NSInteger attempt, void (^done)(id video, NSError *error)) {
  if (operation.cancelled) return;
  id<AABuilder> builder = AAProfileBuilder(0);
  if (!builder) {
    done(nil, AAYouTubeError(nil));
    return;
  }
  AARequestJSON([builder GET:[@"media/youtube/" stringByAppendingString:videoID] query:nil], ^(NSDictionary *result) {
    if (operation.cancelled) return;
    NSDictionary *info = AADict(result[@"youtube"]);
    NSString *status = AAStr(info[@"status"]);
    if ([status isEqual:@"ready"]) {
      id video = AAYouTubeVideo(videoID, info);
      done(video, video ? nil : AAYouTubeError(nil));
    } else if ((!result || [status isEqual:@"pending"]) && attempt < 45) {
      // the first viewer waits while the server downloads it, up to a few minutes
      double wait = attempt < 8 ? 2.5 : 5;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        AAYouTubeAsk(videoID, operation, attempt + 1, done);
      });
    } else {
      done(nil, AAYouTubeError(nil));
    }
  });
}

%group YouTubePlayback
%hook XCDYouTubeClient
- (id)getVideoWithIdentifier:(NSString *)videoID completionHandler:(void (^)(id video, NSError *error))handler {
  if (![videoID isKindOfClass:NSString.class] || videoID.length != 11 || !handler) return %orig;
  AAYouTubeOperation *operation = [AAYouTubeOperation new];
  void (^done)(id, NSError *) = [handler copy];
  dispatch_async(dispatch_get_main_queue(), ^{
    AAYouTubeAsk(videoID, operation, 0, ^(id video, NSError *error) {
      if (!operation.cancelled) done(video, error);
    });
  });
  return operation;
}
%end
%end

%ctor {
  Class client = objc_getClass("XCDYouTubeClient");
  if (client && class_getInstanceMethod(client, @selector(getVideoWithIdentifier:completionHandler:)) && objc_getClass("XCDYouTubeVideo"))
    %init(YouTubePlayback);
}
