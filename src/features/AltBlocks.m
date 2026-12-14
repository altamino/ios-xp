#import "AltBlocks.h"
#import "AltMark.h"
#import <CoreText/CoreText.h>
#import <os/lock.h>
#include <xlocale.h>
#include <math.h>

// Port of AltBlocks.java (Android). Layout follows the Android LinearLayout tree one to one:
// every size in dp is a point here, paddings/margins/weights are the same, colors are ARGB
// ints mixed the same way. Drawing is recorded as ops during layout, then replayed.

NSAttributedStringKey const AABlockActionAttributeName = @"AABlockAction";

typedef uint32_t AAC; // ARGB like Android ints

static NSString *const AABContainers = @"BOX|CARD|CALLOUT|ALERT|QUOTE|COLLAPSE|COLS|COL|TABLE|SAY|SHEET|FIELD|CENTER|PIC|GALLERY";
static NSString *const AABLeaves = @"BAR|STAT|DIV|DIVIDER|SPACER";
static NSString *const AABBlockOnly = @"CARD|CALLOUT|COLLAPSE|COLS|COL|TABLE|SAY|SHEET|FIELD|CENTER|DIVIDER|SPACER|PIC|GALLERY";
static const NSInteger AABMaxNodes = 400, AABMaxDepth = 10;

#pragma mark - node

@interface AABlockNode ()
@property(nonatomic, copy, readwrite, nullable) NSString *name;
@property(nonatomic, copy, readwrite) NSDictionary<NSString *, NSString *> *attrs;
@property(nonatomic, strong) NSMutableArray<AABlockNode *> *kids;
@property(nonatomic, copy, readwrite, nullable) NSString *text;
@property(nonatomic, copy, readwrite) NSString *nodeId;
@property(nonatomic, readwrite) NSInteger start, end;
@end

@implementation AABlockNode
- (instancetype)init {
  if ((self = [super init])) {
    _attrs = @{};
    _kids = [NSMutableArray array];
    _nodeId = @"";
  }
  return self;
}
- (NSArray<AABlockNode *> *)children { return _kids; }
- (NSString *)description {
  if (!_name) return [NSString stringWithFormat:@"<text %@>", _text];
  return [NSString stringWithFormat:@"<%@ %@ %@ %@>", _name, _nodeId, _attrs, _kids];
}
@end

@implementation AABlockEnv
- (instancetype)init {
  if ((self = [super init])) {
    _scale = 3;
    _openSections = [NSMutableSet set];
  }
  return self;
}
@end

#pragma mark - small helpers

static BOOL AABIn(NSString *list, NSString *name) {
  for (NSString *x in [list componentsSeparatedByString:@"|"]) if ([x isEqualToString:name]) return YES;
  return NO;
}

// Java String.trim(): chars <= ' ' at both ends
static NSString *AABJTrim(NSString *s) {
  NSInteger a = 0, b = s.length;
  while (a < b && [s characterAtIndex:a] <= ' ') a++;
  while (b > a && [s characterAtIndex:b - 1] <= ' ') b--;
  return (a == 0 && b == (NSInteger)s.length) ? s : [s substringWithRange:NSMakeRange(a, b - a)];
}

// AltBlocks.trimEdges: leading line breaks, trailing line breaks and spaces
static NSString *AABTrimEdges(NSString *s) {
  NSInteger a = 0, b = s.length;
  while (a < b && ([s characterAtIndex:a] == '\n' || [s characterAtIndex:a] == '\r')) a++;
  while (b > a) {
    unichar c = [s characterAtIndex:b - 1];
    if (c != '\n' && c != '\r' && c != ' ') break;
    b--;
  }
  return [s substringWithRange:NSMakeRange(a, b - a)];
}

// ASCII-only case-insensitive name, like Java's CASE_INSENSITIVE without UNICODE_CASE
static NSString *AABCI(NSString *alts) {
  NSMutableString *b = [NSMutableString string];
  for (NSUInteger i = 0; i < alts.length; i++) {
    unichar c = [alts characterAtIndex:i];
    if (c >= 'A' && c <= 'Z') [b appendFormat:@"[%C%C]", c, (unichar)(c + 32)];
    else [b appendFormat:@"%C", c];
  }
  return b;
}

static NSRegularExpression *AABRegex(NSString *p) {
  return [NSRegularExpression regularExpressionWithPattern:p options:0 error:nil];
}
static NSRegularExpression *AABTagRe(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    r = AABRegex([NSString stringWithFormat:@"\\[(/?)(%@|%@)(;[^\\]\\n]{0,400})?\\]", AABCI(AABContainers), AABCI(AABLeaves)]);
  });
  return r;
}
static NSRegularExpression *AABImgRe(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ r = AABRegex(@"\\[[Ii][Mm][Gg]=(.{1,10}?)\\]"); });
  return r;
}
static NSRegularExpression *AABStripRe(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSMutableArray *paired = [NSMutableArray array];
    for (NSString *n in @[@"BOX", @"QUOTE", @"ALERT"])
      [paired addObject:[NSString stringWithFormat:@"\\[%@\\](?=[\\s\\S]*?\\[/%@\\])", AABCI(n), AABCI(n)]];
    r = AABRegex([NSString stringWithFormat:@"\\[/(?:%@)\\]|\\[(?:%@|%@);[^\\]\\n]{0,400}\\]|\\[(?:%@)\\]|%@",
                  AABCI(AABContainers), AABCI(AABContainers), AABCI(AABLeaves), AABCI(AABBlockOnly),
                  [paired componentsJoinedByString:@"|"]]);
  });
  return r;
}

// AltBlocks.num: Float.parseFloat after dropping "dp", "px", "%"
static CGFloat AABNum(NSString *s, CGFloat def) {
  if (!s) return def;
  NSString *t = AABJTrim([[[s stringByReplacingOccurrencesOfString:@"dp" withString:@""]
      stringByReplacingOccurrencesOfString:@"px" withString:@""] stringByReplacingOccurrencesOfString:@"%" withString:@""]);
  if (!t.length || t.length > 64) return def;
  // Java accepts a trailing f/F/d/D type suffix
  unichar last = [t characterAtIndex:t.length - 1];
  if (last == 'f' || last == 'F' || last == 'd' || last == 'D') t = [t substringToIndex:t.length - 1];
  const char *cs = t.UTF8String;
  if (!cs || !*cs) return def;
  for (const char *p = cs; *p; p++)
    if (!((*p >= '0' && *p <= '9') || *p == '.' || *p == '-' || *p == '+' || *p == 'e' || *p == 'E')) return def;
  static locale_t posix;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ posix = newlocale(LC_ALL_MASK, "C", NULL); });
  char *end = NULL;
  double v = strtod_l(cs, &end, posix);
  if (end == cs || *end != 0 || !isfinite(v)) return def;
  return (CGFloat)(float)v;
}
static CGFloat AABClamp(CGFloat v, CGFloat a, CGFloat b) { return MAX(a, MIN(b, v)); }
// AltBlocks.trim(float)
static NSString *AABTrimNum(CGFloat v) {
  float f = (float)v;
  if (f == (float)(int)f) return [NSString stringWithFormat:@"%d", (int)f];
  float r = roundf(f * 10) / 10.f;
  return [NSString stringWithFormat:@"%.1f", r];
}

static CGFloat AABLum(AAC c) {
  return (((c >> 16) & 0xFF) * 0.299 + ((c >> 8) & 0xFF) * 0.587 + (c & 0xFF) * 0.114) / 255.0;
}
static AAC AABWA(AAC c, uint32_t a) { return (c & 0x00FFFFFF) | (a << 24); }
static AAC AABMix(AAC a, AAC b) {
  uint32_t r = (((a >> 16) & 0xFF) + ((b >> 16) & 0xFF)) / 2;
  uint32_t g = (((a >> 8) & 0xFF) + ((b >> 8) & 0xFF)) / 2;
  uint32_t bl = ((a & 0xFF) + (b & 0xFF)) / 2;
  return 0xFF000000u | (r << 16) | (g << 8) | bl;
}
static AAC AABLerp(NSArray<NSNumber *> *cs, CGFloat t) {
  if (cs.count == 1) return cs[0].unsignedIntValue;
  t = MAX(0, MIN(1, t)) * (cs.count - 1);
  NSInteger i = MIN((NSInteger)cs.count - 2, (NSInteger)t);
  CGFloat f = t - i;
  AAC a = cs[i].unsignedIntValue, b = cs[i + 1].unsignedIntValue;
  uint32_t r = (uint32_t)(((a >> 16) & 0xFF) * (1 - f) + ((b >> 16) & 0xFF) * f);
  uint32_t g = (uint32_t)(((a >> 8) & 0xFF) * (1 - f) + ((b >> 8) & 0xFF) * f);
  uint32_t bl = (uint32_t)((a & 0xFF) * (1 - f) + (b & 0xFF) * f);
  return 0xFF000000u | (r << 16) | (g << 8) | bl;
}
static UIColor *AABUI(AAC c) {
  return [UIColor colorWithRed:((c >> 16) & 0xFF) / 255.0 green:((c >> 8) & 0xFF) / 255.0 blue:(c & 0xFF) / 255.0 alpha:((c >> 24) & 0xFF) / 255.0];
}
static BOOL AABFromUI(UIColor *u, AAC *out) {
  CGFloat r, g, b, a;
  if (!u || ![u getRed:&r green:&g blue:&b alpha:&a]) return NO;
  r = MAX(0, MIN(1, r)); g = MAX(0, MIN(1, g)); b = MAX(0, MIN(1, b)); a = MAX(0, MIN(1, a));
  *out = ((uint32_t)lround(a * 255) << 24) | ((uint32_t)lround(r * 255) << 16) | ((uint32_t)lround(g * 255) << 8) | (uint32_t)lround(b * 255);
  return YES;
}

// AltMark.color
static NSNumber *AABColor(NSString *arg) {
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
  NSString *a = AABJTrim(arg).lowercaseString;
  NSString *named = names[a];
  if (named) return @(0xFF000000u | (uint32_t)strtoul(named.UTF8String, NULL, 16));
  if ([a hasPrefix:@"#"]) a = [a substringFromIndex:1];
  if (a.length != 3 && a.length != 6 && a.length != 8) return nil;
  for (NSUInteger i = 0; i < a.length; i++) {
    unichar c = [a characterAtIndex:i];
    if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return nil;
  }
  uint32_t v = (uint32_t)strtoul(a.UTF8String, NULL, 16);
  if (a.length == 3) {
    uint32_t r = (v >> 8) & 0xF, g = (v >> 4) & 0xF, b = v & 0xF;
    return @(0xFF000000u | (r * 17 << 16) | (g * 17 << 8) | b * 17);
  }
  if (a.length == 6) return @(0xFF000000u | v);
  return @(v);
}
static AAC AABCol(NSString *s, AAC def) {
  NSNumber *c = AABColor(s);
  return c ? c.unsignedIntValue : def;
}
// AltMarkFx.preset
static NSString *AABPreset(NSString *arg) {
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
  return presets[AABJTrim(arg).lowercaseString] ?: arg;
}
// Ctx.colors: a color, a list "a,b" / "a/b" or a preset; at most 6
static NSArray<NSNumber *> *AABColors(NSString *s) {
  if (!s) return nil;
  NSString *v = AABPreset(AABJTrim(s));
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *p in [v componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",/"]]) {
    NSNumber *c = AABColor(AABJTrim(p));
    if (c && out.count < 6) [out addObject:c];
  }
  return out.count ? out : nil;
}

static NSString *AABA(AABlockNode *n, NSString *k) { return n.attrs[k]; }
static NSString *AABAD(AABlockNode *n, NSString *k, NSString *def) {
  NSString *v = n.attrs[k];
  return v.length ? v : def;
}

#pragma mark - parsing

