#import "AAProfile.h"
#import "AAChatUI.h"
#import <objc/runtime.h>

@interface NDCUserProfileBioPreviewView : UIView
- (UILabel *)titleLabel;
- (UIView *)topLineView;
@end

@interface NDCUserCoverPage : UIView
- (UIView *)avatarButton;
- (NDCUserProfileBioPreviewView *)bioPreviewView;
- (BOOL)shouldShowUserBioPreview;
@end

@interface NDCUserProfileViewController : UIViewController
- (id<AAUserRef>)user;
- (NDCUserCoverPage *)userCoverPage;
- (void)updateCoverPageHeight;
@end

@protocol AAHeaderModel <NSObject>
- (id<AAUserRef>)user;
@end

@interface NDCGlobalUserProfileHeaderView : UIView
- (UIView *)avatarButton;
- (UIStackView *)bottomStackView;
- (UIView *)emptyBioButton;
- (UIView *)bioTextView;
- (id<AAHeaderModel>)dtk_viewModel;
@end

@interface NDCAbstractGlobalUserProfileViewController : UIViewController
- (NDCGlobalUserProfileHeaderView *)userProfileHeaderView;
- (id<AAHeaderModel>)userProfileHeaderViewModel;
- (void)globalUserProfileHeaderViewDidInvalidCurrentHeight:(NDCGlobalUserProfileHeaderView *)header;
@end

@interface NDCMiniProfileViewController : UIViewController
- (id<AAUserRef>)user;
- (UIView *)contentView;
- (UIView *)avatarButton;
- (NSInteger)communityID;
@end

#pragma mark - note bubble

static char AAHeaderKey;

@interface AAHeaderState : NSObject
@property(nonatomic,copy) NSString *uid;
@property(nonatomic) NSInteger scope;
@property(nonatomic) BOOL mine, noteOverride;
@property(nonatomic,copy) NSDictionary *note;
@property(nonatomic,strong) UIView *bubble;
@end
@implementation AAHeaderState
- (instancetype)init {
  if ((self = [super init]))
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(noteSaved:) name:AANoteSaved object:nil];
  return self;
}
- (void)noteSaved:(NSNotification *)saved {
  if (!self.mine || [saved.userInfo[@"scope"] integerValue] != self.scope) return;
  self.noteOverride = YES;
  self.note = saved.userInfo[@"note"];
  UIView *host = self.bubble.superview;
  [self.bubble removeFromSuperview]; self.bubble = nil;
  [host setNeedsLayout];
}
- (void)dealloc {
  [NSNotificationCenter.defaultCenter removeObserver:self];
  [_bubble removeFromSuperview];
}
@end

@interface AANoteBubble : UIControl
@property(nonatomic,strong) UILabel *text;
@property(nonatomic,strong) CAShapeLayer *shape;
@property(nonatomic) BOOL edge;
@end

@implementation AANoteBubble
- (instancetype)initWithNote:(NSDictionary *)note {
  if ((self = [super initWithFrame:CGRectZero])) {
    _edge = ![note[@"border"] isEqual:@"none"];
    _shape = [CAShapeLayer layer];
    _shape.fillColor = UIColor.whiteColor.CGColor;
    _shape.strokeColor = (_edge ? AAHexColor(@"#F2C14E") : [UIColor colorWithWhite:0 alpha:0.08]).CGColor;
    _shape.lineWidth = _edge ? 2 : 1;
    _shape.shadowColor = UIColor.blackColor.CGColor;
    _shape.shadowOpacity = 0.18; _shape.shadowRadius = 6; _shape.shadowOffset = CGSizeMake(0, 2);
    [self.layer addSublayer:_shape];
    _text = [UILabel new];
    _text.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    _text.textColor = [UIColor colorWithWhite:0.13 alpha:1];
    _text.numberOfLines = 2;
    _text.text = AAStr(note[@"text"]);
    [self addSubview:_text];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = [AAT(@"Note: ", @"Заметка: ") stringByAppendingString:_text.text];
    CGSize fit = [_text sizeThatFits:CGSizeMake(150, 40)];
    CGFloat width = MAX(44, ceil(fit.width) + 22), height = ceil(fit.height) + 14;
    self.bounds = CGRectMake(0, 0, width, height + 14);
    _text.frame = CGRectMake(11, 7, width - 22, height - 14);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, width, height) cornerRadius:MIN(14, height / 2)];
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(12, height + 2, 7, 7)]];
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6, height + 9, 4, 4)]];
    _shape.path = path.CGPath;
  }
  return self;
}
- (void)aa_edit {
  UIViewController *owner = nil;
  for (UIResponder *r = self; r; r = r.nextResponder)
    if ([r isKindOfClass:UIViewController.class]) { owner = (UIViewController *)r; break; }
  AAHeaderState *state = objc_getAssociatedObject(owner, &AAHeaderKey);
  if (!owner || !state) return;
  __weak UIViewController *weakOwner = owner;
  AAOpenNoteEditor(owner, state.scope, ^(NSDictionary *note) { [weakOwner.view setNeedsLayout]; });
}
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  [UIView animateWithDuration:0.15 animations:^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.95, 0.95) : CGAffineTransformIdentity; }];
}
@end

