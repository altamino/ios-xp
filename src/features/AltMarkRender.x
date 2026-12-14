#import "AltMark.h"
#import "AltMarkDraw.h"
#import "AltBlocksHost.h"
#import <CoreText/CoreText.h>
#import <objc/runtime.h>

// Draws AltMark: the app renders the text with the AltMark tags taken out
// (its own [BCIUS] markers still in), then the AltMark styles go on top.

#pragma mark - matching parsed text to the app's rendering

static BOOL AASameChar(unichar a, unichar b) {
  if (a == b) return YES;
  BOOL spaceA = a == ' ' || a == 0x00A0, spaceB = b == ' ' || b == 0x00A0;
  BOOL lineA = a == '\n' || a == 0x2028 || a == 0x2029, lineB = b == '\n' || b == 0x2028 || b == 0x2029;
  return (spaceA && spaceB) || (lineA && lineB);
}

// For each character of the parsed text, its index in the rendering, or -1 if the app dropped it.
static NSInteger *AAMatch(NSString *parsed, NSString *rendered) {
  NSInteger n = parsed.length, m = rendered.length;
  NSInteger *pos = malloc(sizeof(NSInteger) * MAX(n, 1));
  for (NSInteger i = 0; i < n; i++) pos[i] = -1;
  // the app drops its own legacy markers at line starts; skip them up front
  BOOL *dropped = calloc(MAX(n, 1), sizeof(BOOL));
  static NSRegularExpression *legacy;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    legacy = [NSRegularExpression regularExpressionWithPattern:@"^\\[[BCIUS]+\\]" options:NSRegularExpressionCaseInsensitive | NSRegularExpressionAnchorsMatchLines error:nil];
  });
  for (NSTextCheckingResult *r in [legacy matchesInString:parsed options:0 range:NSMakeRange(0, n)])
    for (NSUInteger k = r.range.location; k < NSMaxRange(r.range); k++) dropped[k] = YES;
  unichar *a = malloc(sizeof(unichar) * MAX(n, 1)), *b = malloc(sizeof(unichar) * MAX(m, 1));
  [parsed getCharacters:a range:NSMakeRange(0, n)];
  [rendered getCharacters:b range:NSMakeRange(0, m)];
  NSInteger i = 0, j = 0;
  while (i < n && j < m) {
    if (dropped[i] && !AASameChar(a[i], b[j])) { i++; continue; }
    if (AASameChar(a[i], b[j])) { pos[i++] = j++; continue; }
    // nearest later match in the parsed text: the app removed the characters in between
    NSInteger k = i + 1, limit = MIN(n, i + 600);
    while (k < limit && !AASameChar(a[k], b[j])) k++;
    if (k < limit) i = k;
    else j++; // a character the app added
  }
  free(a); free(b); free(dropped);
  return pos;
}

static NSRange AAMapped(NSInteger *pos, NSInteger n, NSInteger start, NSInteger end) {
  NSInteger first = -1, last = -1;
  for (NSInteger i = MAX(0, start); i < MIN(n, end); i++)
    if (pos[i] >= 0) { if (first < 0) first = pos[i]; last = pos[i]; }
  return first < 0 ? NSMakeRange(NSNotFound, 0) : NSMakeRange(first, last - first + 1);
}

#pragma mark - attributes

