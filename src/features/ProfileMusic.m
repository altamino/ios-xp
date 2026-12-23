#import "AAProfile.h"
#import "AAChatUI.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

static NSString *const AAMusicChanged = @"AAMusicChanged";
static NSString *const AAMusicTick = @"AAMusicTick";
static NSString *const AAMusicSaved = @"AAProfileMusicSaved";

static NSString *AAMusicKey(NSDictionary *music) {
  return [NSString stringWithFormat:@"%@|%@", AAStr(music[@"url"]), AAStr(music[@"updatedTime"])];
}
static BOOL AAIsSpotify(NSDictionary *music) { return [music[@"kind"] isEqual:@"spotify"]; }
static NSString *AAClock(double seconds) {
  if (!isfinite(seconds) || seconds < 0) seconds = 0;
  long whole = (long)seconds;
  return whole >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", whole / 3600, whole / 60 % 60, whole % 60] :
      [NSString stringWithFormat:@"%ld:%02ld", whole / 60, whole % 60];
}
// Start and end of the chosen section in seconds; NO when the whole song plays.
static BOOL AAClipRange(NSDictionary *music, double *start, double *end) {
  NSDictionary *clip = AADict(music[@"clip"]);
  NSNumber *from = clip[@"startMs"], *to = clip[@"endMs"];
  if (![from isKindOfClass:NSNumber.class] || ![to isKindOfClass:NSNumber.class] || to.integerValue <= from.integerValue) return NO;
  *start = from.doubleValue / 1000; *end = to.doubleValue / 1000;
  return YES;
}
static UIViewController *AAOwner(UIView *view) {
  for (UIResponder *r = view; r; r = r.nextResponder)
    if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
  return AATopController();
}

#pragma mark - player

@interface AAMusicPlayer : NSObject
@property(nonatomic,strong) AVPlayer *player;
@property(nonatomic,strong) id tickObserver;
@property(nonatomic,copy) NSString *source;
@property(nonatomic) BOOL resolving, repeats;
@property(nonatomic) double start, end;
@property(nonatomic,readonly) BOOL playing, loading;
@property(nonatomic,readonly) double length, position;
+ (instancetype)shared;
@end

@implementation AAMusicPlayer
+ (instancetype)shared {
  static AAMusicPlayer *player;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    player = [AAMusicPlayer new];
    player.repeats = YES;
    [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
      if (note.object == player.player.currentItem) [player finished];
    }];
  });
  return player;
}
- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:AAMusicChanged object:nil]; }
- (BOOL)playing { return self.player.rate > 0; }
- (BOOL)loading {
  return self.resolving || (self.playing && self.player.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate);
}
- (double)length {
  if (self.end > self.start) return self.end - self.start;
  double total = CMTimeGetSeconds(self.player.currentItem.duration);
  return isfinite(total) && total > 0 ? total : 0;
}
- (double)position {
  double now = CMTimeGetSeconds(self.player.currentTime) - self.start;
  return isfinite(now) ? MAX(0, now) : 0;
}
- (void)seekSeconds:(double)seconds {
  [self.player seekToTime:CMTimeMakeWithSeconds(self.start + seconds, 600)
          toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
}
- (void)seekFraction:(double)fraction { [self seekSeconds:self.length * MAX(0, MIN(1, fraction))]; }
- (void)finished {
  [self seekSeconds:0];
  self.repeats ? [self.player play] : [self.player pause];
  [self changed];
}
- (void)teardown {
  if (self.player) {
    if (self.tickObserver) [self.player removeTimeObserver:self.tickObserver];
    [self.player removeObserver:self forKeyPath:@"timeControlStatus"];
    [self.player removeObserver:self forKeyPath:@"currentItem.status"];
    [self.player pause];
  }
  self.tickObserver = nil;
  self.player = nil;
  self.source = nil;
  self.resolving = NO;
  self.start = self.end = 0;
}
- (void)stop { [self teardown]; [self changed]; }
- (void)failed {
  [self stop];
  UIViewController *top = AATopController();
  if (top) AANotice(top, AAT(@"This song can’t be played right now.", @"Эту песню сейчас нельзя воспроизвести."));
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
  dispatch_async(dispatch_get_main_queue(), ^{
    if (object != self.player) return;
    if (self.player.currentItem.status == AVPlayerItemStatusFailed) [self failed];
    else [self changed];
  });
}
- (void)playURL:(NSURL *)url music:(NSDictionary *)music {
  [self teardown];
  if (![url.scheme.lowercaseString isEqual:@"https"]) { [self failed]; return; }
  [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback
      withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
  [[AVAudioSession sharedInstance] setActive:YES error:nil];
  double start = 0, end = 0;
  if (AAClipRange(music, &start, &end)) { self.start = start; self.end = end; }
  self.source = AAMusicKey(music);
  self.player = [AVPlayer playerWithURL:url];
  [self.player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:NULL];
  [self.player addObserver:self forKeyPath:@"currentItem.status" options:0 context:NULL];
  __weak AAMusicPlayer *weakSelf = self;
  self.tickObserver = [self.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 10)
      queue:dispatch_get_main_queue() usingBlock:^(CMTime time) {
    AAMusicPlayer *player = weakSelf;
    if (player.end > player.start && player.playing && CMTimeGetSeconds(time) >= player.end) [player finished];
    [NSNotificationCenter.defaultCenter postNotificationName:AAMusicTick object:nil];
  }];
  if (self.start > 0) [self seekSeconds:0];
  [self.player play];
  [self changed];
}
// Finds the playable address; YouTube songs are downloaded by the server first.
+ (void)resolve:(NSDictionary *)music attempt:(NSInteger)attempt while:(BOOL (^)(void))wanted done:(void (^)(NSURL *))done {
  if (![music[@"kind"] isEqual:@"youtube"]) { done([NSURL URLWithString:AAStr(music[@"url"])]); return; }
  NSString *video = AAStr(music[@"videoId"]);
  id<AABuilder> builder = AAProfileBuilder(0);
  if (!video.length || !builder) { done(nil); return; }
  AARequestJSON([builder GET:[@"music/youtube/" stringByAppendingString:video] query:nil], ^(NSDictionary *result) {
    if (!wanted()) return;
    NSDictionary *info = AADict(result[@"youtube"]);
    if ([info[@"status"] isEqual:@"ready"]) { done([NSURL URLWithString:AAStr(info[@"url"])]); return; }
    if ((result && ![info[@"status"] isEqual:@"pending"]) || attempt >= 45) { done(nil); return; }
    // The first download can take a minute or two.
    double wait = attempt < 8 ? 2.5 : 5;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (wanted()) [self resolve:music attempt:attempt + 1 while:wanted done:done];
    });
  });
}
- (void)play:(NSDictionary *)music {
  if (AAIsSpotify(music)) {
    NSURL *url = [NSURL URLWithString:AAStr(music[@"url"])];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    return;
  }
  [self teardown];
  NSString *key = AAMusicKey(music);
  self.source = key;
  self.resolving = YES;
  [self changed];
  [AAMusicPlayer resolve:music attempt:0 while:^BOOL{ return self.resolving && [self.source isEqual:key]; }
                    done:^(NSURL *url) { url ? [self playURL:url music:music] : [self failed]; }];
}
- (void)toggle:(NSDictionary *)music {
  if (![self.source isEqual:AAMusicKey(music)]) { [self play:music]; return; }
  if (!self.player) { [self stop]; return; }
  self.playing ? [self.player pause] : [self.player play];
  [self changed];
}
@end

