#import "AltMark.h"

// Port of AltMark.java, AltLineStyle.java and the text parts of AltMarkFx.java
// from the Android client. Indices are UTF-16 on both platforms, so offsets
// carry over one to one.

@implementation AAMarkSpan
@end

@implementation AAMarked
@end

// Generated text ([DIV], [BAR]...) with spans relative to its own start.
@interface AAMarkText : NSObject
@property(nonatomic, copy) NSString *string;
@property(nonatomic, strong) NSMutableArray<AAMarkSpan *> *spans;
@end
@implementation AAMarkText
@end

@interface AAMarkEdit : NSObject
@property(nonatomic) NSInteger start, end, order;
@property(nonatomic, strong) AAMarkText *text;
@end
@implementation AAMarkEdit
@end

static NSString *const AAStyleFx = @"NEON|BLUR|SLANT|WIDE|NARROW|CODE|NOTE|GLITCH|EMBOSS|WAVY|DOTTED|DU|BORDER|PILL|KBD"
    "|MIRROR|FLIP|ROTATE|METAL|VGRADIENT|HOLO|MARKER|CIRCLE|STAMP|HOLLOW|LONG|WAVE|UL|RUBY|ALT|STRIPES|FADE|COPY|SECRET";
static NSString *const AALineFx = @"FRAME|CARD|CHECK|TODO|LI|ARROW|STAR|CHAPTER|GAP|PROGRESS"
    "|BOX|BANNER|SMALL|CITE|ALERT|CHAR|FIELD|DOTS|HEARTS|NUM";
static NSString *const AAGenFx = @"CHECK|TODO|LI|ARROW|STAR|CHAPTER|GAP|PROGRESS|ALERT|CHAR|FIELD|DOTS|HEARTS|NUM";
static NSString *const AARoleplay = @"SH|OOC|SFX|SYS|ENV|N|A|D|T|W";
static NSString *const AAArg = @"(?:=([^\\[\\]\\n]{1,80}))?";
static const NSInteger AAMaxTags = 300, AAMaxOpen = 16;

static NSString *AAStyleList(void) {
  return [@"COLOR|GRADIENT|RAINBOW|SIZE|HL|BG|GLOW|SHADOW|OUTLINE|OPACITY|FONT|MONO|CAPS|SPACE|SUP|SUBSCRIPT|"
      stringByAppendingString:AAStyleFx];
}
static NSString *AALineList(void) { return [@"R|H1|H2|QUOTE|INDENT|DIV|BAR|RATING|" stringByAppendingString:AALineFx]; }

static NSRegularExpression *AARegex(NSString *pattern) {
  return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
}
static NSRegularExpression *AATagRegex(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ r = AARegex([NSString stringWithFormat:@"\\[(/?)(B|I|U|S|SPOILER|%@)%@\\]", AAStyleList(), AAArg]); });
  return r;
}
static NSRegularExpression *AAPrefixRegex(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    r = AARegex([NSString stringWithFormat:@"\\[(?:([BCIUS]+)|(%@|%@|%@)%@)\\]", AAStyleList(), AALineList(), AARoleplay, AAArg]);
  });
  return r;
}

static BOOL AAIn(NSString *list, NSString *name) {
  return [[list componentsSeparatedByString:@"|"] containsObject:name];
}
static NSString *AAGroup(NSTextCheckingResult *m, NSString *s, NSUInteger i) {
  NSRange r = [m rangeAtIndex:i];
  return r.location == NSNotFound ? nil : [s substringWithRange:r];
}

#pragma mark - values

static UIColor *AARGB(uint32_t argb) {
  return [UIColor colorWithRed:((argb >> 16) & 0xFF) / 255.0 green:((argb >> 8) & 0xFF) / 255.0
                          blue:(argb & 0xFF) / 255.0 alpha:((argb >> 24) & 0xFF) / 255.0];
}

static NSNumber *AAColorValue(NSString *arg) {
  if (!arg) return nil;
  static NSDictionary<NSString *, NSString *> *names;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    names = @{@"pink": @"EC4899", @"purple": @"A855F7", @"violet": @"8B5CF6", @"lavender": @"C4B5FD",
              @"blue": @"3B82F6", @"sky": @"38BDF8", @"cyan": @"22D3EE", @"teal": @"14B8A6",
              @"mint": @"6EE7B7", @"green": @"22C55E", @"lime": @"84CC16", @"yellow": @"FACC15",
              @"gold": @"F59E0B", @"orange": @"F97316", @"peach": @"FDBA74", @"red": @"EF4444",
              @"rose": @"F43F5E", @"brown": @"92400E", @"white": @"FFFFFF", @"black": @"000000",
              @"gray": @"9CA3AF", @"grey": @"9CA3AF", @"silver": @"CBD5E1"};
  });
  NSString *a = [arg stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
  NSString *named = names[a];
  if (named) return @(0xFF000000u | (uint32_t)strtoul(named.UTF8String, NULL, 16));
  if ([a hasPrefix:@"#"]) a = [a substringFromIndex:1];
  NSCharacterSet *notHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet];
  if (!a.length || [a rangeOfCharacterFromSet:notHex].location != NSNotFound) return nil;
  uint32_t v = (uint32_t)strtoul(a.UTF8String, NULL, 16);
  if (a.length == 3) {
    uint32_t r = (v >> 8) & 0xF, g = (v >> 4) & 0xF, b = v & 0xF;
    return @(0xFF000000u | (r * 17 << 16) | (g * 17 << 8) | b * 17);
  }
  if (a.length == 6) return @(0xFF000000u | v);
  if (a.length == 8) return @(v);
  return nil;
}
static UIColor *AAColor(NSString *arg) {
  NSNumber *v = AAColorValue(arg);
  return v ? AARGB(v.unsignedIntValue) : nil;
}
static uint32_t AACol(NSString *arg, uint32_t def) {
  NSNumber *v = AAColorValue(arg);
  return v ? v.unsignedIntValue : def;
}

static CGFloat AANumber(NSString *arg, CGFloat def) {
  if (!arg) return def;
  NSString *t = [[arg stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] stringByReplacingOccurrencesOfString:@"," withString:@"."];
  NSScanner *scanner = [NSScanner scannerWithString:t];
  scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  double v;
  if (![scanner scanDouble:&v] || !scanner.isAtEnd) return def;
  return v;
}
static NSString *AATrimNumber(CGFloat v) {
  return v == (NSInteger)v ? [NSString stringWithFormat:@"%ld", (long)v] : [NSString stringWithFormat:@"%g", v];
}
static NSArray<NSString *> *AAArgs(NSString *arg) {
  if (!arg) return @[];
  return [arg componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",;"]];
}
static NSString *AAArgAt(NSArray<NSString *> *a, NSUInteger i) { return i < a.count ? a[i] : nil; }
static NSString *AATrim(NSString *s) { return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; }

static NSString *AAPreset(NSString *arg) {
  if (!arg) return nil;
  static NSDictionary<NSString *, NSString *> *presets;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    presets = @{@"fire": @"#DC2626,#F97316,#FACC15", @"ice": @"#7DD3FC,#3B82F6,#A5F3FC", @"ocean": @"#22D3EE,#0EA5E9,#1E3A8A",
                @"sunset": @"#F97316,#EC4899,#8B5CF6", @"galaxy": @"#312E81,#7C3AED,#EC4899,#38BDF8",
                @"candy": @"#F472B6,#A78BFA,#2DD4BF", @"forest": @"#166534,#22C55E,#A3E635", @"toxic": @"#A3E635,#22C55E,#0D9488",
                @"peach": @"#FDBA74,#FB7185", @"mint": @"#34D399,#22D3EE", @"lavender": @"#A78BFA,#F0ABFC",
                @"aurora": @"#22D3EE,#A78BFA,#F472B6,#34D399", @"cherry": @"#9F1239,#F43F5E,#FDA4AF",
                @"night": @"#1E3A8A,#6D28D9,#0F172A", @"pastel": @"#F9A8D4,#C4B5FD,#93C5FD,#86EFAC",
                @"gold": @"#FDE68A,#D97706,#FBBF24", @"blood": @"#450A0A,#B91C1C,#EF4444", @"sky": @"#38BDF8,#818CF8",
                @"lemon": @"#FDE047,#84CC16", @"berry": @"#7E22CE,#DB2777", @"coffee": @"#78350F,#B45309,#D6A15C",
                @"vaporwave": @"#F472B6,#A78BFA,#22D3EE", @"neon": @"#FF00FF,#00FFFF",
                @"trans": @"#5BCEFA,#F5A9B8,#FFFFFF,#F5A9B8,#5BCEFA",
                @"pride": @"#E40303,#FF8C00,#FFED00,#008026,#24408E,#732982"};
  });
  return presets[AATrim(arg).lowercaseString] ?: arg;
}
static NSArray<UIColor *> *AAColors(NSString *arg, NSUInteger max) {
  if (!arg) return nil;
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *p in AAArgs(arg)) {
    UIColor *c = AAColor(p);
    if (c && out.count < max) [out addObject:c];
  }
  return out;
}
// AltMarkFx.colors: presets allowed, at least two colors
static NSArray<UIColor *> *AAFxColors(NSString *arg) {
  NSArray *c = AAColors(AAPreset(arg), 6);
  return c.count >= 2 ? c : nil;
}

