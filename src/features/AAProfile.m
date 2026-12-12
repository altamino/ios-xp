#import "AAProfile.h"
#import "AAChatUI.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

void AAHaptic(AAHapticKind kind) {
  switch (kind) {
  case AAHapticSelection: {
    UISelectionFeedbackGenerator *g = [UISelectionFeedbackGenerator new];
    [g selectionChanged];
    break;
  }
  case AAHapticSuccess: {
    UINotificationFeedbackGenerator *g = [UINotificationFeedbackGenerator new];
    [g notificationOccurred:UINotificationFeedbackTypeSuccess];
    break;
  }
  default: {
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc]
        initWithStyle:kind == AAHapticMedium ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleLight];
    [g impactOccurred];
  }
  }
}

UIColor *AAHexColor(NSString *hex) {
  if (![hex isKindOfClass:NSString.class] || hex.length != 7 || ![hex hasPrefix:@"#"]) return nil;
  unsigned value = 0;
  if (![[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&value]) return nil;
  return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0
                          blue:(value & 255) / 255.0 alpha:1];
}

NSDictionary *AAUserExt(id user) {
  if (![user respondsToSelector:@selector(extensions)]) return @{};
  return AADict([(id<AAUserRef>)user extensions]);
}

NSArray<UIColor *> *AAColorsFromHex(NSArray *hex) {
  NSMutableArray *colors = [NSMutableArray array];
  for (NSString *value in AAList(hex)) {
    UIColor *color = AAHexColor(value);
    if (color) [colors addObject:color];
    if (colors.count == 2) break;
  }
  return colors.count ? colors : nil;
}

NSArray<UIColor *> *AANameColors(NSDictionary *extensions) {
  return AAColorsFromHex(AADict(extensions[@"altaminoNameStyle"])[@"colors"]);
}

UIImage *AAGradientImage(NSArray<UIColor *> *colors, CGSize size, BOOL vertical) {
  if (!colors.count || size.width < 1 || size.height < 1) return nil;
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    NSArray *refs = @[(id)colors.firstObject.CGColor, (id)colors.lastObject.CGColor];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)refs, NULL);
    CGPoint end = vertical ? CGPointMake(0, size.height) : CGPointMake(size.width, 0);
    CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, end,
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
  }];
}

static char AAPaintedKey, AAOriginalKey;

void AAPaintLabel(UILabel *label, NSArray<UIColor *> *colors) {
  if (!label) return;
  UIColor *painted = objc_getAssociatedObject(label, &AAPaintedKey);
  if (!colors.count) {
    if (painted && label.textColor == painted) label.textColor = objc_getAssociatedObject(label, &AAOriginalKey);
    objc_setAssociatedObject(label, &AAPaintedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return;
  }
  if (!painted || label.textColor != painted)
    objc_setAssociatedObject(label, &AAOriginalKey, label.textColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  UIColor *color = colors.firstObject;
  CGSize box = label.bounds.size;
  if (colors.count > 1 && box.width >= 1 && box.height >= 1) {
    // Pattern colors tile from the label origin, so the gradient spans only the drawn text.
    CGFloat text = MIN(box.width, label.intrinsicContentSize.width);
    CGFloat start = 0;
    if (label.textAlignment == NSTextAlignmentCenter) start = (box.width - text) / 2;
    else if (label.textAlignment == NSTextAlignmentRight ||
             (label.textAlignment == NSTextAlignmentNatural &&
              label.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft))
      start = box.width - text;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
      NSArray *refs = @[(id)colors.firstObject.CGColor, (id)colors.lastObject.CGColor];
      CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
      CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)refs, NULL);
      CGContextDrawLinearGradient(context.CGContext, gradient, CGPointMake(start, 0),
          CGPointMake(start + MAX(text, 1), 0),
          kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
      CGGradientRelease(gradient);
      CGColorSpaceRelease(space);
    }];
    color = [UIColor colorWithPatternImage:image];
  }
  objc_setAssociatedObject(label, &AAPaintedKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  label.textColor = color;
}