// the font with a transform (slant, width) baked in; CTFont and UIFont are the same object
static UIFont *AAFontWithMatrix(UIFont *font, CGAffineTransform m) {
  CTFontRef copy = CTFontCreateCopyWithAttributes((__bridge CTFontRef)font, font.pointSize, &m, NULL);
  return copy ? (__bridge_transfer UIFont *)copy : font;
}
static void AAEachFont(NSMutableAttributedString *s, NSRange r, UIFont *(^change)(UIFont *font)) {
  [s enumerateAttribute:NSFontAttributeName inRange:r options:0 usingBlock:^(UIFont *font, NSRange sub, BOOL *stop) {
    UIFont *next = change(font ?: [UIFont systemFontOfSize:15]);
    // keep a slant/width matrix through trait and family changes
    CGAffineTransform matrix = font ? CTFontGetMatrix((__bridge CTFontRef)font) : CGAffineTransformIdentity;
    if (next && !CGAffineTransformIsIdentity(matrix) && CGAffineTransformIsIdentity(CTFontGetMatrix((__bridge CTFontRef)next)))
      next = AAFontWithMatrix(next, matrix);
    if (next) [s addAttribute:NSFontAttributeName value:next range:sub];
  }];
}
static UIFont *AAWithTraits(UIFont *font, UIFontDescriptorSymbolicTraits traits) {
  UIFontDescriptor *d = [font.fontDescriptor fontDescriptorWithSymbolicTraits:font.fontDescriptor.symbolicTraits | traits];
  if (d) return [UIFont fontWithDescriptor:d size:font.pointSize];
  if (traits & UIFontDescriptorTraitBold) return [UIFont boldSystemFontOfSize:font.pointSize];
  return [UIFont italicSystemFontOfSize:font.pointSize];
}
static UIFont *AAFamily(UIFont *font, NSString *family) {
  CGFloat size = font.pointSize;
  UIFontDescriptorSymbolicTraits traits = font.fontDescriptor.symbolicTraits & (UIFontDescriptorTraitBold | UIFontDescriptorTraitItalic);
  UIFont *base = nil;
  if ([family isEqual:@"serif"] || [family isEqual:@"mono"] || [family isEqual:@"sans"]) {
    UIFontDescriptor *d = [UIFont systemFontOfSize:size].fontDescriptor;
    if (@available(iOS 13.0, *)) {
      UIFontDescriptorSystemDesign design = [family isEqual:@"serif"] ? UIFontDescriptorSystemDesignSerif :
          [family isEqual:@"mono"] ? UIFontDescriptorSystemDesignMonospaced : UIFontDescriptorSystemDesignDefault;
      d = [d fontDescriptorWithDesign:design] ?: d;
    }
    base = [UIFont fontWithDescriptor:d size:size];
  } else if ([family isEqual:@"light"] || [family isEqual:@"thin"] || [family isEqual:@"medium"] || [family isEqual:@"black"]) {
    UIFontWeight w = [family isEqual:@"light"] ? UIFontWeightLight : [family isEqual:@"thin"] ? UIFontWeightThin :
        [family isEqual:@"medium"] ? UIFontWeightMedium : UIFontWeightBlack;
    return [UIFont systemFontOfSize:size weight:w];
  } else if ([family isEqual:@"condensed"]) base = [UIFont fontWithName:@"AvenirNextCondensed-Medium" size:size];
  else if ([family isEqual:@"cursive"]) base = [UIFont fontWithName:@"SnellRoundhand" size:size * 1.15];
  else if ([family isEqual:@"casual"]) base = [UIFont fontWithName:@"ChalkboardSE-Regular" size:size];
  else if ([family isEqual:@"smallcaps"]) {
    UIFontDescriptor *d = [font.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorFeatureSettingsAttribute: @[
        @{UIFontFeatureTypeIdentifierKey: @(kLowerCaseType), UIFontFeatureSelectorIdentifierKey: @(kLowerCaseSmallCapsSelector)}]}];
    return [UIFont fontWithDescriptor:d size:size];
  }
  if (!base) return font;
  return traits ? AAWithTraits(base, traits) : base;
}

static UIColor *AABlend(UIColor *a, UIColor *b, CGFloat t) {
  CGFloat r1, g1, b1, a1, r2, g2, b2, a2;
  if (![a getRed:&r1 green:&g1 blue:&b1 alpha:&a1] || ![b getRed:&r2 green:&g2 blue:&b2 alpha:&a2]) return a;
  return [UIColor colorWithRed:r1 + (r2 - r1) * t green:g1 + (g2 - g1) * t blue:b1 + (b2 - b1) * t alpha:a1 + (a2 - a1) * t];
}
static UIColor *AAAlong(NSArray<UIColor *> *colors, CGFloat t) {
  if (colors.count == 1) return colors.firstObject;
  t = MAX(0, MIN(1, t)) * (colors.count - 1);
  NSUInteger i = MIN((NSUInteger)floor(t), colors.count - 2);
  return AABlend(colors[i], colors[i + 1], t - i);
}

// The app's text views draw with CoreText, which takes its own color key over UIKit's.
static void AASetColor(NSMutableAttributedString *s, UIColor *color, NSRange r) {
  [s addAttribute:NSForegroundColorAttributeName value:color range:r];
  [s addAttribute:(NSString *)kCTForegroundColorAttributeName value:(__bridge id)color.CGColor range:r];
  [s removeAttribute:(NSString *)kCTForegroundColorFromContextAttributeName range:r];
}

