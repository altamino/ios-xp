#import "AltBlocksHost.h"
#import "AltBlocks.h"
#import "AltMarkDraw.h"
#import <objc/runtime.h>

void AAShowMedia(UIViewController *owner, NSURL *url, BOOL video);

@interface NSString (AABlocksNDC)
- (NSArray *)ndc_segmentsBySplitingInternalMarkup;
@end
@interface NSObject (AABlocksNDC)
- (NSString *)contentText;
- (NSArray *)mediaList;
- (NSString *)referenceID;
- (CGSize)dimensions;
- (NSURL *)mediaURL;
- (NSURL *)coverImageURL;
- (NSURL *)fullSizeHQImageURL;
- (NSString *)caption;
- (BOOL)isPlayableType;
- (id)dtk_viewModel;
- (void)setSizeCache:(id)cache;
- (id)cachedSizes;
- (id)cachedNumberOfLines;
+ (id)shared;
+ (void)releaseCache;
- (BOOL)textView:(UITextView *)tv shouldInteractWithURL:(NSURL *)url inRange:(NSRange)range interaction:(NSInteger)interaction;
@end

static NSString *const AATokenOpen = @"", *const AATokenClose = @"";
static NSString *const AABlockImageLoaded = @"AABlockImageLoaded";

#pragma mark - media

// ref -> media for a list of NDCMedia
static NSDictionary *AAMediaMap(NSArray *list) {
  NSMutableDictionary *map = [NSMutableDictionary dictionary];
  for (id m in list) {
    if (![m respondsToSelector:@selector(referenceID)]) continue;
    NSString *ref = [m referenceID];
    if (ref.length && !map[ref]) map[ref] = m;
  }
  return map;
}

static NSCache *AAImages(void) {
  static NSCache *c;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ c = [NSCache new]; c.totalCostLimit = 64 * 1024 * 1024; });
  return c;
}

static NSURL *AAImageURL(id media) {
  if (!media) return nil;
  BOOL video = [media respondsToSelector:@selector(isPlayableType)] && [media isPlayableType];
  NSURL *u = nil;
  if (video && [media respondsToSelector:@selector(coverImageURL)]) u = [media coverImageURL];
  if (!u && [media respondsToSelector:@selector(fullSizeHQImageURL)]) u = [media fullSizeHQImageURL];
  if (!u && [media respondsToSelector:@selector(mediaURL)]) u = [media mediaURL];
  if ([u isKindOfClass:NSString.class]) u = [NSURL URLWithString:(NSString *)u];
  return [u isKindOfClass:NSURL.class] ? u : nil;
}

// decoded, at most 1600px on its long side
static UIImage *AADecode(NSData *data) {
  UIImage *image = data ? [UIImage imageWithData:data] : nil;
  if (!image) return nil;
  CGFloat px = MAX(image.size.width, image.size.height) * image.scale, limit = 1600;
  CGFloat k = px > limit ? limit / px : 1;
  CGSize size = CGSizeMake(round(image.size.width * image.scale * k), round(image.size.height * image.scale * k));
  UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
  f.scale = 1;
  return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
    [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
  }];
}

static UIImage *AAImageFor(id media) {
  NSURL *url = AAImageURL(media);
  if (!url) return nil;
  UIImage *image = [AAImages() objectForKey:url];
  if (image) return image;
  static NSMutableSet *loading;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ loading = [NSMutableSet set]; });
  @synchronized(loading) {
    if ([loading containsObject:url]) return nil;
    [loading addObject:url];
  }
  [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
    UIImage *decoded = AADecode(data);
    if (decoded) [AAImages() setObject:decoded forKey:url cost:(NSUInteger)(decoded.size.width * decoded.size.height * 4)];
    @synchronized(loading) { [loading removeObject:url]; }
    if (decoded) dispatch_async(dispatch_get_main_queue(), ^{
      [NSNotificationCenter.defaultCenter postNotificationName:AABlockImageLoaded object:url];
    });
  }] resume];
  return nil;
}

#pragma mark - tokens

@interface AABlockRef : NSObject
@property(nonatomic, strong) AABlockNode *node;
@property(nonatomic, copy) NSDictionary *media;
@end
@implementation AABlockRef
@end

