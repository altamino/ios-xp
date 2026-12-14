#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "AltBlocks.h"
#import "AltMark.h"
#import "AAChatUI.h"

// AltMark editor bar: a keyboard toolbar for posts, wikis and bios, ported from
// the Android client's AltEditorBar.java (the visual block editor is left out).
// Every change goes through the text view's own text input, so it can be undone.

#pragma mark - tags (AltWordRange.java, AltLineStyle.java)

@interface AAEdTag : NSObject {
@public
  NSInteger a, b;
  BOOL close;
  NSString *name;
  __unsafe_unretained AAEdTag *pair;
}
@end
@implementation AAEdTag
@end

// tag names, as in AltMark.java / AltMarkFx.java
static NSString *const AAStyleNames = @"COLOR|GRADIENT|RAINBOW|SIZE|HL|BG|GLOW|SHADOW|OUTLINE|OPACITY|FONT|MONO|CAPS|SPACE|SUP|SUBSCRIPT|NEON|BLUR|SLANT|WIDE|NARROW|CODE|NOTE|GLITCH|EMBOSS|WAVY|DOTTED|DU|BORDER|PILL|KBD|MIRROR|FLIP|ROTATE|METAL|VGRADIENT|HOLO|MARKER|CIRCLE|STAMP|HOLLOW|LONG|WAVE|UL|RUBY|ALT|STRIPES|FADE|COPY|SECRET";
static NSString *const AALineNames = @"R|H1|H2|QUOTE|INDENT|DIV|BAR|RATING|FRAME|CARD|CHECK|TODO|LI|ARROW|STAR|CHAPTER|GAP|PROGRESS|BOX|BANNER|SMALL|CITE|ALERT|CHAR|FIELD|DOTS|HEARTS|NUM";
static NSString *const AARoleplayNames = @"SH|OOC|SFX|SYS|ENV|N|A|D|T|W";
static NSString *const AAArg = @"(?:=[^\\[\\]\\n]{1,80})?";

static NSRegularExpression *AARe(NSString *pattern) {
  return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
}
static NSRegularExpression *AATokenRe(void) {
  static NSRegularExpression *re;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ re = AARe(@"\\[[^\\[\\]\\r\\n]{1,400}\\]"); });
  return re;
}
static NSRegularExpression *AATagRe(void) {
  static NSRegularExpression *re;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ re = AARe([NSString stringWithFormat:@"^\\[(/?)(B|I|U|S|SPOILER|%@)%@\\]$", AAStyleNames, AAArg]); });
  return re;
}
// a line prefix: the old [BCIUS] markers or a known [NAME] / [NAME=value]
static NSRegularExpression *AAPrefixRe(void) {
  static NSRegularExpression *re;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ re = AARe([NSString stringWithFormat:@"\\[(?:([BCIUS]+)|(%@|%@|%@)%@)\\]", AAStyleNames, AALineNames, AARoleplayNames, AAArg]); });
  return re;
}

static BOOL AASpace(unichar c) {
  return [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:c];
}

static NSArray<AAEdTag *> *AAEdTags(NSString *raw) {
  NSMutableArray *out = [NSMutableArray array], *stack = [NSMutableArray array];
  for (NSTextCheckingResult *m in [AATokenRe() matchesInString:raw options:0 range:NSMakeRange(0, raw.length)]) {
    NSString *token = [raw substringWithRange:m.range];
    NSTextCheckingResult *k = [AATagRe() firstMatchInString:token options:0 range:NSMakeRange(0, token.length)];
    AAEdTag *t = [AAEdTag new];
    t->a = m.range.location;
    t->b = NSMaxRange(m.range);
    if (k) {
      t->close = [k rangeAtIndex:1].length > 0;
      t->name = [token substringWithRange:[k rangeAtIndex:2]].uppercaseString;
      AAEdTag *top = stack.lastObject;
      if (!t->close) [stack addObject:t];
      else if (top && [top->name isEqualToString:t->name]) {
        [stack removeLastObject];
        top->pair = t;
        t->pair = top;
      } else [stack removeAllObjects];
    } else {
      t->name = @"";
      [stack removeAllObjects];
    }
    [out addObject:t];
  }
  return out;
}

// a and b don't split a tag or only part of a styled run
static BOOL AASafe(NSString *raw, NSInteger a, NSInteger b, NSArray<AAEdTag *> *tags) {
  for (AAEdTag *t in tags ?: AAEdTags(raw)) {
    if ((a > t->a && a < t->b) || (b > t->a && b < t->b)) return NO;
    if (t->pair && !t->close) {
      BOOL left = a >= t->b && a <= t->pair->a, right = b >= t->b && b <= t->pair->a;
      BOOL all = a <= t->a && b >= t->pair->b, disjoint = b <= t->a || a >= t->pair->b;
      if (!all && !disjoint && !(left && right)) return NO;
    }
  }
  return YES;
}

// The word before the caret, with any complete style pairs around it.
// NO with *blocked: the caret is inside markup. NO alone: there's no word.
static BOOL AAWordRange(NSString *raw, NSInteger caret, NSRange *out, BOOL *blocked) {
  *blocked = NO;
  if (caret <= 0 || caret > (NSInteger)raw.length || AASpace([raw characterAtIndex:caret - 1])) return NO;
  NSArray<AAEdTag *> *tags = AAEdTags(raw);
  for (AAEdTag *t in tags) {
    if (caret > t->a && caret < t->b) { *blocked = YES; return NO; }
    if (t->close && t->pair && t->pair->b == t->a && (caret == t->a || caret == t->b)) return NO;
  }
  NSMutableString *visible = [NSMutableString string];
  NSMutableData *mapData = [NSMutableData data];
  NSInteger p = 0, vc = 0, n = raw.length;
  void (^add)(unichar, NSInteger) = ^(unichar c, NSInteger at) {
    [visible appendString:[NSString stringWithCharacters:&c length:1]];
    [mapData appendBytes:&at length:sizeof(NSInteger)];
  };
  for (AAEdTag *t in tags) {
    while (p < t->a) { if (p < caret) vc++; add([raw characterAtIndex:p], p); p++; }
    if (!t->pair) { add(' ', t->a); if (t->b <= caret) vc++; }
    p = t->b;
  }
  while (p < n) { if (p < caret) vc++; add([raw characterAtIndex:p], p); p++; }
  const NSInteger *map = mapData.bytes;
  if (vc == 0 || AASpace([visible characterAtIndex:vc - 1])) return NO;
  NSInteger l = vc - 1, r = vc;
  while (l > 0 && !AASpace([visible characterAtIndex:l - 1])) l--;
  while (r < (NSInteger)visible.length && !AASpace([visible characterAtIndex:r])) r++;
  NSInteger a = map[l], b = map[r - 1] + 1;
  BOOL changed;
  do {
    changed = NO;
    for (AAEdTag *t in tags) {
      if (t->close || !t->pair) continue;
      if (a <= t->b && b >= t->pair->a && a < t->pair->a && b > t->b) {
        if (a > t->a) { a = t->a; changed = YES; }
        if (b < t->pair->b) { b = t->pair->b; changed = YES; }
      }
    }
  } while (changed);
  if (!AASafe(raw, a, b, tags)) { *blocked = YES; return NO; }
  *out = NSMakeRange(a, b - a);
  return YES;
}

// removes complete style pairs
static NSString *AAClearPairs(NSString *raw) {
  NSArray<AAEdTag *> *tags = AAEdTags(raw);
  NSMutableString *out = [raw mutableCopy];
  for (AAEdTag *t in tags.reverseObjectEnumerator)
    if (t->pair) [out deleteCharactersInRange:NSMakeRange(t->a, t->b - t->a)];
  return out;
}