#pragma mark - spans

static AAMarkSpan *AASpan(NSInteger start, NSInteger end, NSString *kind, id value, BOOL inclusive) {
  AAMarkSpan *span = [AAMarkSpan new];
  span.start = start; span.end = end; span.kind = kind; span.value = value; span.inclusive = inclusive;
  return span;
}
static void AAAdd(NSMutableArray *marks, NSInteger cs, NSInteger ce, BOOL inclusive, NSArray<NSArray *> *kinds) {
  for (NSArray *k in kinds) [marks addObject:AASpan(cs, ce, k[0], k.count > 1 ? k[1] : nil, inclusive)];
}
static BOOL AAShortRun(NSString *text) { return text.length <= 48 && [text rangeOfString:@"\n"].location == NSNotFound; }

static NSArray<UIColor *> *AAMetal(NSString *arg) {
  NSString *k = arg ? AATrim(arg).lowercaseString : @"gold";
  NSArray *v;
  if ([k isEqual:@"silver"]) v = @[@0xFFD1D5DB, @0xFF6B7280, @0xFF374151, @0xFF9CA3AF];
  else if ([k isEqual:@"rose"] || [k isEqual:@"rosegold"]) v = @[@0xFFF4B6A8, @0xFFB76E79, @0xFF7F3A47, @0xFFC98B8B];
  else if ([k isEqual:@"bronze"]) v = @[@0xFFE8A86A, @0xFFA0522D, @0xFF5C2E0E, @0xFFB87333];
  else if ([k isEqual:@"chrome"]) v = @[@0xFFBAE6FD, @0xFF475569, @0xFF0F172A, @0xFF64748B];
  else v = @[@0xFFFFD54F, @0xFFC99A06, @0xFF7A5200, @0xFFD4A017];
  NSMutableArray *out = [NSMutableArray array];
  for (NSNumber *n in v) [out addObject:AARGB(n.unsignedIntValue)];
  return out;
}

static uint32_t AAAlpha(uint32_t c, uint32_t alpha) { return (c & 0x00FFFFFF) | (alpha << 24); }

// AltMarkFx.alert: icon, color
static NSArray *AAAlert(NSString *arg) {
  NSString *k = arg ? AATrim(arg).lowercaseString : @"info";
  if ([k hasPrefix:@"warn"]) return @[@"\u26A0", @0xFFF59E0B];
  if ([k isEqual:@"danger"] || [k isEqual:@"error"]) return @[@"\u26D4", @0xFFEF4444];
  if ([k isEqual:@"ok"] || [k isEqual:@"success"]) return @[@"\u2705", @0xFF22C55E];
  if ([k isEqual:@"tip"]) return @[@"\U0001F4A1", @0xFFEAB308];
  if ([k isEqual:@"love"]) return @[@"\U0001F496", @0xFFEC4899];
  if ([k isEqual:@"star"]) return @[@"\u2B50", @0xFFA855F7];
  return @[@"\u2139", @0xFF3B82F6];
}

// AltMarkFx.spans. "RUN" is a short run drawn by itself (an Android ReplacementSpan),
// the rest are attributes or effects the renderer draws.
static NSArray *AARun(NSString *k, id color, NSArray *colors, CGFloat value, NSString *extra) {
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject:k forKey:@"k"];
  if (color) d[@"color"] = color;
  if (colors) d[@"colors"] = colors;
  d[@"value"] = @(value);
  if (extra) d[@"extra"] = extra;
  return @[@[@"RUN", d]];
}
static NSArray<NSArray *> *AAFxSpans(NSString *name, NSString *arg, NSString *text) {
  BOOL fits = AAShortRun(text);
  if ([name isEqual:@"NEON"]) return @[@[@"NEON", AARGB(AACol(arg, 0xFFEC4899))]];
  if ([name isEqual:@"BLUR"]) return @[@[@"BLUR"]];
  if ([name isEqual:@"SLANT"]) return @[@[@"OBLIQUE", @0.3]];
  if ([name isEqual:@"WIDE"]) return @[@[@"EXPAND", @(log(1.35))]];
  if ([name isEqual:@"NARROW"]) return @[@[@"EXPAND", @(log(0.75))]];
  if ([name isEqual:@"CODE"]) return @[@[@"FONT", @"mono"], @[@"BG", AARGB(0x33888888)]];
  if ([name isEqual:@"NOTE"]) return arg ? @[@[@"NOTE", AATrim(arg)]] : nil;
  if ([name isEqual:@"HOLO"]) {
    NSArray *c = @[AARGB(0xFFF9A8D4), AARGB(0xFFC4B5FD), AARGB(0xFF93C5FD), AARGB(0xFF99F6E4), AARGB(0xFFFDE68A), AARGB(0xFFF9A8D4)];
    return fits ? AARun(@"GRUN", nil, c, 0, nil) : @[@[@"GRAD", c]];
  }
  if ([name isEqual:@"CARD"]) {
    NSNumber *c = AAColorValue(arg ?: @"violet");
    if (!c) return nil;
    uint32_t v = c.unsignedIntValue;
    if (!arg || [AATrim([arg stringByReplacingOccurrencesOfString:@"#" withString:@""]) length] != 8) v = AAAlpha(v, 0x40);
    return @[@[@"CARD", AARGB(v)]];
  }
  if ([name isEqual:@"GLITCH"]) return fits ? AARun(@"GLITCH", nil, nil, 0, nil) : nil;
  if ([name isEqual:@"EMBOSS"]) return fits ? AARun(@"EMBOSS", AARGB(AACol(arg, 0xFF4C1D95)), nil, 0, nil) : nil;
  if ([name isEqual:@"WAVY"] || [name isEqual:@"DOTTED"] || [name isEqual:@"DU"]) {
    if (!fits) return @[@[@"U"]];
    NSString *k = [name isEqual:@"WAVY"] ? @"WAVY" : [name isEqual:@"DOTTED"] ? @"DOTTED" : @"DOUBLE";
    return AARun(k, AAColor(arg), nil, 0, nil);
  }
  if ([name isEqual:@"BORDER"]) {
    uint32_t c = AACol(arg, 0xFF8B5CF6);
    return fits ? AARun(@"BORDER", AARGB(c), nil, 0, nil) : @[@[@"BG", AARGB(AAAlpha(c, 0x33))]];
  }
  if ([name isEqual:@"PILL"]) {
    uint32_t c = AACol(arg, 0xFFEC4899);
    return fits ? AARun(@"PILL", AARGB(c), nil, 0, nil) : @[@[@"BG", AARGB(c)]];
  }
  if ([name isEqual:@"KBD"]) return fits ? AARun(@"KBD", nil, nil, 0, nil) : nil;
  if ([name isEqual:@"MIRROR"]) return fits ? AARun(@"MIRROR", nil, nil, 0, nil) : nil;
  if ([name isEqual:@"FLIP"]) return fits ? AARun(@"FLIP", nil, nil, 0, nil) : nil;
  if ([name isEqual:@"ROTATE"]) {
    CGFloat v = 8;
    if (arg) {
      NSScanner *sc = [NSScanner scannerWithString:AATrim(arg)];
      double d;
      if ([sc scanDouble:&d] && sc.isAtEnd) v = d;
    }
    v = MAX(-30, MIN(30, v));
    return fits ? AARun(@"ROTATE", nil, nil, v, nil) : nil;
  }
  if ([name isEqual:@"SECRET"]) return @[@[@"SECRET"]];
  if ([name isEqual:@"COPY"]) return @[@[@"COPY", text ?: @""]];
  if ([name isEqual:@"FADE"]) {
    uint32_t c = AACol(arg, 0xFF8B5CF6);
    NSArray *cs = @[AARGB(c), AARGB(AAAlpha(c, 0x26))];
    return fits ? AARun(@"GRUN", nil, cs, 0, nil) : @[@[@"GRAD", cs]];
  }
  if ([name isEqual:@"MARKER"]) {
    uint32_t c = AACol(arg, 0xFFFDE047);
    return fits ? AARun(@"MARKER", AARGB(c), nil, 0, nil) : @[@[@"BG", AARGB(AAAlpha(c, 0x66))]];
  }
  if ([name isEqual:@"UL"]) return fits ? AARun(@"UL", AARGB(AACol(arg, 0xFFEC4899)), nil, 0, nil) : @[@[@"U"]];
  if ([name isEqual:@"CIRCLE"]) return fits ? AARun(@"CIRCLE", AARGB(AACol(arg, 0xFFEF4444)), nil, 0, nil) : nil;
  if ([name isEqual:@"STAMP"]) return fits ? AARun(@"STAMP", AARGB(AACol(arg, 0xFFDC2626)), nil, 0, nil) : nil;
  if ([name isEqual:@"HOLLOW"]) return fits ? AARun(@"HOLLOW", AAColor(arg), nil, 0, nil) : nil;
  if ([name isEqual:@"LONG"]) return fits ? AARun(@"LONG", AARGB(AACol(arg, 0x66000000)), nil, 0, nil) : nil;
  if ([name isEqual:@"WAVE"]) return fits ? AARun(@"WAVE", nil, nil, 0, nil) : nil;
  if ([name isEqual:@"RUBY"]) return fits && arg ? AARun(@"RUBY", AARGB(0xFF9CA3AF), nil, 0, AATrim(arg)) : nil;
  if ([name isEqual:@"ALT"] || [name isEqual:@"STRIPES"]) {
    NSArray *c = AAFxColors(arg ?: @"pink,violet");
    return fits && c ? AARun(name, nil, c, 0, nil) : nil;
  }
  // line only
  if ([name isEqual:@"BOX"]) return @[@[@"BOX", AARGB(AACol(arg, 0xFF8B5CF6))]];
  if ([name isEqual:@"BANNER"]) {
    uint32_t c = AACol(arg, 0xFF8B5CF6);
    uint32_t lum = (((c >> 16) & 0xFF) * 299 + ((c >> 8) & 0xFF) * 587 + (c & 0xFF) * 114) / 1000;
    return @[@[@"CARD", AARGB(c | 0xFF000000)], @[@"ALIGN", @(NSTextAlignmentCenter)], @[@"B"],
             @[@"COLOR", AARGB(lum > 160 ? 0xFF111827 : 0xFFFFFFFF)]];
  }
  if ([name isEqual:@"SMALL"]) return @[@[@"RSIZE", @0.8], @[@"COLOR", AARGB(0xFF9CA3AF)]];
  if ([name isEqual:@"METAL"]) {
    NSArray *c = AAMetal(arg);
    return fits ? AARun(@"VGRAD", nil, c, 0, nil) : @[@[@"GRAD", c]];
  }
  if ([name isEqual:@"VGRADIENT"]) {
    NSArray *c = AAFxColors(arg);
    if (!c) return nil;
    return fits ? AARun(@"VGRAD", nil, c, 0, nil) : @[@[@"GRAD", c]];
  }
  return nil;
}

