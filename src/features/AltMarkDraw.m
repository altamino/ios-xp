#import "AltMarkDraw.h"
#import <objc/runtime.h>
#import <CoreText/CoreText.h>

NSString *const AAFxAttributeName = @"AAFx";
NSString *const AATapAttributeName = @"AATap";
NSString *const AARunAttributeName = @"AARun";

#pragma mark - helpers

static UIFont *AAFontOf(NSAttributedString *s) {
  UIFont *f = s.length ? [s attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : nil;
  return f ?: [UIFont systemFontOfSize:15];
}
static UIColor *AAColorOf(NSAttributedString *s) {
  UIColor *c = s.length ? [s attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
  if (@available(iOS 13.0, *)) return c ?: UIColor.labelColor;
  return c ?: UIColor.blackColor;
}
static NSAttributedString *AARecolor(NSAttributedString *s, UIColor *color) {
  NSMutableAttributedString *m = [s mutableCopy];
  NSRange all = NSMakeRange(0, m.length);
  [m addAttribute:NSForegroundColorAttributeName value:color range:all];
  [m addAttribute:(NSString *)kCTForegroundColorAttributeName value:(__bridge id)color.CGColor range:all];
  return m;
}
// width the text takes when drawn on one line
static CGFloat AAWidth(NSAttributedString *s) {
  if (!s.length) return 0;
  CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)s);
  CGFloat w = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
  CFRelease(line);
  return w;
}
// draws with the baseline at y (no line fragment origin: the rect origin is the baseline)
static void AADrawText(NSAttributedString *s, CGFloat x, CGFloat y) {
  [s drawWithRect:CGRectMake(x, y, 10000, 10000) options:0 context:nil];
}
static CGFloat AALum(UIColor *c) {
  CGFloat r = 0, g = 0, b = 0, a = 0;
  if (![c getRed:&r green:&g blue:&b alpha:&a]) { [c getWhite:&r alpha:&a]; g = b = r; }
  return (r * 299 + g * 587 + b * 114) / 1000 * 255;
}
static UIColor *AAWithAlpha(UIColor *c, CGFloat a) { return [c colorWithAlphaComponent:a]; }
static UIColor *AAHex(uint32_t argb) {
  return [UIColor colorWithRed:((argb >> 16) & 0xFF) / 255.0 green:((argb >> 8) & 0xFF) / 255.0 blue:(argb & 0xFF) / 255.0 alpha:((argb >> 24) & 0xFF) / 255.0];
}
// Android px minimums (stroke widths, offsets) were tuned for ~3x screens
static CGFloat AAPx(CGFloat px) { return px / 3; }

// Fills the text's glyphs with a gradient: text drawn, then the gradient kept only where the text is.
static void AAGradientText(CGContextRef ctx, NSAttributedString *s, CGFloat x, CGFloat y, NSArray<UIColor *> *colors,
                           CGPoint from, CGPoint to, BOOL mirror, CGFloat locs[]) {
  CGContextSaveGState(ctx);
  CGContextBeginTransparencyLayer(ctx, NULL);
  AADrawText(AARecolor(s, UIColor.blackColor), x, y);
  CGContextSetBlendMode(ctx, kCGBlendModeSourceIn);
  NSMutableArray *cg = [NSMutableArray array];
  for (UIColor *c in colors) [cg addObject:(__bridge id)c.CGColor];
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, locs);
  CGRect clip = CGContextGetClipBoundingBox(ctx);
  if (mirror && to.x != from.x) {
    // Shader.TileMode.MIRROR along x
    CGFloat w = to.x - from.x;
    NSInteger first = (NSInteger)floor((CGRectGetMinX(clip) - from.x) / w), last = (NSInteger)ceil((CGRectGetMaxX(clip) - from.x) / w);
    for (NSInteger i = first; i <= last; i++) {
      CGFloat a = from.x + i * w, b = a + w;
      CGContextSaveGState(ctx);
      CGContextClipToRect(ctx, CGRectMake(a, CGRectGetMinY(clip), w, CGRectGetHeight(clip)));
      BOOL flip = (i % 2 + 2) % 2 == 1;
      CGContextDrawLinearGradient(ctx, g, CGPointMake(flip ? b : a, from.y), CGPointMake(flip ? a : b, to.y), 0);
      CGContextRestoreGState(ctx);
    }
  } else {
    CGContextDrawLinearGradient(ctx, g, from, to, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
  }
  CGGradientRelease(g);
  CGColorSpaceRelease(space);
  CGContextEndTransparencyLayer(ctx);
  CGContextRestoreGState(ctx);
}

#pragma mark - runs (Android ReplacementSpans)

static CGFloat AARunPad(NSString *k, CGFloat ts) {
  if ([k isEqual:@"CIRCLE"] || [k isEqual:@"STAMP"]) return ts * 0.35;
  if ([k isEqual:@"BORDER"] || [k isEqual:@"PILL"] || [k isEqual:@"KBD"]) return ts * 0.3;
  return 0;
}