// The line with its prefix tags changed: the old markers merged into one, alignment,
// headings and list markers replacing their own kind.
static NSString *AALineChange(NSString *line, NSString *requested) {
  NSInteger p = 0, n = line.length;
  NSMutableString *legacy = [NSMutableString string];
  NSMutableArray<NSString *> *keys = [NSMutableArray array];
  NSMutableDictionary<NSString *, NSString *> *extras = [NSMutableDictionary dictionary];
  void (^put)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
    if (!extras[k]) [keys addObject:k];
    extras[k] = v;
  };
  void (^drop)(NSString *) = ^(NSString *k) {
    [keys removeObject:k];
    [extras removeObjectForKey:k];
  };
  while (p < n) {
    NSTextCheckingResult *m = [AAPrefixRe() firstMatchInString:line options:NSMatchingAnchored range:NSMakeRange(p, n - p)];
    if (!m) break;
    BOOL old = [m rangeAtIndex:1].location != NSNotFound;
    NSString *name = [line substringWithRange:[m rangeAtIndex:old ? 1 : 2]].uppercaseString;
    NSString *close = [NSString stringWithFormat:@"[/%@]", name];
    // a complete pair on the line is inline styling
    if ([line rangeOfString:close options:NSCaseInsensitiveSearch range:NSMakeRange(NSMaxRange(m.range), n - NSMaxRange(m.range))].location != NSNotFound) break;
    if (old) {
      for (NSUInteger i = 0; i < name.length; i++) {
        NSString *c = [name substringWithRange:NSMakeRange(i, 1)];
        if (![legacy containsString:c]) [legacy appendString:c];
      }
    } else put(name, [line substringWithRange:m.range]);
    p = NSMaxRange(m.range);
  }
  if (requested.length) {
    NSString *name = [requested componentsSeparatedByString:@"="].firstObject.uppercaseString;
    NSString *tag = [NSString stringWithFormat:@"[%@]", requested];
    if ([name isEqual:@"LEFT"] || [name isEqual:@"C"] || [name isEqual:@"R"]) {
      [legacy replaceOccurrencesOfString:@"C" withString:@"" options:0 range:NSMakeRange(0, legacy.length)];
      drop(@"R");
      if ([name isEqual:@"C"]) [legacy appendString:@"C"];
      else if ([name isEqual:@"R"]) put(@"R", @"[R]");
    } else if ([name isEqual:@"H1"] || [name isEqual:@"H2"]) {
      drop(@"H1"); drop(@"H2");
      put(name, tag);
    } else if ([@[@"LI", @"CHECK", @"TODO", @"NUM", @"ARROW", @"STAR"] containsObject:name]) {
      for (NSString *k in @[@"LI", @"CHECK", @"TODO", @"NUM", @"ARROW", @"STAR"]) drop(k);
      put(name, tag);
    } else put(name, tag);
  }
  if (extras[@"R"]) [legacy replaceOccurrencesOfString:@"C" withString:@"" options:0 range:NSMakeRange(0, legacy.length)];
  NSMutableString *out = [NSMutableString string];
  if (legacy.length) {
    [out appendString:@"["];
    for (NSString *c in @[@"B", @"C", @"I", @"U", @"S"]) if ([legacy containsString:c]) [out appendString:c];
    [out appendString:@"]"];
  }
  for (NSString *k in keys) [out appendString:extras[k]];
  [out appendString:[line substringFromIndex:p]];
  return out;
}

static BOOL AAHasImage(NSString *s) {
  return [s rangeOfString:@"[IMG=" options:NSCaseInsensitiveSearch].location != NSNotFound;
}
// a value that can go inside a tag
static NSString *AASafeValue(NSString *x) {
  for (NSString *bad in @[@"[", @"]"]) x = [x stringByReplacingOccurrencesOfString:bad withString:@""];
  for (NSString *bad in @[@"\n", @"\r", @";"]) x = [x stringByReplacingOccurrencesOfString:bad withString:@" "];
  return [x stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

#pragma mark - lists

static NSArray<NSString *> *AASplit(NSString *s) { return [s componentsSeparatedByString:@","]; }
static NSString *const AAFonts = @"serif,mono,sans,condensed,light,thin,medium,black,cursive,casual,smallcaps";
static NSString *const AAFancy = @"bold,italic,bolditalic,script,boldscript,gothic,boldgothic,double,sans,sansbold,sansitalic,sansbolditalic,typewriter,wide,spaced,bubble,darkbubble,square,darksquare,smallcaps,tiny,parens,upside,alt,upper,lower,hearts,stars,flowers,strike,under,slash,dots,overline,doubleunder,cross,tilde,zalgo";
static NSString *const AAGradients = @"fire,ice,ocean,sunset,galaxy,candy,forest,toxic,peach,mint,lavender,aurora,cherry,night,pastel,gold,blood,sky,lemon,berry,coffee,vaporwave,neon,trans,pride";
static NSString *const AAPalette = @"#FFFFFF,#E5E7EB,#9CA3AF,#4B5563,#111827,#000000,#F87171,#EF4444,#F97316,#F59E0B,#FACC15,#A3E635,#4ADE80,#16A34A,#2DD4BF,#06B6D4,#38BDF8,#2563EB,#818CF8,#8B5CF6,#A855F7,#D946EF,#EC4899,#F9A8D4,#FECACA,#FED7AA,#FEF08A,#BBF7D0,#BAE6FD,#DDD6FE";
static NSString *const AADividers = @"line,stars,hearts,flowers,moon,dots,waves,sparkle,bows,diamonds,arrows,music,crown,gothic,kawaii,clouds,snow,leaves,ribbon,chess,space,zigzag,double,paws,cat,coffee,fire,lightning,skull,butterfly,cherry,sun,planets,dashed,beads,vine,bubbles,swords,cards,rose,ghost,anchor,heartline,starline";
static NSString *const AAFrames = @"brackets,lens,shell,kawaii,stars,quotes,hearts,wings,crown,flowers,chevron,sparkle,arrow,moon,music,bows,diamond,cross,paws,fire,skull,butterfly,cat,bear,sword,cards,sun,cherry,lotus,angle,double,star2,dots,box,fish,ghost,snow,rose";

static UIColor *AAHexColor(NSString *hex) {
  unsigned v = 0;
  [[NSScanner scannerWithString:[hex stringByReplacingOccurrencesOfString:@"#" withString:@""]] scanHexInt:&v];
  return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
}
static NSString *AAHexString(UIColor *c) {
  CGFloat r = 0, g = 0, b = 0, a = 1;
  if (![c getRed:&r green:&g blue:&b alpha:&a]) { [c getWhite:&r alpha:&a]; g = b = r; }
  int R = (int)lround(MAX(0, MIN(1, r)) * 255), G = (int)lround(MAX(0, MIN(1, g)) * 255), B = (int)lround(MAX(0, MIN(1, b)) * 255);
  return [NSString stringWithFormat:@"#%02X%02X%02X", R, G, B];
}
static UIImage *AASwatch(UIColor *c) {
  UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(22, 22)];
  UIImage *image = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
    [c setFill];
    UIBezierPath *p = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 20, 20)];
    [p fill];
    [[UIColor colorWithWhite:0.5 alpha:0.4] setStroke];
    [p stroke];
  }];
  return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
// a strip of the gradient, drawn by AltMark itself
static UIImage *AAGradientSwatch(NSString *tag, NSString *name) {
  NSString *raw = [NSString stringWithFormat:@"[%@=%@]██████████[/%@]", tag, name, tag];
  NSAttributedString *s = AABlockDefaultText(raw, [UIFont systemFontOfSize:9], UIColor.grayColor);
  if (!s.length) return nil;
  CGSize size = s.size;
  if (size.width < 4) return nil;
  UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
    [s drawAtPoint:CGPointZero];
  }];
  return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

#pragma mark - the bar

API_AVAILABLE(ios(14.0))
@interface AAEditorBar : UIInputView <UIColorPickerViewControllerDelegate>
@property(nonatomic, weak) UITextView *tv;
@property(nonatomic, strong) UIButton *undoButton, *redoButton;
@property(nonatomic, copy) NSString *pickTag;
@property(nonatomic) NSRange pickRange;
- (UIViewController *)owner;
- (void)put:(NSString *)s;
- (void)insert:(NSString *)s;
@end

