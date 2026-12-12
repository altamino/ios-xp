#import "AAChatUI.h"
#import <AVKit/AVKit.h>
#import <objc/runtime.h>
#import "AAProfile.h"

// A custom asset loader keeps one-view video bytes out of temporary files.
@interface AAViewer : UIViewController <AVAssetResourceLoaderDelegate>
@property(nonatomic,strong) NSData *bytes;
@property(nonatomic,strong) NSURL *remote;
@property(nonatomic,strong) AVPlayerViewController *playback;
@property(nonatomic) BOOL video, privateMedia;
@end

@implementation AAViewer
- (BOOL)resourceLoader:(AVAssetResourceLoader *)loader shouldWaitForLoadingOfRequestedResource:(AVAssetResourceLoadingRequest *)request {
  NSData *bytes = self.bytes;
  if (!bytes.length) return NO;
  request.contentInformationRequest.contentType = @"public.mpeg-4";
  request.contentInformationRequest.contentLength = bytes.length;
  request.contentInformationRequest.byteRangeAccessSupported = YES;
  AVAssetResourceLoadingDataRequest *range = request.dataRequest;
  if (range) {
    long long start = MAX(range.requestedOffset,range.currentOffset);
    if (start < 0 || start >= (long long)bytes.length) return NO;
    NSUInteger end = range.requestsAllDataToEndOfResource ? bytes.length :
        MIN(bytes.length,(NSUInteger)(range.requestedOffset+range.requestedLength));
    if (end < (NSUInteger)start) return NO;
    [range respondWithData:[bytes subdataWithRange:NSMakeRange((NSUInteger)start,end-(NSUInteger)start)]];
  }
  [request finishLoading];
  return YES;
}
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.blackColor;
  if (self.privateMedia) {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(hideMedia)
        name:UIApplicationWillResignActiveNotification object:nil];
  }
  UIView *content;
  if (self.video) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:self.remote ?: [NSURL URLWithString:@"aa-private://media/clip.mp4"] options:nil];
    if (self.bytes) [asset.resourceLoader setDelegate:self queue:dispatch_get_main_queue()];
    self.playback = [AVPlayerViewController new];
    self.playback.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
    if (self.privateMedia) {
      self.playback.allowsPictureInPicturePlayback = NO;
      self.playback.player.allowsExternalPlayback = NO;
    }
    [self addChildViewController:self.playback];
    content = self.playback.view;
  } else {
    UIImageView *image = [UIImageView new];
    image.contentMode = UIViewContentModeScaleAspectFit;
    if (self.bytes) image.image = [UIImage imageWithData:self.bytes];
    else AAImage(image,self.remote.absoluteString);
    content = image;
  }
  content.frame = self.view.bounds;
  content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.view addSubview:content];
  [self.playback didMoveToParentViewController:self];
  [self.playback.player play];
  __weak AAViewer *weakSelf = self;
  UIButton *close = [AAChatButton button:@"✕" action:^{ [weakSelf hideMedia]; }];
  close.accessibilityLabel = AAT(@"Close",@"Закрыть");
  close.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.85];
  close.layer.cornerRadius = 22; close.tintColor = UIColor.whiteColor;
  close.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:close];
  [NSLayoutConstraint activateConstraints:@[
    [close.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:6],
    [close.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-12],
    [close.widthAnchor constraintEqualToConstant:44],[close.heightAnchor constraintEqualToConstant:44]]];
}
- (void)hideMedia {
  [self.playback.player pause];
  self.playback.player = nil;
  self.bytes = nil;
  if (self.privateMedia) self.view.hidden = YES;
  [self dismissViewControllerAnimated:!self.privateMedia completion:nil];
}
@end

void AAShowMedia(UIViewController *owner, NSURL *url, BOOL video) {
  if (![url.scheme.lowercaseString isEqual:@"https"]) return;
  AAViewer *viewer = [AAViewer new];
  viewer.remote = url; viewer.video = video;
  viewer.modalPresentationStyle = UIModalPresentationFullScreen;
  [owner presentViewController:viewer animated:YES completion:nil];
}

static char AAConsumedKey, AAOpeningKey;

BOOL AAOnceConsumed(NDCChatMessage *message) {
  return objc_getAssociatedObject(message,&AAConsumedKey) != nil;
}