void AAStopProfileMusic(void) { [[AAMusicPlayer shared] stop]; }

#pragma mark - card parts

// Reports the picture once it arrives, so the card can take its color.
@interface AACoverView : UIImageView
@property(nonatomic,copy) void (^loaded)(UIImage *);
@end
@implementation AACoverView
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.contentMode = UIViewContentModeScaleAspectFill;
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
  }
  return self;
}
- (void)setImage:(UIImage *)image {
  [super setImage:image];
  if (image && self.loaded) self.loaded(image);
}
- (void)showCover:(NSString *)url symbolSize:(CGFloat)size {
  if (AAStr(url).length) {
    AAImage(self, url);
    return;
  }
  UIImageView *note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"
      withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightMedium]]];
  note.contentMode = UIViewContentModeCenter;
  note.tintColor = [self.tintColor colorWithAlphaComponent:0.7];
  note.frame = self.bounds;
  note.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self addSubview:note];
}
@end

// Average cover color, leaning to the vivid parts and dark enough for white text.
static UIColor *AACoverTint(UIImage *image) {
  if (!image.CGImage) return nil;
  uint8_t px[16 * 16 * 4] = {0};
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef context = CGBitmapContextCreate(px, 16, 16, 8, 64, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
  CGColorSpaceRelease(space);
  if (!context) return nil;
  CGContextDrawImage(context, CGRectMake(0, 0, 16, 16), image.CGImage);
  CGContextRelease(context);
  double red = 0, green = 0, blue = 0, total = 0;
  for (int i = 0; i < 256; i++) {
    double r = px[i * 4] / 255.0, g = px[i * 4 + 1] / 255.0, b = px[i * 4 + 2] / 255.0;
    double high = MAX(r, MAX(g, b)), low = MIN(r, MIN(g, b));
    int weight = (int)((high > 0 ? (high - low) / high : 0) * 6) + 1;
    red += r * weight; green += g * weight; blue += b * weight; total += weight;
  }
  CGFloat h = 0, s = 0, v = 0, a = 0;
  [[UIColor colorWithRed:red / total green:green / total blue:blue / total alpha:1] getHue:&h saturation:&s brightness:&v alpha:&a];
  return [UIColor colorWithHue:h saturation:MIN(0.72, s * 1.15) brightness:MAX(0.16, MIN(0.30, v * 0.5)) alpha:1];
}

@interface AAEqualizer : UIView
@property(nonatomic) BOOL running;
@end
@implementation AAEqualizer {
  NSArray<CALayer *> *_bars;
}
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    NSMutableArray *bars = [NSMutableArray array];
    NSArray *rest = @[@0.45, @0.9, @0.6];
    for (int i = 0; i < 3; i++) {
      CALayer *bar = [CALayer layer];
      bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.75].CGColor;
      bar.cornerRadius = 1;
      bar.anchorPoint = CGPointMake(0.5, 1);
      bar.bounds = CGRectMake(0, 0, 3, 11);
      bar.position = CGPointMake(1.5 + i * 5, 11);
      bar.transform = CATransform3DMakeScale(1, [rest[i] doubleValue], 1);
      [self.layer addSublayer:bar];
      [bars addObject:bar];
    }
    _bars = bars;
  }
  return self;
}
- (void)setRunning:(BOOL)running {
  if (_running == running) return;
  _running = running;
  [self update];
}
- (void)didMoveToWindow { [super didMoveToWindow]; [self update]; }
- (void)update {
  for (CALayer *bar in _bars) [bar removeAllAnimations];
  if (!_running || !self.window || UIAccessibilityIsReduceMotionEnabled()) return;
  double speeds[] = {0.42, 0.31, 0.5};
  for (int i = 0; i < 3; i++) {
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
    move.fromValue = @0.25; move.toValue = @1;
    move.duration = speeds[i];
    move.autoreverses = YES;
    move.repeatCount = HUGE_VALF;
    move.removedOnCompletion = NO;
    move.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [_bars[i] addAnimation:move forKey:@"beat"];
  }
}
@end

// The bars are a pattern made from the address, the same one Android draws.
@interface AAWaveView : UIControl
@property(nonatomic) double progress;
@property(nonatomic,copy) NSString *seed;
@property(nonatomic,strong) UIColor *rest;
@property(nonatomic,copy) void (^seek)(double fraction);
@end
@implementation AAWaveView
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = AAT(@"Playback position", @"Позиция воспроизведения");
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
  }
  return self;
}
- (void)setProgress:(double)progress { _progress = MAX(0, MIN(1, progress)); [self setNeedsDisplay]; }
- (void)setRest:(UIColor *)rest { _rest = rest; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
  CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
  int32_t hash = 0;
  for (NSUInteger i = 0; i < self.seed.length; i++) hash = (int32_t)((uint32_t)hash * 31u + [self.seed characterAtIndex:i]);
  uint64_t state = (uint64_t)(int64_t)hash;
  int phase = hash & 7;
  NSInteger count = MAX(1, (NSInteger)((w + 2) / 5));
  UIBezierPath *played = [UIBezierPath bezierPath], *left = [UIBezierPath bezierPath];
  for (NSInteger i = 0; i < count; i++) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    double noise = ((state >> 33) & 0xFFFF) / 65535.0;
    double size = (fabs(sin(i * 0.33 + phase)) * 0.45 + 0.55) * (noise * 0.55 + 0.45);
    CGFloat bar = h * MAX(0.18, MIN(1, size));
    UIBezierPath *path = (i + 0.5) / count <= self.progress ? played : left;
    [path appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(i * 5, (h - bar) / 2, 3, bar) cornerRadius:1.5]];
  }
  [self.rest setFill]; [left fill];
  [UIColor.whiteColor setFill]; [played fill];
}
- (void)follow:(UITouch *)touch {
  self.progress = [touch locationInView:self].x / MAX(1, self.bounds.size.width);
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
  AAHaptic(AAHapticSelection);
  [self follow:touch];
  return YES;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self follow:touch]; return YES; }
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { if (self.seek) self.seek(self.progress); }
- (void)accessibilityIncrement { if (self.seek) self.seek(MIN(1, self.progress + 0.05)); }
- (void)accessibilityDecrement { if (self.seek) self.seek(MAX(0, self.progress - 0.05)); }
- (NSString *)accessibilityValue { return [NSString stringWithFormat:@"%d%%", (int)round(self.progress * 100)]; }
@end

#pragma mark - player card

@interface AAMusicCard : UIView
@property(nonatomic,copy) NSDictionary *music;
@property(nonatomic,strong) AACoverView *cover;
@property(nonatomic,strong) AAEqualizer *bars;
@property(nonatomic,strong) UILabel *source, *title, *artist, *elapsed, *total;
@property(nonatomic,strong) AAWaveView *wave;
@property(nonatomic,strong) UIButton *repeatButton, *playButton, *more;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@end