// x, y: where the text starts and its baseline
static void AARunDraw(CGContextRef ctx, NSAttributedString *s, NSDictionary *fx, CGFloat x, CGFloat y) {
  // the run is drawn on one line from x; its paragraph's alignment would move it inside the wide draw rect
  NSMutableAttributedString *flat = [s mutableCopy];
  [flat removeAttribute:NSParagraphStyleAttributeName range:NSMakeRange(0, flat.length)];
  s = flat;
  NSString *k = fx[@"k"];
  UIFont *font = AAFontOf(s);
  CGFloat ts = font.pointSize, w = AAWidth(s), pad = AARunPad(k, ts);
  CGFloat tTop = y - font.ascender, tBot = y - font.descender, mid = (tTop + tBot) / 2;
  UIColor *base = AAColorOf(s);
  UIColor *color = [fx[@"color"] isKindOfClass:UIColor.class] ? fx[@"color"] : nil;
  NSArray<UIColor *> *colors = [fx[@"colors"] isKindOfClass:NSArray.class] ? fx[@"colors"] : nil;
  CGFloat value = [fx[@"value"] doubleValue];

  if ([k isEqual:@"GRUN"]) {
    AAGradientText(ctx, s, x, y, colors, CGPointMake(x, 0), CGPointMake(x + MAX(w, 1), 0), NO, NULL);
  } else if ([k isEqual:@"VGRAD"]) {
    AAGradientText(ctx, s, x, y, colors, CGPointMake(0, tTop), CGPointMake(0, tBot), NO, NULL);
  } else if ([k isEqual:@"GLITCH"]) {
    CGFloat o = MAX(AAPx(1.5), ts * 0.06);
    AADrawText(AARecolor(s, AAHex(0xCCFF2D6F)), x - o, y);
    AADrawText(AARecolor(s, AAHex(0xCC22D3EE)), x + o, y);
    AADrawText(s, x, y);
  } else if ([k isEqual:@"EMBOSS"]) {
    CGFloat step = MAX(AAPx(1), ts * 0.03);
    NSAttributedString *shade = AARecolor(s, color);
    for (int i = 4; i >= 1; i--) AADrawText(shade, x + i * step, y + i * step);
    AADrawText(s, x, y);
  } else if ([k isEqual:@"WAVY"] || [k isEqual:@"DOTTED"] || [k isEqual:@"DOUBLE"]) {
    AADrawText(s, x, y);
    UIColor *line = color ?: base;
    CGFloat yy = y + MAX(AAPx(2), ts * 0.14);
    [line set];
    if ([k isEqual:@"DOTTED"]) {
      CGFloat r = MAX(AAPx(1), ts * 0.04);
      for (CGFloat px = x + r; px <= x + w; px += r * 4) [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(px - r, yy - r, 2 * r, 2 * r)] fill];
    } else {
      UIBezierPath *p = [UIBezierPath bezierPath];
      p.lineWidth = MAX(AAPx(1.5), ts * 0.05);
      if ([k isEqual:@"DOUBLE"]) {
        [p moveToPoint:CGPointMake(x, yy)]; [p addLineToPoint:CGPointMake(x + w, yy)];
        CGFloat y2 = yy + MAX(AAPx(3), ts * 0.1);
        [p moveToPoint:CGPointMake(x, y2)]; [p addLineToPoint:CGPointMake(x + w, y2)];
      } else {
        CGFloat amp = MAX(AAPx(1.5), ts * 0.07), per = MAX(AAPx(6), ts * 0.4);
        [p moveToPoint:CGPointMake(x, yy)];
        for (CGFloat px = x; px < x + w; px += per) {
          [p addQuadCurveToPoint:CGPointMake(px + per / 2, yy) controlPoint:CGPointMake(px + per / 4, yy - amp)];
          [p addQuadCurveToPoint:CGPointMake(px + per, yy) controlPoint:CGPointMake(px + per * 3 / 4, yy + amp)];
        }
      }
      [p stroke];
    }
  } else if ([k isEqual:@"BORDER"] || [k isEqual:@"PILL"] || [k isEqual:@"KBD"]) {
    CGRect r = CGRectMake(x, tTop - pad * 0.2, w + 2 * pad, (tBot - tTop) + pad * 0.4);
    CGFloat rad = [k isEqual:@"KBD"] ? ts * 0.2 : (tBot - tTop) / 2;
    NSAttributedString *text = s;
    if ([k isEqual:@"BORDER"]) {
      UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:rad];
      p.lineWidth = MAX(AAPx(1.5), ts * 0.06);
      [color ?: AAHex(0xFF8B5CF6) setStroke];
      [p stroke];
    } else if ([k isEqual:@"PILL"]) {
      UIColor *c = color ?: AAHex(0xFFEC4899);
      [c setFill];
      [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:rad] fill];
      text = AARecolor(s, AALum(c) > 160 ? AAHex(0xFF111827) : UIColor.whiteColor);
    } else {
      [AAHex(0xFF9CA3AF) setFill];
      [[UIBezierPath bezierPathWithRoundedRect:CGRectOffset(r, 0, AAPx(3)) cornerRadius:rad] fill];
      [AAHex(0xFFF3F4F6) setFill];
      [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:rad] fill];
      text = AARecolor(s, AAHex(0xFF111827));
    }
    AADrawText(text, x + pad, y);
  } else if ([k isEqual:@"MIRROR"] || [k isEqual:@"FLIP"] || [k isEqual:@"ROTATE"]) {
    CGContextSaveGState(ctx);
    if ([k isEqual:@"MIRROR"]) {
      CGContextTranslateCTM(ctx, x + w / 2, y); CGContextScaleCTM(ctx, -1, 1); CGContextTranslateCTM(ctx, -(x + w / 2), -y);
    } else if ([k isEqual:@"FLIP"]) {
      CGContextTranslateCTM(ctx, x + w / 2, mid); CGContextScaleCTM(ctx, 1, -1); CGContextTranslateCTM(ctx, -(x + w / 2), -mid);
    } else {
      CGContextTranslateCTM(ctx, x + w / 2, mid); CGContextRotateCTM(ctx, value * M_PI / 180); CGContextTranslateCTM(ctx, -(x + w / 2), -mid);
    }
    AADrawText(s, x, y);
    CGContextRestoreGState(ctx);
  } else if ([k isEqual:@"MARKER"]) {
    UIColor *c = AAWithAlpha(color ?: AAHex(0xFFFDE047), 0x80 / 255.0);
    CGFloat hTop = y - ts * 0.38, hBot = y + ts * 0.12;
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(x - ts * 0.08, hTop + ts * 0.05)];
    [p addLineToPoint:CGPointMake(x + w + ts * 0.06, hTop)];
    [p addLineToPoint:CGPointMake(x + w + ts * 0.1, hBot - ts * 0.03)];
    [p addLineToPoint:CGPointMake(x - ts * 0.04, hBot)];
    [p closePath];
    [c setFill];
    [p fill];
    AADrawText(s, x, y);
  } else if ([k isEqual:@"UL"]) {
    AADrawText(s, x, y);
    CGFloat th = MAX(AAPx(2), ts * 0.1), yy = y + ts * 0.12;
    [color ?: AAHex(0xFFEC4899) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, yy, w, th) cornerRadius:th / 2] fill];
  } else if ([k isEqual:@"CIRCLE"]) {
    AADrawText(s, x + pad, y);
    CGContextSaveGState(ctx);
    CGFloat cx = x + pad + w / 2, cy = (tTop + tBot) / 2;
    CGContextTranslateCTM(ctx, cx, cy); CGContextRotateCTM(ctx, -3 * M_PI / 180); CGContextTranslateCTM(ctx, -cx, -cy);
    UIBezierPath *p = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(x + AAPx(2), tTop - ts * 0.1, w + 2 * pad - 2 * AAPx(2), (tBot - tTop) + ts * 0.2)];
    p.lineWidth = MAX(AAPx(2), ts * 0.07);
    [color ?: AAHex(0xFFEF4444) setStroke];
    [p stroke];
    CGContextRestoreGState(ctx);
  } else if ([k isEqual:@"STAMP"]) {
    UIColor *c = color ?: AAHex(0xFFDC2626);
    CGContextSaveGState(ctx);
    CGFloat cx = x + pad + w / 2, cy = (tTop + tBot) / 2;
    CGContextTranslateCTM(ctx, cx, cy); CGContextRotateCTM(ctx, -8 * M_PI / 180); CGContextTranslateCTM(ctx, -cx, -cy);
    UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x + AAPx(2), tTop - ts * 0.05, w + 2 * pad - 2 * AAPx(2), (tBot - tTop) + ts * 0.1) cornerRadius:ts * 0.15];
    p.lineWidth = MAX(AAPx(2), ts * 0.08);
    [c setStroke];
    [p stroke];
    AADrawText(AARecolor(s, c), x + pad, y);
    CGContextRestoreGState(ctx);
  } else if ([k isEqual:@"HOLLOW"]) {
    NSMutableAttributedString *m = [AARecolor(s, color ?: base) mutableCopy];
    // stroke only; NSStrokeWidth is a percentage of the font size
    [m addAttribute:NSStrokeWidthAttributeName value:@(MAX(AAPx(1.5), ts * 0.05) / ts * 100) range:NSMakeRange(0, m.length)];
    [m addAttribute:NSStrokeColorAttributeName value:color ?: base range:NSMakeRange(0, m.length)];
    AADrawText(m, x, y);
  } else if ([k isEqual:@"LONG"]) {
    CGFloat step = MAX(AAPx(1), ts * 0.025);
    NSAttributedString *shade = AARecolor(s, color ?: AAHex(0x66000000));
    for (int i = 10; i >= 1; i--) AADrawText(shade, x + i * step, y + i * step);
    AADrawText(s, x, y);
  } else if ([k isEqual:@"WAVE"] || [k isEqual:@"ALT"]) {
    __block CGFloat px = x;
    __block NSInteger n = 0;
    NSString *str = s.string;
    [str enumerateSubstringsInRange:NSMakeRange(0, str.length) options:NSStringEnumerationByComposedCharacterSequences
                         usingBlock:^(NSString *sub, NSRange r, NSRange er, BOOL *stop) {
      NSAttributedString *one = [s attributedSubstringFromRange:r];
      CGFloat dy = [k isEqual:@"WAVE"] ? sin(n * 0.9) * ts * 0.15 : 0;
      if ([k isEqual:@"ALT"] && colors.count) one = AARecolor(one, colors[n % colors.count]);
      AADrawText(one, px, y + dy);
      px += AAWidth(one);
      if (![sub isEqualToString:@" "]) n++;
    }];
  } else if ([k isEqual:@"STRIPES"]) {
    // hard color bands on a diagonal, repeating
    NSUInteger nc = colors.count;
    CGFloat band = ts * 0.25 * nc;
    CGContextSaveGState(ctx);
    CGContextBeginTransparencyLayer(ctx, NULL);
    AADrawText(AARecolor(s, UIColor.blackColor), x, y);
    CGContextSetBlendMode(ctx, kCGBlendModeSourceIn);
    CGRect area = CGRectMake(x - ts, tTop - ts, w + 2 * ts, (tBot - tTop) + 2 * ts);
    // a diagonal stripe pattern: color i covers (i/n .. (i+1)/n) of each band along x+y
    CGContextClipToRect(ctx, area);
    CGFloat diag = (area.size.width + area.size.height);
    for (CGFloat d = -band * ceil(diag / band); d < diag + band; d += band) {
      for (NSUInteger i = 0; i < nc; i++) {
        CGFloat a = x + d + band * i / nc, b = x + d + band * (i + 1) / nc;
        UIBezierPath *p = [UIBezierPath bezierPath];
        // lines of constant (px - x) + (py - tTop) = c, i.e. 45° stripes
        [p moveToPoint:CGPointMake(a, tTop)];
        [p addLineToPoint:CGPointMake(b, tTop)];
        [p addLineToPoint:CGPointMake(b - diag, tTop + diag)];
        [p addLineToPoint:CGPointMake(a - diag, tTop + diag)];
        [p closePath];
        [colors[i] setFill];
        [p fill];
      }
    }
    CGContextEndTransparencyLayer(ctx);
    CGContextRestoreGState(ctx);
  } else if ([k isEqual:@"RUBY"]) {
    NSString *extra = fx[@"extra"] ?: @"";
    NSAttributedString *ruby = [[NSAttributedString alloc] initWithString:extra attributes:@{
      NSFontAttributeName: [font fontWithSize:ts * 0.5], NSForegroundColorAttributeName: color ?: AAHex(0xFF9CA3AF)}];
    CGFloat rw = AAWidth(ruby), full = MAX(w, rw);
    AADrawText(s, x + (full - w) / 2, y);
    AADrawText(ruby, x + (full - rw) / 2, tTop - ts * 0.05);
  } else {
    AADrawText(s, x, y);
  }
}