static NSDictionary<NSString *, NSString *> *AABAttrs(NSString *raw) {
  NSMutableDictionary *m = [NSMutableDictionary dictionary];
  if (!raw || raw.length < 2) return m;
  NSString *s = [raw substringFromIndex:1];
  NSInteger i = 0, n = s.length;
  NSLocale *us = [NSLocale localeWithLocaleIdentifier:@"en_US"];
  while (i < n) {
    while (i < n && ([s characterAtIndex:i] == ';' || [s characterAtIndex:i] == ' ')) i++;
    NSInteger k = i;
    while (i < n && [s characterAtIndex:i] != '=' && [s characterAtIndex:i] != ';') i++;
    NSString *key = [AABJTrim([s substringWithRange:NSMakeRange(k, i - k)]) lowercaseStringWithLocale:us];
    NSString *val = @"";
    if (i < n && [s characterAtIndex:i] == '=') {
      i++;
      while (i < n && [s characterAtIndex:i] == ' ') i++;
      unichar c = i < n ? [s characterAtIndex:i] : 0;
      if (i < n && (c == '"' || c == '\'' || c == 0x201C)) {
        unichar q = c == 0x201C ? 0x201D : c;
        NSInteger e = i + 1;
        while (e < n && [s characterAtIndex:e] != q) e++;
        val = [s substringWithRange:NSMakeRange(i + 1, e - i - 1)];
        i = MIN(n, e + 1);
      } else {
        NSInteger e = i;
        while (e < n && [s characterAtIndex:e] != ';') e++;
        val = AABJTrim([s substringWithRange:NSMakeRange(i, e - i)]);
        i = e;
      }
    }
    if (key.length > 0 && key.length < 20 && m.count < 24) m[key] = val;
  }
  return m;
}

static void AABAddText(AABlockNode *parent, NSString *s, NSInteger from, NSInteger to) {
  if (to <= from) return;
  NSInteger a = from, b = to;
  // one line break hugging a block tag belongs to the tag
  if (b - a >= 2 && [s characterAtIndex:a] == '\r' && [s characterAtIndex:a + 1] == '\n') a += 2;
  else if (b - a >= 1 && [s characterAtIndex:a] == '\n') a += 1;
  if (b - a >= 2 && [s characterAtIndex:b - 2] == '\r' && [s characterAtIndex:b - 1] == '\n') b -= 2;
  else if (b - a >= 1 && [s characterAtIndex:b - 1] == '\n') b -= 1;
  if (b <= a) return;
  NSString *t = [s substringWithRange:NSMakeRange(a, b - a)];
  if (!AABJTrim(t).length) return;
  AABlockNode *n = [AABlockNode new];
  n.text = t;
  [parent.kids addObject:n];
}

static uint32_t AABHash(NSString *s) {
  uint32_t h = 2166136261u;
  NSUInteger n = s.length;
  unichar buf[256];
  for (NSUInteger at = 0; at < n; at += 256) {
    NSUInteger len = MIN(256, n - at);
    [s getCharacters:buf range:NSMakeRange(at, len)];
    for (NSUInteger i = 0; i < len; i++) { h ^= buf[i]; h *= 16777619u; }
  }
  return h;
}

static BOOL AABHasCloser(NSString *s, NSString *name, NSInteger from) {
  if (from >= (NSInteger)s.length) return NO;
  NSString *closer = [NSString stringWithFormat:@"[/%@]", name];
  return [s rangeOfString:closer options:NSCaseInsensitiveSearch | NSLiteralSearch range:NSMakeRange(from, s.length - from)].location != NSNotFound;
}

static AABlockNode *AABBuild(NSString *s) {
  AABlockNode *root = [AABlockNode new];
  root.name = @"ROOT";
  NSMutableArray<AABlockNode *> *stack = [NSMutableArray arrayWithObject:root];
  __block NSInteger last = 0, count = 0;
  __block BOOL any = NO;
  uint32_t hash = AABHash(s);
  [AABTagRe() enumerateMatchesInString:s options:0 range:NSMakeRange(0, s.length) usingBlock:^(NSTextCheckingResult *m, NSMatchingFlags f, BOOL *stop) {
    if (count >= AABMaxNodes) { *stop = YES; return; }
    NSRange g3 = [m rangeAtIndex:3];
    BOOL semi = g3.location != NSNotFound;
    if (semi && g3.length > 401) return; // Java counts UTF-16 units, ICU code points
    BOOL close = [m rangeAtIndex:1].length > 0;
    NSString *name = [s substringWithRange:[m rangeAtIndex:2]].uppercaseString;
    NSInteger ms = m.range.location, me = NSMaxRange(m.range);
    AABlockNode *top = stack.lastObject;
    if (close) {
      NSInteger at = -1;
      for (NSInteger i = (NSInteger)stack.count - 1; i > 0; i--)
        if ([stack[i].name isEqualToString:name]) { at = i; break; }
      if (at < 0) return; // stray closer stays as text
      AABAddText(top, s, last, ms);
      while ((NSInteger)stack.count > at) {
        stack.lastObject.end = me;
        [stack removeLastObject];
      }
      last = me;
      return;
    }
    BOOL container = AABIn(AABContainers, name);
    if (!semi && !AABIn(AABBlockOnly, name)) {
      // bare shared tags are native containers only when explicitly closed;
      // unpaired legacy prefixes and [DIV] keep their old meaning
      if (!container) return;
      if (!AABHasCloser(s, name, me)) return;
    }
    if (container) {
      if (!AABHasCloser(s, name, me)) {
        // [FIELD;label=..;value=..] works without a closing tag
        if (!([name isEqualToString:@"FIELD"] && semi)) return;
        container = NO;
      }
      if ((NSInteger)stack.count > AABMaxDepth) return;
    }
    AABAddText(top, s, last, ms);
    AABlockNode *n = [AABlockNode new];
    n.name = name;
    n.attrs = AABAttrs(semi ? [s substringWithRange:g3] : nil);
    n.nodeId = [NSString stringWithFormat:@"%08x:%ld", hash, (long)++count];
    n.start = ms;
    n.end = me;
    [top.kids addObject:n];
    any = YES;
    if (container) [stack addObject:n];
    last = me;
  }];
  if (!any) return nil;
  AABAddText(stack.lastObject, s, last, s.length);
  return root;
}

static os_unfair_lock AABCacheLock = OS_UNFAIR_LOCK_INIT;

AABlockNode *AABlocksParse(NSString *s) {
  if (![s isKindOfClass:NSString.class] || s.length < 5 || [s rangeOfString:@"["].location == NSNotFound) return nil;
  static NSMutableDictionary<NSString *, id> *cache;
  static NSMutableArray<NSString *> *order;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    cache = [NSMutableDictionary dictionary];
    order = [NSMutableArray array];
  });
  os_unfair_lock_lock(&AABCacheLock);
  id hit = cache[s];
  if (hit) {
    NSUInteger i = [order indexOfObject:s];
    if (i != NSNotFound) {
      NSString *key = order[i];
      [order removeObjectAtIndex:i];
      [order addObject:key];
    }
  }
  os_unfair_lock_unlock(&AABCacheLock);
  if (hit) return hit == NSNull.null ? nil : hit;
  AABlockNode *root = nil;
  @try {
    root = AABBuild(s);
  } @catch (NSException *e) {
    root = nil;
  }
  NSString *key = [s copy];
  os_unfair_lock_lock(&AABCacheLock);
  if (!cache[key]) [order addObject:key];
  cache[key] = root ?: (id)NSNull.null;
  while (order.count > 48) {
    [cache removeObjectForKey:order.firstObject];
    [order removeObjectAtIndex:0];
  }
  os_unfair_lock_unlock(&AABCacheLock);
  return root;
}

BOOL AABlocksHasMarkup(NSString *s) {
  if (![s isKindOfClass:NSString.class] || s.length < 5 || [s rangeOfString:@"["].location == NSNotFound) return NO;
  return [AABStripRe() firstMatchInString:s options:0 range:NSMakeRange(0, s.length)] != nil;
}

NSArray *AABlocksSplit(NSString *content) {
  if (![content isKindOfClass:NSString.class] || !content.length) return @[];
  AABlockNode *root = AABlocksParse(content);
  if (!root) return @[content];
  NSMutableArray *out = [NSMutableArray array];
  for (AABlockNode *k in root.children) {
    if (k.name) {
      [out addObject:k];
      continue;
    }
    // what Android's TextView would show for this piece
    NSString *t = AABTrimEdges(k.text);
    if (AABJTrim(t).length) [out addObject:t];
  }
  return out;
}

AABlockNode *AABlockTextNode(NSString *text) {
  AABlockNode *n = [AABlockNode new];
  n.text = text ?: @"";
  return n;
}

static void AABRefs(AABlockNode *n, NSMutableArray *out, NSMutableSet *seen) {
  if (!n.name) {
    NSString *t = n.text ?: @"";
    for (NSTextCheckingResult *m in [AABImgRe() matchesInString:t options:0 range:NSMakeRange(0, t.length)]) {
      NSString *ref = [t substringWithRange:[m rangeAtIndex:1]];
      if (![seen containsObject:ref]) {
        [seen addObject:ref];
        [out addObject:ref];
      }
    }
    return;
  }
  for (AABlockNode *k in n.children) AABRefs(k, out, seen);
}

NSArray<NSString *> *AABlockImageRefs(id node) {
  if (![node isKindOfClass:AABlockNode.class]) return @[];
  NSMutableArray *out = [NSMutableArray array];
  AABRefs(node, out, [NSMutableSet set]);
  return out;
}

#pragma mark - default text

static NSRegularExpression *AABLegacyRe(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ r = AABRegex(@"\\[([BCIUSbcius]+)\\]"); });
  return r;
}

static UIFont *AABTraits(UIFont *font, UIFontDescriptorSymbolicTraits traits) {
  UIFontDescriptor *d = [font.fontDescriptor fontDescriptorWithSymbolicTraits:font.fontDescriptor.symbolicTraits | traits];
  if (d) return [UIFont fontWithDescriptor:d size:font.pointSize];
  if (traits & UIFontDescriptorTraitBold) return [UIFont boldSystemFontOfSize:font.pointSize];
  return [UIFont italicSystemFontOfSize:font.pointSize];
}

static void AABMarkActions(NSMutableAttributedString *out, NSString *raw) {
  static NSRegularExpression *copy, *note;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    copy = AABRegex(@"\\[[Cc][Oo][Pp][Yy]\\]([\\s\\S]*?)\\[/[Cc][Oo][Pp][Yy]\\]");
    note = AABRegex(@"\\[[Nn][Oo][Tt][Ee]=([^\\[\\]\\n]{1,80})\\]([\\s\\S]*?)\\[/[Nn][Oo][Tt][Ee]\\]");
  });
  NSString *shown = out.string;
  for (NSRegularExpression *re in @[copy, note]) {
    NSUInteger from = 0;
    for (NSTextCheckingResult *m in [re matchesInString:raw options:0 range:NSMakeRange(0, raw.length)]) {
      BOOL isCopy = re == copy;
      NSString *body = [raw substringWithRange:[m rangeAtIndex:isCopy ? 1 : 2]];
      NSString *visible = AAMarkStrip(body) ?: body;
      if (!visible.length || from >= shown.length) continue;
      NSRange r = [shown rangeOfString:visible options:0 range:NSMakeRange(from, shown.length - from)];
      if (r.location == NSNotFound) continue;
      NSString *action = isCopy ? [@"copy:" stringByAppendingString:visible]
                                : [@"note:" stringByAppendingString:[raw substringWithRange:[m rangeAtIndex:1]]];
      [out addAttribute:AABlockActionAttributeName value:action range:r];
      from = NSMaxRange(r);
    }
  }
}