@implementation AAMusicCard
+ (CGFloat)heightFor:(NSDictionary *)music { return AAIsSpotify(music) ? 150 : 222; }
- (UILabel *)label:(CGFloat)size weight:(UIFontWeight)weight alpha:(CGFloat)alpha {
  UILabel *label = [UILabel new];
  label.font = [UIFont systemFontOfSize:size weight:weight];
  label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
  [self addSubview:label];
  return label;
}
- (UIButton *)button:(NSString *)symbol size:(CGFloat)size action:(SEL)action {
  UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
  button.tintColor = UIColor.whiteColor;
  [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
  [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]
                          forImageInState:UIControlStateNormal];
  if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [self addSubview:button];
  return button;
}
- (instancetype)initWithMusic:(NSDictionary *)music {
  if ((self = [super initWithFrame:CGRectZero])) {
    _music = [music copy];
    BOOL spotify = AAIsSpotify(music);
    self.layer.cornerRadius = 16;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    _cover = [[AACoverView alloc] initWithFrame:CGRectMake(14, 14, 72, 72)];
    _cover.layer.cornerRadius = 10;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    _cover.tintColor = UIColor.whiteColor;
    [self addSubview:_cover];
    _bars = [[AAEqualizer alloc] initWithFrame:CGRectMake(100, 20, 13, 11)];
    [self addSubview:_bars];
    _source = [self label:11 weight:UIFontWeightMedium alpha:0.7];
    _title = [self label:17 weight:UIFontWeightBold alpha:1];
    _title.text = AAStr(music[@"title"]).length ? music[@"title"] : AAT(@"Profile music", @"Музыка профиля");
    _artist = [self label:13 weight:UIFontWeightRegular alpha:0.75];
    NSString *artist = AAStr(music[@"artist"]);
    if (artist.length > 3 && [artist isEqual:artist.uppercaseString]) artist = artist.capitalizedString;
    if (spotify) artist = artist.length ? [artist stringByAppendingString:AAT(@"  ·  listen on Spotify", @"  ·  слушать в Spotify")] :
        AAT(@"Listen on Spotify", @"Слушать в Spotify");
    _artist.text = artist;
    if (!spotify) {
      _wave = [AAWaveView new];
      _wave.seed = AAStr(music[@"url"]);
      __weak AAMusicCard *weakSelf = self;
      _wave.seek = ^(double fraction) { [weakSelf seek:fraction]; };
      [self addSubview:_wave];
      _elapsed = [self label:11 weight:UIFontWeightMedium alpha:0.7];
      _total = [self label:11 weight:UIFontWeightMedium alpha:0.7];
      _elapsed.font = _total.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
      _total.textAlignment = NSTextAlignmentRight;
      _repeatButton = [self button:@"repeat" size:17 action:@selector(switchRepeat)];
      _repeatButton.accessibilityLabel = AAT(@"Repeat", @"Повтор");
    }
    _playButton = [self button:@"play.fill" size:19 action:@selector(toggle)];
    _playButton.backgroundColor = UIColor.whiteColor;
    _playButton.layer.cornerRadius = 24;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.userInteractionEnabled = NO;
    [self addSubview:_spinner];
    _more = [self button:@"ellipsis" size:17 action:nil];
    _more.accessibilityLabel = AAT(@"More", @"Ещё");
    [self paint:AAHexColor(@"#26262B")];
    __weak AAMusicCard *weakSelf = self;
    _cover.loaded = ^(UIImage *image) {
      UIColor *tint = AACoverTint(image);
      if (tint) [UIView animateWithDuration:0.3 animations:^{ [weakSelf paint:tint]; }];
    };
    [_cover showCover:music[@"cover"] symbolSize:26];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh) name:AAMusicChanged object:nil];
    [center addObserver:self selector:@selector(tick) name:AAMusicTick object:nil];
    [self refresh];
  }
  return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)paint:(UIColor *)color {
  self.backgroundColor = color;
  self.playButton.tintColor = color;
  self.spinner.color = color;
  CGFloat r = 0, g = 0, b = 0, a = 0;
  [color getRed:&r green:&g blue:&b alpha:&a];
  self.wave.rest = [UIColor colorWithRed:r + (1 - r) * 0.28 green:g + (1 - g) * 0.28 blue:b + (1 - b) * 0.28 alpha:1];
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = self.bounds.size.width, text = w - 100 - 14;
  self.source.frame = CGRectMake(119, 18, w - 133, 15);
  self.title.frame = CGRectMake(100, 37, text, 22);
  self.artist.frame = CGRectMake(100, 61, text, 18);
  CGFloat row = AAIsSpotify(self.music) ? 94 : 164;
  self.wave.frame = CGRectMake(14, 100, w - 28, 40);
  self.elapsed.frame = CGRectMake(14, 144, 80, 14);
  self.total.frame = CGRectMake(w - 94, 144, 80, 14);
  self.repeatButton.frame = CGRectMake(8, row + 2, 44, 44);
  self.playButton.frame = CGRectMake(w / 2 - 24, row, 48, 48);
  self.more.frame = CGRectMake(w - 52, row + 2, 44, 44);
  self.spinner.center = self.playButton.center;
}
- (BOOL)mine { return [[AAMusicPlayer shared].source isEqual:AAMusicKey(self.music)]; }
- (NSString *)sourceName {
  NSString *kind = AAStr(self.music[@"kind"]);
  if ([kind isEqual:@"youtube"]) return @"YouTube";
  if ([kind isEqual:@"spotify"]) return @"Spotify";
  if ([kind isEqual:@"audius"]) return @"Audius";
  return AAT(@"Own audio", @"Своё аудио");
}
- (void)refresh {
  AAMusicPlayer *player = [AAMusicPlayer shared];
  BOOL playing = self.mine && player.playing, loading = self.mine && player.loading;
  self.bars.running = playing && !loading;
  NSString *source = playing && !loading ? AAT(@"Now playing", @"Сейчас играет") : self.sourceName;
  double start = 0, end = 0;
  if (AAClipRange(self.music, &start, &end))
    source = [source stringByAppendingFormat:AAT(@"  ·  part %@–%@", @"  ·  отрывок %@–%@"), AAClock(start), AAClock(end)];
  self.source.text = source;
  loading ? [self.spinner startAnimating] : [self.spinner stopAnimating];
  NSString *symbol = AAIsSpotify(self.music) ? @"arrow.up.right" : playing ? @"pause.fill" : @"play.fill";
  [self.playButton setImage:loading ? nil : [UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
  self.playButton.accessibilityLabel = playing ? AAT(@"Pause", @"Пауза") : AAT(@"Play", @"Воспроизвести");
  self.repeatButton.tintColor = [UIColor colorWithWhite:1 alpha:player.repeats ? 1 : 0.4];
  self.repeatButton.accessibilityValue = player.repeats ? AAT(@"On", @"Вкл.") : AAT(@"Off", @"Выкл.");
  [self tick];
}
- (void)tick {
  if (!self.wave) return;
  AAMusicPlayer *player = [AAMusicPlayer shared];
  double start = 0, end = 0;
  BOOL clip = AAClipRange(self.music, &start, &end), live = self.mine && player.player;
  double length = live ? player.length : clip ? end - start : 0;
  double position = live ? player.position : 0;
  if (length > 0) position = MIN(position, length);
  self.elapsed.text = AAClock(position);
  self.total.text = length > 0 ? AAClock(length) : @"";
  if (!self.wave.isTracking) self.wave.progress = length > 0 ? position / length : 0;
}
- (void)toggle { AAHaptic(AAHapticLight); [[AAMusicPlayer shared] toggle:self.music]; }
- (void)seek:(double)fraction {
  AAMusicPlayer *player = [AAMusicPlayer shared];
  if (self.mine && player.player && player.length > 0) [player seekFraction:fraction];
  else [self tick];
}
- (void)switchRepeat {
  AAHaptic(AAHapticSelection);
  AAMusicPlayer *player = [AAMusicPlayer shared];
  player.repeats = !player.repeats;
  [player changed];
}
- (void)willMoveToWindow:(UIWindow *)window {
  [super willMoveToWindow:window];
  if (!window && self.mine) [[AAMusicPlayer shared] stop];
}
@end

@interface AAEmptyMusicCard : UIControl
@end
@implementation AAEmptyMusicCard {
  CAShapeLayer *_dash;
  UILabel *_title, *_detail;
  UIView *_tile;
  UIImageView *_note, *_plus;
}
- (instancetype)initWithInk:(UIColor *)ink {
  if ((self = [super initWithFrame:CGRectZero])) {
    _dash = [CAShapeLayer layer];
    _dash.fillColor = [ink colorWithAlphaComponent:0.04].CGColor;
    _dash.strokeColor = [ink colorWithAlphaComponent:0.25].CGColor;
    _dash.lineWidth = 1.5;
    _dash.lineDashPattern = @[@6, @4];
    [self.layer addSublayer:_dash];
    _tile = [UIView new];
    _tile.backgroundColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.15];
    _tile.layer.cornerRadius = 10;
    _tile.layer.cornerCurve = kCACornerCurveContinuous;
    _tile.userInteractionEnabled = NO;
    [self addSubview:_tile];
    _note = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold]]];
    _note.tintColor = UIColor.systemGreenColor;
    _note.contentMode = UIViewContentModeCenter;
    [_tile addSubview:_note];
    _title = [UILabel new];
    _title.text = AAT(@"Add music to your profile", @"Добавить музыку в профиль");
    _title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _title.textColor = ink;
    _detail = [UILabel new];
    _detail.text = AAT(@"YouTube, Spotify or your own audio", @"YouTube, Spotify или ваше аудио");
    _detail.font = [UIFont systemFontOfSize:12];
    _detail.textColor = [ink colorWithAlphaComponent:0.6];
    for (UILabel *label in @[_title, _detail]) {
      label.adjustsFontSizeToFitWidth = YES;
      label.minimumScaleFactor = 0.8;
      [self addSubview:label];
    }
    _plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]]];
    _plus.tintColor = [ink colorWithAlphaComponent:0.6];
    _plus.contentMode = UIViewContentModeCenter;
    [self addSubview:_plus];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = _title.text;
    self.accessibilityHint = _detail.text;
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = self.bounds.size.width;
  _dash.frame = self.bounds;
  _dash.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 1, 1) cornerRadius:14].CGPath;
  _tile.frame = CGRectMake(14, 12, 44, 44);
  _note.frame = _tile.bounds;
  _title.frame = CGRectMake(70, 15, w - 70 - 48, 20);
  _detail.frame = CGRectMake(70, 36, w - 70 - 48, 16);
  _plus.frame = CGRectMake(w - 44, 12, 30, 44);
}
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  [UIView animateWithDuration:0.15 animations:^{ self.alpha = highlighted ? 0.55 : 1; }];
}
@end