static BOOL AANoteLive(NSDictionary *note) {
  if (!AAStr(note[@"text"]).length) return NO;
  NSString *expires = AAStr(note[@"expiresAt"]);
  if (!expires.length) return YES;
  NSDateFormatter *format = [NSDateFormatter new];
  format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  format.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
  format.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss'Z'";
  NSDate *date = [format dateFromString:expires];
  return !date || date.timeIntervalSinceNow > 0;
}

static AAHeaderState *AAHeader(UIViewController *owner, NSString *uid, NSInteger scope) {
  AAHeaderState *state = objc_getAssociatedObject(owner, &AAHeaderKey);
  if (!state || ![state.uid isEqual:uid] || state.scope != scope) {
    state = [AAHeaderState new];
    state.uid = uid; state.scope = scope;
    objc_setAssociatedObject(owner, &AAHeaderKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return state;
}

static void AADecorateHeader(UIViewController *owner, UIView *host, UIView *avatar, id<AAUserRef> user, NSInteger scope) {
  NSString *uid = AAStr([(id)user respondsToSelector:@selector(userID)] ? user.userID : nil);
  if (!uid.length || !host.window || CGRectIsEmpty(host.bounds)) return;
  AAHeaderState *state = AAHeader(owner, uid, scope);
  NSDictionary *ext = AAUserExt(user);
  BOOL mine = [uid isEqual:AACurrentUserID()];
  state.mine = mine;

  NSDictionary *effect = AADict(ext[@"altaminoProfileEffect"]);
  if (effect.count && owner.viewIfLoaded.window && !owner.presentedViewController)
    AAPlayEffectOnce(owner.view, effect, [NSString stringWithFormat:@"%@@%ld", uid, (long)scope]);

  NSDictionary *note = state.noteOverride ? state.note : AADict(ext[@"altaminoNote"]);
  if (scope > 0 && avatar.window) {
    BOOL live = AANoteLive(note);
    if (!live) { [state.bubble removeFromSuperview]; state.bubble = nil; }
    if (live && (![state.bubble isKindOfClass:AANoteBubble.class] ||
                 ![((AANoteBubble *)state.bubble).text.text isEqual:note[@"text"]])) {
      [state.bubble removeFromSuperview];
      AANoteBubble *bubble = [[AANoteBubble alloc] initWithNote:note];
      if (mine) [bubble addTarget:bubble action:@selector(aa_edit) forControlEvents:UIControlEventTouchUpInside];
      state.bubble = bubble;
      [host addSubview:bubble];
      bubble.alpha = 0; bubble.transform = CGAffineTransformMakeScale(0.6, 0.6);
      [UIView animateWithDuration:0.45 delay:0.15 usingSpringWithDamping:0.62 initialSpringVelocity:0.4 options:0
          animations:^{ bubble.alpha = 1; bubble.transform = CGAffineTransformIdentity; } completion:nil];
    }
    if (state.bubble) {
      CGRect face = [avatar convertRect:avatar.bounds toView:host];
      CGSize size = state.bubble.bounds.size;
      CGFloat x = MIN(CGRectGetMaxX(face) - 10, host.bounds.size.width - size.width - 8);
      state.bubble.center = CGPointMake(MAX(8, x) + size.width / 2, CGRectGetMinY(face) - size.height / 2 + 12);
      [host bringSubviewToFront:state.bubble];
    }
  }
}

#pragma mark - music section

static char AASectionKey;

static AAMusicSection *AASectionOn(UIView *anchor) { return objc_getAssociatedObject(anchor, &AASectionKey); }
static AAMusicSection *AAMakeSection(UIView *anchor, CGFloat inset, void (^onResize)(void)) {
  AAMusicSection *section = [[AAMusicSection alloc] initWithFrame:CGRectZero];
  section.inset = inset;
  section.onResize = onResize;
  objc_setAssociatedObject(anchor, &AASectionKey, section, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return section;
}
static void AAFillSection(AAMusicSection *section, id<AAUserRef> user, NSInteger scope) {
  NSString *uid = AAStr([(id)user respondsToSelector:@selector(userID)] ? user.userID : nil);
  if (uid.length) [section showUser:uid scope:scope mine:[uid isEqual:AACurrentUserID()]];
}

// The cover page asks the bio for its height and pins it to the bottom edge. The bio
// reports room for the music as well, and the cover then hands the top part to it.
%hook NDCUserProfileBioPreviewView
- (CGSize)sizeThatFits:(CGSize)size {
  CGSize fit = %orig;
  fit.height += AASectionOn(self).height;
  return fit;
}
%end

%hook NDCUserCoverPage
- (void)layoutSubviews {
  %orig;
  NDCUserProfileBioPreviewView *bio = self.bioPreviewView;
  AAMusicSection *section = AASectionOn(bio);
  if (!section) return;
  CGRect frame = bio.frame;
  CGFloat height = section.height;
  BOOL shown = height > 0 && self.shouldShowUserBioPreview && !bio.hidden && frame.size.height > height;
  section.hidden = !shown;
  if (!shown) return;
  section.frame = CGRectMake(frame.origin.x, frame.origin.y, frame.size.width, height);
  bio.frame = CGRectMake(frame.origin.x, frame.origin.y + height, frame.size.width, frame.size.height - height);
}
%end

static void AACommunityHeader(NDCUserProfileViewController *controller) {
  NDCUserCoverPage *cover = controller.userCoverPage;
  id<AAUserRef> user = controller.user;
  if (!cover || !user) return;
  NSInteger scope = MAX(0, user.ndcID);
  AADecorateHeader(controller, cover, cover.avatarButton, user, scope);
  NDCUserProfileBioPreviewView *bio = cover.bioPreviewView;
  if (!bio) return;
  AAMusicSection *section = AASectionOn(bio);
  if (!section) {
    __weak NDCUserProfileViewController *weakController = controller;
    section = AAMakeSection(bio, 12, ^{
      [weakController updateCoverPageHeight];
      [weakController.userCoverPage setNeedsLayout];
    });
    section.hidden = YES;
    [cover addSubview:section];
  }
  section.backgroundColor = bio.backgroundColor;
  [section matchHeading:bio.titleLabel band:bio.topLineView];
  AAFillSection(section, user, scope);
}

%hook NDCUserProfileViewController
- (void)viewDidAppear:(BOOL)animated {
  %orig;
  AACommunityHeader(self);
  [AASectionOn(self.userCoverPage.bioPreviewView) reload];
}
- (void)viewDidLayoutSubviews {
  %orig;
  AACommunityHeader(self);
}
- (void)viewWillDisappear:(BOOL)animated {
  %orig;
  AAStopProfileMusic();
}
%end

static void AAGlobalHeader(NDCAbstractGlobalUserProfileViewController *controller) {
  NDCGlobalUserProfileHeaderView *header = controller.userProfileHeaderView;
  id<AAUserRef> user = controller.userProfileHeaderViewModel.user ?: header.dtk_viewModel.user;
  if (!header || !user) return;
  AADecorateHeader(controller, controller.view, header.avatarButton, user, 0);
  UIStackView *stack = header.bottomStackView;
  if (![stack isKindOfClass:UIStackView.class]) return;
  AAMusicSection *section = AASectionOn(stack);
  if (!section) {
    __weak NDCAbstractGlobalUserProfileViewController *weakController = controller;
    __block __weak AAMusicSection *weakSection = nil;
    __block __weak NSLayoutConstraint *weakHeight = nil;
    section = AAMakeSection(stack, 0, ^{
      weakHeight.constant = weakSection.height;
      weakSection.hidden = weakSection.height <= 0;
      [weakController globalUserProfileHeaderViewDidInvalidCurrentHeight:weakController.userProfileHeaderView];
    });
    weakSection = section;
    section.ink = UIColor.whiteColor;
    section.hidden = YES;
    NSUInteger bio = MIN([stack.arrangedSubviews indexOfObject:header.emptyBioButton], [stack.arrangedSubviews indexOfObject:header.bioTextView]);
    [stack insertArrangedSubview:section atIndex:MIN(bio, stack.arrangedSubviews.count)];
    NSLayoutConstraint *height = [section.heightAnchor constraintEqualToConstant:0];
    NSLayoutConstraint *width = [section.widthAnchor constraintEqualToAnchor:stack.widthAnchor];
    height.priority = width.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[height, width]];
    weakHeight = height;
  }
  AAFillSection(section, user, 0);
}

%hook NDCAbstractGlobalUserProfileViewController
- (void)viewDidAppear:(BOOL)animated {
  %orig;
  AAGlobalHeader(self);
  [AASectionOn(self.userProfileHeaderView.bottomStackView) reload];
}
- (void)viewDidLayoutSubviews {
  %orig;
  AAGlobalHeader(self);
}
- (void)viewWillDisappear:(BOOL)animated {
  %orig;
  AAStopProfileMusic();
}
%end

#pragma mark - mini profile banner and card color

static char AAMiniKey;

@interface AAMiniDecor : NSObject
@property(nonatomic,strong) UIView *layer;
@property(nonatomic) BOOL requested;
@end
@implementation AAMiniDecor
- (void)dealloc { [_layer removeFromSuperview]; }
@end

static void AAMiniApply(NDCMiniProfileViewController *mini, NSDictionary *result) {
  UIView *content = mini.contentView;
  if (!content) return;
  AAMiniDecor *decor = objc_getAssociatedObject(mini, &AAMiniKey);
  NSString *color = AAStr(result[@"cardColor"]);
  NSString *banner = AAStr(AADict(result[@"banner"])[@"url"]);
  NSArray *colors = AAColorsFromHex([color componentsSeparatedByString:@","]);
  if (!colors && !banner.length) return;
  UIView *back = [[UIView alloc] initWithFrame:CGRectMake(0, 0, content.bounds.size.width, 128)];
  back.autoresizingMask = UIViewAutoresizingFlexibleWidth;
  back.userInteractionEnabled = NO;
  back.clipsToBounds = YES;
  if (colors) {
    UIImageView *fill = [[UIImageView alloc] initWithFrame:back.bounds];
    fill.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    fill.image = AAGradientImage(colors, CGSizeMake(320, 128), NO);
    fill.contentMode = UIViewContentModeScaleToFill;
    [back addSubview:fill];
  }
  if (banner.length) {
    UIImageView *image = [[UIImageView alloc] initWithFrame:back.bounds];
    image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    image.contentMode = UIViewContentModeScaleAspectFill;
    [back addSubview:image];
    AAImage(image, banner);
  }
  CAGradientLayer *fade = [CAGradientLayer layer];
  fade.frame = back.bounds;
  fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
  fade.locations = @[@0, @0.55, @1];
  back.layer.mask = fade;
  [decor.layer removeFromSuperview];
  decor.layer = back;
  [content insertSubview:back atIndex:0];
  back.alpha = 0;
  [UIView animateWithDuration:0.25 animations:^{ back.alpha = 1; }];
}

%hook NDCMiniProfileViewController
- (void)viewDidLayoutSubviews {
  %orig;
  AAMiniDecor *decor = objc_getAssociatedObject(self, &AAMiniKey);
  if (decor.requested) return;
  NSString *uid = AAStr(self.user.userID);
  if (!uid.length) return;
  decor = [AAMiniDecor new];
  decor.requested = YES;
  objc_setAssociatedObject(self, &AAMiniKey, decor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  id<AABuilder> builder = AAProfileBuilder(MAX(0, self.communityID));
  NSString *path = [NSString stringWithFormat:@"user-profile/%@/banner", uid];
  __weak NDCMiniProfileViewController *weakSelf = self;
  if (builder) AARequestJSON([builder GET:path query:nil], ^(NSDictionary *result) {
    if (result) AAMiniApply(weakSelf, result);
  });
}
%end