static NSCache *AARefs(void) {
  static NSCache *c;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ c = [NSCache new]; c.countLimit = 600; });
  return c;
}

static NSString *AATokenFor(AABlockNode *node, NSDictionary *media) {
  AABlockRef *ref = [AABlockRef new];
  ref.node = node;
  ref.media = media;
  NSString *key = node.nodeId.length ? node.nodeId : [NSString stringWithFormat:@"%p", node];
  [AARefs() setObject:ref forKey:key];
  return [NSString stringWithFormat:@"%@%@%@", AATokenOpen, key, AATokenClose];
}

BOOL AABlocksHasToken(NSString *s) {
  return s.length > 2 && [s rangeOfString:AATokenOpen].location != NSNotFound;
}

#pragma mark - the attachment

// open/closed sections, kept while the app runs
static NSMutableSet *AAOpenSections(void) {
  static NSMutableSet *s;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ s = [NSMutableSet set]; });
  return s;
}

static CGFloat AALuma(UIColor *c) {
  CGFloat r = 1, g = 1, b = 1, a = 1;
  if (![c getRed:&r green:&g blue:&b alpha:&a]) [c getWhite:&r alpha:&a], g = b = r;
  return 0.299 * r + 0.587 * g + 0.114 * b;
}

@interface AABlockAttachment : NSTextAttachment
@property(nonatomic, strong) AABlockNode *node;
@property(nonatomic, strong) AABlockEnv *env;
@property(nonatomic, copy) NSDictionary *media;
@property(nonatomic, strong) UIImage *rendered;
@property(nonatomic) CGFloat renderedWidth, width, height;
@end

@implementation AABlockAttachment

- (instancetype)initWithRef:(AABlockRef *)ref color:(UIColor *)color {
  if (!(self = [super initWithData:nil ofType:nil])) return nil;
  _node = ref.node;
  _media = ref.media ?: @{};
  AABlockEnv *env = [AABlockEnv new];
  // light text means a dark page, like Android's dark flag; unknown means the default light page
  env.dark = color ? AALuma(color) > 0.5 : NO;
  env.scale = UIScreen.mainScreen.scale;
  env.screenWidth = UIScreen.mainScreen.bounds.size.width;
  env.openSections = AAOpenSections();
  NSDictionary *media = _media;
  env.imageExists = ^BOOL(NSString *r) { return media[r] != nil; };
  env.imageSize = ^CGSize(NSString *r) {
    id m = media[r];
    return [m respondsToSelector:@selector(dimensions)] ? [m dimensions] : CGSizeZero;
  };
  env.imageCaption = ^NSString *(NSString *r) {
    id m = media[r];
    NSString *c = [m respondsToSelector:@selector(caption)] ? [m caption] : nil;
    return [c isKindOfClass:NSString.class] && c.length ? c : nil;
  };
  env.imageIsVideo = ^BOOL(NSString *r) {
    id m = media[r];
    return [m respondsToSelector:@selector(isPlayableType)] && [m isPlayableType];
  };
  env.image = ^UIImage *(NSString *r) { return AAImageFor(media[r]); };
  _env = env;
  return self;
}

- (CGRect)attachmentBoundsForTextContainer:(NSTextContainer *)tc proposedLineFragment:(CGRect)frag glyphPosition:(CGPoint)pos characterIndex:(NSUInteger)ci {
  CGFloat w = frag.size.width - (tc ? 2 * tc.lineFragmentPadding : 0) - MAX(0, pos.x);
  if (w < 40) w = MAX(40, UIScreen.mainScreen.bounds.size.width - 32);
  w = floor(w);
  self.width = w;
  CGFloat h = MAX(1, ceil(AABlockHeight(self.node, w, self.env)));
  self.height = h;
  return CGRectMake(0, 0, w, h);
}

- (UIImage *)imageForBounds:(CGRect)bounds textContainer:(NSTextContainer *)tc characterIndex:(NSUInteger)ci {
  @synchronized(self) {
    if (!self.rendered || fabs(self.renderedWidth - bounds.size.width) > 0.5) {
      self.rendered = AABlockRender(self.node, bounds.size.width, self.env);
      self.renderedWidth = bounds.size.width;
    }
    return self.rendered ?: [UIImage new];
  }
}