#pragma mark - section

static void AAShareMusic(NSInteger scope, NSDictionary *music) {
  [NSNotificationCenter.defaultCenter postNotificationName:AAMusicSaved object:nil
      userInfo:@{@"scope": @(scope), @"music": music ?: @{}}];
}
static void AASendMusic(UIViewController *owner, NSInteger scope, NSString *path, NSDictionary *body, void (^done)(BOOL ok)) {
  AAPost(AAProfileBuilder(scope), path, body, ^(NSDictionary *result) {
    BOOL ok = [result.allKeys containsObject:@"music"];
    if (ok) {
      AAHaptic(AAHapticSuccess);
      AAShareMusic(scope, AADict(result[@"music"]) ?: @{});
    } else AAError(owner, result);
    if (done) done(ok);
  });
}
static void AAConfirmRemove(UIViewController *owner, NSInteger scope, UIView *anchor, void (^done)(BOOL ok)) {
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:AAT(@"Remove profile music?", @"Убрать музыку из профиля?")
      message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  [ask addAction:[UIAlertAction actionWithTitle:AAT(@"Remove", @"Убрать") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
    AASendMusic(owner, scope, @"user-profile/me/music", @{@"url": NSNull.null}, done);
  }]];
  AASheet(owner, ask, anchor);
}
static void AAOpenClipEditor(UIViewController *owner, NSInteger scope, NSDictionary *music);

@interface AAMusicSection ()
@property(nonatomic,copy) NSString *uid;
@property(nonatomic) NSInteger scope;
@property(nonatomic) BOOL mine, loaded, loading;
@property(nonatomic,copy) NSDictionary *music;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic,strong) UIView *band, *card;
@end