static NSArray<NSArray *> *AASpans(NSString *name, NSString *arg, NSString *text) {
  if ([name isEqual:@"B"]) return @[@[@"B"]];
  if ([name isEqual:@"I"]) return @[@[@"I"]];
  if ([name isEqual:@"U"]) return @[@[@"U"]];
  if ([name isEqual:@"S"]) return @[@[@"S"]];
  if ([name isEqual:@"SPOILER"]) return @[@[@"SPOILER"]];
  if ([name isEqual:@"COLOR"]) { UIColor *c = AAColor(arg); return c ? @[@[@"COLOR", c]] : nil; }
  if ([name isEqual:@"HL"]) { NSNumber *c = AAColorValue(arg ?: @"yellow"); return c ? @[@[@"BG", AARGB(AAAlpha(c.unsignedIntValue, 0x66))]] : nil; }
  if ([name isEqual:@"BG"]) { UIColor *c = AAColor(arg ?: @"violet"); return c ? @[@[@"BG", c]] : nil; }
  if ([name isEqual:@"GLOW"]) { UIColor *c = AAColor(arg ?: @"purple"); return c ? @[@[@"GLOW", c]] : nil; }
  if ([name isEqual:@"SHADOW"]) { UIColor *c = AAColor(arg ?: @"black"); return c ? @[@[@"SHADOW", c]] : nil; }
  if ([name isEqual:@"OUTLINE"]) { UIColor *c = AAColor(arg ?: @"white"); return c ? @[@[@"OUTLINE", c]] : nil; }
  if ([name isEqual:@"OPACITY"]) {
    CGFloat v = AANumber(arg, 0.6);
    if (v > 1) v /= 100;
    return @[@[@"OPACITY", @(MAX(0.15, MIN(1, v)))]];
  }
  if ([name isEqual:@"SIZE"]) {
    CGFloat v = AANumber(arg, -1);
    return v <= 0 ? nil : @[@[@"SIZE", @(MAX(10, MIN(36, (NSInteger)v)))]];
  }
  if ([name isEqual:@"FONT"]) {
    NSString *f = arg ? AATrim(arg).lowercaseString : nil;
    if ([f isEqual:@"monospace"]) f = @"mono";
    NSArray *known = @[@"serif", @"mono", @"sans", @"condensed", @"light", @"thin", @"medium", @"black", @"cursive", @"casual", @"smallcaps"];
    return [known containsObject:f] ? @[@[@"FONT", f]] : nil;
  }
  if ([name isEqual:@"MONO"]) return @[@[@"FONT", @"mono"]];
  if ([name isEqual:@"CAPS"]) return @[@[@"CAPS"]];
  if ([name isEqual:@"SPACE"]) return @[@[@"KERN", @(MAX(0, MIN(10, AANumber(arg, 2))) * 0.05)]];
  if ([name isEqual:@"SUP"]) return @[@[@"SUP"]];
  if ([name isEqual:@"SUBSCRIPT"]) return @[@[@"SUB"]];
  if ([name isEqual:@"GRADIENT"] || [name isEqual:@"RAINBOW"]) {
    NSString *a = [name isEqual:@"RAINBOW"] ? @"red,orange,yellow,green,sky,violet" : AAPreset(arg);
    NSArray *colors = AAColors(a, 6);
    if (colors.count < 2) return nil;
    // short single-line runs are drawn by themselves so the colors start and end on the words
    return AAShortRun(text) ? AARun(@"GRUN", nil, colors, 0, nil) : @[@[@"GRAD", colors]];
  }
  // line only
  if ([name isEqual:@"R"]) return @[@[@"ALIGN", @(NSTextAlignmentRight)]];
  if ([name isEqual:@"H1"]) return @[@[@"B"], @[@"RSIZE", @1.6]];
  if ([name isEqual:@"H2"]) return @[@[@"B"], @[@"RSIZE", @1.3]];
  if ([name isEqual:@"QUOTE"]) { UIColor *c = AAColor(arg ?: @"violet"); return c ? @[@[@"QUOTE", c], @[@"I"]] : nil; }
  if ([name isEqual:@"INDENT"]) return @[@[@"INDENT", @(MAX(1, MIN(6, AANumber(arg, 1))) * 16)]];
  return AAFxSpans(name, arg, text);
}

#pragma mark - generated lines

static AAMarkText *AAText(NSString *s) {
  AAMarkText *t = [AAMarkText new];
  t.string = s;
  t.spans = [NSMutableArray array];
  return t;
}
static void AAStyle(AAMarkText *t, NSInteger a, NSInteger b, NSString *kind, id value) {
  if (b > a) [t.spans addObject:AASpan(a, b, kind, value, NO)];
}

static NSDictionary<NSString *, NSString *> *AADividers(void) {
  static NSDictionary *d;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    d = @{@"": @"────── ✦ ──────", @"line": @"━━━━━━━━━━━━━━", @"stars": @"✧ ⋆ ─── ✦ ─── ⋆ ✧",
          @"hearts": @"♡ ─── ♡ ─── ♡", @"flowers": @"❀ ── ✿ ── ❀", @"moon": @"☾ ⋆ ──── ⋆ ☽",
          @"dots": @"• • • • • • •", @"waves": @"﹏﹏﹏﹏﹏﹏﹏﹏﹏﹏", @"sparkle": @"✴ ･ ✵ ･ ✴ ･ ✵ ･ ✴",
          @"bows": @"─── ❀ ✦ ❀ ───", @"diamonds": @"◆ ◇ ◆ ◇ ◆ ◇ ◆", @"arrows": @"➳ ───── ➳",
          @"music": @"♪ ── ♫ ── ♪", @"crown": @"──── ♔ ────", @"gothic": @"† ─── ✠ ─── †",
          @"kawaii": @"₊˚⊹♡ ─── ♡⊹˚₊", @"clouds": @"☁ ─ ☁ ─ ☁", @"snow": @"❄ ── ❅ ── ❆",
          @"leaves": @"❦ ──── ❧", @"ribbon": @"୨୧ ──── ୨୧", @"chess": @"♜ ♞ ♝ ♛ ♚ ♝ ♞ ♜",
          @"space": @"⋆｡°✩ ── ✩°｡⋆", @"zigzag": @"﹋﹋﹋﹋﹋﹋﹋﹋﹋﹋", @"double": @"══════ ❖ ══════",
          @"paws": @"🐾 ─── 🐾 ─── 🐾", @"cat": @"─── ฅ^•ﻌ•^ฅ ───", @"coffee": @"☕ ──── ☕",
          @"fire": @"🔥 ── 🔥 ── 🔥", @"lightning": @"⚡ ──── ⚡ ──── ⚡", @"skull": @"☠ ─── ☠ ─── ☠",
          @"butterfly": @"─── 🦋 ───", @"cherry": @"🍒 ─ 🌸 ─ 🍒", @"sun": @"─── ☀ ───",
          @"planets": @"☀ · ☿ · ♀ · ♁ · ♂ · ♃ · ♄", @"dashed": @"┄┄┄┄┄┄┄┄┄┄┄┄",
          @"beads": @"◦•●◉✿◉●•◦", @"vine": @"⸙❧⸙❧⸙❧⸙", @"bubbles": @"° ∘ ○ ◯ ○ ∘ °",
          @"swords": @"─── ⚔ ───", @"cards": @"♠ ♥ ♣ ♦", @"rose": @"── 🌹 ──", @"ghost": @"👻 ─── 👻",
          @"anchor": @"─── ⚓ ───", @"heartline": @"♡♡♡♡♡♡♡♡♡♡", @"starline": @"☆★☆★☆★☆★☆"};
  });
  return d;
}