API_AVAILABLE(ios(14.0))
@interface AAEditorBar (Guide)
- (void)showGuide;
@end

@implementation AAEditorBar

static const CGFloat AARowHeight = 42;

- (instancetype)initWithTextView:(UITextView *)tv {
  CGFloat w = UIScreen.mainScreen.bounds.size.width;
  if (!(self = [super initWithFrame:CGRectMake(0, 0, w, AARowHeight * 2 + 1) inputViewStyle:UIInputViewStyleKeyboard])) return nil;
  _tv = tv;
  self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
  self.allowsSelfSizing = NO;

  self.undoButton = [self symbol:@"arrow.uturn.backward" label:AAT(@"Undo", @"Отменить") action:@selector(undo)];
  self.redoButton = [self symbol:@"arrow.uturn.forward" label:AAT(@"Redo", @"Повторить") action:@selector(redo)];
  UIButton *insert = [self symbol:@"plus.square" label:AAT(@"Insert a block", @"Вставить блок") menu:[self insertMenu]];
  UIButton *templates = [self symbol:@"doc.text" label:AAT(@"Templates", @"Шаблоны") menu:[self templateMenu]];
  UIButton *symbols = [self symbol:@"star" label:AAT(@"Decorative symbols", @"Символы") menu:[self symbolMenu]];
  UIButton *guide = [self symbol:@"questionmark.circle" label:AAT(@"Formatting guide", @"Справка по форматам") action:@selector(showGuide)];
  UIStackView *top = [self row:@[self.undoButton, self.redoButton, insert, templates, symbols, guide]];

  UIFont *f = [UIFont systemFontOfSize:17];
  UIButton *b = [self text:@"B" font:[UIFont boldSystemFontOfSize:17] attrs:nil label:AAT(@"Bold", @"Жирный") tag:@"B"];
  UIButton *i = [self text:@"I" font:[UIFont italicSystemFontOfSize:17] attrs:nil label:AAT(@"Italic", @"Курсив") tag:@"I"];
  UIButton *u = [self text:@"U" font:f attrs:@{NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle)} label:AAT(@"Underline", @"Подчёркнутый") tag:@"U"];
  UIButton *s = [self text:@"S" font:f attrs:@{NSStrikethroughStyleAttributeName: @(NSUnderlineStyleSingle)} label:AAT(@"Strikethrough", @"Зачёркнутый") tag:@"S"];
  UIButton *type = [self symbol:@"textformat.size" label:AAT(@"Typography", @"Шрифт") menu:[self typeMenu]];
  UIButton *color = [self symbol:@"paintpalette" label:AAT(@"Text color", @"Цвет текста") menu:[self colorMenu]];
  UIButton *para = [self symbol:@"text.alignleft" label:AAT(@"Paragraph", @"Абзац") menu:[self paragraphMenu]];
  UIButton *more = [self symbol:@"ellipsis.circle" label:AAT(@"More formatting", @"Ещё форматы") menu:[self moreMenu]];
  UIStackView *bottom = [self row:@[b, i, u, s, type, color, para, more]];

  UIView *line = [UIView new];
  line.backgroundColor = [UIColor.separatorColor colorWithAlphaComponent:0.5];
  UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[top, line, bottom]];
  all.axis = UILayoutConstraintAxisVertical;
  all.translatesAutoresizingMaskIntoConstraints = NO;
  [self addSubview:all];
  [NSLayoutConstraint activateConstraints:@[
    [all.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:4],
    [all.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-4],
    [all.topAnchor constraintEqualToAnchor:self.topAnchor],
    [top.heightAnchor constraintEqualToConstant:AARowHeight],
    [bottom.heightAnchor constraintEqualToConstant:AARowHeight],
    [line.heightAnchor constraintEqualToConstant:1 / UIScreen.mainScreen.scale],
  ]];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshUndo) name:UITextViewTextDidChangeNotification object:tv];
  [self refreshUndo];
  return self;
}