UIView *AABadgeView(NSDictionary *badge, CGFloat side) {
  NSString *kind = AAStr(badge[@"kind"]);
  if ([kind isEqual:@"emoji"] && AAStr(badge[@"value"]).length) {
    UILabel *label = [UILabel new];
    label.text = badge[@"value"];
    label.font = [UIFont systemFontOfSize:side * 0.82];
    label.textAlignment = NSTextAlignmentCenter;
    label.frame = CGRectMake(0, 0, side, side);
    label.accessibilityLabel = AAStr(badge[@"label"]);
    return label;
  }
  NSString *icon = AAStr(badge[@"icon"]);
  if (([kind isEqual:@"sticker"] || [kind isEqual:@"awarded"]) && [icon hasPrefix:@"https://"]) {
    UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.accessibilityLabel = AAStr(badge[@"label"]);
    image.isAccessibilityElement = YES;
    AAImage(image, icon);
    return image;
  }
  return nil;
}

id<AABuilder> AAProfileBuilder(NSInteger community) {
  Class<AAContext> type = NSClassFromString(@"NDCContext");
  id<AAContext> context = [(id)type respondsToSelector:@selector(rootWindowTopVCContext)] ?
      [type rootWindowTopVCContext] : nil;
  if (!context) return nil;
  return community > 0 ? [context requestBuilderWithCommunityID:community] : context.globalRequestBuilder;
}

NSString *AACurrentUserID(void) {
  Class<AAContext> type = NSClassFromString(@"NDCContext");
  if (![(id)type respondsToSelector:@selector(rootWindowTopVCContext)]) return nil;
  return AAStr([type rootWindowTopVCContext].session.userID);
}

UIViewController *AATopController(void) {
  UIWindow *window = nil;
  for (UIWindow *candidate in UIApplication.sharedApplication.windows)
    if (candidate.isKeyWindow) { window = candidate; break; }
  UIViewController *top = window.rootViewController;
  while (top.presentedViewController && !top.presentedViewController.isBeingDismissed)
    top = top.presentedViewController;
  return top;
}

#pragma mark - music

@interface AAMusicPlayer : NSObject
@property(nonatomic,strong) AVPlayer *player;
@property(nonatomic,strong) id loopObserver;
@property(nonatomic,copy) NSString *source;
@property(nonatomic) BOOL loading;
+ (instancetype)shared;
@end

