#import "AAProfile.h"
#import "AAChatUI.h"
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

// Ported from the Android ProfileEffects presets: counts, colors, speeds and the 3.6 s fade.
static const CFTimeInterval AAEffectDuration = 3.6;

NSArray<NSString *> *AAEffectIDs(void) {
  return @[@"confetti", @"snow", @"sakura", @"hearts", @"stars", @"embers", @"bubbles", @"sparkles", @"aurora", @"pixels"];
}

NSString *AAEffectName(NSString *effectID) {
  NSDictionary *names = @{
    @"confetti": @[@"Confetti", @"Конфетти"], @"snow": @[@"Snowfall", @"Снегопад"],
    @"sakura": @[@"Sakura petals", @"Лепестки сакуры"], @"hearts": @[@"Hearts", @"Сердечки"],
    @"stars": @[@"Starfall", @"Звездопад"], @"embers": @[@"Embers", @"Искры"],
    @"bubbles": @[@"Bubbles", @"Пузыри"], @"sparkles": @[@"Sparkles", @"Блёстки"],
    @"aurora": @[@"Aurora", @"Северное сияние"], @"pixels": @[@"Pixels", @"Пиксели"],
  };
  NSArray *pair = names[effectID];
  return pair ? AAT(pair[0], pair[1]) : AAT(@"Effect", @"Эффект");
}

static UIColor *AAC(uint32_t rgb) {
  return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}

typedef struct {
  CGFloat x, y, vx, vy, size, rot, vr, phase;
  uint32_t color;
} AAParticle;

@interface AAParticleView : UIView
@property(nonatomic,copy) NSString *effect;
@property(nonatomic) BOOL loop;
@property(nonatomic) CGFloat scale, density;
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic) CFTimeInterval start, last;
@property(nonatomic) NSInteger count;
@property(nonatomic) AAParticle *items;
@property(nonatomic,copy) void (^finished)(void);
@end