static NSArray<NSString *> *AAFrame(NSString *arg) {
  static NSDictionary *f;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    f = @{@"brackets": @[@"『 ", @" 』"], @"lens": @[@"【 ", @" 】"], @"shell": @[@"〔 ", @" 〕"],
          @"kawaii": @[@"꒰ ", @" ꒱"], @"stars": @[@"✧ ", @" ✧"], @"quotes": @[@"❝ ", @" ❞"],
          @"hearts": @[@"♡ ", @" ♡"], @"wings": @[@"꧁ ", @" ꧂"], @"crown": @[@"♔ ", @" ♔"],
          @"flowers": @[@"❀ ", @" ❀"], @"chevron": @[@"« ", @" »"], @"sparkle": @[@"⋆｡˚ ", @" ˚｡⋆"],
          @"arrow": @[@"╰┈➤ ", @""], @"moon": @[@"☾ ", @" ☽"], @"music": @[@"♪ ", @" ♫"],
          @"bows": @[@"୨୧ ", @" ୨୧"], @"diamond": @[@"◆ ", @" ◆"], @"cross": @[@"† ", @" †"],
          @"paws": @[@"🐾 ", @" 🐾"], @"fire": @[@"🔥 ", @" 🔥"], @"skull": @[@"☠ ", @" ☠"],
          @"butterfly": @[@"🦋 ", @" 🦋"], @"cat": @[@"ฅ^•ﻌ•^ฅ ", @""], @"bear": @[@"ʕ•ᴥ•ʔ ", @""],
          @"sword": @[@"⚔ ", @" ⚔"], @"cards": @[@"♠ ", @" ♥"], @"sun": @[@"☀ ", @" ☀"],
          @"cherry": @[@"🍒 ", @" 🍒"], @"lotus": @[@"࿉ ", @" ࿉"], @"angle": @[@"「 ", @" 」"],
          @"double": @[@"《 ", @" 》"], @"star2": @[@"★彡 ", @" 彡★"], @"dots": @[@"•°• ", @" •°•"],
          @"box": @[@"┃ ", @" ┃"], @"fish": @[@"⸜ ", @" ⸝"], @"ghost": @[@"👻 ", @" 👻"],
          @"snow": @[@"❄ ", @" ❄"], @"rose": @[@"🌹 ", @" 🌹"]};
  });
  return f[arg ? AATrim(arg).lowercaseString : @"brackets"] ?: f[@"brackets"];
}

static AAMarkText *AAGenerateFx(NSString *name, NSString *arg, BOOL hasText) {
  NSArray<NSString *> *a = AAArgs(arg);
  NSString *bullet = [name isEqual:@"CHECK"] ? @"☑ " : [name isEqual:@"TODO"] ? @"☐ " : [name isEqual:@"LI"] ? @"• " :
      [name isEqual:@"ARROW"] ? @"➤ " : [name isEqual:@"STAR"] ? @"✦ " : nil;
  if (bullet) {
    AAMarkText *t = AAText(bullet);
    AAStyle(t, 0, bullet.length - 1, @"COLOR", AARGB(AACol(AAArgAt(a, 0), 0xFFA78BFA)));
    return t;
  }
  if ([name isEqual:@"ALERT"]) {
    NSArray *al = AAAlert(AAArgAt(a, 0));
    NSString *icon = [al[0] stringByAppendingString:@" "];
    AAMarkText *t = AAText(icon);
    AAStyle(t, 0, icon.length - 1, @"COLOR", AARGB([al[1] unsignedIntValue]));
    return t;
  }
  if ([name isEqual:@"CHAR"] || [name isEqual:@"FIELD"]) {
    NSString *who = a.count ? AATrim(a[0]) : @"";
    if (!who.length) return nil;
    if (who.length > 30) who = [who substringToIndex:30];
    BOOL ch = [name isEqual:@"CHAR"];
    NSString *s = ch ? [who stringByAppendingString:@" \u203A "] : [who stringByAppendingString:@": "];
    AAMarkText *t = AAText(s);
    AAStyle(t, 0, who.length, @"B", nil);
    AAStyle(t, 0, s.length - 1, @"COLOR", AARGB(AACol(AAArgAt(a, 1), ch ? 0xFFEC4899 : 0xFF8B5CF6)));
    return t;
  }
  if ([name isEqual:@"DOTS"] || [name isEqual:@"HEARTS"]) {
    BOOL dots = [name isEqual:@"DOTS"];
    NSUInteger off = dots ? 1 : 0;
    NSString *label = dots && a.count ? AATrim(a[0]) : @"";
    if (label.length > 24) label = [label substringToIndex:24];
    CGFloat v = AANumber(AAArgAt(a, off), 0), max = AANumber(AAArgAt(a, off + 1), dots ? 10 : 5);
    NSInteger m = MAX(1, MIN(20, lround(max))), full = MAX(0, MIN(m, lround(v)));
    NSMutableString *b = [NSMutableString string];
    if (label.length) [b appendFormat:@"%@ ", label];
    NSInteger st = b.length;
    for (NSInteger i = 0; i < m; i++) [b appendString:dots ? (i < full ? @"●" : @"○") : (i < full ? @"♥" : @"♡")];
    if (hasText) [b appendString:@" "];
    AAMarkText *t = AAText(b);
    if (st > 0) AAStyle(t, 0, st, @"B", nil);
    AAStyle(t, st, st + m, @"COLOR", AARGB(AACol(AAArgAt(a, off + 2), dots ? 0xFF8B5CF6 : 0xFFEF4444)));
    return t;
  }
  if ([name isEqual:@"NUM"]) {
    NSInteger n = a.count ? [AATrim(a[0]) integerValue] : 1;
    if (a.count && !n && ![AATrim(a[0]) isEqual:@"0"]) n = 1;
    NSString *s;
    if (n >= 1 && n <= 20) s = [NSString stringWithFormat:@"%C", (unichar)(0x2460 + n - 1)];
    else if (n >= 21 && n <= 35) s = [NSString stringWithFormat:@"%C", (unichar)(0x3251 + n - 21)];
    else s = [NSString stringWithFormat:@"%ld.", (long)n];
    s = [s stringByAppendingString:@" "];
    AAMarkText *t = AAText(s);
    AAStyle(t, 0, s.length - 1, @"COLOR", AARGB(AACol(AAArgAt(a, 1), 0xFF8B5CF6)));
    AAStyle(t, 0, s.length - 1, @"B", nil);
    return t;
  }
  if ([name isEqual:@"GAP"]) {
    NSInteger v = MAX(4, MIN(64, (NSInteger)AANumber(AAArgAt(a, 0), 16)));
    AAMarkText *t = AAText(hasText ? @"\u200B\n" : @"\u200B");
    AAStyle(t, 0, 1, @"SIZE", @(v));
    return t;
  }
  if ([name isEqual:@"CHAPTER"]) {
    NSString *num = a.count ? AATrim(a[0]) : @"";
    if (num.length > 12) num = [num substringToIndex:12];
    NSString *s = [NSString stringWithFormat:@"─── ✦ %@ ✦ ───", num];
    AAMarkText *t = AAText(hasText ? [s stringByAppendingString:@"\n"] : s);
    AAStyle(t, 0, s.length, @"ALIGN", @(NSTextAlignmentCenter));
    AAStyle(t, 0, s.length, @"COLOR", AARGB(AACol(AAArgAt(a, 1), 0xFFA78BFA)));
    AAStyle(t, 0, s.length, @"B", nil);
    return t;
  }
  if ([name isEqual:@"PROGRESS"]) {
    CGFloat v = AANumber([AAArgAt(a, 0) stringByReplacingOccurrencesOfString:@"%" withString:@""], 0);
    v = MAX(0, MIN(100, v));
    NSInteger full = lround(v / 10);
    NSMutableString *b = [NSMutableString string];
    for (NSInteger i = 0; i < 10; i++) [b appendString:i < full ? @"▰" : @"▱"];
    [b appendFormat:@" %ld%%", lround(v)];
    if (hasText) [b appendString:@" "];
    AAMarkText *t = AAText(b);
    AAStyle(t, 0, full, @"COLOR", AARGB(AACol(AAArgAt(a, 1), 0xFF34D399)));
    AAStyle(t, full, 10, @"COLOR", AARGB(0xFF6B7280));
    return t;
  }
  return nil;
}