NSAttributedString *AABlockDefaultText(NSString *raw, UIFont *font, UIColor *color) {
  font = font ?: [UIFont systemFontOfSize:15];
  color = color ?: UIColor.blackColor;
  raw = raw ?: @"";
  AAMarked *marked = nil;
  @try {
    marked = AAMarkParse(raw);
  } @catch (NSException *e) {
    marked = nil;
  }
  NSString *text = marked.text ?: raw;
  NSMutableAttributedString *out = [NSMutableAttributedString new];
  // the old line markers ([B] bold and bigger, [C] centered, [I], [U], [S]) the app's renderer would handle
  NSArray<NSString *> *lines = [text componentsSeparatedByString:@"\n"];
  for (NSUInteger i = 0; i < lines.count; i++) {
    NSString *line = lines[i];
    NSString *flags = @"";
    NSTextCheckingResult *m = [AABLegacyRe() firstMatchInString:line options:NSMatchingAnchored range:NSMakeRange(0, line.length)];
    if (m) {
      flags = [line substringWithRange:[m rangeAtIndex:1]].uppercaseString;
      line = [line substringFromIndex:NSMaxRange(m.range)];
    }
    UIFont *f = font;
    if ([flags containsString:@"B"]) f = AABTraits([font fontWithSize:font.pointSize * 1.15], UIFontDescriptorTraitBold);
    if ([flags containsString:@"I"]) f = AABTraits(f, UIFontDescriptorTraitItalic);
    NSMutableDictionary *attrs = [@{NSFontAttributeName: f, NSForegroundColorAttributeName: color} mutableCopy];
    if ([flags containsString:@"U"]) attrs[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
    if ([flags containsString:@"S"]) attrs[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
    if ([flags containsString:@"C"]) {
      NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
      p.alignment = NSTextAlignmentCenter;
      attrs[NSParagraphStyleAttributeName] = p;
    }
    NSString *piece = i + 1 < lines.count ? [line stringByAppendingString:@"\n"] : line;
    [out appendAttributedString:[[NSAttributedString alloc] initWithString:piece attributes:attrs]];
  }
  // links
  static NSDataDetector *links;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ links = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil]; });
  CGFloat r = 0, g = 0, b = 0, a = 1;
  [color getRed:&r green:&g blue:&b alpha:&a];
  BOOL darkTheme = (r * 0.299 + g * 0.587 + b * 0.114) > 0.6;
  UIColor *linkColor = darkTheme ? AABUI(0xFF7CB8FF) : AABUI(0xFF1E88E5);
  NSString *shown = out.string;
  for (NSTextCheckingResult *m in [links matchesInString:shown options:0 range:NSMakeRange(0, shown.length)]) {
    if (!m.URL) continue;
    [out addAttribute:NSForegroundColorAttributeName value:linkColor range:m.range];
    [out addAttribute:AABlockActionAttributeName value:[@"link:" stringByAppendingString:m.URL.absoluteString] range:m.range];
  }
  if (marked.spans.count) {
    @try {
      AAMarkApply(out, marked, color);
    } @catch (NSException *e) {
    }
  }
  AABMarkActions(out, raw);
  return out;
}

#pragma mark - text layout

@interface AABText : NSObject {
 @public
  NSTextStorage *storage;
  NSLayoutManager *lm;
  NSTextContainer *tc;
  NSRange glyphs;
  CGFloat w, h, used; // container width, height, used width
}
@end
@implementation AABText
@end

typedef void (^AABOp)(CGContextRef g);

enum { AABBold = 1, AABSerif = 2, AABCenter = 4, AABRight = 8 };
typedef struct {
  CGFloat size;
  int flags;
} AABTS;
static AABTS AABTSMake(CGFloat size, int flags) {
  AABTS t = {size, flags};
  return t;
}

@interface AABCtx : NSObject {
 @public
  AABlockEnv *env;
  BOOL dark;
  AAC text, sub, pageBg;
  CGFloat scale, screen;
  NSMutableArray<AABOp> *rec;
  NSMutableArray<NSArray *> *hits;
  NSSet<NSString *> *open;
  NSMutableDictionary<NSString *, NSAttributedString *> *styled;
}
@end
@implementation AABCtx
@end

static CGFloat AABPx(AABCtx *c, CGFloat v) { return round(v * c->scale) / c->scale; }
static CGFloat AABUp(AABCtx *c, CGFloat v) { return ceil(v * c->scale - 0.001) / c->scale; }
// Android's Math.max(1, dp(0.5f)) line
static CGFloat AABHair(AABCtx *c) { return MAX(1, round(0.5 * c->scale)) / c->scale; }

static UIFont *AABFont(AABCtx *c, CGFloat size, BOOL bold) {
  UIFont *base = c->env.baseFont;
  UIFont *f = base ? [base fontWithSize:size] : [UIFont systemFontOfSize:size];
  if (bold) f = base ? AABTraits(f, UIFontDescriptorTraitBold) : [UIFont boldSystemFontOfSize:size];
  return f;
}
static UIFont *AABSerifItalic(CGFloat size) {
  UIFontDescriptor *d = [UIFont systemFontOfSize:size].fontDescriptor;
  if (@available(iOS 13.0, *)) {
    UIFontDescriptor *serif = [d fontDescriptorWithDesign:UIFontDescriptorSystemDesignSerif];
    if (serif) {
      UIFontDescriptor *it = [serif fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic];
      return [UIFont fontWithDescriptor:it ?: serif size:size];
    }
  }
  return [UIFont fontWithName:@"Georgia-Italic" size:size] ?: [UIFont italicSystemFontOfSize:size];
}
static UIFont *AABSerifBold(CGFloat size) {
  UIFontDescriptor *d = [UIFont boldSystemFontOfSize:size].fontDescriptor;
  if (@available(iOS 13.0, *)) {
    UIFontDescriptor *serif = [d fontDescriptorWithDesign:UIFontDescriptorSystemDesignSerif];
    if (serif) return [UIFont fontWithDescriptor:serif size:size];
  }
  return [UIFont fontWithName:@"Georgia-Bold" size:size] ?: [UIFont boldSystemFontOfSize:size];
}

static AABText *AABLay(AABCtx *c, NSAttributedString *s, CGFloat width, UIFont *font) {
  AABText *t = [AABText new];
  t->w = MAX(1, width);
  t->storage = [[NSTextStorage alloc] initWithAttributedString:s ?: [NSAttributedString new]];
  // AltMark's effect drawing (line cards, long gradients, blur) when it's there
  Class lmClass = NSClassFromString(@"AAFxLayoutManager") ?: NSLayoutManager.class;
  t->lm = [lmClass new];
  t->lm.usesFontLeading = YES;
  t->tc = [[NSTextContainer alloc] initWithSize:CGSizeMake(t->w, CGFLOAT_MAX)];
  t->tc.lineFragmentPadding = 0;
  [t->lm addTextContainer:t->tc];
  [t->storage addLayoutManager:t->lm];
  t->glyphs = [t->lm glyphRangeForTextContainer:t->tc];
  CGRect used = [t->lm usedRectForTextContainer:t->tc];
  if (!t->storage.length) {
    // an empty Android TextView is still one line tall
    t->h = AABUp(c, font.lineHeight);
    t->used = 0;
  } else {
    t->h = AABUp(c, used.size.height);
    t->used = MIN(t->w, AABUp(c, CGRectGetMaxX(used)));
  }
  return t;
}

static void AABOpAdd(AABCtx *c, AABOp op) {
  if (c->rec) [c->rec addObject:op];
}

static void AABDrawText(AABCtx *c, AABText *t, CGFloat x, CGFloat y, BOOL hit) {
  if (c->rec) {
    [c->rec addObject:^(CGContextRef g) {
      [t->lm drawBackgroundForGlyphRange:t->glyphs atPoint:CGPointMake(x, y)];
      [t->lm drawGlyphsForGlyphRange:t->glyphs atPoint:CGPointMake(x, y)];
    }];
  }
  if (hit && c->hits) [c->hits addObject:@[[NSValue valueWithCGRect:CGRectMake(x, y, t->w, t->h)], t, [NSValue valueWithCGPoint:CGPointMake(x, y)]]];
}

// Ctx.plain: text as is, no markup
static AABText *AABPlain(AABCtx *c, NSString *s, AAC color, CGFloat size, BOOL bold, CGFloat width, NSTextAlignment align, CGFloat kern) {
  UIFont *f = AABFont(c, size, bold);
  NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
  p.alignment = align;
  NSMutableDictionary *a = [@{NSFontAttributeName: f, NSForegroundColorAttributeName: AABUI(color), NSParagraphStyleAttributeName: p} mutableCopy];
  if (kern) a[NSKernAttributeName] = @(kern);
  return AABLay(c, [[NSAttributedString alloc] initWithString:s ?: @"" attributes:a], width, f);
}

// Spoilers and secrets inside blocks: each run becomes a "reveal:<key>" action, and runs whose key is in
// env.openSections are drawn shown, the way AltMarkDraw's tap handler shows them in plain text views.
static void AABReveal(AABCtx *c, NSMutableAttributedString *m, NSString *body) {
  if (!m.length) return;
  NSMutableArray *runs = [NSMutableArray array];
  [m enumerateAttribute:@"AATap" inRange:NSMakeRange(0, m.length) options:0 usingBlock:^(NSDictionary *tap, NSRange r, BOOL *stop) {
    if (![tap isKindOfClass:NSDictionary.class]) return;
    NSString *k = tap[@"k"];
    if ([k isEqual:@"SPOILER"] || [k isEqual:@"SECRET"]) [runs addObject:@[k, [NSValue valueWithRange:r], tap[@"color"] ?: NSNull.null]];
  }];
  for (NSArray *run in runs) {
    NSString *k = run[0];
    NSRange r = [run[1] rangeValue];
    UIColor *color = run[2] == NSNull.null ? nil : run[2];
    NSString *key = [NSString stringWithFormat:@"reveal:%lx:%lu:%lu", (unsigned long)body.hash, (unsigned long)body.length, (unsigned long)r.location];
    BOOL shown = [c->open containsObject:key];
    [m removeAttribute:@"AATap" range:r];
    // a shown spoiler stays shown; a secret blurs again on the next tap
    if (!shown || [k isEqual:@"SECRET"]) [m addAttribute:AABlockActionAttributeName value:key range:r];
    if (!shown) continue;
    [m removeAttribute:NSShadowAttributeName range:r];
    [m removeAttribute:@"AAFx" range:r];
    [m removeAttribute:NSBackgroundColorAttributeName range:r];
    if ([k isEqual:@"SPOILER"]) [m addAttribute:NSBackgroundColorAttributeName value:AABUI(0x22888888) range:r];
    if (color) [m addAttribute:NSForegroundColorAttributeName value:[color colorWithAlphaComponent:1] range:r];
  }
}

// Ctx.textView: markup through the inline renderer, 2pt extra line spacing
static AABText *AABTextView(AABCtx *c, NSString *raw, AAC color, AABTS ts, CGFloat width) {
  NSString *body = AABTrimEdges(raw ?: @"");
  UIFont *font = ts.flags & AABSerif ? AABSerifItalic(ts.size) : AABFont(c, ts.size, ts.flags & AABBold);
  NSString *key = [NSString stringWithFormat:@"%08x|%g|%d|%@", color, ts.size, ts.flags, body];
  NSAttributedString *styled = c->styled[key];
  if (!styled) {
    UIColor *uc = AABUI(color);
    NSAttributedString *made = nil;
    @try {
      made = c->env.inlineText ? c->env.inlineText(body, font, uc) : AABlockDefaultText(body, font, uc);
    } @catch (NSException *e) {
      made = nil;
    }
    if (![made isKindOfClass:NSAttributedString.class])
      made = [[NSAttributedString alloc] initWithString:body attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: uc}];
    NSMutableAttributedString *m = [made mutableCopy];
    NSRange all = NSMakeRange(0, m.length);
    [m enumerateAttribute:NSFontAttributeName inRange:all options:0 usingBlock:^(id v, NSRange r, BOOL *stop) {
      if (!v) [m addAttribute:NSFontAttributeName value:font range:r];
    }];
    [m enumerateAttribute:NSForegroundColorAttributeName inRange:all options:0 usingBlock:^(id v, NSRange r, BOOL *stop) {
      if (!v) [m addAttribute:NSForegroundColorAttributeName value:uc range:r];
    }];
    [m enumerateAttribute:NSParagraphStyleAttributeName inRange:all options:0 usingBlock:^(NSParagraphStyle *v, NSRange r, BOOL *stop) {
      NSMutableParagraphStyle *p = v ? [v mutableCopy] : [NSMutableParagraphStyle new];
      p.lineSpacing = MAX(p.lineSpacing, 2);
      BOOL plain = p.alignment == NSTextAlignmentNatural || p.alignment == NSTextAlignmentLeft;
      if (plain && (ts.flags & AABCenter)) p.alignment = NSTextAlignmentCenter;
      else if (plain && (ts.flags & AABRight)) p.alignment = NSTextAlignmentRight;
      [m addAttribute:NSParagraphStyleAttributeName value:p range:r];
    }];
    AABReveal(c, m, body);
    styled = m;
    if (c->styled.count < 2000) c->styled[key] = styled;
  }
  return AABLay(c, styled, width, font);
}