- (void)dealloc {
  [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (CGSize)intrinsicContentSize {
  return CGSizeMake(UIViewNoIntrinsicMetric, AARowHeight * 2 + 1);
}

- (UIStackView *)row:(NSArray *)views {
  UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:views];
  row.distribution = UIStackViewDistributionFillEqually;
  row.alignment = UIStackViewAlignmentFill;
  return row;
}

- (UIButton *)plain:(NSString *)label {
  UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
  button.tintColor = UIColor.labelColor;
  button.accessibilityLabel = label;
  button.pointerInteractionEnabled = YES;
  return button;
}
- (UIButton *)symbol:(NSString *)name label:(NSString *)label action:(SEL)action {
  UIButton *button = [self plain:label];
  [button setImage:[UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
  [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  return button;
}
- (UIButton *)symbol:(NSString *)name label:(NSString *)label menu:(UIMenu *)menu {
  UIButton *button = [self plain:label];
  [button setImage:[UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
  button.menu = menu;
  button.showsMenuAsPrimaryAction = YES;
  return button;
}
- (UIButton *)text:(NSString *)title font:(UIFont *)font attrs:(NSDictionary *)attrs label:(NSString *)label tag:(NSString *)tag {
  UIButton *button = [self plain:label];
  NSMutableDictionary *a = [@{NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.labelColor} mutableCopy];
  [a addEntriesFromDictionary:attrs ?: @{}];
  [button setAttributedTitle:[[NSAttributedString alloc] initWithString:title attributes:a] forState:UIControlStateNormal];
  __weak typeof(self) weak = self;
  [button addAction:[UIAction actionWithHandler:^(UIAction *x) { [weak wrap:tag]; }] forControlEvents:UIControlEventTouchUpInside];
  return button;
}

#pragma mark editing

- (void)toast:(NSString *)text {
  UIWindow *window = self.window ?: self.tv.window;
  if (!window || !text.length) return;
  UILabel *label = [UILabel new];
  label.text = text;
  label.numberOfLines = 3;
  label.textAlignment = NSTextAlignmentCenter;
  label.textColor = UIColor.whiteColor;
  label.font = [UIFont systemFontOfSize:14];
  label.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.92];
  label.layer.cornerRadius = 12;
  label.clipsToBounds = YES;
  CGSize size = [label sizeThatFits:CGSizeMake(MIN(320, window.bounds.size.width - 48) - 24, 200)];
  // just above the bar, where the keyboard doesn't cover it
  CGFloat top = self.window ? [self convertRect:self.bounds toView:window].origin.y : window.bounds.size.height - 300;
  label.frame = CGRectMake((window.bounds.size.width - size.width - 24) / 2, top - size.height - 28, size.width + 24, size.height + 16);
  label.alpha = 0;
  [window addSubview:label];
  [UIView animateWithDuration:0.2 animations:^{ label.alpha = 1; } completion:^(BOOL done) {
    [UIView animateWithDuration:0.3 delay:1.8 options:0 animations:^{ label.alpha = 0; } completion:^(BOOL d) { [label removeFromSuperview]; }];
  }];
}

- (NSString *)raw {
  return self.tv.text ?: @"";
}
- (NSRange)selection {
  NSRange r = self.tv.selectedRange;
  NSUInteger n = self.raw.length;
  if (r.location == NSNotFound || r.location > n) return NSMakeRange(n, 0);
  if (NSMaxRange(r) > n) r.length = n - r.location;
  return r;
}

// Replaces r with s through the text view's input, so the app sees a normal edit
// and Undo can take it back. sel: the selection after the edit.
- (BOOL)replace:(NSRange)r with:(NSString *)s select:(NSRange)sel {
  UITextView *tv = self.tv;
  NSString *raw = self.raw;
  if (!tv || NSMaxRange(r) > raw.length) return NO;
  id<UITextViewDelegate> d = tv.delegate;
  if ([d respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)] &&
      ![d textView:tv shouldChangeTextInRange:r replacementText:s]) {
    [self toast:AAT(@"Text limit reached", @"Достигнут лимит текста")];
    return NO;
  }
  UITextPosition *a = [tv positionFromPosition:tv.beginningOfDocument offset:r.location];
  UITextPosition *b = a ? [tv positionFromPosition:a offset:r.length] : nil;
  UITextRange *range = b ? [tv textRangeFromPosition:a toPosition:b] : nil;
  if (!range) return NO;
  [tv.undoManager beginUndoGrouping];
  [tv replaceRange:range withText:s];
  [tv.undoManager endUndoGrouping];
  NSUInteger n = self.raw.length;
  sel.location = MIN(sel.location, n);
  sel.length = MIN(sel.length, n - sel.location);
  tv.selectedRange = sel;
  [tv scrollRangeToVisible:sel];
  if ([d respondsToSelector:@selector(textViewDidChange:)]) [d textViewDidChange:tv];
  [self refreshUndo];
  return YES;
}

- (void)refreshUndo {
  NSUndoManager *undo = self.tv.undoManager;
  self.undoButton.enabled = undo.canUndo;
  self.redoButton.enabled = undo.canRedo;
}
- (void)undo {
  NSUndoManager *undo = self.tv.undoManager;
  if (!undo.canUndo) return;
  [undo undo];
  [self afterHistory];
}
- (void)redo {
  NSUndoManager *undo = self.tv.undoManager;
  if (!undo.canRedo) return;
  [undo redo];
  [self afterHistory];
}
- (void)afterHistory {
  id<UITextViewDelegate> d = self.tv.delegate;
  if ([d respondsToSelector:@selector(textViewDidChange:)]) [d textViewDidChange:self.tv];
  [self refreshUndo];
}

// [TAG]selection[/TAG]; with no selection, the word before the cursor
- (void)wrap:(NSString *)tag {
  NSString *raw = self.raw;
  NSRange sel = self.selection;
  NSInteger x = sel.location, y = NSMaxRange(sel);
  BOOL word = NO;
  if (x == y) {
    NSRange r;
    BOOL blocked;
    if (AAWordRange(raw, x, &r, &blocked)) { x = r.location; y = NSMaxRange(r); word = YES; }
    else if (blocked) { [self toast:AAT(@"Move the cursor outside the formatting tags", @"Переместите курсор за пределы тегов")]; return; }
  }
  if (!AASafe(raw, x, y, nil)) { [self toast:AAT(@"Select a complete formatted word", @"Выделите слово целиком вместе с форматом")]; return; }
  NSRange eq = [tag rangeOfString:@"="];
  NSString *open = [NSString stringWithFormat:@"[%@]", tag];
  NSString *close = [NSString stringWithFormat:@"[/%@]", eq.location == NSNotFound ? tag : [tag substringToIndex:eq.location]];
  NSString *inner = [raw substringWithRange:NSMakeRange(x, y - x)];
  if (word && [inner containsString:open] && [inner containsString:close]) return;
  NSString *s = [NSString stringWithFormat:@"%@%@%@", open, inner, close];
  NSRange after = word ? NSMakeRange(x + s.length, 0) : NSMakeRange(x + open.length, inner.length);
  [self replace:NSMakeRange(x, y - x) with:s select:after];
}

- (void)wrapPair:(NSString *)a :(NSString *)b {
  NSRange sel = self.selection;
  NSString *inner = [self.raw substringWithRange:sel];
  [self replace:sel with:[NSString stringWithFormat:@"%@%@%@", a, inner, b] select:NSMakeRange(sel.location + a.length, inner.length)];
}

// a prefix tag on every selected line
- (void)line:(NSString *)tag {
  NSString *raw = self.raw;
  NSRange sel = self.selection;
  NSInteger x = sel.location, y = NSMaxRange(sel), n = raw.length;
  NSInteger a = x == 0 ? 0 : (NSInteger)[raw rangeOfString:@"\n" options:NSBackwardsSearch range:NSMakeRange(0, x)].location;
  a = (x == 0 || a == NSNotFound) ? 0 : a + 1;
  NSInteger last = (y > x && [raw characterAtIndex:y - 1] == '\n') ? y - 1 : y;
  NSInteger b = [raw rangeOfString:@"\n" options:0 range:NSMakeRange(last, n - last)].location;
  if (b == NSNotFound) b = n;
  NSString *old = [raw substringWithRange:NSMakeRange(a, b - a)];
  NSMutableArray *lines = [[old componentsSeparatedByString:@"\n"] mutableCopy];
  for (NSUInteger i = 0; i < lines.count; i++) {
    // never a heading on a block or an image line
    if (AABlocksHasMarkup(lines[i]) || AAHasImage(lines[i])) continue;
    lines[i] = AALineChange(lines[i], tag);
  }
  NSString *next = [lines componentsJoinedByString:@"\n"];
  if ([next isEqualToString:old]) return;
  [self replace:NSMakeRange(a, b - a) with:next select:NSMakeRange(a + next.length, 0)];
}

// on its own line after the selection
- (void)insert:(NSString *)s {
  NSString *raw = self.raw;
  NSInteger x = NSMaxRange(self.selection);
  NSString *text = [NSString stringWithFormat:@"%@%@\n", (x > 0 && [raw characterAtIndex:x - 1] != '\n') ? @"\n" : @"", s];
  [self replace:NSMakeRange(x, 0) with:text select:NSMakeRange(x + text.length, 0)];
}

- (void)block:(NSString *)tag fallback:(NSString *)fallback {
  NSString *base = [tag componentsSeparatedByString:@";"].firstObject;
  if (self.selection.length)
    [self wrapPair:[NSString stringWithFormat:@"\n[%@]\n", tag] :[NSString stringWithFormat:@"\n[/%@]\n", base]];
  else
    [self insert:[NSString stringWithFormat:@"[%@]\n%@\n[/%@]", tag, fallback, base]];
}

// replaces the selection, if that doesn't split markup
- (void)put:(NSString *)s {
  NSRange sel = self.selection;
  if (!AASafe(self.raw, sel.location, NSMaxRange(sel), nil)) { [self toast:AAT(@"Select a complete formatted word", @"Выделите слово целиком вместе с форматом")]; return; }
  [self replace:sel with:s select:NSMakeRange(sel.location + s.length, 0)];
}

#pragma mark dialogs

- (UIViewController *)owner {
  UIViewController *vc = (self.tv.window ?: self.window).rootViewController;
  while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
  return vc;
}

// asks for one or more values; done gets them trimmed, only when the first isn't empty
- (void)ask:(NSString *)title fields:(NSArray<NSArray<NSString *> *> *)fields done:(void (^)(NSArray<NSString *> *values))done {
  NSRange keep = self.selection;
  UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
  for (NSArray<NSString *> *f in fields)
    [alert addTextFieldWithConfigurationHandler:^(UITextField *t) {
      t.placeholder = f[0];
      t.text = f.count > 1 ? f[1] : @"";
      t.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
  __weak typeof(self) weak = self;
  __weak UIAlertController *weakAlert = alert;
  [alert addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
    [weak.tv becomeFirstResponder];
  }]];
  [alert addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.ok") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
    AAEditorBar *bar = weak;
    if (!bar) return;
    NSMutableArray *values = [NSMutableArray array];
    for (UITextField *t in weakAlert.textFields)
      [values addObject:[t.text ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    [bar.tv becomeFirstResponder];
    bar.tv.selectedRange = keep;
    if ([values.firstObject length]) done(values);
  }]];
  [self.owner presentViewController:alert animated:YES completion:nil];
}

- (void)ask:(NSString *)title hint:(NSString *)hint value:(NSString *)value done:(void (^)(NSString *v))done {
  [self ask:title fields:@[@[hint, value ?: @""]] done:^(NSArray<NSString *> *v) { done(v[0]); }];
}

- (void)pickColorFor:(NSString *)tag {
  self.pickTag = tag;
  self.pickRange = self.selection;
  UIColorPickerViewController *picker = [UIColorPickerViewController new];
  picker.delegate = self;
  picker.supportsAlpha = NO;
  picker.selectedColor = AAHexColor(@"#8B5CF6");
  [self.owner presentViewController:picker animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
  NSString *tag = self.pickTag;
  self.pickTag = nil;
  if (!tag) return;
  [self.tv becomeFirstResponder];
  self.tv.selectedRange = self.pickRange;
  [self wrap:[NSString stringWithFormat:@"%@=%@", tag, AAHexString(picker.selectedColor)]];
}

#pragma mark menus

static UIAction *AAAct(NSString *title, UIImage *image, void (^run)(void)) {
  return [UIAction actionWithTitle:title image:image identifier:nil handler:^(UIAction *a) { run(); }];
}

// TAG=value for each value; previews for gradients
- (UIMenu *)values:(NSString *)title tag:(NSString *)tag list:(NSString *)list {
  NSMutableArray *items = [NSMutableArray array];
  __weak typeof(self) weak = self;
  for (NSString *v in AASplit(list)) {
    UIImage *image = [tag hasSuffix:@"GRADIENT"] ? AAGradientSwatch(tag, v) : nil;
    NSString *label = v;
    if ([tag isEqual:@"FANCY"]) {
      // the converted letters, when AltMark changes them
      NSString *sample = AABlockDefaultText([NSString stringWithFormat:@"[FANCY=%@]Sample[/FANCY]", v], nil, nil).string;
      if (sample.length && ![sample isEqualToString:@"Sample"]) label = [NSString stringWithFormat:@"%@  ·  %@", v, sample];
    }
    [items addObject:AAAct(label, image, ^{ [weak wrap:[NSString stringWithFormat:@"%@=%@", tag, v]]; })];
  }
  return [UIMenu menuWithTitle:title children:items];
}

// presets, then the system picker
- (UIMenu *)colors:(NSString *)title tag:(NSString *)tag {
  __weak typeof(self) weak = self;
  NSMutableArray *swatches = [NSMutableArray array];
  for (NSString *hex in AASplit(AAPalette))
    [swatches addObject:AAAct(hex, AASwatch(AAHexColor(hex)), ^{ [weak wrap:[NSString stringWithFormat:@"%@=%@", tag, hex]]; })];
  UIAction *custom = AAAct(AAT(@"Custom color…", @"Свой цвет…"), [UIImage systemImageNamed:@"eyedropper"], ^{ [weak pickColorFor:tag]; });
  UIMenu *presets = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:swatches];
  return [UIMenu menuWithTitle:title children:@[custom, presets]];
}

- (UIMenu *)typeMenu {
  __weak typeof(self) weak = self;
  return [UIMenu menuWithTitle:@"Aa" children:@[
    [self values:AAT(@"Font", @"Шрифт") tag:@"FONT" list:AAFonts],
    [self values:AAT(@"Fancy letters", @"Особые буквы") tag:@"FANCY" list:AAFancy],
    [self values:AAT(@"Size", @"Размер") tag:@"SIZE" list:@"12,14,16,18,20,24,28,32"],
    [self values:AAT(@"Letter spacing", @"Межбуквенный интервал") tag:@"SPACE" list:@"1,2,3,4,6"],
    AAAct(@"UPPERCASE", nil, ^{ [weak wrap:@"CAPS"]; }),
    AAAct(AAT(@"Monospace", @"Моноширинный"), nil, ^{ [weak wrap:@"MONO"]; }),
    AAAct(AAT(@"Superscript", @"Надстрочный"), nil, ^{ [weak wrap:@"SUP"]; }),
    AAAct(AAT(@"Subscript", @"Подстрочный"), nil, ^{ [weak wrap:@"SUBSCRIPT"]; }),
  ]];
}

- (UIMenu *)effectsMenu {
  __weak typeof(self) weak = self;
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *t in @[@"COLOR", @"GRADIENT", @"VGRADIENT", @"HL", @"BG", @"GLOW", @"NEON", @"OUTLINE", @"SHADOW", @"MARKER", @"PILL", @"BORDER",
                        @"UL", @"WAVY", @"DOTTED", @"DU", @"FADE", @"ALT", @"STRIPES", @"METAL", @"RAINBOW", @"HOLO"]) {
    if ([t isEqual:@"RAINBOW"] || [t isEqual:@"HOLO"]) [items addObject:AAAct(t, nil, ^{ [weak wrap:t]; })];
    else if ([t isEqual:@"METAL"]) [items addObject:[self values:t tag:t list:@"gold,silver,rose,bronze,chrome"]];
    else if ([t containsString:@"GRADIENT"]) [items addObject:[self values:t tag:t list:AAGradients]];
    else if ([t isEqual:@"ALT"] || [t isEqual:@"STRIPES"])
      [items addObject:AAAct(t, nil, ^{
        [weak ask:t hint:AAT(@"Two colors, separated by a comma", @"Два цвета через запятую") value:@"pink,blue" done:^(NSString *v) {
          [weak wrap:[NSString stringWithFormat:@"%@=%@", t, AASafeValue(v)]];
        }];
      })];
    else [items addObject:[self colors:t tag:t]];
  }
  return [UIMenu menuWithTitle:AAT(@"Colors and effects", @"Цвета и эффекты") children:items];
}

- (UIMenu *)colorMenu {
  UIMenu *text = [self colors:AAT(@"Text color", @"Цвет текста") tag:@"COLOR"];
  UIMenu *effects = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[[self effectsMenu]]];
  return [UIMenu menuWithTitle:AAT(@"Color", @"Цвет") children:[@[effects] arrayByAddingObjectsFromArray:text.children]];
}

- (UIMenu *)paragraphMenu {
  __weak typeof(self) weak = self;
  NSArray *labels = @[AAT(@"Left", @"По левому краю"), AAT(@"Center", @"По центру"), AAT(@"Right", @"По правому краю"),
                      AAT(@"Heading 1", @"Заголовок 1"), AAT(@"Heading 2", @"Заголовок 2"), AAT(@"Quote", @"Цитата"),
                      AAT(@"Indent", @"Отступ"), AAT(@"Bullet list", @"Список"), AAT(@"Checklist", @"Чек-лист"), AAT(@"To-do", @"Задача")];
  NSArray *tags = @[@"LEFT", @"C", @"R", @"H1", @"H2", @"QUOTE", @"INDENT=2", @"LI", @"CHECK", @"TODO"];
  NSArray *symbols = @[@"text.alignleft", @"text.aligncenter", @"text.alignright", @"textformat.size.larger", @"textformat.size",
                       @"text.quote", @"increase.indent", @"list.bullet", @"checklist", @"circle"];
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < tags.count; i++) {
    NSString *tag = tags[i];
    [items addObject:AAAct(labels[i], [UIImage systemImageNamed:symbols[i]], ^{ [weak line:tag]; })];
  }
  return [UIMenu menuWithTitle:AAT(@"Paragraph", @"Абзац") children:items];
}

- (UIMenu *)moreMenu {
  __weak typeof(self) weak = self;
  NSMutableArray *styles = [NSMutableArray array];
  for (NSString *t in @[@"SPOILER", @"SECRET", @"COPY", @"NOTE", @"RUBY", @"CODE", @"KBD", @"BLUR", @"GLITCH", @"EMBOSS", @"HOLLOW", @"OPACITY",
                        @"SLANT", @"WIDE", @"NARROW", @"MIRROR", @"FLIP", @"ROTATE", @"WAVE", @"STAMP", @"CIRCLE"]) {
    if ([t isEqual:@"NOTE"] || [t isEqual:@"RUBY"])
      [styles addObject:AAAct(t, nil, ^{
        [weak ask:t hint:AAT(@"Enter text", @"Введите текст") value:@"" done:^(NSString *v) {
          [weak wrap:[NSString stringWithFormat:@"%@=%@", t, AASafeValue(v)]];
        }];
      })];
    else if ([t isEqual:@"OPACITY"]) [styles addObject:[self values:t tag:t list:@"0.25,0.5,0.75,1"]];
    else if ([t isEqual:@"ROTATE"]) [styles addObject:[self values:t tag:t list:@"-15,-10,-5,5,10,15"]];
    else if ([t isEqual:@"HOLLOW"] || [t isEqual:@"STAMP"] || [t isEqual:@"CIRCLE"]) [styles addObject:[self colors:t tag:t]];
    else [styles addObject:AAAct(t, nil, ^{ [weak wrap:t]; })];
  }
  NSMutableArray *frames = [NSMutableArray array];
  for (NSString *f in AASplit(AAFrames)) [frames addObject:AAAct(f, nil, ^{ [weak line:[@"FRAME=" stringByAppendingString:f]]; })];
  NSMutableArray *roleplay = [NSMutableArray array];
  for (NSString *r in @[@"N", @"A", @"D", @"T", @"W", @"SH", @"OOC", @"SFX", @"SYS", @"ENV"]) [roleplay addObject:AAAct(r, nil, ^{ [weak line:r]; })];
  UIMenu *tools = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
    [UIMenu menuWithTitle:@"FRAME" children:frames],
    [UIMenu menuWithTitle:@"Roleplay" children:roleplay],
    [self effectsMenu],
    AAAct(AAT(@"Find and replace", @"Найти и заменить"), [UIImage systemImageNamed:@"magnifyingglass"], ^{ [weak findReplace]; }),
    AAAct(AAT(@"Document info", @"О тексте"), [UIImage systemImageNamed:@"info.circle"], ^{ [weak documentInfo]; }),
    AAAct(AAT(@"Clear selected formatting", @"Убрать формат выделенного"), [UIImage systemImageNamed:@"eraser"], ^{ [weak clearSelection]; }),
  ]];
  return [UIMenu menuWithTitle:AAT(@"More formatting", @"Ещё форматы") children:[@[tools] arrayByAddingObjectsFromArray:styles]];
}

