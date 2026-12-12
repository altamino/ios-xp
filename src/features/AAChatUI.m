#import "AAChatUI.h"
#import <objc/runtime.h>

@implementation AAChatButton
+ (instancetype)button:(NSString *)title action:(AAAction)action {
  AAChatButton *button = [[self alloc] initWithFrame:CGRectZero];
  [button setTitle:title forState:UIControlStateNormal];
  [button setTitleColor:UIColor.systemBlueColor forState:UIControlStateNormal];
  button.action = action;
  [button addTarget:button action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
  return button;
}
- (void)tintColorDidChange {
  [super tintColorDidChange];
  [self setTitleColor:self.tintColor forState:UIControlStateNormal];
}
- (void)run { if (self.action) self.action(); }
@end

AAChat *AAParent(UIResponder *view) {
  while (view && ![view isKindOfClass:NSClassFromString(@"NDCChatMessageListViewController")])
    view = view.nextResponder;
  return (AAChat *)view;
}

id<AABuilder> AABuild(AAChat *chat, NDCChatMessage *message) {
  id<AAChatSource> source = chat.dataSource;
  if (![source isKindOfClass:NSClassFromString(@"NDCChatMessageListViewDataSource")] ||
      (message && ![source.threadID isEqual:message.threadID])) return nil;
  id<AAContext> context = source.context;
  NSNumber *scope = message ? AACommunityScope(message) : nil;
  if (scope && scope.integerValue == 0) return context.globalRequestBuilder;
  NSInteger community = scope ? scope.integerValue : source.forcedCommunityID;
  if (!scope && source.forcedCommunityID == 0) return context.globalRequestBuilder;
  return community > 0 ? [context requestBuilderWithCommunityID:community] : context.requestBuilder;
}

NSString *AAPath(AAChat *chat, NSString *suffix) {
  return [NSString stringWithFormat:@"chat/thread/%@/%@",chat.dataSource.threadID,suffix];
}

void AAChoice(UIAlertController *menu, NSString *title, AAAction action) {
  [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
      handler:^(UIAlertAction *item) { if (action) action(); }]];
}

void AASheet(UIViewController *owner, UIAlertController *menu, UIView *anchor) {
  [menu addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.cancel")
      style:UIAlertActionStyleCancel handler:nil]];
  UIView *source = anchor.window ? anchor : owner.view;
  menu.popoverPresentationController.sourceView = source;
  menu.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(source.bounds),
      CGRectGetMidY(source.bounds), 1, 1);
  [owner presentViewController:menu animated:YES completion:nil];
}

void AAError(UIViewController *owner, NSDictionary *response) {
  NSString *reason = AAStr(response[@"api:message"]);
  AANotice(owner, reason.length && ![reason isEqual:@"OK"] ? reason :
      AAT(@"Couldn’t complete the request. Try again.", @"Не удалось выполнить запрос. Попробуйте ещё раз."));
}

void AAImage(UIImageView *target, NSString *url) {
  static char imageKey;
  static NSCache *cache;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 96; cache.totalCostLimit = 24000000; });
  NSURL *remote = [NSURL URLWithString:AAStr(url)];
  if (![remote.scheme.lowercaseString isEqual:@"https"]) return;
  objc_setAssociatedObject(target, &imageKey, url, OBJC_ASSOCIATION_COPY_NONATOMIC);
  target.image = [cache objectForKey:url];
  if (target.image) return;
  __weak UIImageView *weakTarget = target;
  [[NSURLSession.sharedSession dataTaskWithURL:remote completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
    if (e || !data.length || data.length > 20971520) return;
    UIImage *image = [UIImage imageWithData:data];
    if (!image) return;
    [cache setObject:image forKey:url cost:image.size.width * image.size.height * 4];
    dispatch_async(dispatch_get_main_queue(), ^{
      UIImageView *view = weakTarget;
      if (![objc_getAssociatedObject(view, &imageKey) isEqual:url]) return;
      if (!view.window) { view.image = image; return; }
      [UIView transitionWithView:view duration:0.22 options:UIViewAnimationOptionTransitionCrossDissolve |
          UIViewAnimationOptionAllowUserInteraction animations:^{ view.image = image; } completion:nil];
    });
  }] resume];
}