- (void)forget {
  @synchronized(self) { self.rendered = nil; }
}

// after an image arrives: YES when the block's height changed and the text needs laying out again
- (BOOL)forgetAndCheckHeight {
  [self forget];
  if (self.width < 1) return NO;
  return fabs(ceil(AABlockHeight(self.node, self.width, self.env)) - self.height) > 0.5;
}

@end

NSAttributedString *AABlocksWithAttachments(NSAttributedString *s, UIColor *color) {
  if (![s isKindOfClass:NSAttributedString.class] || !AABlocksHasToken(s.string)) return s;
  NSMutableAttributedString *out = [s mutableCopy];
  NSString *str = out.string;
  NSUInteger at = str.length;
  // later tokens first so earlier ranges stay put
  while (at > 0) {
    NSRange close = [str rangeOfString:AATokenClose options:NSBackwardsSearch range:NSMakeRange(0, at)];
    if (close.location == NSNotFound) break;
    NSRange open = [str rangeOfString:AATokenOpen options:NSBackwardsSearch range:NSMakeRange(0, close.location)];
    if (open.location == NSNotFound) break;
    NSRange token = NSMakeRange(open.location, NSMaxRange(close) - open.location);
    NSString *key = [str substringWithRange:NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))];
    AABlockRef *ref = [AARefs() objectForKey:key];
    NSDictionary *attrs = [out attributesAtIndex:token.location effectiveRange:NULL];
    NSMutableAttributedString *repl = [NSMutableAttributedString new];
    if (ref) {
      UIColor *fg = attrs[NSForegroundColorAttributeName];
      AABlockAttachment *att = [[AABlockAttachment alloc] initWithRef:ref color:[fg isKindOfClass:UIColor.class] ? fg : color];
      NSMutableDictionary *a = [attrs mutableCopy];
      [a removeObjectForKey:NSLinkAttributeName];
      [a removeObjectForKey:NSBackgroundColorAttributeName];
      // blocks take the whole line, from its left edge
      NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
      p.alignment = NSTextAlignmentLeft;
      a[NSParagraphStyleAttributeName] = p;
      a[NSAttachmentAttributeName] = att;
      [repl appendAttributedString:[[NSAttributedString alloc] initWithString:@"￼" attributes:a]];
      // a block sits on its own line
      if (token.location > 0 && [str characterAtIndex:token.location - 1] != '\n')
        [repl insertAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:attrs] atIndex:0];
      if (NSMaxRange(token) < str.length && [str characterAtIndex:NSMaxRange(token)] != '\n')
        [repl appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:attrs]];
    }
    [out replaceCharactersInRange:token withAttributedString:repl];
    str = out.string;
    at = token.location;
  }
  return out;
}

// The page is only known once the text is in a view: match each block's dark flag to the color
// its text is shown in (the run's color, else the view's), so block text reads on the real page.
static void AAMatchBlockText(UITextView *view) {
  NSTextStorage *ts = view.textStorage;
  if (!ts.length) return;
  [ts enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, ts.length) options:0
              usingBlock:^(id att, NSRange r, BOOL *stop) {
    if (![att isKindOfClass:AABlockAttachment.class]) return;
    AABlockAttachment *b = att;
    UIColor *c = [ts attribute:NSForegroundColorAttributeName atIndex:r.location effectiveRange:NULL] ?: view.textColor;
    if (![c isKindOfClass:UIColor.class]) return;
    c = [c resolvedColorWithTraitCollection:view.traitCollection];
    BOOL dark = AALuma(c) > 0.5;
    if (b.env.dark == dark) return;
    b.env.dark = dark;
    [b forget];
    [view.layoutManager invalidateDisplayForCharacterRange:r];
  }];
}

#pragma mark - taps and refresh

static UIViewController *AATopController(UIView *v) {
  UIViewController *vc = v.window.rootViewController;
  while (vc.presentedViewController) vc = vc.presentedViewController;
  return vc;
}