@implementation AAParticleView
- (instancetype)initWithEffect:(NSString *)effect loop:(BOOL)loop mini:(BOOL)mini {
  if ((self = [super initWithFrame:CGRectZero])) {
    _effect = [effect copy];
    _loop = loop;
    _scale = mini ? 0.55 : 1;
    _density = mini ? 0.35 : 1;
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.isAccessibilityElement = NO;
    self.contentMode = UIViewContentModeRedraw;
  }
  return self;
}
- (void)dealloc { free(_items); }
- (void)didMoveToWindow {
  [super didMoveToWindow];
  [self.link invalidate];
  self.link = nil;
  if (!self.window) return;
  self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
  [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)removeFromSuperview {
  [self.link invalidate];
  self.link = nil;
  [super removeFromSuperview];
}
- (uint32_t)pick:(const uint32_t *)list count:(int)n { return list[arc4random_uniform(n)]; }
- (CGFloat)rnd { return arc4random_uniform(100000) / 100000.0; }
- (void)seed {
  NSString *e = self.effect;
  NSInteger n = [e isEqual:@"aurora"] ? 5 : [e isEqual:@"sparkles"] ? 40 : [e isEqual:@"pixels"] ? 90 :
      ([e isEqual:@"hearts"] || [e isEqual:@"bubbles"]) ? 34 : ([e isEqual:@"stars"] || [e isEqual:@"embers"]) ? 42 : 70;
  n = MAX([e isEqual:@"aurora"] ? 3 : 6, (NSInteger)lround(n * self.density));
  free(_items);
  _items = calloc(n, sizeof(AAParticle));
  _count = n;
  for (NSInteger i = 0; i < n; i++) [self reset:i initial:YES];
}
- (void)reset:(NSInteger)i initial:(BOOL)initial {
  CGFloat w = self.bounds.size.width, h = self.bounds.size.height, d = self.scale, r = [self rnd];
  AAParticle *p = &_items[i];
  p->x = [self rnd] * w;
  p->phase = [self rnd] * 6.283;
  p->rot = [self rnd] * 360;
  p->vr = ([self rnd] - 0.5) * 240;
  p->vx = 0;
  NSString *e = self.effect;
  if ([e isEqual:@"aurora"]) {
    static const uint32_t c[] = {0x2EC4B6, 0x9B5DE5, 0x3DA5FF, 0x00F5D4};
    p->y = (i * 0.07 + 0.08) * h;
    p->size = h * (0.06 * r + 0.1);
    p->vx = 0.4 + r * 0.6;
    p->color = [self pick:c count:4];
  } else if ([e isEqual:@"embers"]) {
    static const uint32_t c[] = {0xFF8A3D, 0xFFB347, 0xFF5E3A, 0xFFD166};
    p->y = h + (initial ? [self rnd] * h * 0.4 : 10 * d);
    p->vx = ([self rnd] - 0.5) * 30 * d;
    p->vy = -(110 * r + 70) * d;
    p->size = (3 * r + 1.8) * d;
    p->color = [self pick:c count:4];
  } else if ([e isEqual:@"hearts"]) {
    static const uint32_t c[] = {0xFF4D6D, 0xFF758F, 0xFF006E, 0xFFB3C1};
    p->y = h + (initial ? [self rnd] * h * 0.5 : 20 * d);
    p->vy = -(90 * r + 70) * d;
    p->size = (12 * r + 8) * d;
    p->color = [self pick:c count:4];
  } else if ([e isEqual:@"sakura"]) {
    static const uint32_t c[] = {0xFFB7C5, 0xFFC8D6, 0xF8A5C2};
    p->y = initial ? -[self rnd] * h * 0.7 : -20 * d;
    p->vx = (50 * r + 30) * d;
    p->vy = (70 * r + 60) * d;
    p->size = (6 * r + 6) * d;
    p->color = [self pick:c count:3];
  } else if ([e isEqual:@"confetti"]) {
    static const uint32_t c[] = {0xFF4D6D, 0xFFC233, 0x2EC4B6, 0x3DA5FF, 0x9B5DE5, 0xF15BB5};
    p->y = initial ? -[self rnd] * h * 0.6 : -20 * d;
    p->vx = ([self rnd] - 0.5) * 120 * d;
    p->vy = (160 * r + 140) * d;
    p->size = ([self rnd] * 5 + 5) * d;
    p->color = [self pick:c count:6];
  } else if ([e isEqual:@"snow"]) {
    p->y = initial ? -[self rnd] * h : -10 * d;
    p->vx = ([self rnd] - 0.5) * 20 * d;
    p->vy = (60 * r + 40) * d;
    p->size = (3.5 * r + 1.5) * d;
    p->color = 0xFFFFFF;
  } else if ([e isEqual:@"stars"]) {
    static const uint32_t c[] = {0xFFF3B0, 0xFFFFFF, 0xB8C0FF};
    p->y = initial ? -[self rnd] * h * 0.6 : -20 * d;
    p->x = [self rnd] * (w * 1.4);
    p->vx = -(80 * r + 60) * d;
    p->vy = (160 * r + 180) * d;
    p->size = (4 * r + 3) * d;
    p->color = [self pick:c count:3];
  } else if ([e isEqual:@"bubbles"]) {
    static const uint32_t c[] = {0x9AD9FF, 0xB8F2E6, 0xE0C3FC};
    p->y = h + (initial ? [self rnd] * h * 0.5 : 20 * d);
    p->vy = -(70 * r + 50) * d;
    p->size = (16 * r + 6) * d;
    p->color = [self pick:c count:3];
  } else if ([e isEqual:@"sparkles"]) {
    static const uint32_t c[] = {0xFFFFFF, 0xFFF3B0, 0xB8C0FF, 0xFFC8DD};
    p->y = [self rnd] * h;
    p->size = (5 * r + 4) * d;
    p->phase = [self rnd];
    p->vr = 0.7 + [self rnd] * 0.9;
    p->color = [self pick:c count:4];
  } else {
    static const uint32_t c[] = {0x00F5D4, 0x9BE15D, 0x3DA5FF, 0xF15BB5, 0xFEE440};
    CGFloat cell = 6 * d;
    p->x = floor([self rnd] * w / cell) * cell;
    p->y = initial ? -[self rnd] * h : -cell;
    p->vy = (120 * r + 80) * d;
    p->size = cell;
    p->color = [self pick:c count:5];
  }
}
- (void)tick:(CADisplayLink *)link {
  if (self.bounds.size.width < 1 || self.bounds.size.height < 1) return;
  CFTimeInterval now = link.timestamp;
  if (!self.start) { self.start = now; self.last = now; [self seed]; }
  CGFloat elapsed = now - self.start;
  if (!self.loop && elapsed > AAEffectDuration) {
    [self.link invalidate]; self.link = nil;
    if (self.finished) self.finished(); else [self removeFromSuperview];
    return;
  }
  CGFloat dt = MIN(0.05, MAX(0.001, now - self.last));
  self.last = now;
  BOOL respawn = self.loop || elapsed < 2.4;
  CGFloat w = self.bounds.size.width, h = self.bounds.size.height, d = self.scale;
  BOOL rising = [self.effect isEqual:@"hearts"] || [self.effect isEqual:@"bubbles"] || [self.effect isEqual:@"embers"];
  for (NSInteger i = 0; i < self.count; i++) {
    AAParticle *p = &_items[i];
    if ([self.effect isEqual:@"sparkles"] || [self.effect isEqual:@"aurora"]) continue;
    CGFloat sway = ([self.effect isEqual:@"hearts"] || [self.effect isEqual:@"snow"] || [self.effect isEqual:@"bubbles"]) ?
        sin(elapsed * 2 + p->phase) * 18 * d : 0;
    p->x += (p->vx + sway) * dt;
    p->y += p->vy * dt;
    p->rot += p->vr * dt;
    BOOL gone = rising ? p->y < -40 * d : (p->y > h + 40 * d || p->x < -60 * d || p->x > w * 1.5 + 60 * d);
    if (gone && respawn) [self reset:i initial:NO];
  }
  [self setNeedsDisplay];
}
- (CGFloat)fade {
  if (self.loop || !self.start) return 1;
  CGFloat t = self.last - self.start;
  return MAX(0, MIN(1, MIN(t / 0.35, (AAEffectDuration - t) / 0.7)));
}
- (void)heart:(CGContextRef)ctx at:(CGPoint)c size:(CGFloat)s {
  CGFloat r = s / 4;
  CGContextMoveToPoint(ctx, c.x, c.y + s * 0.45);
  CGContextAddCurveToPoint(ctx, c.x - s * 0.9, c.y - s * 0.05, c.x - r, c.y - s * 0.75, c.x, c.y - s * 0.25);
  CGContextAddCurveToPoint(ctx, c.x + r, c.y - s * 0.75, c.x + s * 0.9, c.y - s * 0.05, c.x, c.y + s * 0.45);
  CGContextFillPath(ctx);
}
- (void)star:(CGContextRef)ctx at:(CGPoint)c radius:(CGFloat)radius points:(int)points {
  for (int k = 0; k < points * 2; k++) {
    CGFloat angle = k * M_PI / points - M_PI_2, length = k % 2 ? radius * 0.38 : radius;
    CGPoint point = CGPointMake(c.x + cos(angle) * length, c.y + sin(angle) * length);
    k ? CGContextAddLineToPoint(ctx, point.x, point.y) : CGContextMoveToPoint(ctx, point.x, point.y);
  }
  CGContextClosePath(ctx);
  CGContextFillPath(ctx);
}
- (void)drawRect:(CGRect)rect {
  if (!self.items) return;
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  CGFloat alpha = [self fade], w = self.bounds.size.width, t = self.last - self.start;
  NSString *e = self.effect;
  for (NSInteger i = 0; i < self.count; i++) {
    AAParticle *p = &_items[i];
    UIColor *color = AAC(p->color);
    CGContextSaveGState(ctx);
    if ([e isEqual:@"aurora"]) {
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.26 * alpha].CGColor);
      CGFloat amp = p->size * 0.35;
      CGContextMoveToPoint(ctx, 0, p->y);
      for (CGFloat x = 0; x <= w; x += MAX(8, w / 40))
        CGContextAddLineToPoint(ctx, x, p->y + sin(x / w * 6.283 * 1.3 + p->vx * t * 2 + p->phase) * amp);
      CGContextAddLineToPoint(ctx, w, p->y + p->size);
      CGContextAddLineToPoint(ctx, 0, p->y + p->size);
      CGContextClosePath(ctx);
      CGContextFillPath(ctx);
    } else if ([e isEqual:@"hearts"]) {
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.9 * alpha].CGColor);
      [self heart:ctx at:CGPointMake(p->x, p->y) size:p->size];
    } else if ([e isEqual:@"sakura"]) {
      CGContextTranslateCTM(ctx, p->x, p->y);
      CGContextRotateCTM(ctx, p->rot * M_PI / 180);
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.92 * alpha].CGColor);
      CGContextFillEllipseInRect(ctx, CGRectMake(-p->size, -p->size * 0.45, p->size * 2, p->size * 0.9));
    } else if ([e isEqual:@"confetti"]) {
      CGContextTranslateCTM(ctx, p->x, p->y);
      CGContextRotateCTM(ctx, p->rot * M_PI / 180);
      CGContextScaleCTM(ctx, 1, MAX(0.15, fabs(cos(t * 6 + p->phase))));
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:alpha].CGColor);
      CGContextFillRect(ctx, CGRectMake(-p->size / 2, -p->size * 0.3, p->size, p->size * 0.6));
    } else if ([e isEqual:@"snow"]) {
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.85 * alpha].CGColor);
      CGContextFillEllipseInRect(ctx, CGRectMake(p->x - p->size, p->y - p->size, p->size * 2, p->size * 2));
    } else if ([e isEqual:@"stars"]) {
      CGContextSetStrokeColorWithColor(ctx, [color colorWithAlphaComponent:0.35 * alpha].CGColor);
      CGContextSetLineWidth(ctx, MAX(1, p->size * 0.3));
      CGContextMoveToPoint(ctx, p->x, p->y);
      CGContextAddLineToPoint(ctx, p->x - p->vx * 0.08, p->y - p->vy * 0.08);
      CGContextStrokePath(ctx);
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:alpha].CGColor);
      [self star:ctx at:CGPointMake(p->x, p->y) radius:p->size points:5];
    } else if ([e isEqual:@"embers"]) {
      CGFloat flicker = 0.55 + 0.45 * sin(t * 9 + p->phase);
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.25 * alpha * flicker].CGColor);
      CGContextFillEllipseInRect(ctx, CGRectMake(p->x - p->size * 2.4, p->y - p->size * 2.4, p->size * 4.8, p->size * 4.8));
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:alpha * flicker].CGColor);
      CGContextFillEllipseInRect(ctx, CGRectMake(p->x - p->size, p->y - p->size, p->size * 2, p->size * 2));
    } else if ([e isEqual:@"bubbles"]) {
      CGRect ring = CGRectMake(p->x - p->size, p->y - p->size, p->size * 2, p->size * 2);
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.16 * alpha].CGColor);
      CGContextFillEllipseInRect(ctx, ring);
      CGContextSetStrokeColorWithColor(ctx, [color colorWithAlphaComponent:0.8 * alpha].CGColor);
      CGContextSetLineWidth(ctx, 1.4 * self.scale);
      CGContextStrokeEllipseInRect(ctx, ring);
      CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1 alpha:0.7 * alpha].CGColor);
      CGContextFillEllipseInRect(ctx, CGRectMake(p->x - p->size * 0.5, p->y - p->size * 0.6, p->size * 0.36, p->size * 0.36));
    } else if ([e isEqual:@"sparkles"]) {
      CGFloat twinkle = MAX(0, sin((t * p->vr + p->phase) * 6.283));
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:alpha * twinkle].CGColor);
      [self star:ctx at:CGPointMake(p->x, p->y) radius:p->size * (0.6 + twinkle * 0.4) points:4];
    } else {
      CGContextSetFillColorWithColor(ctx, [color colorWithAlphaComponent:0.9 * alpha].CGColor);
      CGContextFillRect(ctx, CGRectMake(p->x, floor(p->y / p->size) * p->size, p->size - 1, p->size - 1));
    }
    CGContextRestoreGState(ctx);
  }
}
@end