// [DIV=hearts,pink], [BAR=HP,75,100,red], [RATING=4]
static AAMarkText *AAGenerate(NSString *name, NSString *arg, BOOL hasText) {
  if (AAIn(AAGenFx, name)) return AAGenerateFx(name, arg, hasText);
  NSArray<NSString *> *a = AAArgs(arg);
  if ([name isEqual:@"DIV"]) {
    NSString *kind = a.count ? AATrim(a[0]).lowercaseString : @"";
    UIColor *c = a.count > 1 ? AAColor(a[1]) : nil;
    if (!c && a.count) {
      UIColor *only = AAColor(a[0]);
      if (only) { c = only; kind = @""; }
    }
    NSString *line = AADividers()[kind] ?: AADividers()[@""];
    AAMarkText *t = AAText(hasText ? [line stringByAppendingString:@"\n"] : line);
    AAStyle(t, 0, line.length, @"ALIGN", @(NSTextAlignmentCenter));
    UIColor *c2 = a.count > 2 ? AAColor(a[2]) : nil;
    if (c && c2) AAStyle(t, 0, line.length, @"RUN", @{@"k": @"GRUN", @"colors": @[c, c2], @"value": @0});
    else AAStyle(t, 0, line.length, @"COLOR", c ?: AARGB(0xFFA78BFA));
    return t;
  }
  if ([name isEqual:@"BAR"]) {
    NSString *label = a.count ? AATrim(a[0]) : @"";
    CGFloat v = AANumber(AAArgAt(a, 1), 0), max = AANumber(AAArgAt(a, 2), 100);
    UIColor *c = a.count > 3 ? AAColor(a[3]) : nil;
    if (max <= 0) max = 100;
    v = MAX(0, MIN(max, v));
    NSInteger cells = 10, full = lround(v / max * cells);
    NSMutableString *b = [NSMutableString string];
    if (label.length) [b appendFormat:@"%@ ", label.length > 24 ? [label substringToIndex:24] : label];
    NSInteger barStart = b.length;
    for (NSInteger i = 0; i < cells; i++) [b appendString:i < full ? @"▰" : @"▱"];
    NSInteger barEnd = b.length;
    [b appendFormat:@" %@/%@", AATrimNumber(v), AATrimNumber(max)];
    if (hasText) [b appendString:@" "];
    AAMarkText *t = AAText(b);
    if (barStart > 0) AAStyle(t, 0, barStart, @"B", nil);
    AAStyle(t, barStart, barStart + full, @"COLOR", c ?: AARGB(0xFFF472B6));
    AAStyle(t, barStart + full, barEnd, @"COLOR", AARGB(0xFF6B7280));
    return t;
  }
  if ([name isEqual:@"RATING"]) {
    NSInteger max = MAX(1, MIN(10, (NSInteger)AANumber(AAArgAt(a, 1), 5)));
    NSInteger v = MAX(0, MIN(max, lround(AANumber(AAArgAt(a, 0), 0))));
    NSMutableString *b = [NSMutableString string];
    for (NSInteger i = 0; i < max; i++) [b appendString:i < v ? @"★" : @"☆"];
    if (hasText) [b appendString:@" "];
    AAMarkText *t = AAText(b);
    AAStyle(t, 0, max, @"COLOR", AARGB(0xFFF59E0B));
    return t;
  }
  return nil;
}

// [CITE=author] text -> “text” — author
static NSArray<AAMarkText *> *AACite(NSString *arg) {
  NSString *who = arg ? AATrim(arg) : @"";
  if (who.length > 40) who = [who substringToIndex:40];
  NSString *tail = who.length ? [@"\u201D \u2014 " stringByAppendingString:who] : @"\u201D";
  AAMarkText *t = AAText(tail);
  if (who.length) {
    AAStyle(t, 2, tail.length, @"COLOR", AARGB(0xFF9CA3AF));
    AAStyle(t, 2, tail.length, @"RSIZE", @0.85);
  }
  return @[AAText(@"\u201C"), t];
}

#pragma mark - fancy letters

static BOOL AAIsMark(UTF32Char cp) {
  return [NSCharacterSet.nonBaseCharacterSet longCharacterIsMember:cp];
}
static void AAAppendCP(NSMutableString *b, UTF32Char cp) {
  if (cp > 0xFFFF) {
    unichar pair[2];
    pair[0] = (unichar)(((cp - 0x10000) >> 10) + 0xD800);
    pair[1] = (unichar)(((cp - 0x10000) & 0x3FF) + 0xDC00);
    [b appendString:[NSString stringWithCharacters:pair length:2]];
  } else {
    unichar c = (unichar)cp;
    [b appendString:[NSString stringWithCharacters:&c length:1]];
  }
}
static UTF32Char AACodePoint(NSString *t, NSUInteger i, NSUInteger *len) {
  unichar c = [t characterAtIndex:i];
  if (CFStringIsSurrogateHighCharacter(c) && i + 1 < t.length) {
    unichar d = [t characterAtIndex:i + 1];
    if (CFStringIsSurrogateLowCharacter(d)) { *len = 2; return CFStringGetLongCharacterForSurrogatePair(c, d); }
  }
  *len = 1;
  return c;
}

static NSString *AAMath(NSString *t, UTF32Char upper, UTF32Char lower, UTF32Char digits, NSString *exceptions) {
  NSMutableString *b = [NSMutableString string];
  for (NSUInteger i = 0; i < t.length; i++) {
    unichar c = [t characterAtIndex:i];
    NSInteger ex = -1;
    for (NSUInteger k = 0; exceptions && k + 1 < exceptions.length; k += 2)
      if ([exceptions characterAtIndex:k] == c) { ex = k; break; }
    if (ex >= 0) AAAppendCP(b, [exceptions characterAtIndex:ex + 1]);
    else if (c >= 'A' && c <= 'Z') AAAppendCP(b, upper + c - 'A');
    else if (c >= 'a' && c <= 'z') AAAppendCP(b, lower + c - 'a');
    else if (digits > 0 && c >= '0' && c <= '9') AAAppendCP(b, digits + c - '0');
    else AAAppendCP(b, c);
  }
  return b;
}