static UIView *AAAncestor(UIView *v, NSString *className) {
  Class c = NSClassFromString(className);
  for (UIView *p = v; p && c; p = p.superview) if ([p isKindOfClass:c]) return p;
  return nil;
}

// the app caches text sizes; a block that changed height needs them dropped and the list relaid
static void AARelayout(UITextView *tv) {
  [tv.layoutManager invalidateLayoutForCharacterRange:NSMakeRange(0, tv.textStorage.length) actualCharacterRange:NULL];
  [tv.layoutManager invalidateDisplayForCharacterRange:NSMakeRange(0, tv.textStorage.length)];
  Class measurer = NSClassFromString(@"DTKTextSizeMeasurer");
  if ([measurer respondsToSelector:@selector(shared)]) {
    id shared = [measurer shared];
    for (NSString *sel in @[@"cachedSizes", @"cachedNumberOfLines"]) {
      if (![shared respondsToSelector:NSSelectorFromString(sel)]) continue;
      id cache = [shared valueForKey:sel];
      if ([cache respondsToSelector:@selector(removeAllObjects)]) [cache removeAllObjects];
    }
  }
  UIView *vmv = AAAncestor(tv, @"DTKTextViewModelView");
  if (vmv) {
    if ([vmv.class respondsToSelector:@selector(releaseCache)]) [vmv.class releaseCache];
    id model = [vmv respondsToSelector:@selector(dtk_viewModel)] ? [vmv dtk_viewModel] : nil;
    if ([model respondsToSelector:@selector(setSizeCache:)]) [model setSizeCache:nil];
    [vmv invalidateIntrinsicContentSize];
    [vmv setNeedsLayout];
  }
  [tv invalidateIntrinsicContentSize];
  for (UIView *p = tv.superview; p; p = p.superview) {
    if ([p isKindOfClass:UITableView.class]) {
      [UIView performWithoutAnimation:^{
        [(UITableView *)p beginUpdates];
        [(UITableView *)p endUpdates];
      }];
      break;
    }
    if ([p isKindOfClass:UICollectionView.class]) {
      [((UICollectionView *)p).collectionViewLayout invalidateLayout];
      break;
    }
  }
}

@interface AABlockTapper : NSObject <UIGestureRecognizerDelegate>
@end

@implementation AABlockTapper

+ (instancetype)shared {
  static AABlockTapper *t;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ t = [AABlockTapper new]; });
  return t;
}

// the block attachment under p and p inside it
static AABlockAttachment *AAHit(UITextView *tv, CGPoint p, CGPoint *inside, NSUInteger *index) {
  NSLayoutManager *lm = tv.layoutManager;
  NSTextContainer *tc = tv.textContainer;
  CGPoint q = CGPointMake(p.x - tv.textContainerInset.left, p.y - tv.textContainerInset.top);
  if (!lm.numberOfGlyphs) return nil;
  NSUInteger g = [lm glyphIndexForPoint:q inTextContainer:tc];
  if (g >= lm.numberOfGlyphs) return nil;
  NSUInteger ci = [lm characterIndexForGlyphAtIndex:g];
  if (ci >= tv.textStorage.length) return nil;
  AABlockAttachment *att = [tv.textStorage attribute:NSAttachmentAttributeName atIndex:ci effectiveRange:NULL];
  if (![att isKindOfClass:AABlockAttachment.class]) return nil;
  CGRect r = [lm boundingRectForGlyphRange:NSMakeRange(g, 1) inTextContainer:tc];
  if (!CGRectContainsPoint(r, q)) return nil;
  if (inside) *inside = CGPointMake(q.x - r.origin.x, q.y - r.origin.y);
  if (index) *index = ci;
  return att;
}