#pragma mark - shapes

static UIBezierPath *AABRound(CGRect r, CGFloat tl, CGFloat tr, CGFloat br, CGFloat bl) {
  CGFloat m = MIN(r.size.width, r.size.height) / 2;
  tl = MIN(tl, m); tr = MIN(tr, m); br = MIN(br, m); bl = MIN(bl, m);
  UIBezierPath *p = [UIBezierPath bezierPath];
  CGFloat x0 = CGRectGetMinX(r), y0 = CGRectGetMinY(r), x1 = CGRectGetMaxX(r), y1 = CGRectGetMaxY(r);
  [p moveToPoint:CGPointMake(x0 + tl, y0)];
  [p addLineToPoint:CGPointMake(x1 - tr, y0)];
  if (tr > 0) [p addArcWithCenter:CGPointMake(x1 - tr, y0 + tr) radius:tr startAngle:-M_PI_2 endAngle:0 clockwise:YES];
  [p addLineToPoint:CGPointMake(x1, y1 - br)];
  if (br > 0) [p addArcWithCenter:CGPointMake(x1 - br, y1 - br) radius:br startAngle:0 endAngle:M_PI_2 clockwise:YES];
  [p addLineToPoint:CGPointMake(x0 + bl, y1)];
  if (bl > 0) [p addArcWithCenter:CGPointMake(x0 + bl, y1 - bl) radius:bl startAngle:M_PI_2 endAngle:M_PI clockwise:YES];
  [p addLineToPoint:CGPointMake(x0, y0 + tl)];
  if (tl > 0) [p addArcWithCenter:CGPointMake(x0 + tl, y0 + tl) radius:tl startAngle:M_PI endAngle:M_PI * 1.5 clockwise:YES];
  [p closePath];
  return p;
}
static UIBezierPath *AABRoundAll(CGRect r, CGFloat rad) { return AABRound(r, rad, rad, rad, rad); }

static CGGradientRef AABGradient(NSArray<NSNumber *> *cs) {
  NSMutableArray *cg = [NSMutableArray array];
  for (NSNumber *n in cs) [cg addObject:(__bridge id)AABUI(n.unsignedIntValue).CGColor];
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, NULL);
  CGColorSpaceRelease(space);
  return g;
}

// GradientDrawable orientation
static void AABDirPoints(NSString *dir, CGRect r, CGPoint *a, CGPoint *b) {
  NSString *d = dir.lowercaseString;
  if ([d isEqualToString:@"lr"] || [d isEqualToString:@"horizontal"]) { *a = CGPointMake(CGRectGetMinX(r), CGRectGetMidY(r)); *b = CGPointMake(CGRectGetMaxX(r), CGRectGetMidY(r)); }
  else if ([d isEqualToString:@"tb"] || [d isEqualToString:@"vertical"]) { *a = CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r)); *b = CGPointMake(CGRectGetMidX(r), CGRectGetMaxY(r)); }
  else if ([d isEqualToString:@"bt"]) { *a = CGPointMake(CGRectGetMidX(r), CGRectGetMaxY(r)); *b = CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r)); }
  else if ([d isEqualToString:@"rl"]) { *a = CGPointMake(CGRectGetMaxX(r), CGRectGetMidY(r)); *b = CGPointMake(CGRectGetMinX(r), CGRectGetMidY(r)); }
  else { *a = r.origin; *b = CGPointMake(CGRectGetMaxX(r), CGRectGetMaxY(r)); }
}