#pragma mark - store animations

static NSCache *AAEffectBytes(void) {
  static NSCache *cache;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ cache = [NSCache new]; cache.totalCostLimit = 24 * 1024 * 1024; });
  return cache;
}

static BOOL AASafeEffectURL(NSURL *url) {
  return [url.scheme isEqual:@"https"] && [url.host.lowercaseString isEqual:@"media.altamino.top"] &&
      !url.user && (!url.port || url.port.integerValue == 443);
}

@interface AAEffectArt : UIImageView
@property(nonatomic) BOOL loop, done;
@property(nonatomic,copy) void (^finished)(void);
@end

@implementation AAEffectArt
- (instancetype)initWithURL:(NSURL *)url loop:(BOOL)loop mini:(BOOL)mini {
  if ((self = [super initWithFrame:CGRectZero])) {
    _loop = loop;
    self.userInteractionEnabled = NO;
    self.contentMode = mini ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    self.clipsToBounds = YES;
    NSData *bytes = [AAEffectBytes() objectForKey:url];
    if (bytes) [self show:bytes];
    else {
      __weak AAEffectArt *weakSelf = self;
      [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *error) {
        BOOL ok = !error && data.length && data.length <= 6 * 1024 * 1024;
        if (ok) [AAEffectBytes() setObject:data forKey:url cost:data.length];
        dispatch_async(dispatch_get_main_queue(), ^{ ok ? [weakSelf show:data] : [weakSelf finish]; });
      }] resume];
    }
    if (!loop) {
      __weak AAEffectArt *weakSelf = self;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf finish]; });
    }
  }
  return self;
}
- (void)show:(NSData *)data {
  if (self.done) return;
  CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
  size_t frames = source ? CGImageSourceGetCount(source) : 0;
  if (frames <= 1) {
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    if (image) { self.image = [UIImage imageWithCGImage:image]; CGImageRelease(image); }
    if (source) CFRelease(source);
    if (!self.loop) {
      __weak AAEffectArt *weakSelf = self;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf finish]; });
    }
    if (!image) [self finish];
    return;
  }
  CFRelease(source);
  NSDictionary *options = self.loop ? @{} : @{(id)kCGImageAnimationLoopCount: @1};
  __weak AAEffectArt *weakSelf = self;
  __block size_t shown = 0;
  CGAnimateImageDataWithBlock((__bridge CFDataRef)data, (__bridge CFDictionaryRef)options,
      ^(size_t index, CGImageRef image, bool *stop) {
    AAEffectArt *view = weakSelf;
    if (!view || view.done || !view.window) { *stop = true; return; }
    view.image = [UIImage imageWithCGImage:image];
    if (!view.loop && ++shown >= frames) {
      *stop = true;
      dispatch_async(dispatch_get_main_queue(), ^{ [view finish]; });
    }
  });
}
- (void)finish {
  if (self.done) return;
  self.done = YES;
  if (self.loop) return;
  if (self.finished) self.finished(); else [self removeFromSuperview];
}
@end