- (UIMenu *)insertMenu {
  __weak typeof(self) weak = self;
  NSString *text = AAT(@"Text", @"Текст");
  NSMutableArray *dividers = [NSMutableArray array];
  for (NSString *d in AASplit(AADividers)) [dividers addObject:AAAct(d, nil, ^{ [weak insert:[NSString stringWithFormat:@"[DIV=%@]", d]]; })];
  NSMutableArray *callouts = [NSMutableArray array];
  for (NSString *t in @[@"info", @"warn", @"danger", @"ok", @"tip", @"love", @"note"])
    [callouts addObject:AAAct(t, nil, ^{ [weak block:[@"CALLOUT;type=" stringByAppendingString:t] fallback:AAT(@"Message", @"Сообщение")]; })];
  NSMutableArray *spaces = [NSMutableArray array];
  for (NSString *h in @[@"4", @"8", @"12", @"16", @"24", @"32"]) [spaces addObject:AAAct(h, nil, ^{ [weak insert:[NSString stringWithFormat:@"[SPACER;h=%@]", h]]; })];
  void (^meter)(NSString *, NSString *, NSString *) = ^(NSString *kind, NSString *title, NSString *label) {
    [weak ask:title fields:@[@[AAT(@"Label", @"Название"), label], @[AAT(@"Value / maximum", @"Значение / максимум"), @"75/100"]] done:^(NSArray<NSString *> *v) {
      NSArray *p = [v[1] componentsSeparatedByString:@"/"];
      NSInteger val = p.count == 2 ? [[p[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] integerValue] : -1;
      NSInteger max = p.count == 2 ? [[p[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] integerValue] : 0;
      if (max > 0 && val >= 0 && val <= max && ([kind isEqual:@"BAR"] || max <= 20))
        [weak insert:[NSString stringWithFormat:@"[%@;label=%@;value=%ld;max=%ld]", kind, AASafeValue(v[0]), (long)val, (long)max]];
      else [weak toast:AAT(@"Invalid value", @"Неверное значение")];
    }];
  };
  return [UIMenu menuWithTitle:AAT(@"Insert", @"Вставить") children:@[
    AAAct(AAT(@"Divider", @"Разделитель"), [UIImage systemImageNamed:@"minus"], ^{ [weak insert:@"[DIVIDER]"]; }),
    [UIMenu menuWithTitle:AAT(@"Decorative divider", @"Декоративный разделитель") children:dividers],
    AAAct(AAT(@"Text box", @"Рамка с текстом"), [UIImage systemImageNamed:@"square"], ^{ [weak block:@"BOX" fallback:text]; }),
    AAAct(AAT(@"Quote", @"Цитата"), [UIImage systemImageNamed:@"text.quote"], ^{ [weak block:@"QUOTE" fallback:AAT(@"Quote", @"Цитата")]; }),
    AAAct(AAT(@"Progress bar", @"Полоса прогресса"), [UIImage systemImageNamed:@"chart.bar.fill"], ^{ meter(@"BAR", AAT(@"Progress bar", @"Полоса прогресса"), @"HP"); }),
    AAAct(AAT(@"Attribute", @"Характеристика"), [UIImage systemImageNamed:@"star.leadinghalf.filled"], ^{ meter(@"STAT", AAT(@"Attribute", @"Характеристика"), @"Strength"); }),
    AAAct(AAT(@"Table", @"Таблица"), [UIImage systemImageNamed:@"tablecells"], ^{ [weak insert:@"[TABLE]\nName | Value\nItem 1 | 10\nItem 2 | 20\n[/TABLE]"]; }),
    AAAct(AAT(@"Two columns", @"Две колонки"), [UIImage systemImageNamed:@"rectangle.split.2x1"], ^{
      [weak insert:[NSString stringWithFormat:@"[COLS]\n[COL;w=1]\n%@\n[/COL]\n[COL;w=1]\n%@\n[/COL]\n[/COLS]", AAT(@"Column one", @"Колонка 1"), AAT(@"Column two", @"Колонка 2")]];
    }),
    AAAct(AAT(@"Collapsible section", @"Раскрывающийся раздел"), [UIImage systemImageNamed:@"chevron.down.square"], ^{
      [weak ask:AAT(@"Collapsible section", @"Раскрывающийся раздел") hint:AAT(@"Title", @"Заголовок") value:AAT(@"Read more", @"Читать дальше") done:^(NSString *v) {
        [weak block:[NSString stringWithFormat:@"COLLAPSE;title=%@;open=false", AASafeValue(v)] fallback:text];
      }];
    }),
    [UIMenu menuWithTitle:AAT(@"Callout", @"Выноска") children:callouts],
    AAAct(AAT(@"Dialogue", @"Реплика"), [UIImage systemImageNamed:@"bubble.left"], ^{
      [weak ask:AAT(@"Dialogue", @"Реплика") hint:AAT(@"Character name", @"Имя персонажа") value:@"Alex" done:^(NSString *v) {
        [weak block:[@"SAY;name=" stringByAppendingString:AASafeValue(v)] fallback:AAT(@"Dialogue", @"Реплика")];
      }];
    }),
    AAAct(AAT(@"Character sheet", @"Анкета персонажа"), [UIImage systemImageNamed:@"person.text.rectangle"], ^{
      [weak insert:[NSString stringWithFormat:@"[SHEET;title=%@]\n[FIELD;label=Name]Alex[/FIELD]\n[FIELD;label=Class]Mage[/FIELD]\n[BAR;label=HP;value=80;max=100]\n[STAT;label=Magic;value=8;max=10]\n[/SHEET]", AAT(@"Character", @"Персонаж")]];
    }),
    AAAct(AAT(@"Field", @"Поле"), [UIImage systemImageNamed:@"rectangle.and.pencil.and.ellipsis"], ^{
      [weak ask:AAT(@"Field", @"Поле") hint:AAT(@"Label", @"Название") value:@"Name" done:^(NSString *v) {
        [weak block:[@"FIELD;label=" stringByAppendingString:AASafeValue(v)] fallback:AAT(@"Value", @"Значение")];
      }];
    }),
    [UIMenu menuWithTitle:AAT(@"Space", @"Отступ") children:spaces],
  ]];
}

- (UIMenu *)templateMenu {
  __weak typeof(self) weak = self;
  NSArray *names = @[AAT(@"Editorial blog", @"Статья"), AAT(@"Wiki guide", @"Вики-гайд"), AAT(@"RPG character", @"RPG-персонаж"), AAT(@"Event announcement", @"Анонс события")];
  NSArray *bodies = @[
    [NSString stringWithFormat:@"[C][H1]%@\n[DIV=stars]\n[CI]%@\n\n[H2]%@\n%@\n[DIVIDER]\n[C]%@",
      AAT(@"Title", @"Заголовок"), AAT(@"Introduction", @"Вступление"), AAT(@"Chapter one", @"Глава первая"), AAT(@"Write here", @"Пишите здесь"), AAT(@"Thank you for reading", @"Спасибо за прочтение")],
    [NSString stringWithFormat:@"[H1]%@\n[FIELD;label=Topic]...[/FIELD]\n[H2]%@\n[LI] ...\n[COLLAPSE;title=Details]\n...\n[/COLLAPSE]", AAT(@"Overview", @"Обзор"), AAT(@"Contents", @"Содержание")],
    @"[SHEET;title=Character]\n[FIELD;label=Name]...[/FIELD]\n[FIELD;label=Age]...[/FIELD]\n[FIELD;label=Class]...[/FIELD]\n[BAR;label=HP;value=80;max=100]\n[STAT;label=Magic;value=8;max=10]\n[/SHEET]\n[H2]Backstory\n...\n[H2]Abilities\n...",
    [NSString stringWithFormat:@"[C][H1]%@\n[DIV=stars]\n[FIELD;label=Date]...[/FIELD]\n[FIELD;label=Time]...[/FIELD]\n[H2]%@\n[LI] ...\n[H2]%@\n...", AAT(@"Event", @"Событие"), AAT(@"Rules", @"Правила"), AAT(@"How to join", @"Как участвовать")],
  ];
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < names.count; i++) {
    NSString *body = bodies[i];
    [items addObject:AAAct(names[i], nil, ^{ [weak insert:body]; })];
  }
  return [UIMenu menuWithTitle:AAT(@"Templates", @"Шаблоны") children:items];
}

- (UIMenu *)symbolMenu {
  __weak typeof(self) weak = self;
  NSArray *names = @[AAT(@"Stars and sparkle", @"Звёзды"), AAT(@"Hearts", @"Сердца"), AAT(@"Flowers and nature", @"Цветы и природа"),
                     AAT(@"Borders and dividers", @"Рамки и разделители"), AAT(@"Arrows and bullets", @"Стрелки и маркеры")];
  NSArray *sets = @[
    @[@"★", @"☆", @"✦", @"✧", @"✶", @"✴", @"✩", @"⋆", @"☾", @"☀"],
    @[@"♡", @"♥", @"❤", @"❥", @"♥ ♡ ♥", @"♡ ⋆ ♡"],
    @[@"✿", @"❀", @"❁", @"❃", @"❋", @"❉", @"♧", @"❄"],
    @[@"───", @"═══", @"┌─┐", @"└─┘", @"━━━", @"─⋆─", @"─♡─", @"【 】"],
    @[@"→", @"←", @"⇒", @"↳", @"▸", @"▹", @"•", @"◦", @"◆", @"◇", @"✓", @"☐"],
  ];
  NSMutableArray *menus = [NSMutableArray array];
  for (NSUInteger i = 0; i < names.count; i++) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *s in sets[i]) [items addObject:AAAct(s, nil, ^{ [weak put:s]; })];
    [menus addObject:[UIMenu menuWithTitle:names[i] children:items]];
  }
  return [UIMenu menuWithTitle:AAT(@"Decorative symbols", @"Символы") children:menus];
}

