#import "AAProfile.h"
#import "AAChatUI.h"
#import <objc/runtime.h>

@interface NDCUserCoverPage : UIView
- (UIView *)avatarButton;
- (UIView *)userNicktitleLabel;
- (CGRect)navigationBarFrame;
@end

@interface NDCUserProfileViewController : UIViewController
- (id<AAUserRef>)user;
- (NDCUserCoverPage *)userCoverPage;
@end

@protocol AAHeaderModel <NSObject>
- (id<AAUserRef>)user;
@end

@interface NDCGlobalUserProfileHeaderView : UIView
- (UIView *)avatarButton;
- (id<AAHeaderModel>)dtk_viewModel;
@end

@interface NDCAbstractGlobalUserProfileViewController : UIViewController
- (NDCGlobalUserProfileHeaderView *)userProfileHeaderView;
- (id<AAHeaderModel>)userProfileHeaderViewModel;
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
@property(nonatomic,copy) NSString *uid, *musicKey;
@property(nonatomic) NSInteger scope;
@property(nonatomic,copy) NSDictionary *music, *note;
@property(nonatomic) BOOL musicLoaded, loadingMusic, noteOverride;
@property(nonatomic,strong) UIView *bubble, *pill, *style;
@end
@implementation AAHeaderState
- (void)dealloc {
  [_bubble removeFromSuperview]; [_pill removeFromSuperview]; [_style removeFromSuperview];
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
  AAOpenNoteEditor(owner, state.scope, ^(NSDictionary *note) {
    AAHeaderState *current = objc_getAssociatedObject(weakOwner, &AAHeaderKey);
    current.noteOverride = YES;
    current.note = note;
    [current.bubble removeFromSuperview]; current.bubble = nil;
    [weakOwner.view setNeedsLayout];
  });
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

@interface AAStyleButton : UIButton
@property(nonatomic,copy) void (^tap)(void);
@end
@implementation AAStyleButton
+ (instancetype)make {
  AAStyleButton *button = [self buttonWithType:UIButtonTypeSystem];
  UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
  glass.userInteractionEnabled = NO;
  glass.frame = CGRectMake(0, 0, 84, 34);
  glass.layer.cornerRadius = 17; glass.clipsToBounds = YES;
  [button addSubview:glass];
  [button setImage:[UIImage systemImageNamed:@"sparkles"] forState:UIControlStateNormal];
  [button setTitle:AAT(@" Style", @" Стиль") forState:UIControlStateNormal];
  button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
  button.tintColor = UIColor.whiteColor;
  button.frame = CGRectMake(0, 0, 84, 34);
  [button bringSubviewToFront:button.imageView];
  [button bringSubviewToFront:button.titleLabel];
  button.accessibilityLabel = AAT(@"Profile style", @"Стиль профиля");
  [button addTarget:button action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
  return button;
}
- (void)run { AAHaptic(AAHapticLight); if (self.tap) self.tap(); }
@end

static AAHeaderState *AAHeader(UIViewController *owner, NSString *uid, NSInteger scope) {
  AAHeaderState *state = objc_getAssociatedObject(owner, &AAHeaderKey);
  if (!state || ![state.uid isEqual:uid] || state.scope != scope) {
    state = [AAHeaderState new];
    state.uid = uid; state.scope = scope;
    objc_setAssociatedObject(owner, &AAHeaderKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return state;
}

// Refetch music each time the profile shows, so changes made in Profile Studio appear.
static void AAHeaderRefresh(UIViewController *owner) {
  AAHeaderState *state = objc_getAssociatedObject(owner, &AAHeaderKey);
  if (!state.loadingMusic) state.musicLoaded = NO;
}

// navMid: vertical center of the navigation bar in host coordinates.
static void AADecorateHeader(UIViewController *owner, UIView *host, UIView *avatar, id<AAUserRef> user,
                             NSInteger scope, CGFloat navMid) {
  NSString *uid = AAStr([(id)user respondsToSelector:@selector(userID)] ? user.userID : nil);
  if (!uid.length || !host.window || CGRectIsEmpty(host.bounds)) return;
  AAHeaderState *state = AAHeader(owner, uid, scope);
  NSDictionary *ext = AAUserExt(user);
  BOOL mine = [uid isEqual:AACurrentUserID()];
  __weak UIViewController *weakOwner = owner;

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

  if (!state.musicLoaded && !state.loadingMusic) {
    id<AABuilder> builder = AAProfileBuilder(scope);
    if (builder) {
      state.loadingMusic = YES;
      NSString *path = [NSString stringWithFormat:@"user-profile/%@/music", uid];
      __weak AAHeaderState *weakState = state;
      AARequestJSON([builder GET:path query:nil], ^(NSDictionary *result) {
        AAHeaderState *loaded = weakState;
        loaded.loadingMusic = NO;
        loaded.musicLoaded = YES;
        loaded.music = AADict(result[@"music"]);
        UIViewController *again = weakOwner;
        [again.view setNeedsLayout];
      });
    }
  }
  NSString *musicKey = AAStr(state.music[@"url"]);
  if (![state.musicKey isEqual:musicKey]) {
    [state.pill removeFromSuperview];
    state.pill = AAMusicPill(state.music);
    state.musicKey = musicKey;
    if (state.pill) [host addSubview:state.pill];
  }
  CGFloat right = host.bounds.size.width - 12;
  if (state.pill) {
    // Sit in the free space right of the avatar; fall back under the nav bar when that is too narrow.
    CGRect face = avatar.window ? [avatar convertRect:avatar.bounds toView:host] : CGRectZero;
    CGFloat left = CGRectGetMaxX(face) + 12, room = right - left;
    if (!CGRectIsEmpty(face) && room >= 118)
      state.pill.frame = CGRectMake(left, CGRectGetMidY(face) - 20, MIN(200, room), 40);
    else
      state.pill.frame = CGRectMake(right - 200, navMid + 30, 200, 40);
    [host bringSubviewToFront:state.pill];
  }

  if (mine && !state.style) {
    AAStyleButton *style = [AAStyleButton make];
    style.tap = ^{ AAOpenProfileStudio(weakOwner, scope); };
    state.style = style;
    [host addSubview:style];
  }
  if (state.style) {
    // Mirror the music pill: left of the avatar, below the navigation bar (which takes all taps above it).
    CGRect face = avatar.window ? [avatar convertRect:avatar.bounds toView:host] : CGRectZero;
    CGFloat x = CGRectGetMinX(face) - 12 - 84;
    if (!CGRectIsEmpty(face) && x >= 10)
      state.style.frame = CGRectMake(x, CGRectGetMidY(face) - 17, 84, 34);
    else
      state.style.frame = CGRectMake(12, navMid + 33, 84, 34);
    [host bringSubviewToFront:state.style];
  }
}



static void AACommunityHeader(NDCUserProfileViewController *controller) {
  NDCUserCoverPage *cover = controller.userCoverPage;
  id<AAUserRef> user = controller.user;
  if (!cover || !user) return;
  CGRect nav = cover.navigationBarFrame;
  CGFloat mid = CGRectGetHeight(nav) > 0 ? CGRectGetMidY(nav) : cover.safeAreaInsets.top + 22;
  AADecorateHeader(controller, cover, cover.avatarButton, user, MAX(0, user.ndcID), mid);
}

%hook NDCUserProfileViewController
- (void)viewDidAppear:(BOOL)animated {
  %orig;
  AAHeaderRefresh(self);
  AACommunityHeader(self);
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
  AADecorateHeader(controller, controller.view, header.avatarButton, user, 0, controller.view.safeAreaInsets.top + 22);
}

%hook NDCAbstractGlobalUserProfileViewController
- (void)viewDidAppear:(BOOL)animated {
  %orig;
  AAHeaderRefresh(self);
  AAGlobalHeader(self);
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