UIView *AAMakeEffectView(NSDictionary *effect, BOOL loop, BOOL mini) {
  NSString *identifier = AAStr(effect[@"effectId"]);
  if ([AAEffectIDs() containsObject:identifier])
    return [[AAParticleView alloc] initWithEffect:identifier loop:loop mini:mini];
  NSURL *url = [NSURL URLWithString:AAStr(effect[@"url"])];
  if ([identifier hasPrefix:@"fx-"] && AASafeEffectURL(url))
    return [[AAEffectArt alloc] initWithURL:url loop:loop mini:mini];
  return nil;
}

static char AAPlayedKey;

void AAPlayEffectOnce(UIView *anchor, NSDictionary *effect, NSString *key) {
  UIWindow *window = anchor.window;
  if (!window || !key.length || UIAccessibilityIsReduceMotionEnabled()) return;
  if ([objc_getAssociatedObject(anchor, &AAPlayedKey) isEqual:key]) return;
  UIView *view = AAMakeEffectView(effect, NO, NO);
  if (!view) return;
  objc_setAssociatedObject(anchor, &AAPlayedKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
  view.frame = window.bounds;
  view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [window addSubview:view];
  __weak UIView *weakView = view;
  void (^finish)(void) = ^{
    [UIView animateWithDuration:0.2 animations:^{ weakView.alpha = 0; }
        completion:^(BOOL done) { [weakView removeFromSuperview]; }];
  };
  if ([view isKindOfClass:AAParticleView.class]) ((AAParticleView *)view).finished = finish;
  else ((AAEffectArt *)view).finished = finish;
}