NSAttributedString *AARunAttachment(NSAttributedString *run, NSDictionary *fx) {
  if (!run.length || !fx) return run;
  NSString *k = fx[@"k"];
  UIFont *font = AAFontOf(run);
  CGFloat ts = font.pointSize, w = AAWidth(run), pad = AARunPad(k, ts);
  CGFloat asc = font.ascender, desc = -font.descender, up = 0, width = w + 2 * pad;
  if ([k isEqual:@"RUBY"]) {
    up = round(ts * 0.55);
    NSAttributedString *ruby = [[NSAttributedString alloc] initWithString:fx[@"extra"] ?: @"" attributes:@{NSFontAttributeName: [font fontWithSize:ts * 0.5]}];
    width = MAX(w, AAWidth(ruby));
  }
  CGFloat margin = ceil(ts * 0.6);
  CGSize full = CGSizeMake(ceil(width + 2 * margin), ceil(asc + desc + up + 2 * margin));
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.opaque = NO;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:full format:format] imageWithActions:^(UIGraphicsImageRendererContext *c) {
    AARunDraw(c.CGContext, run, fx, margin, margin + up + asc);
  }];
  // the plain attachment shows the run's own box; the layout manager draws the full image
  CGRect box = CGRectMake(margin, margin, width, asc + desc + up);
  CGImageRef crop = CGImageCreateWithImageInRect(image.CGImage, CGRectMake(box.origin.x * image.scale, box.origin.y * image.scale,
                                                                          box.size.width * image.scale, box.size.height * image.scale));
  NSTextAttachment *att = [NSTextAttachment new];
  att.image = crop ? [UIImage imageWithCGImage:crop scale:image.scale orientation:UIImageOrientationUp] : image;
  if (crop) CGImageRelease(crop);
  att.bounds = CGRectMake(0, -desc, width, asc + desc + up);
  NSMutableAttributedString *out = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
  NSMutableDictionary *keep = [[run attributesAtIndex:0 effectiveRange:NULL] mutableCopy];
  [keep removeObjectForKey:NSAttachmentAttributeName];
  [keep removeObjectForKey:NSKernAttributeName];
  [keep removeObjectForKey:NSShadowAttributeName];
  [keep removeObjectForKey:NSBackgroundColorAttributeName];
  [keep removeObjectForKey:NSUnderlineStyleAttributeName];
  [keep removeObjectForKey:NSStrikethroughStyleAttributeName];
  keep[NSAttachmentAttributeName] = att;
  keep[AARunAttributeName] = @{@"image": image, @"margin": @(margin), @"up": @(up), @"text": run.string};
  [out setAttributes:keep range:NSMakeRange(0, out.length)];
  return out;
}