// Ctx.paint: background as a color list (one = solid, several = gradient)
static NSArray<NSNumber *> *AABPaint(NSString *bg, AAC def) {
  NSArray *cs = AABColors(bg);
  if (cs.count > 1) return cs;
  return @[cs.count ? cs[0] : @(def)];
}
static BOOL AABPaintVisible(NSArray<NSNumber *> *paint) {
  for (NSNumber *n in paint) if (n.unsignedIntValue >> 24) return YES;
  return NO;
}
static void AABFill(CGContextRef g, UIBezierPath *path, NSArray<NSNumber *> *paint, NSString *dir) {
  if (!AABPaintVisible(paint)) return;
  if (paint.count == 1) {
    CGContextSetFillColorWithColor(g, AABUI(paint[0].unsignedIntValue).CGColor);
    CGContextAddPath(g, path.CGPath);
    CGContextFillPath(g);
    return;
  }
  CGContextSaveGState(g);
  CGContextAddPath(g, path.CGPath);
  CGContextClip(g);
  CGPoint a, b;
  AABDirPoints(dir, path.bounds, &a, &b);
  CGGradientRef gr = AABGradient(paint);
  CGContextDrawLinearGradient(g, gr, a, b, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
  CGGradientRelease(gr);
  CGContextRestoreGState(g);
}
static void AABFillColor(CGContextRef g, CGRect r, AAC color) {
  if (!(color >> 24)) return;
  CGContextSetFillColorWithColor(g, AABUI(color).CGColor);
  CGContextFillRect(g, r);
}

// Ctx.bgColor / Ctx.onColor
static AAC AABBgColor(NSString *bg, AAC def) {
  NSArray<NSNumber *> *cs = AABColors(bg);
  if (!cs) return def;
  if (cs.count == 1) return cs[0].unsignedIntValue;
  return AABMix(cs[0].unsignedIntValue, cs.lastObject.unsignedIntValue);
}
static AAC AABOnColor(AABCtx *c, NSString *bg, AAC def, NSString *explicitColor) {
  NSNumber *e = AABColor(explicitColor);
  if (e) return e.unsignedIntValue;
  if (!bg || !AABColors(bg) || (AABBgColor(bg, c->pageBg) >> 24) == 0) return def;
  return AABLum(AABBgColor(bg, c->pageBg)) < 0.45 ? 0xFFF3F4F6 : 0xFF1F2937;
}

#pragma mark - images

static BOOL AABEqCI(NSString *a, NSString *b) { return a && [a caseInsensitiveCompare:b] == NSOrderedSame; }

static BOOL AABExists(AABCtx *c, NSString *ref) { return c->env.imageExists ? c->env.imageExists(ref) : YES; }
static CGSize AABImgSize(AABCtx *c, NSString *ref) {
  CGSize s = c->env.imageSize ? c->env.imageSize(ref) : CGSizeZero;
  if (s.width > 0 && s.height > 0) return s;
  UIImage *im = c->env.image ? c->env.image(ref) : nil;
  if (im.size.width > 0 && im.size.height > 0) return CGSizeMake(im.size.width * im.scale, im.size.height * im.scale);
  return CGSizeZero;
}

// Android ColorMatrix.setSaturation
static void AABSaturation(float m[3][4], float s) {
  float inv = 1 - s, R = 0.213f * inv, G = 0.715f * inv, B = 0.072f * inv;
  float t[3][4] = {{R + s, G, B, 0}, {R, G + s, B, 0}, {R, G, B + s, 0}};
  memcpy(m, t, sizeof(t));
}
static void AABScaleRows(float m[3][4], float r, float g, float b) {
  for (int j = 0; j < 4; j++) { m[0][j] *= r; m[1][j] *= g; m[2][j] *= b; }
}
// Ctx.filter
static BOOL AABFilterMatrix(NSString *f, float m[3][4]) {
  if (!f) return NO;
  NSString *k = f.lowercaseString;
  AABSaturation(m, 1);
  if ([k isEqualToString:@"gray"] || [k isEqualToString:@"grey"] || [k isEqualToString:@"bw"]) AABSaturation(m, 0);
  else if ([k isEqualToString:@"sepia"]) { AABSaturation(m, 0); AABScaleRows(m, 1, 0.92f, 0.76f); }
  else if ([k isEqualToString:@"dim"]) AABScaleRows(m, 0.6f, 0.6f, 0.6f);
  else if ([k isEqualToString:@"bright"]) AABScaleRows(m, 1.2f, 1.2f, 1.2f);
  else if ([k isEqualToString:@"warm"]) AABScaleRows(m, 1.1f, 1, 0.85f);
  else if ([k isEqualToString:@"cool"]) AABScaleRows(m, 0.88f, 1, 1.12f);
  else if ([k isEqualToString:@"vivid"]) AABSaturation(m, 1.6f);
  else if ([k isEqualToString:@"fade"]) AABSaturation(m, 0.45f);
  else return NO;
  return YES;
}

// center-crop into frame; filters run on a private bitmap (thread-safe, no CoreImage context)
static void AABDrawImage(UIImage *img, CGRect frame, NSString *filter, CGFloat scale) {
  CGSize is = img.size;
  if (is.width <= 0 || is.height <= 0 || frame.size.width <= 0 || frame.size.height <= 0) return;
  CGFloat k = MAX(frame.size.width / is.width, frame.size.height / is.height);
  CGSize ds = CGSizeMake(is.width * k, is.height * k);
  CGRect dr = CGRectMake(CGRectGetMidX(frame) - ds.width / 2, CGRectGetMidY(frame) - ds.height / 2, ds.width, ds.height);
  float m[3][4];
  if (!AABFilterMatrix(filter, m)) {
    [img drawInRect:dr];
    return;
  }
  size_t pw = (size_t)ceil(frame.size.width * scale), ph = (size_t)ceil(frame.size.height * scale);
  if (!pw || !ph || pw * ph > 16000000) {
    [img drawInRect:dr];
    return;
  }
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef bc = CGBitmapContextCreate(NULL, pw, ph, 8, pw * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(space);
  if (!bc) {
    [img drawInRect:dr];
    return;
  }
  CGContextTranslateCTM(bc, 0, ph);
  CGContextScaleCTM(bc, scale, -scale);
  UIGraphicsPushContext(bc);
  [img drawInRect:CGRectOffset(dr, -frame.origin.x, -frame.origin.y)];
  UIGraphicsPopContext();
  uint8_t *px = CGBitmapContextGetData(bc);
  for (size_t i = 0, n = pw * ph; px && i < n; i++, px += 4) {
    float a = px[3];
    if (a <= 0) continue;
    float r = px[0] * 255.f / a, g = px[1] * 255.f / a, b = px[2] * 255.f / a, o[3];
    for (int j = 0; j < 3; j++) {
      float v = m[j][0] * r + m[j][1] * g + m[j][2] * b + m[j][3];
      o[j] = v < 0 ? 0 : v > 255 ? 255 : v;
    }
    px[0] = (uint8_t)lroundf(o[0] * a / 255.f);
    px[1] = (uint8_t)lroundf(o[1] * a / 255.f);
    px[2] = (uint8_t)lroundf(o[2] * a / 255.f);
  }
  CGImageRef out = CGBitmapContextCreateImage(bc);
  CGContextRelease(bc);
  if (out) [[UIImage imageWithCGImage:out] drawInRect:frame];
  CGImageRelease(out);
}

// Ctx.picture: rounded/circle/square frame, placeholder while loading, border, filter, tap target
static CGFloat AABPicture(AABCtx *c, NSString *ref, AABlockNode *o, CGFloat force, CGFloat x, CGFloat y, CGFloat w) {
  NSString *shape = o ? AABAD(o, @"shape", @"rounded").lowercaseString : @"rounded";
  BOOL circle = [shape isEqualToString:@"circle"];
  CGFloat ratio;
  if (circle) ratio = 1;
  else if (force > 0) ratio = force;
  else if (o && AABA(o, @"ratio")) ratio = AABClamp(AABNum(AABA(o, @"ratio"), 1), 0.3, 3);
  else {
    CGSize s = AABImgSize(c, ref);
    ratio = s.width > 0 && s.height > 0 ? AABClamp(s.height / s.width, 0.3, 1.6) : 0.75;
  }
  CGFloat radius = (circle || [shape isEqualToString:@"square"]) ? 0 : (o ? AABClamp(AABNum(AABA(o, @"radius"), 12), 0, 60) : 12);
  CGFloat fh = AABPx(c, w * ratio);
  CGRect fr = CGRectMake(x, y, w, fh);
  AAC holder = c->dark ? 0x1FFFFFFF : 0x12000000;
  NSString *filter = o ? AABA(o, @"filter") : nil;
  NSNumber *border = o ? AABColor(AABA(o, @"border")) : nil;
  CGFloat bw = o ? AABPx(c, AABClamp(AABNum(AABA(o, @"bw"), 3), 1, 12)) : 0;
  AABlockEnv *env = c->env;
  CGFloat scale = c->scale;
  AABText *play = nil;
  if (env.imageIsVideo && env.imageIsVideo(ref)) play = AABPlain(c, @"▶", 0xFFFFFFFF, 26, YES, w, NSTextAlignmentNatural, 0);
  AABOpAdd(c, ^(CGContextRef g) {
    UIBezierPath *clip = circle ? [UIBezierPath bezierPathWithOvalInRect:fr] : AABRoundAll(fr, radius);
    CGContextSaveGState(g);
    CGContextAddPath(g, clip.CGPath);
    CGContextClip(g);
    AABFillColor(g, fr, holder);
    UIImage *img = env.image ? env.image(ref) : nil;
    if (img) AABDrawImage(img, fr, filter, scale);
    if (play) {
      CGContextSaveGState(g);
      CGContextSetShadowWithColor(g, CGSizeZero, 6, AABUI(0x99000000).CGColor);
      CGPoint at = CGPointMake(CGRectGetMidX(fr) - play->used / 2, CGRectGetMidY(fr) - play->h / 2);
      [play->lm drawGlyphsForGlyphRange:play->glyphs atPoint:at];
      CGContextRestoreGState(g);
    }
    if (border) {
      CGRect in = CGRectInset(fr, bw / 2, bw / 2);
      UIBezierPath *bp = circle ? [UIBezierPath bezierPathWithOvalInRect:in] : AABRoundAll(in, radius);
      bp.lineWidth = bw;
      [AABUI(border.unsignedIntValue) setStroke];
      [bp stroke];
    }
    CGContextRestoreGState(g);
  });
  if (c->hits) [c->hits addObject:@[[NSValue valueWithCGRect:fr], [@"img:" stringByAppendingString:ref]]];
  CGFloat h = fh;
  // a plain image in a box keeps its own caption under it
  NSString *cap = !o && env.imageCaption ? AABJTrim(env.imageCaption(ref) ?: @"") : nil;
  if (cap.length) {
    AABText *t = AABPlain(c, cap, c->sub, 13, NO, w, NSTextAlignmentCenter, 0);
    AABDrawText(c, t, x, y + h + 6, NO);
    h += 6 + t->h;
  }
  return h;
}

// Ctx.mixed: words and pictures in order
static CGFloat AABMixed(AABCtx *c, NSString *s, AAC color, BOOL top, CGFloat x, CGFloat y, CGFloat w) {
  NSArray<NSTextCheckingResult *> *ms = [AABImgRe() matchesInString:s options:0 range:NSMakeRange(0, s.length)];
  NSInteger pos = 0;
  BOOL first = YES;
  CGFloat cy = y, px = top ? 10 : 0, py = top ? 4 : 0;
  for (NSUInteger i = 0; i <= ms.count; i++) {
    NSTextCheckingResult *m = i < ms.count ? ms[i] : nil;
    NSInteger end = m ? (NSInteger)m.range.location : (NSInteger)s.length;
    NSString *part = AABTrimEdges([s substringWithRange:NSMakeRange(pos, end - pos)]);
    if (AABJTrim(part).length) {
      if (!first) cy += 8;
      AABText *t = AABTextView(c, part, color, AABTSMake(15, 0), w - 2 * px);
      AABDrawText(c, t, x + px, cy + py, YES);
      cy += t->h + 2 * py;
      first = NO;
    }
    if (!m) break;
    NSString *ref = [s substringWithRange:[m rangeAtIndex:1]];
    if (AABExists(c, ref)) {
      if (!first) cy += 10;
      cy += AABPicture(c, ref, nil, -1, top ? x + 10 : x, cy, top ? MAX(1, w - 20) : w);
      first = NO;
    }
    pos = NSMaxRange(m.range);
  }
  return cy - y;
}

// Ctx.images: refs in the node's own text, at most 30
static NSArray<NSString *> *AABImages(AABCtx *c, AABlockNode *n) {
  NSMutableArray *out = [NSMutableArray array];
  for (AABlockNode *k in n.children) {
    if (k.name) continue;
    for (NSTextCheckingResult *m in [AABImgRe() matchesInString:k.text options:0 range:NSMakeRange(0, k.text.length)]) {
      if (out.count >= 30) break;
      NSString *ref = [k.text substringWithRange:[m rangeAtIndex:1]];
      if (AABExists(c, ref)) [out addObject:ref];
    }
  }
  return out;
}
// Ctx.words: the node's text without its image markers
static NSString *AABWords(AABlockNode *n) {
  NSMutableString *b = [NSMutableString string];
  for (AABlockNode *k in n.children) {
    if (k.name) continue;
    [b appendString:[AABImgRe() stringByReplacingMatchesInString:k.text options:0 range:NSMakeRange(0, k.text.length) withTemplate:@""]];
    [b appendString:@"\n"];
  }
  return AABJTrim(b);
}

#pragma mark - blocks

static CGFloat AABLNode(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color, BOOL top, AABTS ts);

static CGFloat AABGap(AABlockNode *n) { return AABClamp(AABNum(AABA(n, @"gap"), 6), 0, 40); }

// Ctx.column / Ctx.fill
static CGFloat AABColumn(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color, CGFloat gap, AABTS ts) {
  CGFloat cy = y;
  BOOL first = YES;
  for (AABlockNode *k in n.children) {
    if (!first) cy += gap;
    cy += AABLNode(c, k, x, cy, w, color, NO, ts);
    first = NO;
  }
  return cy - y;
}

static void AABInsert(AABCtx *c, NSUInteger mark, AABOp op) {
  if (c->rec) [c->rec insertObject:op atIndex:MIN(mark, c->rec.count)];
}

static AAC AABAccent(AABlockNode *n, AAC fallback) {
  NSNumber *a = AABColor(AABA(n, @"accent"));
  if (a) return a.unsignedIntValue;
  NSNumber *b = AABColor(AABA(n, @"border"));
  return b ? b.unsignedIntValue : fallback;
}

static CGFloat AABBox(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  NSString *bg = AABAD(n, @"bg", AABA(n, @"background"));
  CGFloat pad = AABClamp(AABNum(AABA(n, @"padding"), !bg && !AABA(n, @"border") ? 0 : 10), 0, 48);
  NSUInteger mark = c->rec.count;
  NSArray<NSNumber *> *paint = AABPaint(bg, 0);
  NSString *dir = AABA(n, @"dir");
  CGFloat radius = AABClamp(AABNum(AABA(n, @"radius"), 6), 0, 40);
  NSNumber *border = AABColor(AABA(n, @"border"));
  CGFloat bw = MAX(1 / c->scale, AABPx(c, AABClamp(AABNum(AABA(n, @"bw"), 1), 0.5, 8)));
  BOOL shadow = [AABA(n, @"shadow") isEqualToString:@"true"];
  AAC fg = AABOnColor(c, bg, color, AABA(n, @"color"));
  CGFloat iw = MAX(1, w - 2 * pad), cy = y + pad;
  NSString *title = AABA(n, @"title");
  if (title) {
    NSString *icon = AABA(n, @"icon");
    AAC acc = AABAccent(n, fg);
    AABText *t = AABPlain(c, [NSString stringWithFormat:@"%@%@", icon ? [icon stringByAppendingString:@"  "] : @"", title], acc, 16, YES, iw, NSTextAlignmentNatural, 0);
    AABDrawText(c, t, x + pad, cy, NO);
    cy += t->h + 6;
    CGRect rr = CGRectMake(x + pad, cy, iw, MAX(1 / c->scale, AABPx(c, 1)));
    AAC rc = AABWA(acc, 0x40);
    AABOpAdd(c, ^(CGContextRef g) { AABFillColor(g, rr, rc); });
    cy += rr.size.height + 8;
  }
  BOOL center = AABEqCI(AABA(n, @"align"), @"center");
  cy += AABColumn(c, n, x + pad, cy, iw, fg, AABGap(n), AABTSMake(15, center ? AABCenter : 0));
  cy += pad;
  CGFloat h = cy - y;
  CGRect r = CGRectMake(x, y, w, h);
  AABInsert(c, mark, ^(CGContextRef g) {
    // GradientDrawable insets its shape by half the stroke
    CGRect in = border ? CGRectInset(r, bw / 2, bw / 2) : r;
    UIBezierPath *p = AABRoundAll(in, radius);
    if (shadow && AABPaintVisible(paint)) {
      CGContextSaveGState(g);
      CGContextSetShadowWithColor(g, CGSizeMake(0, 1), 3, AABUI(0x4D000000).CGColor);
      CGContextSetFillColorWithColor(g, AABUI(AABWA(paint[0].unsignedIntValue, 0xFF)).CGColor);
      CGContextAddPath(g, p.CGPath);
      CGContextFillPath(g);
      CGContextRestoreGState(g);
    }
    AABFill(g, p, paint, dir);
    if (border) {
      p.lineWidth = bw;
      [AABUI(border.unsignedIntValue) setStroke];
      [p stroke];
    }
  });
  return h;
}

static CGFloat AABCallout(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  NSString *type = AABAD(n, @"type", @"info").lowercaseString;
  AAC col;
  NSString *icon;
  if ([type hasPrefix:@"warn"]) { col = 0xFFF59E0B; icon = @"⚠️"; }
  else if ([type isEqualToString:@"danger"] || [type isEqualToString:@"error"]) { col = 0xFFEF4444; icon = @"⛔"; }
  else if ([type isEqualToString:@"ok"] || [type isEqualToString:@"success"]) { col = 0xFF22C55E; icon = @"✅"; }
  else if ([type isEqualToString:@"tip"]) { col = 0xFFEAB308; icon = @"\U0001F4A1"; }
  else if ([type isEqualToString:@"love"]) { col = 0xFFEC4899; icon = @"\U0001F496"; }
  else if ([type isEqualToString:@"note"]) { col = 0xFF8B5CF6; icon = @"\U0001F4DD"; }
  else { col = 0xFF3B82F6; icon = @"ℹ️"; }
  NSNumber *custom = AABColor(AABA(n, @"color"));
  if (custom) col = custom.unsignedIntValue;
  if (AABA(n, @"icon")) icon = AABA(n, @"icon");
  NSUInteger mark = c->rec.count;
  NSString *bgA = AABA(n, @"bg");
  NSString *dir = AABA(n, @"dir");
  // icon: wrap_content after the 3pt stripe and a 9pt margin
  CGFloat maxIcon = MAX(1, w - 12 - 40);
  AABText *ic = AABPlain(c, icon, col, 16, NO, maxIcon, NSTextAlignmentNatural, 0);
  CGFloat icw = ic->used;
  CGFloat bx = x + 12 + icw, bw = MAX(1, x + w - bx), inner = MAX(1, bw - 18);
  CGFloat cy = y + 10;
  NSString *title = AABA(n, @"title");
  if (title) {
    AABText *t = AABPlain(c, title, color, 15, YES, inner, NSTextAlignmentNatural, 0);
    AABDrawText(c, t, bx + 8, cy, NO);
    cy += t->h + 4;
  }
  cy += AABColumn(c, n, bx + 8, cy, inner, AABOnColor(c, bgA, color, AABA(n, @"text")), AABGap(n), AABTSMake(15, 0));
  cy += 10;
  CGFloat h = MAX(cy - y, 10 + ic->h);
  AABDrawText(c, ic, x + 12, y + 10, NO);
  CGRect r = CGRectMake(x, y, w, h), stripe = CGRectMake(x, y, 3, h);
  NSArray *paint = bgA ? AABPaint(bgA, 0) : nil;
  CGFloat sr = 1;
  AABInsert(c, mark, ^(CGContextRef g) {
    // Android builds a tinted rounded background here but never sets it; only bg= paints
    if (paint) AABFill(g, [UIBezierPath bezierPathWithRect:r], paint, dir);
    AABFill(g, AABRoundAll(stripe, sr), @[@(col)], nil);
  });
  return h;
}

static CGFloat AABQuote(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  AAC qc = AABCol(AABA(n, @"color"), color);
  NSString *bg = AABA(n, @"bg");
  NSUInteger mark = c->rec.count;
  AAC fg = AABOnColor(c, bg, color, AABA(n, @"text"));
  CGFloat iw = MAX(1, w - 28), cy = y + 6;
  UIFont *mf = AABSerifBold(24);
  NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
  NSAttributedString *ms = [[NSAttributedString alloc] initWithString:@"“" attributes:@{NSFontAttributeName: mf, NSForegroundColorAttributeName: AABUI(AABWA(qc, 0xCC)), NSParagraphStyleAttributeName: p}];
  AABText *mk = AABLay(c, ms, iw, mf);
  AABDrawText(c, mk, x + 14, cy, NO);
  // includeFontPadding=false and 0.8 line spacing
  cy += AABUp(c, mk->h * 0.8);
  cy += AABColumn(c, n, x + 14, cy, iw, fg, AABGap(n), AABTSMake(16, AABSerif));
  NSString *who = AABAD(n, @"author", AABA(n, @"by"));
  if (who) {
    AABText *a = AABPlain(c, [@"— " stringByAppendingString:who], qc, 14, YES, iw, NSTextAlignmentRight, 0);
    cy += 4;
    AABDrawText(c, a, x + 14, cy, NO);
    cy += a->h;
  }
  cy += 10;
  CGFloat h = cy - y;
  NSArray *paint = AABPaint(bg, 0);
  NSString *dir = AABA(n, @"dir");
  CGRect r = CGRectMake(x, y, w, h);
  AABInsert(c, mark, ^(CGContextRef g) { AABFill(g, AABRoundAll(r, 6), paint, dir); });
  return h;
}

static CGFloat AABCollapse(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  NSString *key = n.nodeId;
  BOOL open = [AABA(n, @"open") isEqualToString:@"true"];
  if ([c->open containsObject:key]) open = !open; // the set holds sections the user flipped
  AAC cc = AABCol(AABA(n, @"color"), color);
  NSString *bg = AABA(n, @"bg");
  NSUInteger mark = c->rec.count;
  AAC fg = AABOnColor(c, bg, color, AABA(n, @"text"));
  NSString *icon = AABA(n, @"icon");
  AABText *chev = AABPlain(c, open ? @"▴" : @"▾", cc, 16, YES, w, NSTextAlignmentNatural, 0);
  CGFloat tw = MAX(1, w - chev->used);
  AABText *t = AABPlain(c, [NSString stringWithFormat:@"%@%@", icon ? [icon stringByAppendingString:@"  "] : @"", AABAD(n, @"title", @"…")],
                        AABA(n, @"color") ? cc : fg, 15, YES, tw, NSTextAlignmentNatural, 0);
  CGFloat hi = MAX(t->h, chev->h), headH = hi + 16;
  AABDrawText(c, t, x, y + 8 + (hi - t->h) / 2, NO);
  AABDrawText(c, chev, x + w - chev->used, y + 8 + (hi - chev->h) / 2, NO);
  if (c->hits) [c->hits addObject:@[[NSValue valueWithCGRect:CGRectMake(x, y, w, headH)], [@"toggle:" stringByAppendingString:key]]];
  CGFloat cy = y + headH;
  if (open) cy += AABColumn(c, n, x, cy, w, fg, AABGap(n), AABTSMake(15, 0)) + 8;
  CGRect rule = CGRectMake(x, cy, w, AABHair(c));
  AAC rc = AABWA(fg, 0x30);
  AABOpAdd(c, ^(CGContextRef g) { AABFillColor(g, rule, rc); });
  cy += rule.size.height;
  CGFloat h = cy - y;
  NSArray *paint = AABPaint(bg, 0);
  NSString *dir = AABA(n, @"dir");
  CGRect r = CGRectMake(x, y, w, h);
  AABInsert(c, mark, ^(CGContextRef g) { AABFill(g, AABRoundAll(r, 6), paint, dir); });
  return h;
}

static CGFloat AABCols(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  CGFloat gap = AABClamp(AABNum(AABA(n, @"gap"), 10), 0, 40);
  int screen = (int)c->screen;
  int min = (int)AABClamp(AABNum(AABA(n, @"min"), 140), 60, 400);
  int count = (int)n.children.count;
  BOOL stack = count > 0 && (screen - 20) / count < min;
  if (stack) {
    CGFloat cy = y;
    BOOL first = YES;
    for (AABlockNode *k in n.children) {
      if (!first) cy += gap;
      cy += AABLNode(c, k, x, cy, w, color, NO, AABTSMake(15, 0));
      first = NO;
    }
    return cy - y;
  }
  CGFloat sum = 0;
  for (AABlockNode *k in n.children) sum += AABClamp(AABNum(AABA(k, @"w"), 1), 0.2, 6);
  CGFloat avail = MAX(0, w - gap * (count - 1)), cx = x, h = 0;
  for (AABlockNode *k in n.children) {
    CGFloat cw = sum > 0 ? avail * AABClamp(AABNum(AABA(k, @"w"), 1), 0.2, 6) / sum : 0;
    h = MAX(h, AABLNode(c, k, cx, y, MAX(1, cw), color, NO, AABTSMake(15, 0)));
    cx += cw + gap;
  }
  return h;
}

static CGFloat AABTable(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  AAC tc = AABCol(AABA(n, @"color"), color);
  BOOL header = ![AABA(n, @"header") isEqualToString:@"false"];
  BOOL zebra = ![AABA(n, @"zebra") isEqualToString:@"false"];
  static NSRegularExpression *sep;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ sep = AABRegex(@"^\\|?[ \\t\\n\\x0B\\f\\r\\-:|]+\\|?$"); });
  NSMutableString *all = [NSMutableString string];
  for (AABlockNode *k in n.children) if (!k.name) [all appendFormat:@"%@\n", k.text];
  NSMutableArray<NSArray<NSString *> *> *rows = [NSMutableArray array];
  NSInteger cols = 1;
  for (NSString *line in [all componentsSeparatedByString:@"\n"]) {
    NSString *t = AABJTrim(line);
    if (!t.length || [sep firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) continue;
    if ([t hasPrefix:@"|"]) t = [t substringFromIndex:1];
    if ([t hasSuffix:@"|"]) t = [t substringToIndex:t.length - 1];
    NSArray *cells = [t componentsSeparatedByString:@"|"];
    cols = MAX(cols, MIN(8, (NSInteger)cells.count));
    [rows addObject:cells];
    if (rows.count >= 60) break;
  }
  NSUInteger mark = c->rec.count;
  NSArray *paint = AABPaint(AABA(n, @"bg"), 0);
  NSString *dir = AABA(n, @"dir");
  color = AABOnColor(c, AABA(n, @"bg"), color, AABA(n, @"text"));
  CGFloat cw = w / cols, cy = y;
  for (NSUInteger r = 0; r < rows.count; r++) {
    BOOL head = header && r == 0;
    NSArray<NSString *> *cells = rows[r];
    NSMutableArray<AABText *> *texts = [NSMutableArray array];
    CGFloat rh = 0;
    for (NSInteger i = 0; i < cols; i++) {
      NSString *v = i < (NSInteger)cells.count ? AABJTrim(cells[i]) : @"";
      AABText *t = AABTextView(c, v.length ? v : @" ", color, AABTSMake(14, head ? AABBold : 0), MAX(1, cw - 16));
      [texts addObject:t];
      rh = MAX(rh, t->h + 14);
    }
    CGRect rowR = CGRectMake(x, cy, w, rh);
    if (head) {
      AAC hc = AABWA(tc, 0x12);
      AABOpAdd(c, ^(CGContextRef g) { AABFill(g, AABRound(rowR, 5, 5, 0, 0), @[@(hc)], nil); });
    } else if (zebra && (NSInteger)(r % 2) == (header ? 0 : 1)) {
      AAC zc = AABWA(color, 0x08);
      AABOpAdd(c, ^(CGContextRef g) { AABFillColor(g, rowR, zc); });
    }
    for (NSInteger i = 0; i < cols; i++) AABDrawText(c, texts[i], x + i * cw + 8, cy + 7, YES);
    cy += rh;
    if (r + 1 < rows.count) {
      CGRect sr = CGRectMake(x, cy, w, AABHair(c));
      AAC sc = AABWA(color, 0x28);
      AABOpAdd(c, ^(CGContextRef g) { AABFillColor(g, sr, sc); });
      cy += sr.size.height;
    }
  }
  CGFloat h = cy - y;
  CGRect r = CGRectMake(x, y, w, h);
  AABInsert(c, mark, ^(CGContextRef g) { AABFill(g, [UIBezierPath bezierPathWithRect:r], paint, dir); });
  return h;
}

static NSString *AABInitial(NSString *name) {
  NSString *t = AABJTrim(name ?: @"");
  if (!t.length) return @"?";
  // Java takes one code point
  unichar c0 = [t characterAtIndex:0];
  NSUInteger len = CFStringIsSurrogateHighCharacter(c0) && t.length > 1 ? 2 : 1;
  return [[t substringToIndex:len] uppercaseString];
}

static CGFloat AABSay(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  NSString *name = AABAD(n, @"name", @"");
  AAC sc = AABCol(AABA(n, @"color"), color);
  BOOL right = AABEqCI(AABA(n, @"side"), @"right");
  NSString *avatar = AABAD(n, @"avatar", AABA(n, @"emoji"));
  BOOL emoji = avatar.length > 0 && ![avatar hasPrefix:@"http"];
  BOOL hasColor = AABA(n, @"color") != nil;
  AAC avText = !hasColor ? color : (AABLum(sc) < 0.5 ? 0xFFFFFFFF : 0xFF222222);
  AAC avBg = !hasColor ? AABWA(color, 0x20) : sc;
  AABText *av = AABPlain(c, emoji ? avatar : AABInitial(name), avText, emoji ? 20 : 17, YES, 400, NSTextAlignmentNatural, 0);
  CGFloat ax = right ? x + w - 34 : x;
  CGFloat bx = right ? x + 20 : x + 34 + 8, bw = MAX(1, w - 34 - 8 - 20), iw = MAX(1, bw - 20);
  NSUInteger mark = c->rec.count;
  CGFloat cy = y + 8;
  if (name.length) {
    AABText *nm = AABPlain(c, name, color, 13, YES, iw, NSTextAlignmentNatural, 13 * 0.02);
    AABDrawText(c, nm, bx + 10, cy, NO);
    cy += nm->h + 2;
  }
  cy += AABColumn(c, n, bx + 10, cy, iw, color, AABGap(n), AABTSMake(15, 0));
  cy += 8;
  CGFloat bh = cy - y;
  CGRect avR = CGRectMake(ax, y, 34, 34), bR = CGRectMake(bx, y, bw, bh);
  AAC bubble = AABWA(sc, 0x12);
  AABInsert(c, mark, ^(CGContextRef g) {
    AABFill(g, right ? AABRound(bR, 8, 3, 8, 8) : AABRound(bR, 3, 8, 8, 8), @[@(bubble)], nil);
  });
  AABOpAdd(c, ^(CGContextRef g) {
    AABFill(g, [UIBezierPath bezierPathWithOvalInRect:avR], @[@(avBg)], nil);
    CGContextSaveGState(g);
    CGContextClipToRect(g, avR);
    CGPoint at = CGPointMake(CGRectGetMidX(avR) - av->used / 2, CGRectGetMidY(avR) - av->h / 2);
    [av->lm drawGlyphsForGlyphRange:av->glyphs atPoint:at];
    CGContextRestoreGState(g);
  });
  return MAX(34, bh);
}

static CGFloat AABSheet(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  AAC c1 = AABCol(AABA(n, @"color"), color);
  AAC c2 = AABCol(AABA(n, @"color2"), c1);
  NSUInteger mark = c->rec.count;
  NSArray *paint = AABPaint(AABA(n, @"bg"), 0);
  NSString *dir = AABA(n, @"dir");
  color = AABOnColor(c, AABA(n, @"bg"), color, AABA(n, @"text"));
  BOOL custom = AABA(n, @"color2") != nil;
  AAC on = custom ? (AABLum(AABMix(c1, c2)) < 0.5 ? 0xFFFFFFFF : 0xFF222222) : color;
  NSString *subtitle = AABA(n, @"subtitle");
  CGFloat cy = y;
  if (AABA(n, @"title") || subtitle) {
    CGFloat pl = custom ? 10 : 0, pt = custom ? 8 : 6, pb = 8;
    CGFloat iw = MAX(1, w - 2 * pl);
    CGFloat hy = cy + pt;
    AABText *t = AABPlain(c, AABAD(n, @"title", @""), on, 20, YES, iw, NSTextAlignmentNatural, 0);
    NSUInteger headMark = c->rec.count;
    AABDrawText(c, t, x + pl, hy, NO);
    hy += t->h;
    if (subtitle) {
      AABText *st = AABPlain(c, subtitle, AABWA(on, 0xCC), 13, NO, iw, NSTextAlignmentNatural, 0);
      AABDrawText(c, st, x + pl, hy, NO);
      hy += st->h;
    }
    hy += pb;
    if (custom) {
      CGRect hr = CGRectMake(x, cy, w, hy - cy);
      AABInsert(c, headMark, ^(CGContextRef g) { AABFill(g, AABRound(hr, 6, 6, 0, 0), @[@(c1), @(c2)], nil); });
    }
    cy = hy;
  }
  cy += 4;
  cy += AABColumn(c, n, x, cy, w, color, AABGap(n), AABTSMake(15, 0));
  cy += 4;
  CGFloat h = cy - y;
  CGRect r = CGRectMake(x, y, w, h);
  AABInsert(c, mark, ^(CGContextRef g) { AABFill(g, [UIBezierPath bezierPathWithRect:r], paint, dir); });
  return h;
}

static CGFloat AABField(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  NSString *label = AABAD(n, @"label", AABAD(n, @"name", @""));
  NSMutableString *v = [NSMutableString string];
  for (AABlockNode *k in n.children) if (!k.name) [v appendString:k.text];
  NSString *value = v.length ? AABJTrim(v) : AABAD(n, @"value", @"");
  AAC lc = AABCol(AABA(n, @"color"), AABWA(color, 0xCC));
  CGFloat lw = w * 0.42, vw = w * 0.58;
  AABText *l = AABPlain(c, label, lc, 13, NO, MAX(1, lw), NSTextAlignmentNatural, 0);
  AABText *t = AABTextView(c, value.length ? value : @"—", color, AABTSMake(15, 0), MAX(1, vw));
  CGFloat hi = MAX(l->h, t->h);
  AABDrawText(c, l, x, y + 3 + (hi - l->h) / 2, NO);
  AABDrawText(c, t, x + lw, y + 3 + (hi - t->h) / 2, YES);
  CGFloat cy = y + hi + 6;
  CGRect rule = CGRectMake(x, cy, w, AABHair(c));
  AAC rc = AABWA(color, 0x28);
  AABOpAdd(c, ^(CGContextRef g) { AABFillColor(g, rule, rc); });
  return cy + rule.size.height - y;
}

static CGFloat AABBar(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  CGFloat max = AABNum(AABA(n, @"max"), 100);
  if (max <= 0) max = 100;
  CGFloat val = AABClamp(AABNum(AABAD(n, @"value", AABA(n, @"v")), 0), 0, max);
  NSString *label = AABA(n, @"label");
  BOOL showValue = ![AABA(n, @"show") isEqualToString:@"false"];
  CGFloat cy = y;
  if (label || showValue) {
    AABText *vt = nil;
    if (showValue) {
      NSString *txt = [AABA(n, @"format") isEqualToString:@"percent"] || !AABA(n, @"max")
          ? [NSString stringWithFormat:@"%d%%", (int)floorf((float)(val / max * 100) + 0.5f)]
          : [NSString stringWithFormat:@"%@ / %@", AABTrimNum(val), AABTrimNum(max)];
      vt = AABPlain(c, txt, AABWA(color, 0xCC), 13, NO, w, NSTextAlignmentNatural, 0);
    }
    CGFloat vw = vt ? vt->used : 0;
    AABText *lt = AABPlain(c, label ?: @"", color, 14, NO, MAX(1, w - vw), NSTextAlignmentNatural, 0);
    AABDrawText(c, lt, x, cy, NO);
    if (vt) AABDrawText(c, vt, x + w - vw, cy, NO);
    cy += MAX(lt->h, vt ? vt->h : 0);
  }
  CGFloat h = AABClamp(AABNum(AABA(n, @"height"), 6), 2, 40);
  CGFloat radius = AABClamp(AABNum(AABA(n, @"radius"), AABNum(AABA(n, @"height"), 6) / 2), 0, 20);
  NSArray<NSNumber *> *fill = !AABA(n, @"color") ? @[@(color)] : AABColors(AABA(n, @"color"));
  if (!fill) fill = @[@(0xFFEC4899)];
  AAC track = AABCol(AABA(n, @"track"), AABWA(color, 0x30));
  CGFloat frac = MAX(0, MIN(1, val / max));
  cy += 4;
  CGRect tr = CGRectMake(x, cy, w, h);
  AABOpAdd(c, ^(CGContextRef g) {
    AABFill(g, AABRoundAll(tr, radius), @[@(track)], nil);
    if (frac <= 0) return;
    CGRect fr = CGRectMake(tr.origin.x, tr.origin.y, MIN(tr.size.width, tr.size.width * frac), tr.size.height);
    UIBezierPath *p = AABRoundAll(fr, radius);
    if (fill.count > 1) {
      CGContextSaveGState(g);
      CGContextAddPath(g, p.CGPath);
      CGContextClip(g);
      CGGradientRef gr = AABGradient(fill);
      CGContextDrawLinearGradient(g, gr, CGPointMake(CGRectGetMinX(tr), 0), CGPointMake(CGRectGetMaxX(tr), 0),
                                  kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
      CGGradientRelease(gr);
      CGContextRestoreGState(g);
    } else AABFill(g, p, fill, nil);
  });
  return cy + h - y;
}

static CGFloat AABStat(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  int max = (int)AABClamp(AABNum(AABA(n, @"max"), 10), 1, 20);
  CGFloat val = AABClamp(AABNum(AABAD(n, @"value", AABA(n, @"v")), 0), 0, max);
  CGFloat lw = w * 0.36, pw = w * 0.5, vw = w * 0.14;
  AABText *lt = AABPlain(c, AABAD(n, @"label", @""), color, 14, YES, MAX(1, lw), NSTextAlignmentNatural, 0);
  AABText *vt = AABPlain(c, AABTrimNum(val), AABWA(color, 0xCC), 13, NO, MAX(1, vw), NSTextAlignmentRight, 0);
  CGFloat ph = 7, hi = MAX(MAX(lt->h, vt->h), ph);
  AABDrawText(c, lt, x, y + (hi - lt->h) / 2, NO);
  AABDrawText(c, vt, x + lw + pw, y + (hi - vt->h) / 2, NO);
  NSArray<NSNumber *> *fill = !AABA(n, @"color") ? @[@(color)] : AABColors(AABA(n, @"color"));
  if (!fill) fill = @[@(0xFF8B5CF6)];
  AAC track = AABWA(color, 0x30);
  CGRect pr = CGRectMake(x + lw, y + (hi - ph) / 2, pw, ph);
  AABOpAdd(c, ^(CGContextRef g) {
    CGFloat W = pr.size.width, H = pr.size.height;
    CGFloat gap = MIN(4, W / MAX(1, max * 2.0));
    CGFloat seg = MAX(0, (W - gap * (max - 1)) / max);
    for (int i = 0; i < max; i++) {
      CGFloat px = pr.origin.x + i * (seg + gap);
      CGRect r = CGRectMake(px, pr.origin.y, seg, H);
      CGFloat part = MAX(0, MIN(1, val - i));
      AABFill(g, AABRoundAll(r, H / 2), @[@(track)], nil);
      if (part > 0) {
        AAC fc = fill.count > 1 ? AABLerp(fill, max == 1 ? 0 : (CGFloat)i / (max - 1)) : fill[0].unsignedIntValue;
        AABFill(g, AABRoundAll(CGRectMake(px, pr.origin.y, seg * part, H), H / 2), @[@(fc)], nil);
      }
    }
  });
  return hi;
}

static void AABStroke(CGContextRef g, CGMutablePathRef path, NSArray<NSNumber *> *cs, CGFloat x0, CGFloat x1) {
  if (CGPathIsEmpty(path)) return;
  CGContextAddPath(g, path);
  if (cs.count > 1) {
    CGContextSaveGState(g);
    CGContextReplacePathWithStrokedPath(g);
    CGContextClip(g);
    CGGradientRef gr = AABGradient(cs);
    CGContextDrawLinearGradient(g, gr, CGPointMake(x0, 0), CGPointMake(x1, 0), kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gr);
    CGContextRestoreGState(g);
  } else {
    CGContextSetStrokeColorWithColor(g, AABUI(cs[0].unsignedIntValue).CGColor);
    CGContextStrokePath(g);
  }
}

static CGFloat AABDivider(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color) {
  NSArray<NSNumber *> *cs = !AABA(n, @"color") ? @[@(AABWA(color, 0x38))] : AABColors(AABA(n, @"color"));
  NSString *style = AABAD(n, @"style", AABAD(n, @"type", cs.count > 1 ? @"gradient" : @"line")).lowercaseString;
  if (!cs) cs = @[@(0xFFC4B5FD)];
  CGFloat th = MAX(1 / c->scale, AABPx(c, AABClamp(AABNum(AABA(n, @"thickness"), 1), 0.5, 12)));
  CGFloat space = AABClamp(AABNum(AABA(n, @"spacing"), 8), 0, 64);
  NSString *icon = AABA(n, @"icon");
  CGFloat frac = AABClamp(AABNum(AABA(n, @"width"), 100), 10, 100) / 100;
  CGFloat h = !icon ? MAX(th, 4) : 22;
  AABText *it = icon ? AABPlain(c, icon, cs[cs.count / 2].unsignedIntValue, 16, NO, w, NSTextAlignmentNatural, 0) : nil;
  CGRect R = CGRectMake(x, y + space, w, h);
  CGFloat onePx = 1 / c->scale;
  AABOpAdd(c, ^(CGContextRef g) {
    CGFloat W = R.size.width, lw = W * frac, x0 = R.origin.x + (W - lw) / 2, x1 = x0 + lw, cy = CGRectGetMidY(R);
    CGFloat gapL = x1, gapR = x1;
    if (it) {
      CGFloat iw = it->used, mid = R.origin.x + W / 2;
      gapL = mid - iw / 2 - 8;
      gapR = mid + iw / 2 + 8;
      [it->lm drawGlyphsForGlyphRange:it->glyphs atPoint:CGPointMake(mid - iw / 2, cy - it->h / 2)];
    }
    CGContextSetLineWidth(g, th);
    CGContextSetLineCap(g, kCGLineCapRound);
    if ([style isEqualToString:@"dots"]) {
      CGFloat step = th * 3;
      for (CGFloat px = x0 + th; px <= x1; px += step) {
        if (px > gapL && px < gapR) continue;
        AAC dc = AABLerp(cs, (px - x0) / MAX(onePx, lw));
        CGFloat r = th / 2 + onePx / 2;
        CGContextSetFillColorWithColor(g, AABUI(dc).CGColor);
        CGContextFillEllipseInRect(g, CGRectMake(px - r, cy - r, 2 * r, 2 * r));
      }
      return;
    }
    if ([style isEqualToString:@"dashed"]) {
      CGFloat dash[2] = {th * 4, th * 3};
      CGContextSetLineDash(g, 0, dash, 2);
    }
    CGMutablePathRef path = CGPathCreateMutable();
    void (^seg)(CGFloat, CGFloat, CGFloat) = ^(CGFloat a, CGFloat b, CGFloat yy) {
      if (b - a > onePx) {
        CGPathMoveToPoint(path, NULL, a, yy);
        CGPathAddLineToPoint(path, NULL, b, yy);
      }
    };
    if ([style isEqualToString:@"double"]) {
      CGFloat off = th * 1.5;
      seg(x0, MIN(gapL, x1), cy - off);
      seg(MAX(gapR, x0), x1, cy - off);
      seg(x0, MIN(gapL, x1), cy + off);
      seg(MAX(gapR, x0), x1, cy + off);
    } else {
      seg(x0, MIN(gapL, x1), cy);
      if (it) seg(MAX(gapR, x0), x1, cy);
    }
    AABStroke(g, path, cs, x0, x1);
    CGPathRelease(path);
  });
  return h + 2 * space;
}

static CGFloat AABPic(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w) {
  NSString *align = AABAD(n, @"align", @"center").lowercaseString;
  NSArray<NSString *> *ims = AABImages(c, n);
  BOOL circle = AABEqCI(AABA(n, @"shape"), @"circle");
  CGFloat size = AABNum(AABA(n, @"size"), circle ? 140 : -1);
  CGFloat cy = y;
  BOOL first = YES;
  for (NSString *ref in ims) {
    CGFloat pw = size > 0 ? MIN(w, AABClamp(size, 32, 400)) : w;
    CGFloat px = [align isEqualToString:@"left"] ? x : [align isEqualToString:@"right"] ? x + w - pw : x + (w - pw) / 2;
    if (!first) cy += 10;
    cy += AABPicture(c, ref, n, -1, px, cy, pw);
    first = NO;
  }
  NSString *cap = AABA(n, @"caption");
  NSString *extra = AABWords(n);
  if (!cap && extra.length) cap = extra;
  if (cap.length) {
    int flags = [align isEqualToString:@"left"] ? 0 : [align isEqualToString:@"right"] ? AABRight : AABCenter;
    AABText *t = AABTextView(c, cap, c->sub, AABTSMake(13, flags), w);
    cy += 6;
    AABDrawText(c, t, x, cy, YES);
    cy += t->h;
  }
  return cy - y;
}

static CGFloat AABGallery(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w) {
  NSArray<NSString *> *ims = AABImages(c, n);
  NSInteger count = ims.count;
  NSInteger cols = (NSInteger)AABClamp(AABNum(AABA(n, @"cols"), count == 1 ? 1 : count == 3 ? 3 : 2), 1, 4);
  if (count > 0 && count < cols) cols = count;
  CGFloat gap = AABClamp(AABNum(AABA(n, @"gap"), 6), 0, 24);
  CGFloat ratio = AABClamp(AABNum(AABA(n, @"ratio"), 1), 0.3, 3);
  CGFloat cw = MAX(1, (w - gap * (cols - 1)) / cols), cy = y;
  for (NSInteger i = 0; i < count; i += cols) {
    if (i > 0) cy += gap;
    CGFloat rh = 0;
    for (NSInteger k = 0; k < cols && i + k < count; k++)
      rh = MAX(rh, AABPicture(c, ims[i + k], n, ratio, x + k * (cw + gap), cy, cw));
    cy += rh;
  }
  NSString *cap = AABA(n, @"caption") ?: AABWords(n);
  if (cap.length) {
    AABText *t = AABTextView(c, cap, c->sub, AABTSMake(13, AABCenter), w);
    cy += 6;
    AABDrawText(c, t, x, cy, YES);
    cy += t->h;
  }
  return cy - y;
}

static CGFloat AABLNode(AABCtx *c, AABlockNode *n, CGFloat x, CGFloat y, CGFloat w, AAC color, BOOL top, AABTS ts) {
  w = MAX(1, w);
  if (!n.name) {
    NSString *s = n.text ?: @"";
    if ([AABImgRe() firstMatchInString:s options:0 range:NSMakeRange(0, s.length)]) return AABMixed(c, s, color, top, x, y, w);
    CGFloat px = top ? 10 : 0, py = top ? 4 : 0;
    AABText *t = AABTextView(c, s, color, ts, MAX(1, w - 2 * px));
    AABDrawText(c, t, x + px, y + py, YES);
    return t->h + 2 * py;
  }
  NSString *k = n.name;
  if ([k isEqualToString:@"PIC"]) return AABPic(c, n, x, y, w);
  if ([k isEqualToString:@"GALLERY"]) return AABGallery(c, n, x, y, w);
  if ([k isEqualToString:@"BOX"] || [k isEqualToString:@"CARD"]) return AABBox(c, n, x, y, w, color);
  if ([k isEqualToString:@"CALLOUT"] || [k isEqualToString:@"ALERT"]) return AABCallout(c, n, x, y, w, color);
  if ([k isEqualToString:@"QUOTE"]) return AABQuote(c, n, x, y, w, color);
  if ([k isEqualToString:@"COLLAPSE"]) return AABCollapse(c, n, x, y, w, color);
  if ([k isEqualToString:@"COLS"]) return AABCols(c, n, x, y, w, color);
  // CENTER only sets the LinearLayout's gravity on Android; its full-width children don't move
  if ([k isEqualToString:@"COL"] || [k isEqualToString:@"CENTER"]) return AABColumn(c, n, x, y, w, color, AABGap(n), AABTSMake(15, 0));
  if ([k isEqualToString:@"TABLE"]) return AABTable(c, n, x, y, w, color);
  if ([k isEqualToString:@"SAY"]) return AABSay(c, n, x, y, w, color);
  if ([k isEqualToString:@"SHEET"]) return AABSheet(c, n, x, y, w, color);
  if ([k isEqualToString:@"FIELD"]) return AABField(c, n, x, y, w, color);
  if ([k isEqualToString:@"BAR"]) return AABBar(c, n, x, y, w, color);
  if ([k isEqualToString:@"STAT"]) return AABStat(c, n, x, y, w, color);
  if ([k isEqualToString:@"DIV"] || [k isEqualToString:@"DIVIDER"]) return AABDivider(c, n, x, y, w, color);
  if ([k isEqualToString:@"SPACER"]) return AABClamp(AABNum(AABAD(n, @"h", AABA(n, @"height")), 16), 2, 120);
  if ([k isEqualToString:@"ROOT"]) return AABColumn(c, n, x, y, w, color, 0, AABTSMake(15, 0));
  return 0;
}

#pragma mark - API

static AABCtx *AABMakeCtx(AABlockEnv *env, CGFloat width) {
  AABCtx *c = [AABCtx new];
  c->env = env ?: [AABlockEnv new];
  AAC bg = 0;
  BOOL hasBg = AABFromUI(c->env.background, &bg);
  c->pageBg = hasBg && (bg >> 24) == 0xFF ? bg : (c->env.dark ? 0xFF242424 : 0xFFFFFFFF);
  c->dark = AABLum(c->pageBg) < 0.5;
  AAC tc = 0;
  c->text = AABFromUI(c->env.textColor, &tc) ? tc : (c->dark ? 0xFFF1F1F1 : 0xFF333333);
  c->sub = AABWA(c->text, 0xCC);
  c->scale = c->env.scale > 0 ? MIN(c->env.scale, 4) : 3;
  c->screen = c->env.screenWidth > 0 ? c->env.screenWidth : width;
  NSMutableSet *set = c->env.openSections;
  if (set) {
    @synchronized(set) {
      c->open = [set copy];
    }
  }
  c->styled = [NSMutableDictionary dictionary];
  return c;
}

// AltBlocks.view: the outer list; a single block gets its own margins
static CGFloat AABTop(AABCtx *c, AABlockNode *n, CGFloat w) {
  AABTS ts = AABTSMake(15, 0);
  if ([n.name isEqualToString:@"ROOT"]) {
    CGFloat cy = 4;
    for (AABlockNode *k in n.children) {
      if (!k.name) {
        cy += AABLNode(c, k, 0, cy, w, c->text, YES, ts);
        continue;
      }
      CGFloat mh = AABClamp(AABNum(AABA(k, @"margin"), 10), 0, 32);
      cy += 4;
      cy += AABLNode(c, k, mh, cy, w - 2 * mh, c->text, YES, ts);
      cy += 4;
    }
    return cy + 4;
  }
  if (!n.name) return AABLNode(c, n, 0, 0, w, c->text, YES, ts);
  CGFloat mh = AABClamp(AABNum(AABA(n, @"margin"), 10), 0, 32);
  return 4 + AABLNode(c, n, mh, 4, w - 2 * mh, c->text, YES, ts) + 4;
}

CGFloat AABlockHeight(id node, CGFloat width, AABlockEnv *env) {
  if (![node isKindOfClass:AABlockNode.class] || !(width > 0)) return 0;
  @try {
    AABCtx *c = AABMakeCtx(env, width);
    return AABUp(c, AABTop(c, node, width));
  } @catch (NSException *e) {
    return 0;
  }
}

UIImage *AABlockRender(id node, CGFloat width, AABlockEnv *env) {
  if (![node isKindOfClass:AABlockNode.class] || !(width > 0)) return nil;
  @try {
    AABCtx *c = AABMakeCtx(env, width);
    c->rec = [NSMutableArray array];
    CGFloat h = AABUp(c, AABTop(c, node, width));
    if (!(h > 0)) return nil;
    CGFloat scale = c->scale;
    // keep one bitmap under ~192 MB
    double bytes = width * scale * h * scale * 4;
    if (bytes > 192e6) scale = MAX(0.25, sqrt(192e6 / (width * h * 4)));
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = scale;
    fmt.opaque = NO;
    if (@available(iOS 12.0, *)) fmt.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width, h) format:fmt];
    NSArray<AABOp> *ops = c->rec;
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
      CGContextRef g = ctx.CGContext;
      for (AABOp op in ops) {
        CGContextSaveGState(g);
        @try {
          op(g);
        } @catch (NSException *e) {
        }
        CGContextRestoreGState(g);
      }
    }];
  } @catch (NSException *e) {
    return nil;
  }
}