@implementation AAMusicSection
// Last known songs, so a profile opens at its final height.
+ (NSCache *)known {
  static NSCache *cache;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 200; });
  return cache;
}
- (NSString *)cacheKey { return [NSString stringWithFormat:@"%ld/%@", (long)self.scope, self.uid]; }
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    _ink = UIColor.labelColor;
    self.clipsToBounds = YES;
    _band = [UIView new];
    [self addSubview:_band];
    _heading = [UILabel new];
    _heading.text = AAT(@"Music", @"Музыка");
    _heading.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    _heading.accessibilityTraits = UIAccessibilityTraitHeader;
    [self addSubview:_heading];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(saved:) name:AAMusicSaved object:nil];
  }
  return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)matchHeading:(UILabel *)label band:(UIView *)band {
  if (label.font) self.heading.font = label.font;
  if (label.textColor) self.ink = label.textColor;
  self.band.backgroundColor = band.backgroundColor;
  self.bandHeight = band.bounds.size.height;
}
- (void)setInk:(UIColor *)ink {
  self.heading.textColor = ink;
  if ([_ink isEqual:ink]) return;
  _ink = ink;
  if ([self.card isKindOfClass:AAEmptyMusicCard.class]) [self rebuild];
}
- (void)setBandHeight:(CGFloat)height {
  if (fabs(_bandHeight - height) < 0.1) return;
  _bandHeight = height;
  [self setNeedsLayout];
  [self resized];
}
- (void)resized {
  // Layout passes call into this view, so report the new height afterwards.
  dispatch_async(dispatch_get_main_queue(), ^{ if (self.onResize) self.onResize(); });
}
- (CGFloat)cardHeight { return self.music.count ? [AAMusicCard heightFor:self.music] : 68; }
- (CGFloat)height { return self.card ? self.bandHeight + 14 + 22 + 8 + self.cardHeight + 16 : 0; }
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = self.bounds.size.width, y = self.bandHeight;
  self.band.frame = CGRectMake(0, 0, w, y);
  self.heading.frame = CGRectMake(self.inset, y + 14, w - self.inset * 2, 22);
  self.card.frame = CGRectMake(self.inset, y + 44, w - self.inset * 2, self.cardHeight);
}
- (void)showUser:(NSString *)uid scope:(NSInteger)scope mine:(BOOL)mine {
  if ([self.uid isEqual:uid] && self.scope == scope && self.mine == mine) return;
  self.uid = uid; self.scope = scope; self.mine = mine;
  self.loaded = self.loading = NO;
  self.music = nil;
  [self.card removeFromSuperview]; self.card = nil;
  NSDictionary *known = [[AAMusicSection known] objectForKey:self.cacheKey];
  if (known) [self apply:known];
  [self reload];
}
- (void)reload {
  id<AABuilder> builder = AAProfileBuilder(self.scope);
  if (!builder || !self.uid.length || self.loading) return;
  self.loading = YES;
  NSString *key = self.cacheKey;
  __weak AAMusicSection *weakSelf = self;
  AARequestJSON([builder GET:[NSString stringWithFormat:@"user-profile/%@/music", self.uid] query:nil], ^(NSDictionary *result) {
    AAMusicSection *section = weakSelf;
    if (![section.cacheKey isEqual:key]) return;
    section.loading = NO;
    if ([result.allKeys containsObject:@"music"]) [section apply:AADict(result[@"music"]) ?: @{}];
  });
}
- (void)saved:(NSNotification *)note {
  if (self.mine && [note.userInfo[@"scope"] integerValue] == self.scope) [self apply:note.userInfo[@"music"]];
}
- (void)apply:(NSDictionary *)music {
  if (!AAStr(music[@"url"]).length) music = @{};
  [[AAMusicSection known] setObject:music forKey:self.cacheKey];
  if (self.loaded && [self.music isEqual:music]) return;
  self.loaded = YES;
  self.music = music;
  [self rebuild];
}
- (void)rebuild {
  CGFloat before = self.height;
  [self.card removeFromSuperview]; self.card = nil;
  if (self.music.count) {
    AAMusicCard *card = [[AAMusicCard alloc] initWithMusic:self.music];
    [self setUpMenu:card.more];
    self.card = card;
  } else if (self.mine) {
    AAEmptyMusicCard *card = [[AAEmptyMusicCard alloc] initWithInk:self.ink];
    [card addTarget:self action:@selector(change) forControlEvents:UIControlEventTouchUpInside];
    self.card = card;
  }
  if (self.card) [self addSubview:self.card];
  [self setNeedsLayout];
  if (before != self.height) [self resized];
}

- (void)change {
  AAHaptic(AAHapticLight);
  AAOpenMusicPicker(AAOwner(self), self.scope, self.music.count > 0);
}
- (void)chooseSection { AAOpenClipEditor(AAOwner(self), self.scope, self.music); }
- (void)removeMusic { AAConfirmRemove(AAOwner(self), self.scope, self.card, nil); }
- (NSArray *)reasons {
  return @[@[@"spam", AAT(@"Spam", @"Спам")], @[@"inappropriate", AAT(@"Inappropriate content", @"Неприемлемый контент")],
           @[@"copyright", AAT(@"Copyright", @"Авторские права")], @[@"hate", AAT(@"Hate or offensive", @"Ненависть или оскорбления")],
           @[@"other", AAT(@"Other", @"Другое")]];
}
- (void)report:(NSString *)reason {
  UIViewController *owner = AAOwner(self);
  AAPost(AAProfileBuilder(self.scope), [NSString stringWithFormat:@"user-profile/%@/music/report", self.uid], @{@"reason": reason}, ^(NSDictionary *result) {
    if ([result[@"reported"] boolValue]) AANotice(owner, AAT(@"Thanks, the team will review it.", @"Спасибо, команда проверит."));
    else AAError(owner, result);
  });
}
- (void)setUpMenu:(UIButton *)button {
  if (@available(iOS 14.0, *)) {
    __weak AAMusicSection *weakSelf = self;
    UIAction *(^item)(NSString *, NSString *, AAAction) = ^UIAction *(NSString *title, NSString *symbol, AAAction action) {
      return [UIAction actionWithTitle:title image:symbol ? [UIImage systemImageNamed:symbol] : nil identifier:nil
                               handler:^(UIAction *a) { action(); }];
    };
    NSMutableArray *items = [NSMutableArray array];
    if (self.mine) {
      if (!AAIsSpotify(self.music))
        [items addObject:item(AAT(@"Choose section", @"Выбрать фрагмент"), @"scissors", ^{ [weakSelf chooseSection]; })];
      [items addObject:item(AAT(@"Change music", @"Сменить музыку"), @"music.note.list", ^{ [weakSelf change]; })];
      UIAction *remove = item(AAT(@"Remove profile music", @"Убрать музыку из профиля"), @"trash", ^{ [weakSelf removeMusic]; });
      remove.attributes = UIMenuElementAttributesDestructive;
      [items addObject:remove];
    } else {
      NSMutableArray *reasons = [NSMutableArray array];
      for (NSArray *reason in self.reasons) [reasons addObject:item(reason[1], nil, ^{ [weakSelf report:reason[0]]; })];
      [items addObject:[UIMenu menuWithTitle:AAT(@"Report audio", @"Пожаловаться на аудио")
          image:[UIImage systemImageNamed:@"exclamationmark.bubble"] identifier:nil options:0 children:reasons]];
    }
    button.menu = [UIMenu menuWithTitle:@"" children:items];
    button.showsMenuAsPrimaryAction = YES;
    return;
  }
  [button addTarget:self action:@selector(moreSheet:) forControlEvents:UIControlEventTouchUpInside];
}
- (void)moreSheet:(UIButton *)button {
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:self.mine ? nil : AAT(@"Why are you reporting?", @"Причина жалобы?")
      message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  if (self.mine) {
    if (!AAIsSpotify(self.music)) AAChoice(menu, AAT(@"Choose section", @"Выбрать фрагмент"), ^{ [self chooseSection]; });
    AAChoice(menu, AAT(@"Change music", @"Сменить музыку"), ^{ [self change]; });
    [menu addAction:[UIAlertAction actionWithTitle:AAT(@"Remove profile music", @"Убрать музыку из профиля")
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self removeMusic]; }]];
  } else for (NSArray *reason in self.reasons) AAChoice(menu, reason[1], ^{ [self report:reason[0]]; });
  AASheet(AAOwner(self), menu, button);
}
@end

#pragma mark - song picker