static void AAConsumed(AAChat *chat,NDCChatMessage *message) {
  objc_setAssociatedObject(message,&AAConsumedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  AARefreshCells(chat);
}

void AAOpenOnce(AAChat *chat, NDCChatMessage *message) {
  NSString *identifier = AAExtras(message)[@"once"][@"id"];
  if (!identifier.length || chat.presentedViewController || objc_getAssociatedObject(message,&AAOpeningKey)) return;
  if (AAOnceConsumed(message)) return;
  objc_setAssociatedObject(message,&AAOpeningKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  id<AABuilder> builder = AABuild(chat,message);
  NSString *path = [@"chat/view-once/" stringByAppendingString:identifier];
  NSString *unavailable = AAT(@"Already opened or unavailable.",@"Уже открыто или недоступно.");
  AARequestJSON([builder GET:path query:nil],^(NSDictionary *state) {
    objc_setAssociatedObject(message,&AAOpeningKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!chat.viewIfLoaded.window || chat.presentedViewController) return;
    BOOL sender = [state[@"sender"] boolValue];
    if ([state[@"opened"] boolValue]) AAConsumed(chat,message);
    if (!state[@"viewOnceId"] || [state[@"opened"] boolValue] || [state[@"expired"] boolValue] ||
        (sender && ![state[@"canPreview"] boolValue])) { AANotice(chat,unavailable); return; }
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:
        sender ? AAT(@"Preview",@"Предпросмотр") : AAT(@"Open once?",@"Открыть один раз?")
        message:sender ? nil : AAT(@"Opening consumes your view, even if playback fails.",
            @"Просмотр будет использован, даже если воспроизведение не удастся.")
        preferredStyle:UIAlertControllerStyleAlert];
    AAChoice(confirm,AAT(@"Open",@"Открыть"),^{
      if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
      id<AARequest> req = sender ? [builder GET:[path stringByAppendingString:@"/preview"] query:nil] :
                                   [builder POST:[path stringByAppendingString:@"/open"] body:@{}];
      objc_setAssociatedObject(message,&AAOpeningKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      AARequestJSON(req,^(NSDictionary *result) {
        objc_setAssociatedObject(message,&AAOpeningKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sender && [result[@"opened"] boolValue]) AAConsumed(chat,message);
        NSString *encoded = AAStr(result[@"media"]);
        if (!encoded.length || encoded.length>8388608 || ![result[@"viewOnceId"] isEqual:identifier]) {
          AANotice(chat,unavailable); return;
        }
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            !chat.viewIfLoaded.window || chat.presentedViewController) return;
        AAViewer *viewer = [AAViewer new];
        viewer.bytes = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
        viewer.video = [result[@"video"] boolValue]; viewer.privateMedia = YES;
        if (!viewer.bytes.length || (!viewer.video && ![UIImage imageWithData:viewer.bytes])) {
          AANotice(chat,unavailable); return;
        }
        viewer.modalPresentationStyle = UIModalPresentationFullScreen;
        [chat presentViewController:viewer animated:YES completion:nil];
      });
    });
    AASheet(chat,confirm,nil);
  });
}

#pragma mark - album gallery

@interface AAGallery : UIViewController <UIScrollViewDelegate>
@property(nonatomic,copy) NSArray<NSDictionary *> *tiles;
@property(nonatomic) NSUInteger index;
@property(nonatomic,strong) UIScrollView *pager;
@property(nonatomic,strong) UILabel *counter;
@property(nonatomic,strong) NSMutableArray<UIScrollView *> *pages;
@end

@implementation AAGallery
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.blackColor;
  self.pager = [[UIScrollView alloc] initWithFrame:self.view.bounds];
  self.pager.pagingEnabled = YES;
  self.pager.showsHorizontalScrollIndicator = NO;
  self.pager.delegate = self;
  self.pager.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  if (@available(iOS 13.0,*)) self.pager.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  [self.view addSubview:self.pager];
  self.pages = [NSMutableArray array];
  for (NSDictionary *tile in self.tiles) {
    UIScrollView *page = [UIScrollView new];
    page.delegate = self;
    page.maximumZoomScale = 3;
    page.showsVerticalScrollIndicator = NO;
    page.showsHorizontalScrollIndicator = NO;
    UIImageView *image = [UIImageView new];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.tag = 5;
    [page addSubview:image];
    BOOL video = [tile[@"video"] boolValue];
    if (!video) AAImage(image,tile[@"url"]);
    else {
      __weak AAGallery *weakSelf = self;
      UIButton *play = [AAChatButton button:@"" action:^{
        AAShowMedia(weakSelf,[NSURL URLWithString:AAStr(tile[@"url"])],YES);
      }];
      [play setImage:[UIImage systemImageNamed:@"play.circle.fill"] forState:UIControlStateNormal];
      [play setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:64] forImageInState:UIControlStateNormal];
      play.tintColor = UIColor.whiteColor;
      play.accessibilityLabel = AAT(@"Play video",@"Воспроизвести видео");
      play.tag = 6;
      [page addSubview:play];
    }
    UITapGestureRecognizer *zoom = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(zoom:)];
    zoom.numberOfTapsRequired = 2;
    [page addGestureRecognizer:zoom];
    [self.pager addSubview:page];
    [self.pages addObject:page];
  }
  UIPanGestureRecognizer *pull = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pull:)];
  [self.view addGestureRecognizer:pull];
  __weak AAGallery *weakSelf = self;
  UIButton *close = [AAChatButton button:@"" action:^{ [weakSelf dismissViewControllerAnimated:YES completion:nil]; }];
  [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
  close.accessibilityLabel = AAT(@"Close",@"Закрыть");
  close.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.8];
  close.layer.cornerRadius = 20; close.tintColor = UIColor.whiteColor;
  close.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:close];
  self.counter = [UILabel new];
  self.counter.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
  self.counter.textColor = UIColor.whiteColor;
  self.counter.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:self.counter];
  [NSLayoutConstraint activateConstraints:@[
    [close.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
    [close.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-14],
    [close.widthAnchor constraintEqualToConstant:40],[close.heightAnchor constraintEqualToConstant:40],
    [self.counter.centerYAnchor constraintEqualToAnchor:close.centerYAnchor],
    [self.counter.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor]]];
  [self updateCounter];
}
- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  CGSize size = self.view.bounds.size;
  [self.pages enumerateObjectsUsingBlock:^(UIScrollView *page,NSUInteger i,BOOL *stop) {
    page.frame = CGRectMake(i*size.width,0,size.width,size.height);
    [page viewWithTag:5].frame = page.bounds;
    UIView *play = [page viewWithTag:6];
    play.frame = CGRectMake(0,0,96,96);
    play.center = CGPointMake(size.width/2,size.height/2);
  }];
  self.pager.contentSize = CGSizeMake(size.width*self.pages.count,size.height);
  self.pager.contentOffset = CGPointMake(size.width*self.index,0);
}
- (void)updateCounter {
  self.counter.text = self.tiles.count > 1 ?
      [NSString stringWithFormat:@"%lu / %lu",(unsigned long)self.index+1,(unsigned long)self.tiles.count] : @"";
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)view {
  return view == self.pager ? nil : [view viewWithTag:5];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)view {
  if (view != self.pager) return;
  NSUInteger page = (NSUInteger)lround(view.contentOffset.x/MAX(1,view.bounds.size.width));
  if (page == self.index) return;
  for (UIScrollView *other in self.pages) [other setZoomScale:1 animated:NO];
  self.index = MIN(page,self.tiles.count-1);
  AAHaptic(AAHapticSelection);
  [self updateCounter];
}
- (void)zoom:(UITapGestureRecognizer *)tap {
  UIScrollView *page = (UIScrollView *)tap.view;
  if (page.zoomScale > 1) { [page setZoomScale:1 animated:YES]; return; }
  CGPoint at = [tap locationInView:[page viewWithTag:5]];
  [page zoomToRect:CGRectMake(at.x-60,at.y-60,120,120) animated:YES];
}
- (void)pull:(UIPanGestureRecognizer *)pan {
  UIScrollView *page = self.index < self.pages.count ? self.pages[self.index] : nil;
  if (page.zoomScale > 1) return;
  CGPoint move = [pan translationInView:self.view];
  if (pan.state == UIGestureRecognizerStateChanged) {
    if (fabs(move.y) < fabs(move.x)) return;
    self.pager.transform = CGAffineTransformMakeTranslation(0,move.y);
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:MAX(0.3,1-fabs(move.y)/400)];
  } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
    if (fabs(move.y) > 120 || fabs([pan velocityInView:self.view].y) > 900) {
      [self dismissViewControllerAnimated:YES completion:nil];
      return;
    }
    [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0 options:0 animations:^{
      self.pager.transform = CGAffineTransformIdentity;
      self.view.backgroundColor = UIColor.blackColor;
    } completion:nil];
  }
}
@end

void AAShowAlbum(UIViewController *owner, NSArray<NSDictionary *> *tiles, NSUInteger index) {
  if (!owner || owner.presentedViewController || !tiles.count) return;
  AAGallery *gallery = [AAGallery new];
  gallery.tiles = tiles;
  gallery.index = MIN(index,tiles.count-1);
  gallery.modalPresentationStyle = UIModalPresentationOverFullScreen;
  gallery.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
  [owner presentViewController:gallery animated:YES completion:nil];
}