// Gradient by character: each one takes the color at its place along the run.
// Long runs repeat the gradient every line's worth of text, mirrored, like Android.
static void AAGradient(NSMutableAttributedString *s, NSRange r, NSArray<UIColor *> *colors) {
  NSString *text = [s.string substringWithRange:r];
  NSMutableArray<NSValue *> *glyphs = [NSMutableArray array];
  [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                        usingBlock:^(NSString *sub, NSRange sr, NSRange er, BOOL *stop) { [glyphs addObject:[NSValue valueWithRange:sr]]; }];
  NSUInteger total = glyphs.count, span = MAX((NSUInteger)2, MIN(total, (NSUInteger)36));
  for (NSUInteger i = 0; i < total; i++) {
    NSRange g = glyphs[i].rangeValue;
    CGFloat t = span > 1 ? (CGFloat)(i % (2 * (span - 1))) / (span - 1) : 0;
    if (t > 1) t = 2 - t;
    AASetColor(s, AAAlong(colors, t), NSMakeRange(r.location + g.location, g.length));
  }
}
static void AACycle(NSMutableAttributedString *s, NSRange r, NSArray<UIColor *> *colors) {
  NSString *text = [s.string substringWithRange:r];
  __block NSUInteger n = 0;
  [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
                        usingBlock:^(NSString *sub, NSRange sr, NSRange er, BOOL *stop) {
    if ([sub stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length == 0) return;
    AASetColor(s, colors[n++ % colors.count], NSMakeRange(r.location + sr.location, sr.length));
  }];
}

static CGFloat AASizeAt(NSMutableAttributedString *s, NSRange r) {
  UIFont *font = r.location < s.length ? [s attribute:NSFontAttributeName atIndex:r.location effectiveRange:NULL] : nil;
  return font ? font.pointSize : 15;
}
static UIColor *AATextColor(NSMutableAttributedString *s, NSRange r, UIColor *base) {
  UIColor *c = r.location < s.length ? [s attribute:NSForegroundColorAttributeName atIndex:r.location effectiveRange:NULL] : nil;
  return c ?: base ?: UIColor.labelColor;
}
static NSShadow *AAShadowMake(UIColor *color, CGFloat blur, CGSize offset) {
  NSShadow *shadow = [NSShadow new];
  shadow.shadowColor = color;
  shadow.shadowBlurRadius = blur;
  shadow.shadowOffset = offset;
  return shadow;
}

static void AAParagraph(NSMutableAttributedString *s, NSRange r, void (^change)(NSMutableParagraphStyle *p)) {
  NSRange whole = [s.string paragraphRangeForRange:r];
  [s enumerateAttribute:NSParagraphStyleAttributeName inRange:whole options:0 usingBlock:^(NSParagraphStyle *p, NSRange sub, BOOL *stop) {
    NSMutableParagraphStyle *m = p ? [p mutableCopy] : [NSMutableParagraphStyle new];
    change(m);
    [s addAttribute:NSParagraphStyleAttributeName value:m range:sub];
  }];
}

static void AAApplySpan(NSMutableAttributedString *s, NSRange r, AAMarkSpan *span, UIColor *base) {
  NSString *k = span.kind;
  id v = span.value;
  CGFloat size = AASizeAt(s, r);
  if ([k isEqual:@"B"]) AAEachFont(s, r, ^UIFont *(UIFont *f) { return AAWithTraits(f, UIFontDescriptorTraitBold); });
  else if ([k isEqual:@"I"]) AAEachFont(s, r, ^UIFont *(UIFont *f) { return AAWithTraits(f, UIFontDescriptorTraitItalic); });
  else if ([k isEqual:@"U"]) [s addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:r];
  else if ([k isEqual:@"S"]) [s addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:r];
  else if ([k isEqual:@"COLOR"]) AASetColor(s, v, r);
  else if ([k isEqual:@"BG"]) [s addAttribute:NSBackgroundColorAttributeName value:v range:r];
  else if ([k isEqual:@"CARD"] || [k isEqual:@"BOX"]) {
    // whole-line backgrounds drawn by the text view; plain background where it can't
    [s addAttribute:NSBackgroundColorAttributeName value:[k isEqual:@"BOX"] ? [(UIColor *)v colorWithAlphaComponent:0.18] : v range:r];
    [s addAttribute:AAFxAttributeName value:@{@"k": k, @"color": v} range:r];
  }
  else if ([k isEqual:@"GLOW"]) [s addAttribute:NSShadowAttributeName value:AAShadowMake(v, MAX(6, size * 0.5), CGSizeZero) range:r];
  else if ([k isEqual:@"NEON"]) {
    AASetColor(s, AABlend(v, UIColor.whiteColor, 0.5), r);
    [s addAttribute:NSShadowAttributeName value:AAShadowMake(v, MAX(8, size * 0.6), CGSizeZero) range:r];
  } else if ([k isEqual:@"SHADOW"]) [s addAttribute:NSShadowAttributeName value:AAShadowMake(v, MAX(2, size * 0.12), CGSizeMake(size * 0.08, size * 0.08)) range:r];
  else if ([k isEqual:@"LONG"]) [s addAttribute:NSShadowAttributeName value:AAShadowMake(v, 0, CGSizeMake(size * 0.15, size * 0.15)) range:r];
  else if ([k isEqual:@"EMBOSS"]) [s addAttribute:NSShadowAttributeName value:AAShadowMake(v, 0, CGSizeMake(1, 1.5)) range:r];
  else if ([k isEqual:@"GLITCH"]) [s addAttribute:NSShadowAttributeName value:AAShadowMake([UIColor colorWithRed:1 green:0 blue:0.4 alpha:0.85], 0, CGSizeMake(-1.5, 0)) range:r];
  else if ([k isEqual:@"BLUR"] || [k isEqual:@"SECRET"]) {
    // Android: a shadow in the text color, the text itself nearly transparent
    BOOL secret = [k isEqual:@"SECRET"];
    UIColor *c = AATextColor(s, r, base);
    CGFloat blur = secret ? MAX(2, size * 0.45) : MAX(1.3, size * 0.3);
    [s addAttribute:NSShadowAttributeName value:AAShadowMake([c colorWithAlphaComponent:1], blur, CGSizeZero) range:r];
    [s addAttribute:AAFxAttributeName value:@{@"k": @"BLUR", @"color": [c colorWithAlphaComponent:1], @"blur": @(blur)} range:r];
    AASetColor(s, [c colorWithAlphaComponent:(secret ? 0x08 : 0x10) / 255.0], r);
    if (secret) [s addAttribute:AATapAttributeName value:@{@"k": @"SECRET", @"color": c} range:r];
  } else if ([k isEqual:@"SPOILER"]) {
    UIColor *orig = AATextColor(s, r, base);
    UIColor *c = [orig colorWithAlphaComponent:1];
    AASetColor(s, c, r);
    [s addAttribute:NSBackgroundColorAttributeName value:c range:r];
    [s removeAttribute:NSShadowAttributeName range:r];
    [s addAttribute:AATapAttributeName value:@{@"k": @"SPOILER", @"color": orig} range:r];
  } else if ([k isEqual:@"NOTE"]) {
    [s addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:r];
    [s addAttribute:AATapAttributeName value:@{@"k": @"NOTE", @"text": v ?: @""} range:r];
  } else if ([k isEqual:@"COPY"]) {
    [s addAttribute:NSBackgroundColorAttributeName value:[UIColor colorWithRed:0x8B / 255.0 green:0x5C / 255.0 blue:0xF6 / 255.0 alpha:0x22 / 255.0] range:r];
    [s addAttribute:AATapAttributeName value:@{@"k": @"COPY", @"text": v ?: @""} range:r];
  } else if ([k isEqual:@"OUTLINE"] || [k isEqual:@"HOLLOW"]) {
    // Android: stroke only, max(2px, 7% of the size) wide; NSStrokeWidth is a percentage of the size
    UIColor *c = [v isKindOfClass:UIColor.class] ? v : AATextColor(s, r, base);
    [s addAttribute:NSStrokeWidthAttributeName value:@(MAX(0.67, size * 0.07) / MAX(size, 1) * 100) range:r];
    [s addAttribute:NSStrokeColorAttributeName value:c range:r];
    AASetColor(s, c, r);
  } else if ([k isEqual:@"OPACITY"]) {
    CGFloat a = [v doubleValue];
    [s enumerateAttribute:NSForegroundColorAttributeName inRange:r options:0 usingBlock:^(UIColor *c, NSRange sub, BOOL *stop) {
      UIColor *color = c ?: base ?: UIColor.labelColor;
      CGFloat alpha = 1;
      [color getWhite:NULL alpha:&alpha];
      AASetColor(s, [color colorWithAlphaComponent:alpha * a], sub);
    }];
  } else if ([k isEqual:@"SIZE"]) AAEachFont(s, r, ^UIFont *(UIFont *f) { return [f fontWithSize:[v doubleValue]]; });
  else if ([k isEqual:@"RSIZE"]) AAEachFont(s, r, ^UIFont *(UIFont *f) { return [f fontWithSize:f.pointSize * [v doubleValue]]; });
  else if ([k isEqual:@"FONT"]) AAEachFont(s, r, ^UIFont *(UIFont *f) { return AAFamily(f, v); });
  else if ([k isEqual:@"CAPS"]) AAEachFont(s, r, ^UIFont *(UIFont *f) { return AAFamily(f, @"smallcaps"); });
  else if ([k isEqual:@"KERN"]) [s addAttribute:NSKernAttributeName value:@(size * [v doubleValue]) range:r];
  else if ([k isEqual:@"SUP"] || [k isEqual:@"SUB"]) {
    AAEachFont(s, r, ^UIFont *(UIFont *f) { return [f fontWithSize:f.pointSize * 0.7]; });
    [s addAttribute:NSBaselineOffsetAttributeName value:@([k isEqual:@"SUP"] ? size * 0.35 : -size * 0.15) range:r];
  } else if ([k isEqual:@"GRAD"]) {
    // Android's Gradient span: a shader as wide as the text, mirrored; per-character colors where it can't be drawn
    AAGradient(s, r, v);
    CGFloat w = MAX([s attributedSubstringFromRange:r].size.width, size);
    [s addAttribute:AAFxAttributeName value:@{@"k": @"GRAD", @"colors": v, @"w": @(w)} range:r];
  }
  else if ([k isEqual:@"ALT"] || [k isEqual:@"STRIPES"]) AACycle(s, r, v);
  else if ([k isEqual:@"ALIGN"]) AAParagraph(s, r, ^(NSMutableParagraphStyle *p) { p.alignment = [v integerValue]; });
  else if ([k isEqual:@"INDENT"]) AAParagraph(s, r, ^(NSMutableParagraphStyle *p) {
    p.firstLineHeadIndent += [v doubleValue];
    p.headIndent += [v doubleValue];
  });
  else if ([k isEqual:@"QUOTE"]) {
    // Android's QuoteSpan: a 2px stripe and a 2px gap before the text; the stripe is drawn by the text view
    AAParagraph(s, r, ^(NSMutableParagraphStyle *p) { p.firstLineHeadIndent += 4.0 / 3; p.headIndent += 4.0 / 3; });
    [s addAttribute:AAFxAttributeName value:@{@"k": @"QUOTE", @"color": v} range:[s.string paragraphRangeForRange:r]];
  }
  else if ([k isEqual:@"OBLIQUE"] || [k isEqual:@"EXPAND"]) {
    // Android's textSkewX / textScaleX, as the font's own matrix (text views ignore obliqueness and expansion)
    CGAffineTransform m = [k isEqual:@"OBLIQUE"] ? CGAffineTransformMake(1, 0, [v doubleValue], 1, 0, 0)
                                                 : CGAffineTransformMakeScale(exp([v doubleValue]), 1);
    AAEachFont(s, r, ^UIFont *(UIFont *f) {
      return AAFontWithMatrix(f, CGAffineTransformConcat(m, CTFontGetMatrix((__bridge CTFontRef)f)));
    });
  }
  else if ([k isEqual:@"ULINE"]) {
    NSArray *u = v;
    [s addAttribute:NSUnderlineStyleAttributeName value:u[0] range:r];
    if (u[1] != NSNull.null) [s addAttribute:NSUnderlineColorAttributeName value:u[1] range:r];
  }
}

void AAMarkApply(NSMutableAttributedString *rendered, AAMarked *marked, UIColor *base) {
  if (!marked.spans.count || !rendered.length) return;
  NSInteger n = marked.text.length;
  NSInteger *pos = AAMatch(marked.text, rendered.string);
  NSMutableArray *runs = [NSMutableArray array];
  for (AAMarkSpan *span in marked.spans) {
    NSRange r = AAMapped(pos, n, span.start, span.end);
    if (r.location == NSNotFound || NSMaxRange(r) > rendered.length) continue;
    if ([span.kind isEqual:@"RUN"]) { [runs addObject:@[[NSValue valueWithRange:r], span.value]]; continue; }
    AAApplySpan(rendered, r, span, base);
  }
  free(pos);
  // short runs drawn by themselves, after every other style is on them; later ones first so ranges stay valid
  [runs sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
    NSUInteger x = [a[0] rangeValue].location, y = [b[0] rangeValue].location;
    return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : NSOrderedSame;
  }];
  NSUInteger floor = NSNotFound;
  for (NSArray *run in runs) {
    NSRange r = [run[0] rangeValue];
    // an outer run already took these characters
    if (floor != NSNotFound && NSMaxRange(r) > floor) continue;
    NSAttributedString *made = AARunAttachment([rendered attributedSubstringFromRange:r], run[1]);
    if (!made.length) continue;
    [rendered replaceCharactersInRange:r withAttributedString:made];
    floor = r.location;
  }
}