static NSString *AATransform(NSString *kind, NSString *t) {
  NSString *k = kind.lowercaseString;
  if ([k isEqual:@"upper"]) return t.uppercaseString;
  if ([k isEqual:@"lower"]) return t.lowercaseString;
  // "ção" -> c + cedilla: the base letter gets the style, the accent rides on top
  t = t.decomposedStringWithCanonicalMapping;
  if ([k isEqual:@"upside"])
    t = [t stringByReplacingOccurrencesOfString:@"\\p{M}+" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, t.length)];
  if ([k isEqual:@"bold"]) return AAMath(t, 0x1D400, 0x1D41A, 0x1D7CE, nil);
  if ([k isEqual:@"italic"]) return AAMath(t, 0x1D434, 0x1D44E, 0, @"hℎ");
  if ([k isEqual:@"bolditalic"]) return AAMath(t, 0x1D468, 0x1D482, 0x1D7CE, nil);
  if ([k isEqual:@"script"]) return AAMath(t, 0x1D49C, 0x1D4B6, 0, @"BℬEℰFℱHℋIℐLℒMℳRℛeℯgℊoℴ");
  if ([k isEqual:@"boldscript"]) return AAMath(t, 0x1D4D0, 0x1D4EA, 0x1D7CE, nil);
  if ([k isEqual:@"gothic"] || [k isEqual:@"fraktur"]) return AAMath(t, 0x1D504, 0x1D51E, 0, @"CℭHℌIℑRℜZℨ");
  if ([k isEqual:@"boldgothic"]) return AAMath(t, 0x1D56C, 0x1D586, 0x1D7CE, nil);
  if ([k isEqual:@"double"]) return AAMath(t, 0x1D538, 0x1D552, 0x1D7D8, @"CℂHℍNℕPℙQℚRℝZℤ");
  if ([k isEqual:@"sans"]) return AAMath(t, 0x1D5A0, 0x1D5BA, 0x1D7E2, nil);
  if ([k isEqual:@"sansbold"]) return AAMath(t, 0x1D5D4, 0x1D5EE, 0x1D7EC, nil);
  if ([k isEqual:@"sansitalic"]) return AAMath(t, 0x1D608, 0x1D622, 0, nil);
  if ([k isEqual:@"typewriter"]) return AAMath(t, 0x1D670, 0x1D68A, 0x1D7F6, nil);
  if ([k isEqual:@"sansbolditalic"]) return AAMath(t, 0x1D63C, 0x1D656, 0, nil);
  NSMutableString *b = [NSMutableString string];
  if ([k isEqual:@"wide"]) {
    for (NSUInteger i = 0; i < t.length; i++) {
      unichar c = [t characterAtIndex:i];
      if (c == ' ') AAAppendCP(b, 0x3000);
      else if (c >= '!' && c <= '~') AAAppendCP(b, c + 0xFEE0);
      else AAAppendCP(b, c);
    }
    return b;
  }
  if ([k isEqual:@"spaced"]) {
    NSUInteger i = 0, len;
    while (i < t.length) {
      UTF32Char cp = AACodePoint(t, i, &len);
      if (b.length && !AAIsMark(cp)) [b appendString:@" "];
      AAAppendCP(b, cp);
      i += len;
    }
    return b;
  }
  if ([k isEqual:@"bubble"] || [k isEqual:@"darkbubble"] || [k isEqual:@"square"] || [k isEqual:@"darksquare"]) {
    for (NSUInteger i = 0; i < t.length; i++) {
      unichar c = [t characterAtIndex:i];
      unichar u = (c >= 'a' && c <= 'z') ? c - 32 : c;
      BOOL letter = u >= 'A' && u <= 'Z';
      if ([k isEqual:@"bubble"]) {
        if (c >= 'A' && c <= 'Z') AAAppendCP(b, 0x24B6 + c - 'A');
        else if (c >= 'a' && c <= 'z') AAAppendCP(b, 0x24D0 + c - 'a');
        else if (c >= '1' && c <= '9') AAAppendCP(b, 0x2460 + c - '1');
        else if (c == '0') AAAppendCP(b, 0x24EA);
        else AAAppendCP(b, c);
      } else if ([k isEqual:@"darkbubble"]) {
        if (letter) AAAppendCP(b, 0x1F150 + u - 'A');
        else if (c >= '1' && c <= '9') AAAppendCP(b, 0x2776 + c - '1');
        else if (c == '0') AAAppendCP(b, 0x24FF);
        else AAAppendCP(b, c);
      } else if ([k isEqual:@"square"]) {
        letter ? AAAppendCP(b, 0x1F130 + u - 'A') : AAAppendCP(b, c);
      } else {
        letter ? AAAppendCP(b, 0x1F170 + u - 'A') : AAAppendCP(b, c);
      }
    }
    return b;
  }
  if ([k isEqual:@"smallcaps"] || [k isEqual:@"tiny"]) {
    NSString *table = [k isEqual:@"tiny"] ? @"ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖᵠʳˢᵗᵘᵛʷˣʸᶻ" : @"ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘǫʀꜱᴛᴜᴠᴡxʏᴢ";
    for (NSUInteger i = 0; i < t.length; i++) {
      unichar o = [t characterAtIndex:i];
      unichar c = (o >= 'A' && o <= 'Z') ? o + 32 : o;
      if (c >= 'a' && c <= 'z') AAAppendCP(b, [table characterAtIndex:c - 'a']);
      else if ([k isEqual:@"tiny"] && c >= '0' && c <= '9') AAAppendCP(b, [@"⁰¹²³⁴⁵⁶⁷⁸⁹" characterAtIndex:c - '0']);
      else AAAppendCP(b, o);
    }
    return b;
  }
  if ([k isEqual:@"upside"]) {
    NSString *upside = @"ɐqɔpǝɟƃɥᴉɾʞlɯuodbɹsʇnʌʍxʎz";
    for (NSInteger i = (NSInteger)t.length - 1; i >= 0; i--) {
      unichar c = [t characterAtIndex:i];
      unichar l = (c >= 'A' && c <= 'Z') ? c + 32 : c;
      if (CFStringIsSurrogateLowCharacter(c) && i > 0) {
        AAAppendCP(b, [t characterAtIndex:i - 1]); AAAppendCP(b, c); i--;
      } else if (l >= 'a' && l <= 'z') AAAppendCP(b, [upside characterAtIndex:l - 'a']);
      else if (c == '?') [b appendString:@"¿"];
      else if (c == '!') [b appendString:@"¡"];
      else if (c == '.') [b appendString:@"˙"];
      else if (c == ',') [b appendString:@"'"];
      else if (c == '(') [b appendString:@")"];
      else if (c == ')') [b appendString:@"("];
      else AAAppendCP(b, c);
    }
    return b;
  }
  if ([k isEqual:@"parens"]) {
    for (NSUInteger i = 0; i < t.length; i++) {
      unichar o = [t characterAtIndex:i];
      unichar c = (o >= 'A' && o <= 'Z') ? o + 32 : o;
      if (c >= 'a' && c <= 'z') AAAppendCP(b, 0x249C + c - 'a');
      else if (c >= '1' && c <= '9') AAAppendCP(b, 0x2474 + c - '1');
      else AAAppendCP(b, o);
    }
    return b;
  }
  if ([k isEqual:@"alt"]) {
    NSInteger n = 0;
    for (NSUInteger i = 0; i < t.length; i++) {
      NSString *c = [t substringWithRange:NSMakeRange(i, 1)];
      if ([NSCharacterSet.letterCharacterSet characterIsMember:[c characterAtIndex:0]])
        [b appendString:n++ % 2 == 0 ? c.lowercaseString : c.uppercaseString];
      else [b appendString:c];
    }
    return b;
  }
  if ([k isEqual:@"hearts"] || [k isEqual:@"stars"] || [k isEqual:@"flowers"]) {
    NSString *sep = [k isEqual:@"hearts"] ? @"\u2661" : [k isEqual:@"stars"] ? @"\u2726" : @"\u2740";
    NSUInteger i = 0, len;
    while (i < t.length) {
      UTF32Char cp = AACodePoint(t, i, &len);
      if (b.length && cp != ' ' && !AAIsMark(cp) && [b characterAtIndex:b.length - 1] != ' ') [b appendString:sep];
      AAAppendCP(b, cp);
      i += len;
    }
    return b;
  }
  if ([k isEqual:@"zalgo"]) {
    NSString *up = @"\u030D\u030E\u0304\u0305\u033F\u0311\u0306\u0310\u0352\u0357\u0351\u0307\u0308\u030A\u0342\u0343";
    NSString *down = @"\u0316\u0317\u0318\u0319\u031C\u031D\u031E\u031F\u0320\u0324\u0325\u0326\u0329\u032A\u032B\u032C";
    uint32_t n = 7;
    NSUInteger i = 0, len;
    while (i < t.length) {
      UTF32Char cp = AACodePoint(t, i, &len);
      AAAppendCP(b, cp);
      if (cp != ' ' && !AAIsMark(cp)) {
        for (int j = 0; j < 2; j++) {
          n = n * 1103515245u + 12345u;
          AAAppendCP(b, [up characterAtIndex:(n >> 16) % up.length]);
          n = n * 1103515245u + 12345u;
          AAAppendCP(b, [down characterAtIndex:(n >> 16) % down.length]);
        }
      }
      i += len;
    }
    return b;
  }
  NSDictionary *marks = @{@"overline": @"\u0305", @"doubleunder": @"\u0333", @"cross": @"\u033D", @"tilde": @"\u0303",
                          @"strike": @"\u0336", @"under": @"\u0332", @"slash": @"\u0338", @"dots": @"\u0324"};
  NSString *mark = marks[k];
  if (mark) {
    NSUInteger i = 0, len;
    while (i < t.length) {
      UTF32Char cp = AACodePoint(t, i, &len);
      AAAppendCP(b, cp);
      i += len;
      while (i < t.length) {
        NSUInteger l2;
        UTF32Char m2 = AACodePoint(t, i, &l2);
        if (!AAIsMark(m2)) break;
        AAAppendCP(b, m2);
        i += l2;
      }
      if (cp != ' ') [b appendString:mark];
    }
    return b;
  }
  return nil;
}

// other tags inside a FANCY run are kept; only the words between them change
static NSString *AAKeepTags(NSString *kind, NSString *body) {
  static NSRegularExpression *inner;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ inner = AARegex(@"\\[[^\\[\\]\\n]{1,120}\\]"); });
  NSMutableString *b = [NSMutableString string];
  __block NSUInteger last = 0;
  [inner enumerateMatchesInString:body options:0 range:NSMakeRange(0, body.length) usingBlock:^(NSTextCheckingResult *t, NSMatchingFlags f, BOOL *stop) {
    if (t.range.location > last) [b appendString:AATransform(kind, [body substringWithRange:NSMakeRange(last, t.range.location - last)]) ?: @""];
    [b appendString:[body substringWithRange:t.range]];
    last = NSMaxRange(t.range);
  }];
  if (last < body.length) [b appendString:AATransform(kind, [body substringFromIndex:last]) ?: @""];
  return b;
}

// [FANCY=script]text[/FANCY]: real unicode letters, so they also show in previews
static NSString *AAFancy(NSString *s) {
  if (s.length < 9 || [s rangeOfString:@"[FANCY=" options:NSCaseInsensitiveSearch].location == NSNotFound) return s;
  static NSRegularExpression *open;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ open = AARegex(@"\\[FANCY=([A-Za-z]{2,16})\\]"); });
  NSMutableArray *hits = [NSMutableArray array];
  NSUInteger pos = 0;
  while (pos < s.length && hits.count < 100) {
    NSTextCheckingResult *m = [open firstMatchInString:s options:0 range:NSMakeRange(pos, s.length - pos)];
    if (!m) break;
    pos = NSMaxRange(m.range);
    if (m.range.location > 0 && [s characterAtIndex:m.range.location - 1] == '\\') continue;
    NSString *kind = AAGroup(m, s, 1);
    if (!AATransform(kind, @"a")) continue;
    NSUInteger lineEnd = [s rangeOfString:@"\n" options:0 range:NSMakeRange(pos, s.length - pos)].location;
    if (lineEnd == NSNotFound) lineEnd = s.length;
    NSUInteger close = [s rangeOfString:@"[/FANCY]" options:NSCaseInsensitiveSearch range:NSMakeRange(pos, lineEnd - pos)].location;
    NSUInteger bodyEnd = close == NSNotFound ? lineEnd : close;
    NSUInteger stop = close == NSNotFound ? lineEnd : bodyEnd + 8;
    [hits addObject:@[@(m.range.location), @(stop), AAKeepTags(kind, [s substringWithRange:NSMakeRange(pos, bodyEnd - pos)])]];
    pos = stop;
  }
  if (!hits.count) return s;
  NSMutableString *out = [s mutableCopy];
  for (NSArray *h in hits.reverseObjectEnumerator)
    [out replaceCharactersInRange:NSMakeRange([h[0] unsignedIntegerValue], [h[1] unsignedIntegerValue] - [h[0] unsignedIntegerValue]) withString:h[2]];
  return out;
}