#pragma mark - layout manager

BOOL AAFxNeeded(NSAttributedString *s) {
  if (!s.length) return NO;
  __block BOOL found = NO;
  for (NSString *key in @[AAFxAttributeName, AATapAttributeName, AARunAttributeName]) {
    [s enumerateAttribute:key inRange:NSMakeRange(0, s.length) options:0 usingBlock:^(id v, NSRange r, BOOL *stop) {
      if (v) { found = YES; *stop = YES; }
    }];
    if (found) return YES;
  }
  return NO;
}

@interface AAFxLayoutManager : NSLayoutManager
@end

@implementation AAFxLayoutManager

- (void)drawBackgroundForGlyphRange:(NSRange)glyphs atPoint:(CGPoint)origin {
  [super drawBackgroundForGlyphRange:glyphs atPoint:origin];
  NSTextStorage *ts = self.textStorage;
  NSRange chars = [self characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
  if (!chars.length || NSMaxRange(chars) > ts.length) return;
  [ts enumerateAttribute:AAFxAttributeName inRange:chars options:0 usingBlock:^(NSDictionary *fx, NSRange r, BOOL *stop) {
    NSString *k = fx[@"k"];
    if (![k isEqual:@"CARD"] && ![k isEqual:@"BOX"] && ![k isEqual:@"QUOTE"]) return;
    UIColor *color = fx[@"color"];
    NSRange g = [self glyphRangeForCharacterRange:r actualCharacterRange:NULL];
    [self enumerateLineFragmentsForGlyphRange:g usingBlock:^(CGRect rect, CGRect used, NSTextContainer *tc, NSRange lineGlyphs, BOOL *stop2) {
      NSUInteger ci = [self characterIndexForGlyphAtIndex:lineGlyphs.location];
      UIFont *font = ci < ts.length ? [ts attribute:NSFontAttributeName atIndex:ci effectiveRange:NULL] : nil;
      CGFloat size = font ? font.pointSize : 15;
      CGFloat pad = tc.lineFragmentPadding;
      // the whole line, like Android's LineBackgroundSpan (left..right of the layout)
      CGRect line = CGRectMake(origin.x + rect.origin.x + pad, origin.y + rect.origin.y, rect.size.width - 2 * pad, rect.size.height);
      CGFloat rad = size * 0.3;
      if ([k isEqual:@"QUOTE"]) {
        NSParagraphStyle *ps = [ts attribute:NSParagraphStyleAttributeName atIndex:ci effectiveRange:NULL];
        CGFloat indent = (ci == 0 || [ts.string characterAtIndex:ci - 1] == '\n') ? ps.firstLineHeadIndent : ps.headIndent;
        [color setFill];
        UIRectFill(CGRectMake(line.origin.x + MAX(0, indent - 4.0 / 3), line.origin.y, 2.0 / 3, line.size.height));
        return;
      }
      if ([k isEqual:@"CARD"]) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:line cornerRadius:rad] fill];
      } else {
        CGFloat h = size * 0.05;
        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(line, h, h) cornerRadius:rad];
        p.lineWidth = MAX(AAPx(2), size * 0.07);
        [color setStroke];
        [p stroke];
      }
    }];
  }];
}