@interface AASongCell : UITableViewCell
@property(nonatomic,strong) AACoverView *cover;
@property(nonatomic,strong) UILabel *title, *detail;
@property(nonatomic,strong) UIImageView *glyph;
@property(nonatomic,strong) UIButton *use;
@property(nonatomic,copy) NSDictionary *preview;
@property(nonatomic,copy) void (^choose)(void);
@end
@implementation AASongCell
- (instancetype)initWithTrack:(NSDictionary *)track {
  if ((self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil])) {
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _preview = @{@"kind": @"audius", @"updatedTime": @"preview",
        @"url": [NSString stringWithFormat:@"https://api.audius.co/v1/tracks/%@/stream?app_name=AltAmino", AAStr(track[@"trackId"])]};
    _cover = [[AACoverView alloc] initWithFrame:CGRectMake(12, 9, 46, 46)];
    _cover.layer.cornerRadius = 8;
    _cover.backgroundColor = UIColor.tertiarySystemFillColor;
    if (AAStr(track[@"cover"]).length) AAImage(_cover, track[@"cover"]);
    [self.contentView addSubview:_cover];
    _glyph = [[UIImageView alloc] initWithFrame:_cover.frame];
    _glyph.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    _glyph.tintColor = UIColor.whiteColor;
    _glyph.contentMode = UIViewContentModeCenter;
    _glyph.layer.cornerRadius = 8;
    _glyph.clipsToBounds = YES;
    [self.contentView addSubview:_glyph];
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    _title.text = AAStr(track[@"title"]);
    _detail = [UILabel new];
    _detail.font = [UIFont systemFontOfSize:13];
    _detail.textColor = UIColor.secondaryLabelColor;
    NSInteger seconds = [track[@"duration"] integerValue];
    _detail.text = seconds > 0 ? [NSString stringWithFormat:@"%@ · %@", AAStr(track[@"artist"]), AAClock(seconds)] : AAStr(track[@"artist"]);
    [self.contentView addSubview:_title];
    [self.contentView addSubview:_detail];
    _use = [UIButton buttonWithType:UIButtonTypeSystem];
    [_use setTitle:AAT(@"Use", @"Выбрать") forState:UIControlStateNormal];
    _use.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    _use.backgroundColor = UIColor.tertiarySystemFillColor;
    _use.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 16);
    _use.layer.cornerRadius = 15;
    [_use addTarget:self action:@selector(pick) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:_use];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:AAMusicChanged object:nil];
    [self refresh];
  }
  return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)pick { if (self.choose) self.choose(); }
- (void)refresh {
  AAMusicPlayer *player = [AAMusicPlayer shared];
  BOOL mine = [player.source isEqual:AAMusicKey(self.preview)];
  NSString *symbol = mine && player.loading ? @"ellipsis" : mine && player.playing ? @"pause.fill" : @"play.fill";
  self.glyph.image = [UIImage systemImageNamed:symbol];
  self.accessibilityHint = AAT(@"Plays a preview", @"Прослушать");
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = self.contentView.bounds.size.width;
  CGFloat use = ceil([self.use sizeThatFits:CGSizeMake(140, 30)].width);
  self.use.frame = CGRectMake(w - use - 12, 17, use, 30);
  CGFloat text = CGRectGetMinX(self.use.frame) - 70 - 10;
  self.title.frame = CGRectMake(70, 12, text, 21);
  self.detail.frame = CGRectMake(70, 34, text, 17);
}
@end

typedef NS_ENUM(NSInteger, AAMusicTab) { AAMusicSongs, AAMusicLink, AAMusicFile };

@interface AAMusicPicker : UITableViewController <UISearchBarDelegate, UITextFieldDelegate, UIDocumentPickerDelegate>
@property(nonatomic) NSInteger scope;
@property(nonatomic) BOOL hasMusic, busy, searched;
@property(nonatomic) AAMusicTab tab;
@property(nonatomic,copy) NSArray *tracks;
@property(nonatomic,copy) NSString *query;
@property(nonatomic,strong) UISearchBar *search;
@property(nonatomic,strong) UITextField *link;
@end

@implementation AAMusicPicker
- (void)viewDidLoad {
  [super viewDidLoad];
  self.title = AAT(@"Profile music", @"Музыка профиля");
  self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
  UISegmentedControl *tabs = [[UISegmentedControl alloc] initWithItems:@[AAT(@"Songs", @"Песни"), AAT(@"Link", @"Ссылка"), AAT(@"My audio", @"Моё аудио")]];
  tabs.selectedSegmentIndex = 0;
  [tabs addTarget:self action:@selector(switchTab:) forControlEvents:UIControlEventValueChanged];
  self.navigationItem.titleView = tabs;
  self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
  self.search = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 56)];
  self.search.searchBarStyle = UISearchBarStyleMinimal;
  self.search.placeholder = AAT(@"Search songs", @"Поиск песен");
  self.search.delegate = self;
  self.tableView.tableHeaderView = self.search;
  self.link = [UITextField new];
  self.link.placeholder = AAT(@"Paste the link here", @"Вставьте ссылку");
  self.link.keyboardType = UIKeyboardTypeURL;
  self.link.autocapitalizationType = UITextAutocapitalizationTypeNone;
  self.link.autocorrectionType = UITextAutocorrectionTypeNo;
  self.link.clearButtonMode = UITextFieldViewModeWhileEditing;
  self.link.returnKeyType = UIReturnKeyDone;
  self.link.delegate = self;
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; AAStopProfileMusic(); }
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)switchTab:(UISegmentedControl *)tabs {
  AAHaptic(AAHapticSelection);
  AAStopProfileMusic();
  [self.view endEditing:YES];
  self.tab = tabs.selectedSegmentIndex;
  self.tableView.tableHeaderView = self.tab == AAMusicSongs ? self.search : nil;
  [self.tableView reloadData];
}
- (void)setBusy:(BOOL)busy {
  _busy = busy;
  self.tableView.userInteractionEnabled = !busy;
  if (self.tab == AAMusicLink) [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:1 inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
  if (!busy) { self.navigationItem.rightBarButtonItem = nil; return; }
  UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
  [spinner startAnimating];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:spinner];
}
- (void)apply:(NSDictionary *)body {
  if (self.busy) return;
  self.busy = YES;
  AAStopProfileMusic();
  AASendMusic(self, self.scope, @"user-profile/me/music", body, ^(BOOL ok) {
    self.busy = NO;
    if (ok) [self cancel];
  });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return self.hasMusic ? 2 : 1; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
  if (section) return 1;
  return self.tab == AAMusicSongs ? self.tracks.count : self.tab == AAMusicLink ? 2 : 1;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
  if (section) return nil;
  if (self.tab == AAMusicLink) return AAT(@"YouTube, YouTube Music or Spotify. Title, artist and cover come by themselves.",
      @"YouTube, YouTube Music или Spotify. Название, исполнитель и обложка подставятся сами.");
  if (self.tab == AAMusicFile) return AAT(@"mp3, m4a, ogg or wav, up to 15 MB.", @"mp3, m4a, ogg или wav, до 15 МБ.");
  if (self.tracks.count) return AAT(@"Tap a song to hear it.", @"Нажмите на песню, чтобы прослушать.");
  return self.searched ? AAT(@"No songs found.", @"Песни не найдены.") : AAT(@"Search for a song by title or artist.", @"Найдите песню по названию или исполнителю.");
}
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
  return self.tab == AAMusicSongs && !path.section ? 64 : 50;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
  if (!path.section && self.tab == AAMusicSongs) {
    NSDictionary *track = AADict(self.tracks[path.row]);
    AASongCell *cell = [[AASongCell alloc] initWithTrack:track];
    __weak AAMusicPicker *weakSelf = self;
    cell.choose = ^{ [weakSelf apply:@{@"source": @"audius", @"trackId": AAStr(track[@"trackId"]) ?: @""}]; };
    return cell;
  }
  UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
  if (!path.section && self.tab == AAMusicLink && path.row == 0) {
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    self.link.frame = CGRectMake(16, 0, cell.contentView.bounds.size.width - 32, cell.contentView.bounds.size.height);
    self.link.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [cell.contentView addSubview:self.link];
    return cell;
  }
  cell.textLabel.textColor = path.section ? UIColor.systemRedColor : self.view.tintColor;
  cell.textLabel.textAlignment = NSTextAlignmentCenter;
  cell.accessibilityTraits = UIAccessibilityTraitButton;
  cell.textLabel.text = path.section ? AAT(@"Remove profile music", @"Убрать музыку из профиля") :
      self.tab == AAMusicLink ? (self.busy ? AAT(@"Saving…", @"Сохранение…") : AALocalizedString(@"button.save")) : AAT(@"Choose file", @"Выбрать файл");
  return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
  [table deselectRowAtIndexPath:path animated:YES];
  if (path.section) {
    AAConfirmRemove(self, self.scope, [table cellForRowAtIndexPath:path], ^(BOOL ok) { if (ok) [self cancel]; });
  } else if (self.tab == AAMusicSongs) {
    AAHaptic(AAHapticLight);
    AASongCell *cell = (AASongCell *)[table cellForRowAtIndexPath:path];
    if ([cell isKindOfClass:AASongCell.class]) [[AAMusicPlayer shared] toggle:cell.preview];
  } else if (self.tab == AAMusicLink) {
    path.row ? [self saveLink] : (void)[self.link becomeFirstResponder];
  } else {
    UIDocumentPickerViewController *files = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.audio"] inMode:UIDocumentPickerModeImport];
    files.delegate = self;
    [self presentViewController:files animated:YES completion:nil];
  }
}