#pragma mark - hooks


@interface NSString (AAMarkNDC)
- (NSString *)ndc_plainTextWithInternalMarkupRemoved;
- (NSUInteger)ndc_paragrpahStyleAtIndex:(NSInteger)index markupRange:(NSRange *)range;
- (id)ndc_attributedStringWithStyle:(NSUInteger)style fontForStyle:(id)fonts color:(UIColor *)color linkFont:(UIFont *)linkFont
                      lineBreakMode:(NSInteger)mode allowsAutoDetectLinks:(BOOL)links allowsTitledLinks:(BOOL)titled allowsStyle:(BOOL)allowsStyle;
@end

// per thread: the app also renders text off the main thread
static __thread BOOL AAInside;

static AAMarked *AACachedParse(NSString *text) {
  static NSCache<NSString *, AAMarked *> *cache;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 200; });
  AAMarked *marked = [cache objectForKey:text];
  if (!marked) {
    marked = AAMarkParse(text);
    [cache setObject:marked forKey:text];
  }
  return marked;
}

%group AltMark
%hook NSString
// Every ndc_attributedString... variant ends up here.
- (id)ndc_attributedStringWithStyle:(NSUInteger)style fontForStyle:(id)fonts color:(UIColor *)color linkFont:(UIFont *)linkFont
                      lineBreakMode:(NSInteger)mode allowsAutoDetectLinks:(BOOL)links allowsTitledLinks:(BOOL)titled allowsStyle:(BOOL)allowsStyle {
  BOOL blocks = !AAInside && AABlocksHasToken(self);
  if (AAInside || ([self rangeOfString:@"["].location == NSNotFound && !blocks))
    return blocks ? AABlocksWithAttachments(%orig, color) : %orig;
  // allowsStyle is about the app's own markers: the post and bio pages split
  // paragraphs themselves and render each with it off, so AltMark still applies.
  AAMarked *marked = AACachedParse([self copy]);
  NSString *text = marked.text;
  if ([text isEqualToString:self] && !marked.spans.count) return blocks ? AABlocksWithAttachments(%orig, color) : %orig;
  AAInside = YES;
  id result = [text ndc_attributedStringWithStyle:style fontForStyle:fonts color:color linkFont:linkFont lineBreakMode:mode
                            allowsAutoDetectLinks:links allowsTitledLinks:titled allowsStyle:allowsStyle];
  AAInside = NO;
  if (![result isKindOfClass:NSAttributedString.class] || !marked.spans.count) return blocks ? AABlocksWithAttachments(result, color) : result;
  NSMutableAttributedString *styled = [result mutableCopy];
  @try {
    AAMarkApply(styled, marked, color);
  } @catch (NSException *e) {
    return blocks ? AABlocksWithAttachments(result, color) : result;
  }
  return blocks ? AABlocksWithAttachments(styled, color) : styled;
}