- (void)drawGlyphsForGlyphRange:(NSRange)glyphs atPoint:(CGPoint)origin {
  NSTextStorage *ts = self.textStorage;
  NSRange chars = [self characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
  if (!chars.length || NSMaxRange(chars) > ts.length) { [super drawGlyphsForGlyphRange:glyphs atPoint:origin]; return; }
  CGContextRef ctx = UIGraphicsGetCurrentContext();
  NSUInteger g = glyphs.location, end = NSMaxRange(glyphs);
  while (g < end) {
    NSUInteger ci = [self characterIndexForGlyphAtIndex:g];
    NSRange eff = NSMakeRange(ci, 1);
    NSDictionary *attrs = ci < ts.length ? [ts attributesAtIndex:ci longestEffectiveRange:&eff inRange:chars] : @{};
    NSRange sub = NSIntersectionRange([self glyphRangeForCharacterRange:eff actualCharacterRange:NULL], NSMakeRange(g, end - g));
    if (!sub.length) sub = NSMakeRange(g, 1);
    NSDictionary *run = attrs[AARunAttributeName];
    NSDictionary *fx = attrs[AAFxAttributeName];
    if (run && ctx) {
      // the full drawing, effects reaching outside the run included
      UIImage *image = run[@"image"];
      CGFloat margin = [run[@"margin"] doubleValue];
      NSTextAttachment *att = attrs[NSAttachmentAttributeName];
      for (NSUInteger i = sub.location; i < NSMaxRange(sub); i++) {
        NSTextContainer *tc = [self textContainerForGlyphAtIndex:i effectiveRange:NULL];
        if (!tc) continue;
        CGRect box = [self boundingRectForGlyphRange:NSMakeRange(i, 1) inTextContainer:tc];
        CGFloat top = origin.y + CGRectGetMaxY(box) - att.bounds.size.height;
        [image drawInRect:CGRectMake(origin.x + box.origin.x - margin, top - margin, image.size.width, image.size.height)];
      }
    } else if ([fx[@"k"] isEqual:@"GRAD"] && ctx) {
      // Android's Gradient span: a shader from the layout's left edge, mirrored past the text's width
      NSArray *colors = fx[@"colors"];
      CGFloat w = [fx[@"w"] doubleValue];
      [self enumerateLineFragmentsForGlyphRange:sub usingBlock:^(CGRect rect, CGRect used, NSTextContainer *tc, NSRange lg, BOOL *stop) {
        NSRange part = NSIntersectionRange(lg, sub);
        if (!part.length) return;
        CGFloat left = origin.x + rect.origin.x + tc.lineFragmentPadding;
        CGContextSaveGState(ctx);
        CGContextBeginTransparencyLayer(ctx, NULL);
        [super drawGlyphsForGlyphRange:part atPoint:origin];
        CGContextSetBlendMode(ctx, kCGBlendModeSourceIn);
        CGRect band = CGRectMake(origin.x + rect.origin.x, origin.y + rect.origin.y - rect.size.height, rect.size.width, rect.size.height * 3);
        NSMutableArray *cg = [NSMutableArray array];
        for (UIColor *c in colors) [cg addObject:(__bridge id)c.CGColor];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef grad = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, NULL);
        CGFloat span = MAX(w, 1);
        NSInteger last = (NSInteger)ceil((CGRectGetMaxX(band) - left) / span);
        for (NSInteger i = 0; i <= last; i++) {
          CGFloat a = left + i * span, b = a + span;
          CGContextSaveGState(ctx);
          CGContextClipToRect(ctx, CGRectMake(i == 0 ? CGRectGetMinX(band) : a, band.origin.y, (i == 0 ? b - CGRectGetMinX(band) : span), band.size.height));
          BOOL flip = i % 2 == 1;
          CGContextDrawLinearGradient(ctx, grad, CGPointMake(flip ? b : a, 0), CGPointMake(flip ? a : b, 0),
                                      i == 0 ? kCGGradientDrawsBeforeStartLocation : 0);
          CGContextRestoreGState(ctx);
        }
        CGGradientRelease(grad);
        CGColorSpaceRelease(space);
        CGContextEndTransparencyLayer(ctx);
        CGContextRestoreGState(ctx);
      }];
    } else if (ctx && [attrs[AATapAttributeName] isKindOfClass:NSDictionary.class] &&
               [attrs[AATapAttributeName][@"k"] isEqual:@"SPOILER"] && ![attrs[AATapAttributeName][@"shown"] boolValue]) {
      // a hidden spoiler is a solid bar in the text color with nothing drawn on it, whatever the app
      // did to the run's background or text color
      UIColor *c = attrs[AATapAttributeName][@"color"];
      c = [([c isKindOfClass:UIColor.class] ? c : UIColor.grayColor) colorWithAlphaComponent:1];
      NSTextContainer *tc = [self textContainerForGlyphAtIndex:sub.location effectiveRange:NULL];
      if (tc) {
        UIFont *font = attrs[NSFontAttributeName];
        CGFloat rad = (font ? font.pointSize : 15) * 0.2;
        [c setFill];
        [self enumerateEnclosingRectsForGlyphRange:sub withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:tc
                                       usingBlock:^(CGRect rect, BOOL *stop) {
          [[UIBezierPath bezierPathWithRoundedRect:CGRectOffset(rect, origin.x, origin.y) cornerRadius:rad] fill];
        }];
      }
    } else {
      [super drawGlyphsForGlyphRange:sub atPoint:origin];
    }
    g = NSMaxRange(sub);
  }
}