#pragma mark tools

- (void)findReplace {
  __weak typeof(self) weak = self;
  [self ask:AAT(@"Find and replace", @"Найти и заменить") fields:@[@[AAT(@"Find", @"Найти"), @""], @[AAT(@"Replace with", @"Заменить на"), @""]]
       done:^(NSArray<NSString *> *v) {
    AAEditorBar *bar = weak;
    NSString *raw = bar.raw;
    NSUInteger count = [raw componentsSeparatedByString:v[0]].count - 1;
    if (!count) { [bar toast:AAT(@"Nothing found", @"Ничего не найдено")]; return; }
    NSString *next = [raw stringByReplacingOccurrencesOfString:v[0] withString:v[1]];
    if ([bar replace:NSMakeRange(0, raw.length) with:next select:NSMakeRange(MIN(bar.selection.location, next.length), 0)])
      [bar toast:[NSString stringWithFormat:AAT(@"Replaced %lu", @"Заменено: %lu"), (unsigned long)count]];
  }];
}

- (void)documentInfo {
  NSString *raw = self.raw;
  NSString *plain = AAMarkStrip(raw);
  __block NSUInteger words = 0;
  [plain enumerateSubstringsInRange:NSMakeRange(0, plain.length) options:NSStringEnumerationByWords usingBlock:^(NSString *s, NSRange r, NSRange e, BOOL *stop) { words++; }];
  NSUInteger lines = [raw componentsSeparatedByString:@"\n"].count;
  NSString *msg = [NSString stringWithFormat:AAT(@"Characters: %lu\nWithout formatting: %lu\nWords: %lu\nLines: %lu", @"Символов: %lu\nБез форматирования: %lu\nСлов: %lu\nСтрок: %lu"),
                   (unsigned long)raw.length, (unsigned long)plain.length, (unsigned long)words, (unsigned long)lines];
  UIAlertController *alert = [UIAlertController alertControllerWithTitle:AAT(@"Document info", @"О тексте") message:msg preferredStyle:UIAlertControllerStyleAlert];
  __weak typeof(self) weak = self;
  [alert addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.ok") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [weak.tv becomeFirstResponder]; }]];
  [self.owner presentViewController:alert animated:YES completion:nil];
}

- (void)clearSelection {
  NSRange sel = self.selection;
  if (!sel.length) { [self toast:AAT(@"Select the text to clear", @"Выделите текст")]; return; }
  NSString *raw = self.raw;
  if (!AASafe(raw, sel.location, NSMaxRange(sel), nil)) { [self toast:AAT(@"Select a complete formatted word", @"Выделите слово целиком вместе с форматом")]; return; }
  NSString *old = [raw substringWithRange:sel], *next = AAClearPairs(old);
  if ([next isEqualToString:old]) return;
  [self replace:sel with:next select:NSMakeRange(sel.location, next.length)];
}

@end

#pragma mark - formatting guide

API_AVAILABLE(ios(14.0))
@interface AAEditorGuide : UITableViewController
@property(nonatomic, weak) AAEditorBar *bar;
@property(nonatomic, copy) NSArray<NSString *> *sections;
@property(nonatomic, copy) NSArray<NSArray<NSArray<NSString *> *> *> *rows;  // [name, example]
@end

@implementation AAEditorGuide

- (instancetype)init {
  if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
  NSMutableArray *text = [NSMutableArray array], *effects = [NSMutableArray array], *para = [NSMutableArray array], *blocks = [NSMutableArray array];
  for (NSString *n in @[@"B", @"I", @"U", @"S", @"SPOILER", @"SECRET", @"CODE", @"MONO", @"CAPS", @"SUP", @"SUBSCRIPT", @"RAINBOW", @"HOLO", @"BLUR", @"GLITCH", @"EMBOSS", @"MIRROR", @"FLIP", @"WAVE", @"COPY"])
    [text addObject:@[n, [NSString stringWithFormat:@"[%@]Sample text[/%@]", n, n]]];
  NSArray *style = @[@[@"COLOR", @"#EC4899"], @[@"GRADIENT", @"sunset"], @[@"VGRADIENT", @"ocean"], @[@"FONT", @"serif"], @[@"FANCY", @"script"], @[@"SIZE", @"24"],
                     @[@"SPACE", @"2"], @[@"HL", @"#FACC15"], @[@"BG", @"#DDD6FE"], @[@"GLOW", @"pink"], @[@"NEON", @"cyan"], @[@"SHADOW", @"gray"], @[@"OUTLINE", @"purple"],
                     @[@"OPACITY", @"0.5"], @[@"METAL", @"gold"], @[@"BORDER", @"blue"], @[@"PILL", @"pink"], @[@"UL", @"rose"], @[@"WAVY", @"blue"], @[@"DOTTED", @"purple"],
                     @[@"DU", @"blue"], @[@"NOTE", @"Note"], @[@"RUBY", @"ruby"], @[@"ROTATE", @"10"], @[@"ALT", @"pink,blue"], @[@"STRIPES", @"pink,blue"], @[@"FADE", @"pink"],
                     @[@"MARKER", @"yellow"], @[@"CIRCLE", @"pink"], @[@"STAMP", @"red"], @[@"HOLLOW", @"purple"], @[@"LONG", @"gray"], @[@"SLANT", @"10"], @[@"WIDE", @"1.3"],
                     @[@"NARROW", @"0.8"], @[@"KBD", @""]];
  for (NSArray *f in style)
    [effects addObject:@[f[0], [NSString stringWithFormat:@"[%@%@]Sample[/%@]", f[0], [f[1] length] ? [@"=" stringByAppendingString:f[1]] : @"", f[0]]]];
  for (NSString *n in @[@"C", @"BC", @"CI", @"R", @"H1", @"H2", @"QUOTE", @"INDENT=2", @"LI", @"CHECK", @"TODO", @"ARROW", @"STAR", @"NUM", @"SMALL", @"FRAME=stars", @"DIV=hearts",
                        @"GAP=12", @"N", @"A", @"D", @"T", @"W", @"SH", @"OOC", @"SFX", @"SYS", @"ENV"])
    [para addObject:@[n, [NSString stringWithFormat:@"[%@]%@", n, [n hasPrefix:@"DIV"] ? @"" : @"Sample text"]]];
  [blocks addObjectsFromArray:@[
    @[@"BOX", @"[BOX;border=purple;radius=8]\nSample text\n[/BOX]"], @[@"CARD", @"[CARD]\nSample text\n[/CARD]"], @[@"BAR", @"[BAR;label=HP;value=75;max=100]"],
    @[@"STAT", @"[STAT;label=Magic;value=8;max=10]"], @[@"DIVIDER", @"[DIVIDER]"], @[@"TABLE", @"[TABLE;header=true]\nName | Value\nHP | 75\n[/TABLE]"],
    @[@"COLS", @"[COLS]\n[COL;w=1]\nLeft\n[/COL]\n[COL;w=1]\nRight\n[/COL]\n[/COLS]"], @[@"CALLOUT", @"[CALLOUT;type=info;title=Note]\nSample text\n[/CALLOUT]"],
    @[@"COLLAPSE", @"[COLLAPSE;title=Read more]\nSample text\n[/COLLAPSE]"], @[@"SAY", @"[SAY;name=Alex]\nHello!\n[/SAY]"], @[@"FIELD", @"[FIELD;label=Name]Alex[/FIELD]"],
    @[@"SHEET", @"[SHEET;title=Character]\n[FIELD;label=Name]Alex[/FIELD]\n[BAR;label=HP;value=75;max=100]\n[/SHEET]"], @[@"SPACER", @"[SPACER;h=24]"],
    @[@"CENTER", @"[CENTER]\nSample text\n[/CENTER]"],
  ]];
  _sections = @[AAT(@"Text", @"Текст"), AAT(@"Effects", @"Эффекты"), AAT(@"Paragraph", @"Абзац"), AAT(@"Blocks", @"Блоки")];
  _rows = @[text, effects, para, blocks];
  self.title = AAT(@"Formatting guide", @"Справка по форматам");
  return self;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
  self.tableView.estimatedRowHeight = 60;
  self.tableView.rowHeight = UITableViewAutomaticDimension;
}
- (void)close {
  AAEditorBar *bar = self.bar;
  [self dismissViewControllerAnimated:YES completion:^{ [bar.tv becomeFirstResponder]; }];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return self.sections.count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.sections[s]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
  return s == 0 ? AAT(@"Tap an example to add it to your text.", @"Нажмите на пример, чтобы добавить его в текст.") : nil;
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return self.rows[s].count; }

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
  UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"g"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"g"];
  NSArray<NSString *> *row = self.rows[ip.section][ip.row];
  cell.textLabel.text = row[1];
  cell.textLabel.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
  cell.textLabel.textColor = UIColor.secondaryLabelColor;
  cell.textLabel.numberOfLines = 0;
  cell.detailTextLabel.numberOfLines = 0;
  if (ip.section < 3) {
    cell.detailTextLabel.attributedText = AABlockDefaultText(row[1], [UIFont systemFontOfSize:17], UIColor.labelColor);
  } else {
    cell.detailTextLabel.attributedText = nil;
    cell.detailTextLabel.text = row[0];
    cell.detailTextLabel.font = [UIFont boldSystemFontOfSize:15];
    cell.detailTextLabel.textColor = UIColor.labelColor;
  }
  return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
  [t deselectRowAtIndexPath:ip animated:YES];
  NSString *example = self.rows[ip.section][ip.row][1];
  BOOL inlineText = ip.section < 2;
  AAEditorBar *bar = self.bar;
  [self dismissViewControllerAnimated:YES completion:^{
    [bar.tv becomeFirstResponder];
    if (inlineText) [bar put:example];
    else [bar insert:example];
  }];
}