@implementation AAMusicPlayer
+ (instancetype)shared {
  static AAMusicPlayer *player;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    player = [AAMusicPlayer new];
    [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
      if (note.object != player.player.currentItem) return;
      [player.player seekToTime:kCMTimeZero];
      [player.player play];
    }];
  });
  return player;
}
- (BOOL)playing { return self.player.rate > 0; }
- (void)stop {
  if (self.loopObserver) [self.player removeTimeObserver:self.loopObserver];
  self.loopObserver = nil;
  [self.player pause];
  self.player = nil;
  self.source = nil;
  [NSNotificationCenter.defaultCenter postNotificationName:@"AAMusicChanged" object:nil];
}
- (void)playURL:(NSURL *)url key:(NSString *)key clip:(NSDictionary *)clip {
  [self stop];
  if (![url.scheme.lowercaseString isEqual:@"https"]) return;
  [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback
      withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
  [[AVAudioSession sharedInstance] setActive:YES error:nil];
  self.source = key;
  self.player = [AVPlayer playerWithURL:url];
  NSNumber *start = clip[@"startMs"], *end = clip[@"endMs"];
  if ([start isKindOfClass:NSNumber.class] && [end isKindOfClass:NSNumber.class] && end.integerValue > start.integerValue) {
    CMTime from = CMTimeMake(start.integerValue, 1000), to = CMTimeMake(end.integerValue, 1000);
    [self.player seekToTime:from];
    __weak AAMusicPlayer *weakSelf = self;
    self.loopObserver = [self.player addBoundaryTimeObserverForTimes:@[[NSValue valueWithCMTime:to]]
        queue:dispatch_get_main_queue() usingBlock:^{ [weakSelf.player seekToTime:from]; }];
  }
  [self.player play];
  [NSNotificationCenter.defaultCenter postNotificationName:@"AAMusicChanged" object:nil];
}
- (void)play:(NSDictionary *)music {
  NSString *kind = AAStr(music[@"kind"]);
  NSString *key = [NSString stringWithFormat:@"%@|%@", AAStr(music[@"url"]), AAStr(music[@"updatedTime"])];
  if ([kind isEqual:@"spotify"]) {
    NSURL *url = [NSURL URLWithString:AAStr(music[@"url"])];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    return;
  }
  if ([kind isEqual:@"youtube"]) {
    [self stop];
    self.loading = YES;
    self.source = key;
    [NSNotificationCenter.defaultCenter postNotificationName:@"AAMusicChanged" object:nil];
    [self resolve:AAStr(music[@"videoId"]) key:key clip:music[@"clip"] attempt:0];
    return;
  }
  [self playURL:[NSURL URLWithString:AAStr(music[@"url"])] key:key clip:AADict(music[@"clip"])];
}
- (void)resolve:(NSString *)video key:(NSString *)key clip:(NSDictionary *)clip attempt:(NSInteger)attempt {
  id<AABuilder> builder = AAProfileBuilder(0);
  if (!video.length || !builder) { self.loading = NO; [self stop]; return; }
  NSString *path = [@"music/youtube/" stringByAppendingString:video];
  AARequestJSON([builder GET:path query:nil], ^(NSDictionary *result) {
    if (![self.source isEqual:key]) return;
    NSDictionary *info = AADict(result[@"youtube"]);
    if ([info[@"status"] isEqual:@"ready"]) {
      self.loading = NO;
      [self playURL:[NSURL URLWithString:AAStr(info[@"url"])] key:key clip:AADict(clip)];
    } else if ((!result || [info[@"status"] isEqual:@"pending"]) && attempt < 45) {
      // The server downloads the video first; that can take a minute or two the first time.
      double wait = attempt < 8 ? 2.5 : 5;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self resolve:video key:key clip:clip attempt:attempt + 1];
      });
    } else {
      self.loading = NO;
      [self stop];
      UIViewController *top = AATopController();
      if (top) AANotice(top, AAT(@"This YouTube song can’t be played right now.", @"Эту песню с YouTube сейчас нельзя воспроизвести."));
    }
  });
}
@end

void AAStopProfileMusic(void) { [[AAMusicPlayer shared] stop]; }

@interface AAMusicPillView : UIControl
@property(nonatomic,copy) NSDictionary *music;
@property(nonatomic,strong) UIImageView *cover;
@property(nonatomic,strong) UILabel *title, *artist;
@property(nonatomic,strong) UIImageView *glyph;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@end