// Android draws BLUR/SECRET as a full-strength shadow under almost transparent text. A CoreGraphics
// shadow fades with the text, so the shadow comes from an opaque copy drawn off to the side.
- (void)showCGGlyphs:(const CGGlyph *)glyphs positions:(const CGPoint *)positions count:(NSInteger)count font:(UIFont *)font
          textMatrix:(CGAffineTransform)textMatrix attributes:(NSDictionary<NSAttributedStringKey, id> *)attributes inContext:(CGContextRef)ctx {
  NSDictionary *fx = attributes[AAFxAttributeName];
  if ([fx[@"k"] isEqual:@"BLUR"] && ctx) {
    UIColor *c = fx[@"color"];
    CGFloat big = 4000;
    CGAffineTransform ctm = CGContextGetCTM(ctx);
    CGSize off = CGSizeApplyAffineTransform(CGSizeMake(big, 0), ctm);
    CGFloat scale = sqrt(fabs(ctm.a * ctm.d - ctm.b * ctm.c));
    NSMutableDictionary *opaque = [attributes mutableCopy];
    opaque[NSForegroundColorAttributeName] = c;
    opaque[(NSString *)kCTForegroundColorAttributeName] = (__bridge id)c.CGColor;
    [opaque removeObjectForKey:NSShadowAttributeName];
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, off, [fx[@"blur"] doubleValue] * scale, c.CGColor);
    CGContextTranslateCTM(ctx, -big, 0);
    CGContextSetFillColorWithColor(ctx, c.CGColor);
    [super showCGGlyphs:glyphs positions:positions count:count font:font textMatrix:textMatrix attributes:opaque inContext:ctx];
    CGContextRestoreGState(ctx);
    NSMutableDictionary *plain = [attributes mutableCopy];
    [plain removeObjectForKey:NSShadowAttributeName];
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
    [super showCGGlyphs:glyphs positions:positions count:count font:font textMatrix:textMatrix attributes:plain inContext:ctx];
    CGContextRestoreGState(ctx);
    return;
  }
  [super showCGGlyphs:glyphs positions:positions count:count font:font textMatrix:textMatrix attributes:attributes inContext:ctx];
}