NSString *AABlockActionAt(id node, CGFloat width, AABlockEnv *env, CGPoint p) {
  if (![node isKindOfClass:AABlockNode.class] || !(width > 0)) return nil;
  @try {
    AABCtx *c = AABMakeCtx(env, width);
    c->hits = [NSMutableArray array];
    AABTop(c, node, width);
    for (NSArray *hit in c->hits.reverseObjectEnumerator) {
      CGRect r = [hit[0] CGRectValue];
      if (!CGRectContainsPoint(r, p)) continue;
      if ([hit[1] isKindOfClass:NSString.class]) return hit[1];
      AABText *t = hit[1];
      CGPoint o = [hit[2] CGPointValue];
      CGPoint lp = CGPointMake(p.x - o.x, p.y - o.y);
      if (!t->glyphs.length) continue;
      NSUInteger gi = [t->lm glyphIndexForPoint:lp inTextContainer:t->tc fractionOfDistanceThroughGlyph:NULL];
      CGRect gr = [t->lm boundingRectForGlyphRange:NSMakeRange(gi, 1) inTextContainer:t->tc];
      if (!CGRectContainsPoint(CGRectInset(gr, -2, -3), lp)) continue;
      NSUInteger ci = [t->lm characterIndexForGlyphAtIndex:gi];
      if (ci >= t->storage.length) continue;
      id act = [t->storage attribute:AABlockActionAttributeName atIndex:ci effectiveRange:NULL];
      if ([act isKindOfClass:NSString.class]) return act;
      id link = [t->storage attribute:NSLinkAttributeName atIndex:ci effectiveRange:NULL];
      if ([link isKindOfClass:NSURL.class]) return [@"link:" stringByAppendingString:[link absoluteString]];
      if ([link isKindOfClass:NSString.class]) return [@"link:" stringByAppendingString:link];
    }
  } @catch (NSException *e) {
  }
  return nil;
}

BOOL AABlockToggle(AABlockEnv *env, NSString *action) {
  if (![action isKindOfClass:NSString.class] || ![action hasPrefix:@"toggle:"] || !env) return NO;
  NSString *key = [action substringFromIndex:7];
  if (!key.length) return NO;
  if (!env.openSections) env.openSections = [NSMutableSet set];
  NSMutableSet *set = env.openSections;
  @synchronized(set) {
    if ([set containsObject:key]) [set removeObject:key];
    else [set addObject:key];
  }
  return YES;
}