- (void)saveLink {
  NSString *url = [self.link.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (!url.length) { [self.link becomeFirstResponder]; return; }
  [self.view endEditing:YES];
  [self apply:@{@"url": url}];
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [self saveLink]; return NO; }

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
  NSString *query = [bar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  [bar resignFirstResponder];
  if (!query.length) return;
  self.query = query;
  self.busy = YES;
  AARequestJSON([AAProfileBuilder(0) GET:@"music/search" query:@{@"q": query}], ^(NSDictionary *result) {
    self.busy = NO;
    if (![self.query isEqual:query]) return;
    if (!result) { AAError(self, nil); return; }
    self.searched = YES;
    self.tracks = AAList(result[@"trackList"]);
    if (self.tab == AAMusicSongs) [self.tableView reloadData];
  });
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
  NSURL *file = urls.firstObject;
  NSNumber *size = nil;
  [file getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
  if (!file) return;
  // The file screen is still closing, and a message can only show after it.
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    if (size.unsignedLongLongValue > 15 * 1024 * 1024) {
      AANotice(self, AAT(@"This file is larger than 15 MB.", @"Файл больше 15 МБ."));
      return;
    }
    [self upload:file];
  });
}
- (void)upload:(NSURL *)file {
  NSData *data = [NSData dataWithContentsOfURL:file];
  if (!data.length) { AANotice(self, AAT(@"Couldn’t read this file.", @"Не удалось прочитать файл.")); return; }
  NSMutableDictionary *body = [NSMutableDictionary dictionary];
  body[@"title"] = file.lastPathComponent.stringByDeletingPathExtension;
  self.busy = YES;
  AARequestJSON([AAProfileBuilder(0) POST:@"media/upload" query:nil data:data contentType:@"audio/mpeg"], ^(NSDictionary *result) {
    self.busy = NO;
    NSString *url = AAStr(result[@"mediaValue"]);
    if (!url.length) { AAError(self, result); return; }
    body[@"url"] = url;
    [self apply:body];
  });
}
@end

static void AAPresentSheet(UIViewController *owner, UIViewController *page, BOOL half) {
  UIViewController *host = owner.viewIfLoaded.window ? owner : AATopController();
  if (!host || host.presentedViewController) return;
  UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
  nav.modalPresentationStyle = UIModalPresentationPageSheet;
  if (@available(iOS 15.0, *)) {
    UISheetPresentationController *sheet = nav.sheetPresentationController;
    sheet.prefersGrabberVisible = YES;
    if (half) sheet.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
  }
  [host presentViewController:nav animated:YES completion:nil];
}