@end

#pragma mark - taps

void AAToast(UIView *from, NSString *text) {
  UIWindow *window = from.window;
  if (!window || !text.length) return;
  UILabel *label = [UILabel new];
  label.text = text;
  label.numberOfLines = 4;
  label.textAlignment = NSTextAlignmentCenter;
  label.textColor = UIColor.whiteColor;
  label.font = [UIFont systemFontOfSize:14];
  label.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.92];
  label.layer.cornerRadius = 12;
  label.clipsToBounds = YES;
  CGFloat maxW = MIN(320, window.bounds.size.width - 48);
  CGSize size = [label sizeThatFits:CGSizeMake(maxW - 24, 200)];
  label.frame = CGRectMake((window.bounds.size.width - size.width - 24) / 2, window.bounds.size.height - window.safeAreaInsets.bottom - size.height - 90,
                           size.width + 24, size.height + 16);
  label.alpha = 0;
  [window addSubview:label];
  [UIView animateWithDuration:0.2 animations:^{ label.alpha = 1; } completion:^(BOOL done) {
    [UIView animateWithDuration:0.3 delay:2.2 options:0 animations:^{ label.alpha = 0; } completion:^(BOOL d) { [label removeFromSuperview]; }];
  }];
}

@interface AAFxTapper : NSObject <UIGestureRecognizerDelegate>
@end

@implementation AAFxTapper

+ (instancetype)shared {
  static AAFxTapper *t;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ t = [AAFxTapper new]; });
  return t;
}