static NSString *AAActionAt(UITextView *tv, CGPoint p, AABlockAttachment **hit, NSUInteger *index) {
  CGPoint inside;
  AABlockAttachment *att = AAHit(tv, p, &inside, index);
  if (!att) return nil;
  if (hit) *hit = att;
  return AABlockActionAt(att.node, att.width ?: att.renderedWidth, att.env, inside);
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gr {
  UITextView *tv = (UITextView *)gr.view;
  return [tv isKindOfClass:UITextView.class] && AAActionAt(tv, [gr locationInView:tv], NULL, NULL) != nil;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b {
  return YES;
}

- (void)tapped:(UITapGestureRecognizer *)gr {
  UITextView *tv = (UITextView *)gr.view;
  AABlockAttachment *att = nil;
  NSUInteger ci = 0;
  NSString *action = AAActionAt(tv, [gr locationInView:tv], &att, &ci);
  if (!action || !att) return;
  NSRange colon = [action rangeOfString:@":"];
  NSString *kind = colon.location == NSNotFound ? action : [action substringToIndex:colon.location];
  NSString *arg = colon.location == NSNotFound ? @"" : [action substringFromIndex:NSMaxRange(colon)];
  if ([kind isEqual:@"toggle"]) {
    if (AABlockToggle(att.env, action)) {
      [att forget];
      AARelayout(tv);
    }
  } else if ([kind isEqual:@"img"]) {
    id media = att.media[arg];
    BOOL video = [media respondsToSelector:@selector(isPlayableType)] && [media isPlayableType];
    NSURL *url = video && [media respondsToSelector:@selector(mediaURL)] ? [media mediaURL] : AAImageURL(media);
    if (url) AAShowMedia(AATopController(tv), url, video);
  } else if ([kind isEqual:@"link"]) {
    NSURL *url = [NSURL URLWithString:arg];
    if (!url) return;
    // the app's own link handling first (profiles, posts, chats), then the system
    UIView *vmv = AAAncestor(tv, @"DTKTextViewModelView");
    BOOL open = YES;
    if ([vmv respondsToSelector:@selector(textView:shouldInteractWithURL:inRange:interaction:)])
      open = [vmv textView:tv shouldInteractWithURL:url inRange:NSMakeRange(ci, 1) interaction:0];
    if (open) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
  } else if ([kind isEqual:@"copy"]) {
    UIPasteboard.generalPasteboard.string = arg;
    AAToast(tv, @"\U0001F4CB ✓");
  } else if ([kind isEqual:@"note"]) {
    AAToast(tv, arg);
  } else if ([kind isEqual:@"reveal"]) {
    NSMutableSet *set = att.env.openSections;
    if (!set) return;
    @synchronized(set) {
      if ([set containsObject:action]) [set removeObject:action];
      else [set addObject:action];
    }
    [att forget];
    AARelayout(tv);
  }
}

@end

static const void *AABlockTapKey = &AABlockTapKey;

BOOL AABlocksTapAt(UITextView *tv, CGPoint p) {
  return objc_getAssociatedObject(tv, AABlockTapKey) && AAActionAt(tv, p, NULL, NULL) != nil;
}
static NSHashTable *AABlockViews(void) {
  static NSHashTable *t;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ t = [NSHashTable weakObjectsHashTable]; });
  return t;
}

static BOOL AAHasBlocks(NSAttributedString *s) {
  if (!s.length) return NO;
  __block BOOL found = NO;
  [s enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, s.length) options:0 usingBlock:^(id v, NSRange r, BOOL *stop) {
    if ([v isKindOfClass:AABlockAttachment.class]) { found = YES; *stop = YES; }
  }];
  return found;
}

static NSArray *AAComposeStack;  // data sources composing their items, innermost last
static BOOL AASplitting;

%group AltBlocks

%hook NDCDetailDataSource
- (id)composeTableItemsWithReusedMediaItemMap:(id)map {
  NSArray *saved = AAComposeStack;
  AAComposeStack = [(saved ?: @[]) arrayByAddingObject:self];
  id result = %orig;
  AAComposeStack = saved;
  return result;
}
%end

%hook NSString
- (NSArray *)ndc_segmentsBySplitingInternalMarkup {
  id source = AAComposeStack.lastObject;
  if (!source || AASplitting || !AABlocksHasMarkup(self)) return %orig;
  NSArray *pieces = AABlocksSplit(self);
  if (pieces.count == 1 && [pieces.firstObject isKindOfClass:NSString.class]) return %orig;
  NSDictionary *media = AAMediaMap([source respondsToSelector:@selector(mediaList)] ? [source mediaList] : nil);
  NSMutableArray *out = [NSMutableArray array];
  AASplitting = YES;
  @try {
    for (id piece in pieces) {
      if ([piece isKindOfClass:NSString.class]) {
        if (![piece length]) continue;
        NSArray *parts = [piece ndc_segmentsBySplitingInternalMarkup];
        if (parts) [out addObjectsFromArray:parts];
      } else if ([piece isKindOfClass:AABlockNode.class]) {
        [out addObject:AATokenFor(piece, media)];
      }
    }
  } @finally {
    AASplitting = NO;
  }
  return out;
}
%end