// The app reads every [word] at a paragraph start as its own style marker and
// drops the ones it doesn't know, so [C][H1] lost the [H1]. Keep its markup
// range to the leading [BCIUS] markers and leave the rest for AltMark.
- (NSUInteger)ndc_paragrpahStyleAtIndex:(NSInteger)index markupRange:(NSRange *)out {
  // ndc_paragrpahStyleAtIndex: asks with no range; the style still has to skip AltMark tags
  NSRange local = NSMakeRange(NSNotFound, 0);
  NSRange *range = out ?: &local;
  NSUInteger style = %orig(index, range);
  if (range->length == 0 || range->location == NSNotFound || NSMaxRange(*range) > self.length) return style;
  static NSRegularExpression *marker;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ marker = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\w+)\\]" options:0 error:nil]; });
  NSCharacterSet *legacy = [NSCharacterSet characterSetWithCharactersInString:@"BCIUSbcius"];
  NSUInteger at = range->location, end = NSMaxRange(*range);
  BOOL foreign = NO;
  while (at < end) {
    NSTextCheckingResult *m = [marker firstMatchInString:self options:NSMatchingAnchored range:NSMakeRange(at, end - at)];
    if (!m) break;
    NSString *word = [self substringWithRange:[m rangeAtIndex:1]];
    if ([word stringByTrimmingCharactersInSet:legacy].length) { foreign = YES; break; }
    // [B]bold[/B] at a line start is AltMark inline styling, not the app's whole-line bold
    if (word.length == 1 && ![word.uppercaseString isEqualToString:@"C"]) {
      NSUInteger lineEnd = NSMaxRange([self lineRangeForRange:NSMakeRange(at, 0)]);
      NSRange rest = NSMakeRange(NSMaxRange(m.range), lineEnd - NSMaxRange(m.range));
      NSString *close = [NSString stringWithFormat:@"[/%@]", word];
      if ([self rangeOfString:close options:NSCaseInsensitiveSearch range:rest].location != NSNotFound) { foreign = YES; break; }
    }
    at = NSMaxRange(m.range);
  }
  if (!foreign) return style;
  range->length = at - range->location;
  // the style must come only from the markers the app keeps
  NSString *kept = [[self substringWithRange:*range] stringByAppendingString:@"x"];
  NSRange ignored = NSMakeRange(0, 0);
  return [kept ndc_paragrpahStyleAtIndex:0 markupRange:&ignored];
}