@end

@implementation AAEditorBar (Guide)
- (void)showGuide {
  AAEditorGuide *guide = [AAEditorGuide new];
  guide.bar = self;
  UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:guide];
  [self.owner presentViewController:nav animated:YES completion:nil];
}
@end

#pragma mark - attaching

static const void *AAEditorKey = &AAEditorKey;

static void AAEditorAttach(UITextView *tv) {
  if (@available(iOS 14.0, *)) {
    if (![tv isKindOfClass:UITextView.class] || !tv.isEditable) return;
    if ([tv.inputAccessoryView isKindOfClass:AAEditorBar.class]) return;
    if (tv.inputAccessoryView) return;  // the app has its own
    AAEditorBar *bar = objc_getAssociatedObject(tv, AAEditorKey);
    if (!bar) {
      bar = [[AAEditorBar alloc] initWithTextView:tv];
      objc_setAssociatedObject(tv, AAEditorKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    tv.inputAccessoryView = bar;
    [tv reloadInputViews];
  }
}

%group AAEditCell
%hook NDCComposeContentTableCell
- (void)textViewDidBeginEditing:(UITextView *)tv {
  AAEditorAttach(tv);
  %orig;
}
%end
%end

%group AAEditView
%hook NDCNewComposeContentView
- (void)textViewDidBeginEditing:(UITextView *)tv {
  AAEditorAttach(tv);
  %orig;
}
%end
%end

%ctor {
  if (@available(iOS 14.0, *)) {
    Class cell = NSClassFromString(@"NDCComposeContentTableCell"), view = NSClassFromString(@"NDCNewComposeContentView");
    if (cell && class_getInstanceMethod(cell, @selector(textViewDidBeginEditing:))) %init(AAEditCell);
    if (view && class_getInstanceMethod(view, @selector(textViewDidBeginEditing:))) %init(AAEditView);
  }
}