%hook UITextView
- (void)setAttributedText:(NSAttributedString *)text {
  BOOL blocks = AAHasBlocks(text);
  // TextKit 1 before the text goes in: the attachments size and draw through the layout manager
  if (blocks) [self layoutManager];
  %orig;
  if (!blocks) return;
  AAMatchBlockText(self);
  [AABlockViews() addObject:self];
  if (!objc_getAssociatedObject(self, AABlockTapKey)) {
    UITapGestureRecognizer *gr = [[UITapGestureRecognizer alloc] initWithTarget:AABlockTapper.shared action:@selector(tapped:)];
    gr.delegate = AABlockTapper.shared;
    [self addGestureRecognizer:gr];
    objc_setAssociatedObject(self, AABlockTapKey, gr, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
}
%end

%end

// Images inside blocks are part of the block; the "more media" list under the post shouldn't repeat them.
static NSArray *AAWithoutBlockMedia(id source, NSArray *excluded) {
  NSString *content = [source respondsToSelector:@selector(contentText)] ? [source contentText] : nil;
  if (![content isKindOfClass:NSString.class] || !AABlocksHasMarkup(content)) return excluded;
  AABlockNode *root = AABlocksParse(content);
  NSArray *refs = root ? AABlockImageRefs(root) : nil;
  if (!refs.count) return excluded;
  NSDictionary *media = AAMediaMap([source respondsToSelector:@selector(mediaList)] ? [source mediaList] : nil);
  NSMutableArray *out = [excluded isKindOfClass:NSArray.class] ? [excluded mutableCopy] : [NSMutableArray array];
  for (NSString *ref in refs) {
    id m = media[ref];
    if (m && ![out containsObject:m]) [out addObject:m];
  }
  return out;
}

%group AltBlocksMedia
%hook NDCDetailDataSource
- (NSArray *)excludedAdditionalMediaList { return AAWithoutBlockMedia(self, %orig); }
%end
%end

%group AltBlocksBlogMedia
%hook NDCBlogDetailDataSource
- (NSArray *)excludedAdditionalMediaList { return AAWithoutBlockMedia(self, %orig); }
%end
%end

%ctor {
  if (!NSClassFromString(@"NDCDetailDataSource") || !class_getInstanceMethod(NSString.class, @selector(ndc_segmentsBySplitingInternalMarkup))) return;
  %init(AltBlocks);
  if (class_getInstanceMethod(NSClassFromString(@"NDCDetailDataSource"), @selector(excludedAdditionalMediaList))) %init(AltBlocksMedia);
  if (class_getInstanceMethod(NSClassFromString(@"NDCBlogDetailDataSource"), @selector(excludedAdditionalMediaList))) %init(AltBlocksBlogMedia);
  // images arrive in bursts: redraw once per burst
  static BOOL pending;
  [NSNotificationCenter.defaultCenter addObserverForName:AABlockImageLoaded object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      pending = NO;
      for (UITextView *tv in AABlockViews().allObjects) {
        NSTextStorage *ts = tv.textStorage;
        __block BOOL any = NO, resized = NO;
        [ts enumerateAttribute:NSAttachmentAttributeName inRange:NSMakeRange(0, ts.length) options:0 usingBlock:^(id v, NSRange r, BOOL *stop) {
          if (![v isKindOfClass:AABlockAttachment.class]) return;
          any = YES;
          if ([(AABlockAttachment *)v forgetAndCheckHeight]) resized = YES;
        }];
        if (resized) AARelayout(tv);
        else if (any) [tv.layoutManager invalidateDisplayForCharacterRange:NSMakeRange(0, ts.length)];
      }
    });
  }];
}