#pragma mark - legacy lines and blocks

static NSString *const AAContainers = @"BOX|CARD|CALLOUT|ALERT|QUOTE|COLLAPSE|COLS|COL|TABLE|SAY|SHEET|FIELD|CENTER|PIC|GALLERY";
static NSString *const AALeaves = @"BAR|STAT|DIV|DIVIDER|SPACER";
static NSString *const AABlockOnly = @"CARD|CALLOUT|COLLAPSE|COLS|COL|TABLE|SAY|SHEET|FIELD|CENTER|DIVIDER|SPACER|PIC|GALLERY";

// Block markup isn't drawn yet: keep the words, drop the block tags (the Android text-only fallback).
static NSString *AAStripBlocks(NSString *s) {
  if (s.length < 5 || [s rangeOfString:@"["].location == NSNotFound) return s;
  static NSRegularExpression *strip;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    strip = AARegex([NSString stringWithFormat:@"\\[/(?:%@)\\]|\\[(?:%@|%@);[^\\]\\n]{0,400}\\]|\\[(?:%@)\\]|\\[(BOX|QUOTE|ALERT)\\](?=[\\s\\S]*?\\[/\\1\\])",
        AAContainers, AAContainers, AALeaves, AABlockOnly]);
  });
  return [strip stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@""];
}

// The app's renderer expects one legacy marker per line: [B][C] -> [BC].
static NSString *AANormalizeLine(NSString *line) {
  static NSRegularExpression *legacy;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ legacy = AARegex(@"\\[([BCIUS]+)\\]"); });
  NSUInteger p = 0, count = 0;
  NSMutableString *letters = [NSMutableString string];
  NSString *upper = line.uppercaseString;
  while (p < line.length) {
    NSTextCheckingResult *m = [legacy firstMatchInString:line options:NSMatchingAnchored range:NSMakeRange(p, line.length - p)];
    if (!m) break;
    NSString *name = AAGroup(m, line, 1).uppercaseString;
    if ([upper rangeOfString:[NSString stringWithFormat:@"[/%@]", name] options:0 range:NSMakeRange(NSMaxRange(m.range), line.length - NSMaxRange(m.range))].location != NSNotFound) break;
    for (NSUInteger i = 0; i < name.length; i++) {
      NSString *c = [name substringWithRange:NSMakeRange(i, 1)];
      if ([letters rangeOfString:c].location == NSNotFound) [letters appendString:c];
    }
    p = NSMaxRange(m.range);
    count++;
  }
  if (!count) return line;
  NSMutableString *out = [NSMutableString stringWithString:@"["];
  for (NSString *c in @[@"B", @"C", @"I", @"U", @"S"])
    if ([letters rangeOfString:c].location != NSNotFound) [out appendString:c];
  [out appendString:@"]"];
  [out appendString:[line substringFromIndex:p]];
  return out;
}
static NSString *AANormalize(NSString *s) {
  NSArray *lines = [s componentsSeparatedByString:@"\n"];
  NSMutableArray *out = [NSMutableArray arrayWithCapacity:lines.count];
  for (NSString *line in lines) [out addObject:AANormalizeLine(line)];
  return [out componentsJoinedByString:@"\n"];
}

#pragma mark - parser

static BOOL AAHasClose(NSString *s, NSUInteger from, NSUInteger to, NSString *name) {
  if (from >= to) return NO;
  return [[s substringWithRange:NSMakeRange(from, to - from)].uppercaseString rangeOfString:[NSString stringWithFormat:@"[/%@]", name.uppercaseString]].location != NSNotFound;
}

static void AAEditAdd(NSMutableArray *edits, NSInteger start, NSInteger end, AAMarkText *text) {
  AAMarkEdit *e = [AAMarkEdit new];
  e.start = start; e.end = end; e.text = text; e.order = edits.count;
  [edits addObject:e];
}
static void AAWrap(NSMutableArray *edits, NSInteger cs, NSInteger ce, NSString *a, NSString *b) {
  AAEditAdd(edits, cs, cs, AAText(a));
  AAEditAdd(edits, ce, ce, AAText(b));
}

static void AAAddSpans(NSMutableArray *marks, NSString *name, NSString *arg, NSString *text, NSInteger cs, NSInteger ce) {
  NSArray *spans = AASpans(name, arg, text);
  if (spans) AAAdd(marks, cs, ce, NO, spans);
}

// roleplay lines: narration, action, dialogue, thought, whisper, shout, ooc, sound, system, scenery
static void AARoleplayLine(NSString *rp, NSInteger cs, NSInteger ce, NSMutableArray *edits, NSMutableArray *marks) {
  if ([rp isEqual:@"N"]) AAAdd(marks, cs, ce, NO, @[@[@"I"], @[@"COLOR", AARGB(0xFFA1A1AA)]]);
  else if ([rp isEqual:@"A"]) AAAdd(marks, cs, ce, NO, @[@[@"I"], @[@"COLOR", AARGB(0xFFC084FC)]]);
  else if ([rp isEqual:@"D"]) { AAAdd(marks, cs, ce, YES, @[@[@"COLOR", AARGB(0xFFF472B6)]]); AAWrap(edits, cs, ce, @"\u201C", @"\u201D"); }
  else if ([rp isEqual:@"T"]) AAAdd(marks, cs, ce, NO, @[@[@"I"], @[@"COLOR", AARGB(0xFF60A5FA)]]);
  else if ([rp isEqual:@"W"]) AAAdd(marks, cs, ce, NO, @[@[@"I"], @[@"RSIZE", @0.85], @[@"COLOR", AARGB(0xFF94A3B8)]]);
  else if ([rp isEqual:@"SH"]) AAAdd(marks, cs, ce, NO, @[@[@"B"], @[@"RSIZE", @1.2], @[@"COLOR", AARGB(0xFFF87171)]]);
  else if ([rp isEqual:@"OOC"]) { AAAdd(marks, cs, ce, YES, @[@[@"RSIZE", @0.85], @[@"COLOR", AARGB(0xFF9CA3AF)]]); AAWrap(edits, cs, ce, @"(( ", @" ))"); }
  else if ([rp isEqual:@"SFX"]) { AAAdd(marks, cs, ce, YES, @[@[@"B"], @[@"I"], @[@"COLOR", AARGB(0xFFFB923C)]]); AAWrap(edits, cs, ce, @"*", @"*"); }
  else if ([rp isEqual:@"SYS"]) { AAAdd(marks, cs, ce, YES, @[@[@"FONT", @"mono"], @[@"COLOR", AARGB(0xFF4ADE80)]]); AAWrap(edits, cs, ce, @"\u27E6 ", @" \u27E7"); }
  else if ([rp isEqual:@"ENV"]) AAAdd(marks, cs, ce, NO, @[@[@"I"], @[@"COLOR", AARGB(0xFF2DD4BF)]]);
}