@implementation AAMusicPillView
- (instancetype)initWithMusic:(NSDictionary *)music {
  if ((self = [super initWithFrame:CGRectMake(0, 0, 230, 46)])) {
    _music = [music copy];
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    glass.frame = self.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    glass.userInteractionEnabled = NO;
    glass.layer.cornerRadius = 23; glass.clipsToBounds = YES;
    [self addSubview:glass];
    _cover = [[UIImageView alloc] initWithFrame:CGRectMake(6, 6, 34, 34)];
    _cover.layer.cornerRadius = 17; _cover.clipsToBounds = YES;
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _cover.image = [UIImage systemImageNamed:@"music.note"];
    _cover.tintColor = UIColor.whiteColor;
    [self addSubview:_cover];
    if (AAStr(music[@"cover"]).length) AAImage(_cover, music[@"cover"]);
    _title = [[UILabel alloc] initWithFrame:CGRectMake(48, 6, 140, 18)];
    _title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _title.textColor = UIColor.whiteColor;
    _title.text = AAStr(music[@"title"]).length ? music[@"title"] : AAT(@"Profile music", @"Музыка профиля");
    _artist = [[UILabel alloc] initWithFrame:CGRectMake(48, 23, 140, 16)];
    _artist.font = [UIFont systemFontOfSize:11];
    _artist.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    _artist.text = AAStr(music[@"artist"]);
    [self addSubview:_title]; [self addSubview:_artist];
    _glyph = [[UIImageView alloc] initWithFrame:CGRectMake(196, 13, 20, 20)];
    _glyph.tintColor = UIColor.whiteColor;
    _glyph.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_glyph];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = UIColor.whiteColor;
    _spinner.center = _glyph.center;
    [self addSubview:_spinner];
    [self addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:@"AAMusicChanged" object:nil];
    [self refresh];
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
  CGFloat side = h - 12;
  self.cover.frame = CGRectMake(6, 6, side, side);
  self.cover.layer.cornerRadius = side / 2;
  CGFloat x = side + 14, text = MAX(20, w - x - 34);
  self.title.frame = CGRectMake(x, h / 2 - 17, text, 18);
  self.artist.frame = CGRectMake(x, h / 2, text, 16);
  self.glyph.frame = CGRectMake(w - 30, h / 2 - 10, 20, 20);
  self.spinner.center = self.glyph.center;
  self.subviews.firstObject.layer.cornerRadius = h / 2;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (NSString *)key {
  return [NSString stringWithFormat:@"%@|%@", AAStr(self.music[@"url"]), AAStr(self.music[@"updatedTime"])];
}
- (void)refresh {
  AAMusicPlayer *player = [AAMusicPlayer shared];
  BOOL mine = [player.source isEqual:self.key];
  BOOL loading = mine && player.loading;
  loading ? [self.spinner startAnimating] : [self.spinner stopAnimating];
  self.glyph.hidden = loading;
  NSString *symbol = [self.music[@"kind"] isEqual:@"spotify"] ? @"arrow.up.right" :
      (mine && player.player ? @"pause.fill" : @"play.fill");
  self.glyph.image = [UIImage systemImageNamed:symbol];
  self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", self.title.text, self.artist.text];
}
- (void)toggle {
  AAHaptic(AAHapticLight);
  AAMusicPlayer *player = [AAMusicPlayer shared];
  if ([player.source isEqual:self.key]) [player stop];
  else [player play:self.music];
}
- (void)willMoveToWindow:(UIWindow *)window {
  [super willMoveToWindow:window];
  if (!window && [[AAMusicPlayer shared].source isEqual:self.key]) [[AAMusicPlayer shared] stop];
}
@end

UIView *AAMusicPill(NSDictionary *music) {
  if (!AAStr(music[@"url"]).length) return nil;
  return [[AAMusicPillView alloc] initWithMusic:music];
}

@interface AAMusicButtonView : UIButton
@property(nonatomic,copy) NSDictionary *music;
@end

@implementation AAMusicButtonView
- (NSString *)key {
  return [NSString stringWithFormat:@"%@|%@", AAStr(self.music[@"url"]), AAStr(self.music[@"updatedTime"])];
}
- (void)refresh {
  AAMusicPlayer *player = [AAMusicPlayer shared];
  BOOL mine = [player.source isEqual:self.key] && player.player;
  [self setImage:[UIImage systemImageNamed:mine ? @"pause.circle.fill" : @"play.circle.fill"] forState:UIControlStateNormal];
  self.accessibilityLabel = mine ? AAT(@"Pause preview", @"Пауза") : AAT(@"Play preview", @"Прослушать");
}
- (void)toggle {
  AAHaptic(AAHapticLight);
  AAMusicPlayer *player = [AAMusicPlayer shared];
  if ([player.source isEqual:self.key]) [player stop];
  else [player play:self.music];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

UIButton *AAMusicButton(NSDictionary *music) {
  AAMusicButtonView *button = [AAMusicButtonView buttonWithType:UIButtonTypeSystem];
  button.music = music;
  button.tintColor = UIColor.systemIndigoColor;
  [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:28] forImageInState:UIControlStateNormal];
  [button addTarget:button action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
  [NSNotificationCenter.defaultCenter addObserver:button selector:@selector(refresh) name:@"AAMusicChanged" object:nil];
  [button refresh];
  return button;
}