// previews, notifications and other plain-text places.
// AltMark goes first: the app's own pass drops the brackets and would leave "H1 GRADIENT=sunset".
- (NSString *)ndc_plainTextWithInternalMarkupRemoved {
  if (AAInside || [self rangeOfString:@"["].location == NSNotFound) return %orig;
  NSString *stripped = AAMarkStrip(self);
  if ([stripped isEqualToString:self]) return %orig;
  AAInside = YES;
  NSString *plain = [stripped ndc_plainTextWithInternalMarkupRemoved];
  AAInside = NO;
  return plain;
}
%end

// Text views showing AltMark effects get the drawing and tap handling for them.
%hook UITextView
- (void)setAttributedText:(NSAttributedString *)text {
  BOOL fx = AAFxNeeded(text);
  // TextKit 1 before the text goes in: the effects are drawn by its layout manager
  if (fx) [self layoutManager];
  %orig;
  if (fx) AAFxInstall(self);
}
%end

%end

// Post and bio text views only take taps on links (hitTest returns nil elsewhere),
// so taps on spoilers, notes, copy runs and blocks never reached their handlers.
@interface DTKTouchibilityTextView : UITextView
@end

%group AltMarkTouch
%hook DTKTouchibilityTextView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)event {
  UIView *hit = %orig;
  if (hit || self.hidden || self.alpha < 0.01 || !self.userInteractionEnabled || ![self pointInside:p withEvent:event]) return hit;
  return (AAFxTapAt(self, p) || AABlocksTapAt(self, p)) ? self : hit;
}
%end
%end

%ctor {
  // only when the app's NSString methods are there
  if (class_getInstanceMethod(NSString.class, @selector(ndc_attributedStringWithStyle:fontForStyle:color:linkFont:lineBreakMode:allowsAutoDetectLinks:allowsTitledLinks:allowsStyle:)) &&
      class_getInstanceMethod(NSString.class, @selector(ndc_plainTextWithInternalMarkupRemoved)))
    %init(AltMark);
  Class touch = NSClassFromString(@"DTKTouchibilityTextView");
  if (touch && class_getInstanceMethod(touch, @selector(hitTest:withEvent:))) %init(AltMarkTouch);
}