// Reads a line's prefix tags; returns where the line content starts.
static NSInteger AAPrefix(NSString *s, NSInteger ls, NSInteger le, NSMutableArray *edits, NSMutableArray *marks) {
  NSRegularExpression *re = AAPrefixRegex();
  NSInteger pos = ls, guard = 0, mark = edits.count;
  NSMutableArray<NSArray *> *styles = nil;
  NSString *rp = nil, *gen = nil, *genArg = nil, *frame = nil;
  while (pos < le && guard++ < 8) {
    NSTextCheckingResult *m = [re firstMatchInString:s options:NSMatchingAnchored range:NSMakeRange(pos, le - pos)];
    if (!m) break;
    NSString *legacy = AAGroup(m, s, 1);
    NSInteger mEnd = NSMaxRange(m.range);
    if (legacy) {
      // [B]word[/B] at the start of a line is inline, not a line marker
      if (legacy.length == 1 && [@"BIUS" rangeOfString:legacy.uppercaseString].location != NSNotFound && AAHasClose(s, mEnd, le, legacy)) break;
      pos = mEnd;
      continue;
    }
    NSString *name = AAGroup(m, s, 2).uppercaseString, *arg = AAGroup(m, s, 3);
    if (AAIn(AAStyleList(), name) && AAHasClose(s, mEnd, le, name)) break;
    if (AAIn(AARoleplay, name)) {
      if (rp) break;
      rp = name;
    } else if ([name isEqual:@"FRAME"] || [name isEqual:@"CITE"]) {
      if (frame) break;
      frame = [NSString stringWithFormat:@"%@=%@", name, arg ?: @""];
    } else if ([name isEqual:@"DIV"] || [name isEqual:@"BAR"] || [name isEqual:@"RATING"] || AAIn(AAGenFx, name)) {
      if (gen) break;
      gen = name;
      genArg = arg;
    } else {
      if (!styles) styles = [NSMutableArray array];
      [styles addObject:@[name, arg ?: NSNull.null]];
    }
    AAEditAdd(edits, m.range.location, mEnd, nil);
    pos = mEnd;
  }
  NSInteger cs = pos, ce = le;
  if (ce > cs && [s characterAtIndex:ce - 1] == '\r') ce--;
  if (!styles && !rp && !gen && !frame) return pos;
  // "[N] text": the space after the tags goes away
  while (cs < ce && [s characterAtIndex:cs] == ' ') cs++;
  AAMarkText *made = gen ? AAGenerate(gen, genArg, cs < ce) : nil;
  if (ce <= cs && !made) {
    // tags with nothing after them stay as plain text
    while ((NSInteger)edits.count > mark) [edits removeLastObject];
    return ls;
  }
  if (cs > pos) AAEditAdd(edits, pos, cs, nil);
  if (made) AAEditAdd(edits, cs, cs, made);
  if (ce <= cs) return pos;
  NSString *text = [s substringWithRange:NSMakeRange(cs, ce - cs)];
  for (NSArray *st in styles) {
    NSString *arg = st[1] == NSNull.null ? nil : st[1];
    AAAddSpans(marks, st[0], arg, text, cs, ce);
  }
  if (rp) AARoleplayLine(rp, cs, ce, edits, marks);
  if ([gen isEqual:@"CHAPTER"]) AAAdd(marks, cs, ce, NO, @[@[@"B"], @[@"RSIZE", @1.3], @[@"ALIGN", @(NSTextAlignmentCenter)]]);
  if ([gen isEqual:@"ALERT"]) {
    NSArray *al = AAAlert(AAArgAt(AAArgs(genArg), 0));
    AAAdd(marks, cs, ce, NO, @[@[@"CARD", AARGB(AAAlpha([al[1] unsignedIntValue], 0x30))]]);
  }
  if (frame) {
    NSRange eq = [frame rangeOfString:@"="];
    NSString *fa = [frame substringFromIndex:NSMaxRange(eq)];
    if ([frame hasPrefix:@"CITE"]) {
      NSArray *q = AACite(fa.length ? fa : nil);
      AAEditAdd(edits, cs, cs, q[0]);
      AAEditAdd(edits, ce, ce, q[1]);
      AAAdd(marks, cs, ce, NO, @[@[@"I"]]);
    } else {
      NSArray *fr = AAFrame(fa.length ? fa : nil);
      AAWrap(edits, cs, ce, fr[0], fr[1]);
    }
  }
  return pos;
}

// Moves a span edge across one replacement, the way Android's SpannableStringBuilder does.
static NSInteger AAShift(NSInteger p, NSInteger a, NSInteger b, NSInteger len, BOOL isStart, BOOL inclusive) {
  if (p >= b) p -= b - a;
  else if (p > a) p = a;
  if (p > a) return p + len;
  if (p == a && len) {
    if (isStart) return inclusive ? p : p + len;
    return inclusive ? p + len : p;
  }
  return p;
}

AAMarked *AAMarkParse(NSString *source) {
  AAMarked *result = [AAMarked new];
  result.text = source ?: @"";
  result.spans = @[];
  if (!source.length) return result;
  @try {
    NSString *s = AAFancy(AANormalize(AAStripBlocks(source)));
    result.text = s;
    if ([s rangeOfString:@"["].location == NSNotFound) return result;
    NSInteger n = s.length;
    NSMutableArray<AAMarkEdit *> *edits = [NSMutableArray array];
    NSMutableArray<AAMarkSpan *> *marks = [NSMutableArray array];

    // line prefixes: [start, end, content start]
    NSMutableArray<NSArray<NSNumber *> *> *lines = [NSMutableArray array];
    NSInteger ls = 0;
    while (ls <= n) {
      NSInteger le = [s rangeOfString:@"\n" options:0 range:NSMakeRange(ls, n - ls)].location;
      if (le == NSNotFound) le = n;
      [lines addObject:@[@(ls), @(le), @(AAPrefix(s, ls, le, edits, marks))]];
      ls = le + 1;
    }

    // inline pairs
    NSMutableArray<NSDictionary *> *open = [NSMutableArray array];
    __block NSUInteger li = 0;
    __block NSInteger count = 0;
    NSArray<NSTextCheckingResult *> *tags = [AATagRegex() matchesInString:s options:0 range:NSMakeRange(0, n)];
    for (NSTextCheckingResult *m in tags) {
      if (count >= AAMaxTags) break;
      NSInteger st = m.range.location, mEnd = NSMaxRange(m.range);
      while (li < lines.count - 1 && st > lines[li][1].integerValue) li++;
      if (st < lines[li][2].integerValue) continue;
      if (st > 0 && [s characterAtIndex:st - 1] == '\\') {
        // at a line start the old [BCIUS] pass would still read it, so an invisible char stays there
        BOOL lineStart = st - 1 == 0 || [s characterAtIndex:st - 2] == '\n';
        AAEditAdd(edits, st - 1, st, lineStart ? AAText(@"\u200B") : nil);
        continue;
      }
      count++;
      NSString *name = AAGroup(m, s, 2).uppercaseString;
      if (![m rangeAtIndex:1].length) {
        if (open.count < AAMaxOpen) [open insertObject:@{@"start": @(st), @"end": @(mEnd), @"name": name, @"arg": AAGroup(m, s, 3) ?: NSNull.null, @"line": @(li)} atIndex:0];
        continue;
      }
      NSDictionary *o = nil;
      for (NSDictionary *t in open) if ([t[@"name"] isEqual:name]) { o = t; break; }
      if (!o) continue;
      // the one-letter tags pair only inside one line so old [B] titles stay what they were
      if (name.length == 1 && [o[@"line"] unsignedIntegerValue] != li) continue;
      while (open.count) {
        NSDictionary *top = open.firstObject;
        [open removeObjectAtIndex:0];
        if (top == o) break;
      }
      NSInteger oEnd = [o[@"end"] integerValue];
      NSString *arg = o[@"arg"] == NSNull.null ? nil : o[@"arg"];
      if (st > oEnd) AAAddSpans(marks, name, arg, [s substringWithRange:NSMakeRange(oEnd, st - oEnd)], oEnd, st);
      AAEditAdd(edits, [o[@"start"] integerValue], oEnd, nil);
      AAEditAdd(edits, st, mEnd, nil);
    }
    if (!edits.count && !marks.count) return result;

    // later edits first; at the same spot a deletion goes before an insertion; otherwise stable
    NSArray *ordered = [edits sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(AAMarkEdit *a, AAMarkEdit *b) {
      if (a.start != b.start) return a.start > b.start ? NSOrderedAscending : NSOrderedDescending;
      BOOL da = a.end > a.start, db = b.end > b.start;
      if (da != db) return da ? NSOrderedAscending : NSOrderedDescending;
      return NSOrderedSame;
    }];
    NSMutableString *out = [s mutableCopy];
    for (AAMarkEdit *e in ordered) {
      NSString *insert = e.text.string ?: @"";
      NSInteger len = insert.length;
      for (AAMarkSpan *k in marks) {
        k.start = AAShift(k.start, e.start, e.end, len, YES, k.inclusive);
        k.end = AAShift(k.end, e.start, e.end, len, NO, k.inclusive);
      }
      [out replaceCharactersInRange:NSMakeRange(e.start, e.end - e.start) withString:insert];
      for (AAMarkSpan *k in e.text.spans) [marks addObject:AASpan(e.start + k.start, e.start + k.end, k.kind, k.value, NO)];
    }
    NSMutableArray *kept = [NSMutableArray array];
    for (AAMarkSpan *k in marks) if (k.end > k.start && k.start >= 0 && k.end <= (NSInteger)out.length) [kept addObject:k];
    result.text = out;
    result.spans = kept;
  } @catch (NSException *e) {
    result.text = source;
    result.spans = @[];
  }
  return result;
}

NSString *AAMarkStrip(NSString *source) {
  if (!source.length || [source rangeOfString:@"["].location == NSNotFound) return source;
  @try {
    static NSRegularExpression *spoiler, *open, *tag;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      spoiler = AARegex(@"\\[(SPOILER|SECRET)\\][\\s\\S]*?\\[/\\1\\]");
      open = AARegex(@"\\[(B|I|U|S)\\](?=[^\\n]*\\[/\\1\\])");
      tag = AARegex([NSString stringWithFormat:@"\\[/(?:B|I|U|S)\\]|\\[/?(?:SPOILER|%@|%@|%@)%@\\]", AAStyleList(), AALineList(), AARoleplay, AAArg]);
    });
    NSString *s = AAFancy(AAStripBlocks(source));
    s = [spoiler stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@"\u2022\u2022\u2022"];
    s = [open stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@""];
    return [tag stringByReplacingMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@""];
  } @catch (NSException *e) {
    return source;
  }
}