static NSUInteger AACharAt(UITextView *tv, CGPoint p) {
  NSLayoutManager *lm = tv.layoutManager;
  NSTextContainer *tc = tv.textContainer;
  p.x -= tv.textContainerInset.left;
  p.y -= tv.textContainerInset.top;
  CGFloat frac = 0;
  NSUInteger g = [lm glyphIndexForPoint:p inTextContainer:tc fractionOfDistanceThroughGlyph:&frac];
  if (g >= lm.numberOfGlyphs) return NSNotFound;
  CGRect r = [lm boundingRectForGlyphRange:NSMakeRange(g, 1) inTextContainer:tc];
  if (!CGRectContainsPoint(CGRectInset(r, -4, -4), p)) return NSNotFound;
  return [lm characterIndexForGlyphAtIndex:g];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
  UITextView *tv = (UITextView *)gr.view;
  if (![tv isKindOfClass:UITextView.class]) return NO;
  NSUInteger i = AACharAt(tv, [gr locationInView:tv]);
  return i != NSNotFound && i < tv.textStorage.length && [tv.textStorage attribute:AATapAttributeName atIndex:i effectiveRange:NULL];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b {
  return NO;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b {
  // our taps win over the text view's own link and selection taps
  return YES;
}

- (void)tapped:(UITapGestureRecognizer *)gr {
  UITextView *tv = (UITextView *)gr.view;
  NSTextStorage *ts = tv.textStorage;
  NSUInteger i = AACharAt(tv, [gr locationInView:tv]);
  if (i == NSNotFound || i >= ts.length) return;
  NSRange r;
  NSDictionary *tap = [ts attribute:AATapAttributeName atIndex:i effectiveRange:&r];
  NSString *k = tap[@"k"];
  if ([k isEqual:@"NOTE"]) AAToast(tv, tap[@"text"]);
  else if ([k isEqual:@"COPY"]) {
    UIPasteboard.generalPasteboard.string = tap[@"text"] ?: [ts.string substringWithRange:r];
    AAToast(tv, @"\U0001F4CB ✓");
  } else if ([k isEqual:@"SPOILER"] || [k isEqual:@"SECRET"]) {
    BOOL shown = [tap[@"shown"] boolValue];
    if ([k isEqual:@"SPOILER"] && shown) return;
    UIColor *color = tap[@"color"];
    NSMutableDictionary *next = [tap mutableCopy];
    next[@"shown"] = @(!shown);
    [ts beginEditing];
    if (!shown) {
      [ts removeAttribute:NSShadowAttributeName range:r];
      [ts removeAttribute:AAFxAttributeName range:r];
      [ts removeAttribute:NSBackgroundColorAttributeName range:r];
      if ([k isEqual:@"SPOILER"]) [ts addAttribute:NSBackgroundColorAttributeName value:AAHex(0x22888888) range:r];
      if (color) {
        [ts addAttribute:NSForegroundColorAttributeName value:color range:r];
        [ts addAttribute:(NSString *)kCTForegroundColorAttributeName value:(__bridge id)color.CGColor range:r];
      }
    } else {
      UIColor *c = color ?: UIColor.grayColor;
      CGFloat size = [[ts attribute:NSFontAttributeName atIndex:r.location effectiveRange:NULL] pointSize] ?: 15;
      NSShadow *sh = [NSShadow new];
      sh.shadowColor = [c colorWithAlphaComponent:1];
      sh.shadowBlurRadius = MAX(AAPx(6), size * 0.45);
      [ts addAttribute:NSShadowAttributeName value:sh range:r];
      [ts addAttribute:AAFxAttributeName value:@{@"k": @"BLUR", @"color": sh.shadowColor, @"blur": @(sh.shadowBlurRadius)} range:r];
      UIColor *faint = [c colorWithAlphaComponent:0x08 / 255.0];
      [ts addAttribute:NSForegroundColorAttributeName value:faint range:r];
      [ts addAttribute:(NSString *)kCTForegroundColorAttributeName value:(__bridge id)faint.CGColor range:r];
    }
    [ts addAttribute:AATapAttributeName value:next range:r];
    [ts endEditing];
  }
}

@end

static const void *AATapKey = &AATapKey;

void AAFxInstall(UITextView *tv) {
  if (!tv) return;
  NSLayoutManager *lm = tv.layoutManager;
  if (lm && object_getClass(lm) == NSLayoutManager.class) object_setClass(lm, AAFxLayoutManager.class);
  if (![lm isKindOfClass:AAFxLayoutManager.class]) return;
  // line backgrounds are drawn whole now; drop the plain glyph backgrounds that stood in for them
  NSTextStorage *ts = tv.textStorage;
  NSMutableArray *cut = [NSMutableArray array];
  [ts enumerateAttribute:AAFxAttributeName inRange:NSMakeRange(0, ts.length) options:0 usingBlock:^(NSDictionary *fx, NSRange r, BOOL *stop) {
    if ([fx[@"k"] isEqual:@"CARD"] || [fx[@"k"] isEqual:@"BOX"]) [cut addObject:[NSValue valueWithRange:r]];
  }];
  if (cut.count) {
    [ts beginEditing];
    for (NSValue *v in cut) [ts removeAttribute:NSBackgroundColorAttributeName range:v.rangeValue];
    [ts endEditing];
  }
  if (!objc_getAssociatedObject(tv, AATapKey)) {
    UITapGestureRecognizer *gr = [[UITapGestureRecognizer alloc] initWithTarget:AAFxTapper.shared action:@selector(tapped:)];
    gr.delegate = AAFxTapper.shared;
    [tv addGestureRecognizer:gr];
    objc_setAssociatedObject(tv, AATapKey, gr, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  [lm invalidateDisplayForCharacterRange:NSMakeRange(0, tv.textStorage.length)];
}

BOOL AAFxTapAt(UITextView *tv, CGPoint p) {
  if (!objc_getAssociatedObject(tv, AATapKey)) return NO;
  NSUInteger i = AACharAt(tv, p);
  return i != NSNotFound && i < tv.textStorage.length && [tv.textStorage attribute:AATapAttributeName atIndex:i effectiveRange:NULL] != nil;
}