void AAOpenMusicPicker(UIViewController *owner, NSInteger community, BOOL hasMusic) {
  AAStopProfileMusic();
  AAMusicPicker *picker = [[AAMusicPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
  picker.scope = MAX(0, community);
  picker.hasMusic = hasMusic;
  AAPresentSheet(owner, picker, NO);
}

#pragma mark - section of the song

@interface AAClipEditor : UIViewController
@property(nonatomic) NSInteger scope;
@property(nonatomic,copy) NSDictionary *music;
@property(nonatomic) double total;
@property(nonatomic,strong) AVURLAsset *asset;
@property(nonatomic,strong) UISlider *slider;
@property(nonatomic,strong) UISegmentedControl *lengths;
@property(nonatomic,strong) UILabel *range, *status;
@property(nonatomic,strong) UIButton *listen;
@property(nonatomic) BOOL closed;
@end

@implementation AAClipEditor
- (NSArray<NSNumber *> *)seconds { return @[@15, @30, @45, @60]; }
- (void)viewDidLoad {
  [super viewDidLoad];
  self.title = AAT(@"Choose section", @"Выбрать фрагмент");
  self.view.backgroundColor = UIColor.systemBackgroundColor;
  self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(save)];

  AACoverView *cover = [[AACoverView alloc] initWithFrame:CGRectMake(0, 0, 52, 52)];
  cover.layer.cornerRadius = 8;
  cover.backgroundColor = UIColor.tertiarySystemFillColor;
  cover.tintColor = UIColor.labelColor;
  [cover showCover:self.music[@"cover"] symbolSize:19];
  [cover.widthAnchor constraintEqualToConstant:52].active = YES;
  [cover.heightAnchor constraintEqualToConstant:52].active = YES;
  UILabel *title = [UILabel new];
  title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
  title.text = AAStr(self.music[@"title"]);
  self.status = [UILabel new];
  self.status.font = [UIFont systemFontOfSize:14];
  self.status.textColor = UIColor.secondaryLabelColor;
  self.status.text = AAT(@"Loading the song…", @"Загрузка песни…");
  UIStackView *names = [[UIStackView alloc] initWithArrangedSubviews:@[title, self.status]];
  names.axis = UILayoutConstraintAxisVertical;
  names.spacing = 2;
  UIStackView *song = [[UIStackView alloc] initWithArrangedSubviews:@[cover, names]];
  song.spacing = 12;
  song.alignment = UIStackViewAlignmentCenter;

  self.range = [UILabel new];
  self.range.font = [UIFont monospacedDigitSystemFontOfSize:22 weight:UIFontWeightSemibold];
  self.range.textAlignment = NSTextAlignmentCenter;
  self.slider = [UISlider new];
  self.slider.accessibilityLabel = AAT(@"Start", @"Начало");
  [self.slider addTarget:self action:@selector(moved) forControlEvents:UIControlEventValueChanged];
  [self.slider addTarget:self action:@selector(settled) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
  NSMutableArray *titles = [NSMutableArray array];
  for (NSNumber *value in self.seconds) [titles addObject:[NSString stringWithFormat:AAT(@"%@ s", @"%@ с"), value]];
  self.lengths = [[UISegmentedControl alloc] initWithItems:titles];
  self.lengths.selectedSegmentIndex = 1;
  self.lengths.accessibilityLabel = AAT(@"Length", @"Длительность");
  [self.lengths addTarget:self action:@selector(resized) forControlEvents:UIControlEventValueChanged];

  self.listen = [UIButton buttonWithType:UIButtonTypeSystem];
  self.listen.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
  self.listen.backgroundColor = UIColor.tertiarySystemFillColor;
  self.listen.layer.cornerRadius = 12;
  self.listen.layer.cornerCurve = kCACornerCurveContinuous;
  [self.listen.heightAnchor constraintEqualToConstant:50].active = YES;
  [self.listen addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
  UIButton *whole = [UIButton buttonWithType:UIButtonTypeSystem];
  [whole setTitle:AAT(@"Use the whole song", @"Вся песня целиком") forState:UIControlStateNormal];
  whole.titleLabel.font = [UIFont systemFontOfSize:16];
  [whole.heightAnchor constraintEqualToConstant:44].active = YES;
  [whole addTarget:self action:@selector(useWhole) forControlEvents:UIControlEventTouchUpInside];

  UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[song, self.range, self.slider, self.lengths, self.listen, whole]];
  stack.axis = UILayoutConstraintAxisVertical;
  stack.spacing = 14;
  [stack setCustomSpacing:20 afterView:song];
  [stack setCustomSpacing:20 afterView:self.lengths];
  [stack setCustomSpacing:4 afterView:self.listen];
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:stack];
  UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],
    [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
    [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20]]];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:AAMusicChanged object:nil];
  [self setReady:NO];
  [self refresh];
  [self moved];
  [self load];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewWillDisappear:(BOOL)animated {
  [super viewWillDisappear:animated];
  self.closed = YES;
  AAStopProfileMusic();
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)setReady:(BOOL)ready {
  self.slider.enabled = self.lengths.enabled = self.listen.enabled = ready;
  self.navigationItem.rightBarButtonItem.enabled = ready;
}
- (void)load {
  __weak AAClipEditor *weakSelf = self;
  [AAMusicPlayer resolve:self.music attempt:0 while:^BOOL{ return weakSelf && !weakSelf.closed; } done:^(NSURL *url) {
    AVURLAsset *asset = url ? [AVURLAsset URLAssetWithURL:url options:nil] : nil;
    if (!asset) { [weakSelf measured:0]; return; }
    weakSelf.asset = asset;
    [asset loadValuesAsynchronouslyForKeys:@[@"duration"] completionHandler:^{
      double total = [asset statusOfValueForKey:@"duration" error:nil] == AVKeyValueStatusLoaded ? CMTimeGetSeconds(asset.duration) : 0;
      dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf measured:total]; });
    }];
  }];
}
- (void)measured:(double)total {
  if (!isfinite(total) || total < 5) {
    self.status.text = total > 0 ? AAT(@"This song is too short for a section.", @"Песня слишком короткая.") :
        AAT(@"Couldn’t load the song.", @"Не удалось загрузить песню.");
    return;
  }
  self.total = total;
  NSString *artist = AAStr(self.music[@"artist"]);
  self.status.text = artist.length ? [NSString stringWithFormat:@"%@ · %@", artist, AAClock(total)] : AAClock(total);
  double start = 0, end = 0;
  if (AAClipRange(self.music, &start, &end)) {
    NSInteger nearest = 0;
    for (NSInteger i = 1; i < (NSInteger)self.seconds.count; i++)
      if (fabs(self.seconds[i].doubleValue - (end - start)) < fabs(self.seconds[nearest].doubleValue - (end - start))) nearest = i;
    self.lengths.selectedSegmentIndex = nearest;
  }
  [self setReady:YES];
  self.slider.maximumValue = MAX(0, self.total - self.length);
  self.slider.value = start;
  [self moved];
}
- (double)length { return MIN(self.seconds[self.lengths.selectedSegmentIndex].doubleValue, self.total > 0 ? floor(self.total) : 60); }
- (double)start { return floor(self.slider.value); }
- (void)moved {
  self.range.text = [NSString stringWithFormat:@"%@ – %@", AAClock(self.start), AAClock(self.start + self.length)];
  self.slider.accessibilityValue = self.range.text;
}
- (void)settled { if (self.previewing) [[AAMusicPlayer shared] play:self.preview]; }
- (void)resized {
  AAHaptic(AAHapticSelection);
  self.slider.maximumValue = MAX(0, self.total - self.length);
  [self moved];
  [self settled];
}
- (NSDictionary *)clip { return @{@"startMs": @((long)(self.start * 1000)), @"endMs": @((long)((self.start + self.length) * 1000))}; }
- (NSDictionary *)preview {
  NSMutableDictionary *music = [self.music mutableCopy];
  music[@"clip"] = self.clip;
  music[@"updatedTime"] = @"clip-preview";
  return music;
}
- (BOOL)previewing { return [[AAMusicPlayer shared].source isEqual:AAMusicKey(self.preview)]; }
- (void)toggle {
  AAHaptic(AAHapticLight);
  self.previewing ? AAStopProfileMusic() : [[AAMusicPlayer shared] play:self.preview];
}
- (void)refresh {
  BOOL on = self.previewing;
  [self.listen setImage:[UIImage systemImageNamed:on ? @"stop.fill" : @"play.fill"] forState:UIControlStateNormal];
  [self.listen setTitle:on ? AAT(@"  Stop", @"  Остановить") : AAT(@"  Listen to section", @"  Прослушать фрагмент") forState:UIControlStateNormal];
}
- (void)send:(NSDictionary *)body {
  self.view.userInteractionEnabled = NO;
  AASendMusic(self, self.scope, @"user-profile/me/music/clip", body, ^(BOOL ok) {
    self.view.userInteractionEnabled = YES;
    if (ok) [self cancel];
  });
}
- (void)save { [self send:self.clip]; }
- (void)useWhole { [self send:@{@"startMs": NSNull.null}]; }
@end

static void AAOpenClipEditor(UIViewController *owner, NSInteger scope, NSDictionary *music) {
  AAStopProfileMusic();
  AAClipEditor *editor = [AAClipEditor new];
  editor.scope = scope;
  editor.music = music;
  AAPresentSheet(owner, editor, YES);
}
