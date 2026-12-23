#import "AAProfile.h"
#import "AAChatUI.h"
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

NSString *const AANoteSaved = @"AANoteSaved";

NSString *AAProfilePageTitle(AAProfilePage page) {
  switch (page) {
  case AAPageName: return AAT(@"Name color", @"Цвет имени");
  case AAPageEffect: return AAT(@"Profile effect", @"Эффект профиля");
  case AAPageBadge: return AAT(@"Profile badge", @"Значок профиля");
  case AAPageBanner: return AAT(@"Mini-profile banner", @"Баннер мини-профиля");
  case AAPageCard: return AAT(@"Mini-profile card color", @"Цвет карточки мини-профиля");
  }
  return @"";
}
NSString *AAProfilePageSymbol(AAProfilePage page) {
  switch (page) {
  case AAPageName: return @"textformat";
  case AAPageEffect: return @"sparkles";
  case AAPageBadge: return @"rosette";
  case AAPageBanner: return @"photo";
  case AAPageCard: return @"paintbrush";
  }
  return @"circle";
}

static NSArray *AASolidPresets(void) {
  return @[@[@"Ruby", @"Рубин", @"#FF4D6D"], @[@"Tangerine", @"Мандарин", @"#FF8A3D"], @[@"Gold", @"Золото", @"#FFC233"],
           @[@"Lime", @"Лайм", @"#9BE15D"], @[@"Teal", @"Бирюза", @"#2EC4B6"], @[@"Sky", @"Небо", @"#3DA5FF"],
           @[@"Indigo", @"Индиго", @"#5B6CFF"], @[@"Amethyst", @"Аметист", @"#9B5DE5"], @[@"Bubblegum", @"Жвачка", @"#F15BB5"]];
}
static NSArray *AAGradientPresets(void) {
  return @[@[@"Sunset", @"Закат", @"#FF4D6D", @"#FFC233"], @[@"Ocean", @"Океан", @"#00F5D4", @"#3DA5FF"],
           @[@"Galaxy", @"Галактика", @"#5B6CFF", @"#F15BB5"], @[@"Aurora", @"Сияние", @"#2EC4B6", @"#9B5DE5"],
           @[@"Fire", @"Огонь", @"#FF5E3A", @"#FFD166"], @[@"Synthwave", @"Синтвейв", @"#FF006E", @"#9B5DE5"]];
}

static NSString *AAHex(UIColor *color) {
  CGFloat r = 0, g = 0, b = 0, a = 0;
  [color getRed:&r green:&g blue:&b alpha:&a];
  return [NSString stringWithFormat:@"#%02X%02X%02X", (int)lround(MAX(0, MIN(1, r)) * 255),
          (int)lround(MAX(0, MIN(1, g)) * 255), (int)lround(MAX(0, MIN(1, b)) * 255)];
}

#pragma mark - tile

@interface AATile : UIControl
@property(nonatomic,strong) UIView *plate;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) UIImageView *check, *lock;
@property(nonatomic,copy) NSString *title;
@property(nonatomic,copy) AAAction action, paint;
@end

@implementation AATile
- (instancetype)initWithTitle:(NSString *)title {
  if ((self = [super initWithFrame:CGRectZero])) {
    _title = [title copy];
    _plate = [UIView new];
    _plate.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    _plate.layer.cornerRadius = 14;
    _plate.layer.cornerCurve = kCACornerCurveContinuous;
    _plate.clipsToBounds = YES;
    _plate.userInteractionEnabled = NO;
    [self addSubview:_plate];
    _caption = [UILabel new];
    _caption.font = [UIFont systemFontOfSize:12];
    _caption.textAlignment = NSTextAlignmentCenter;
    _caption.textColor = UIColor.secondaryLabelColor;
    _caption.text = title;
    _caption.adjustsFontSizeToFitWidth = YES;
    _caption.minimumScaleFactor = 0.8;
    [self addSubview:_caption];
    _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    _check.tintColor = UIColor.whiteColor;
    _check.backgroundColor = UIColor.systemBlueColor;
    _check.layer.cornerRadius = 10; _check.clipsToBounds = YES;
    _check.hidden = YES;
    [self addSubview:_check];
    _lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill"]];
    _lock.tintColor = UIColor.whiteColor;
    _lock.contentMode = UIViewContentModeCenter;
    _lock.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    _lock.hidden = YES;
    [_plate addSubview:_lock];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = title;
    [self addTarget:self action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = MIN(self.bounds.size.width, MAX(0, self.bounds.size.height - 22));
  CGFloat x = floor((self.bounds.size.width - w) / 2);
  self.plate.frame = CGRectMake(x, 0, w, w);
  self.lock.frame = self.plate.bounds;
  self.caption.frame = CGRectMake(x - 2, w + 4, w + 4, 15);
  self.check.frame = CGRectMake(x + w - 17, -3, 20, 20);
  for (UIView *child in self.plate.subviews) {
    if (child == self.lock) continue;
    if (child.tag == 77) child.center = CGPointMake(w / 2, w / 2);
    else child.frame = self.plate.bounds;
  }
  if (self.paint && w > 0) self.paint();
}
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  [UIView animateWithDuration:0.18 delay:0 usingSpringWithDamping:0.7 initialSpringVelocity:0.5 options:UIViewAnimationOptionAllowUserInteraction
      animations:^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.93, 0.93) : CGAffineTransformIdentity; } completion:nil];
}
- (void)mark:(BOOL)selected inUse:(BOOL)inUse locked:(BOOL)locked {
  self.check.hidden = !selected;
  self.lock.hidden = !locked;
  for (UIView *child in self.plate.subviews) if (child != self.lock && [child isKindOfClass:UIImageView.class]) child.alpha = locked ? 0.15 : 1;
  self.plate.layer.borderWidth = selected ? 2.5 : 0;
  self.plate.layer.borderColor = UIColor.systemBlueColor.CGColor;
  self.caption.text = inUse ? AAT(@"In use", @"Используется") : self.title;
  self.caption.textColor = inUse ? UIColor.systemBlueColor : UIColor.secondaryLabelColor;
  self.caption.font = [UIFont systemFontOfSize:12 weight:inUse ? UIFontWeightSemibold : UIFontWeightRegular];
  self.accessibilityLabel = selected ? [self.title stringByAppendingString:AAT(@", selected", @", выбрано")] : self.title;
}
- (void)run { AAHaptic(AAHapticSelection); if (self.action) self.action(); }
@end

static UILabel *AAPlateText(NSString *text, CGFloat size) {
  UILabel *label = [UILabel new];
  label.text = text;
  label.textAlignment = NSTextAlignmentCenter;
  label.font = [UIFont systemFontOfSize:size weight:UIFontWeightBold];
  label.textColor = UIColor.labelColor;
  label.adjustsFontSizeToFitWidth = YES;
  return label;
}
static UIImageView *AAPlateSymbol(NSString *symbol) {
  UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol
      withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightRegular]]];
  view.contentMode = UIViewContentModeCenter;
  view.tintColor = UIColor.secondaryLabelColor;
  return view;
}

#pragma mark - row

// A choice with an icon, a title and a line below it; rows sit together on one card.
@interface AAChoiceRow : UIControl
@property(nonatomic,copy) AAAction action;
@end

@implementation AAChoiceRow
- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail icon:(UIView *)icon selected:(BOOL)selected opens:(BOOL)opens action:(AAAction)action {
  if ((self = [super initWithFrame:CGRectZero])) {
    _action = [action copy];
    UILabel *name = [UILabel new];
    name.text = title;
    name.font = [UIFont systemFontOfSize:16];
    name.textColor = UIColor.labelColor;
    UILabel *line = [UILabel new];
    line.text = detail;
    line.font = [UIFont systemFontOfSize:13];
    line.textColor = UIColor.secondaryLabelColor;
    line.numberOfLines = 0;
    line.hidden = !detail.length;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[name, line]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 2;
    UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:selected ? @"checkmark" : @"chevron.forward"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:selected ? 16 : 13 weight:UIImageSymbolWeightSemibold]]];
    mark.tintColor = selected ? UIColor.systemBlueColor : UIColor.tertiaryLabelColor;
    mark.contentMode = UIViewContentModeCenter;
    mark.hidden = !selected && !opens;
    [mark setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [mark setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIView *slot = [UIView new];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [slot addSubview:icon];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[slot, text, mark]];
    row.spacing = 12;
    row.alignment = UIStackViewAlignmentCenter;
    row.userInteractionEnabled = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
      [slot.widthAnchor constraintEqualToConstant:32], [slot.heightAnchor constraintEqualToConstant:32],
      [icon.centerXAnchor constraintEqualToAnchor:slot.centerXAnchor], [icon.centerYAnchor constraintEqualToAnchor:slot.centerYAnchor],
      [icon.widthAnchor constraintEqualToConstant:28], [icon.heightAnchor constraintEqualToConstant:28],
      [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
      [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
      [row.topAnchor constraintEqualToAnchor:self.topAnchor constant:10],
      [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
      [self.heightAnchor constraintGreaterThanOrEqualToConstant:56]]];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = detail.length ? [NSString stringWithFormat:@"%@, %@", title, detail] : title;
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    [self addTarget:self action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
  }
  return self;
}
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  self.backgroundColor = highlighted ? UIColor.tertiarySystemFillColor : UIColor.clearColor;
}
- (void)run { AAHaptic(AAHapticSelection); if (self.action) self.action(); }
@end

#pragma mark - studio

// One page of the profile style: a preview on top and the choices under it.
@interface AAProfileStudio : UIViewController <UIAdaptivePresentationControllerDelegate>
@property(nonatomic) NSInteger scope;
@property(nonatomic,strong) id<AABuilder> builder;
@property(nonatomic,copy) NSString *uid;
@property(nonatomic,copy) NSDictionary *cosmetics, *badgeState, *card;
@property(nonatomic,copy) NSArray *cardPresets;
@property(nonatomic) BOOL cardCustom, loaded, busy;
@property(nonatomic) NSInteger badgeTab;
@property(nonatomic,strong) UIView *badge;
@property(nonatomic,copy) NSString *colorMode, *effectMode, *savedColorMode, *savedEffectMode;
@property(nonatomic,copy) NSArray *colors, *savedColors;
@property(nonatomic,copy) NSDictionary *effect, *savedEffect;
@property(nonatomic) AAProfilePage kind;
@property(nonatomic,strong) UIView *stage, *footer, *effectLayer;
@property(nonatomic,strong) UIImageView *avatar, *backdrop, *bannerView;
@property(nonatomic,strong) UILabel *name, *status;
@property(nonatomic,strong) UIButton *equip;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *page;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) NSMutableArray<AAAction> *repaint;
@property(nonatomic,copy) NSArray *pendingGradient;
@property(nonatomic,strong) id pickerHelper;
- (void)acceptColor:(NSString *)hex next:(NSString *)next;
- (void)usePickedImage:(NSItemProvider *)provider;
@end

API_AVAILABLE(ios(14.0))
@interface AAStudioPickers : NSObject <UIColorPickerViewControllerDelegate, PHPickerViewControllerDelegate>
@property(nonatomic,weak) AAProfileStudio *studio;
@end

@implementation AAStudioPickers
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
  NSString *next = picker.accessibilityHint;
  NSString *hex = AAHex(picker.selectedColor);
  AAProfileStudio *studio = self.studio;
  [picker dismissViewControllerAnimated:YES completion:^{ [studio acceptColor:hex next:next]; }];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
  [picker dismissViewControllerAnimated:YES completion:nil];
  NSItemProvider *provider = results.firstObject.itemProvider;
  if (provider) [self.studio usePickedImage:provider];
}
@end

@implementation AAProfileStudio

- (BOOL)equips { return self.kind == AAPageName || self.kind == AAPageEffect; }

- (void)viewDidLoad {
  [super viewDidLoad];
  self.title = AAProfilePageTitle(self.kind);
  self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
  self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:
      self.equips ? UIBarButtonSystemItemCancel : UIBarButtonSystemItemDone target:self action:@selector(close)];
  self.repaint = [NSMutableArray array];
  self.uid = AACurrentUserID();
  self.builder = AAProfileBuilder(self.scope);

  self.scroll = [UIScrollView new];
  self.scroll.alwaysBounceVertical = YES;
  self.scroll.frame = self.view.bounds;
  self.scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.view addSubview:self.scroll];

  self.stage = [UIView new];
  self.stage.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
  self.stage.layer.cornerRadius = 16;
  self.stage.layer.cornerCurve = kCACornerCurveContinuous;
  self.stage.clipsToBounds = YES;
  self.stage.translatesAutoresizingMaskIntoConstraints = NO;
  [self.scroll addSubview:self.stage];
  self.backdrop = [UIImageView new];
  self.bannerView = [UIImageView new];
  self.bannerView.contentMode = UIViewContentModeScaleAspectFill;
  [self.stage addSubview:self.backdrop];
  [self.stage addSubview:self.bannerView];
  self.avatar = [UIImageView new];
  self.avatar.contentMode = UIViewContentModeScaleAspectFill;
  self.avatar.clipsToBounds = YES;
  self.avatar.backgroundColor = UIColor.tertiarySystemFillColor;
  self.avatar.image = [UIImage systemImageNamed:@"person.fill"];
  self.avatar.tintColor = UIColor.tertiaryLabelColor;
  self.avatar.layer.cornerRadius = 42;
  [self.stage addSubview:self.avatar];
  self.name = [UILabel new];
  self.name.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
  self.name.textColor = UIColor.labelColor;
  self.name.textAlignment = NSTextAlignmentCenter;
  self.name.text = AAT(@"Your name", @"Ваше имя");
  [self.stage addSubview:self.name];
  self.status = [UILabel new];
  self.status.font = [UIFont systemFontOfSize:13];
  self.status.textColor = UIColor.secondaryLabelColor;
  self.status.textAlignment = NSTextAlignmentCenter;
  self.status.adjustsFontSizeToFitWidth = YES;
  self.status.text = self.scopeName;
  [self.stage addSubview:self.status];

  self.page = [UIStackView new];
  self.page.axis = UILayoutConstraintAxisVertical;
  self.page.spacing = 12;
  self.page.translatesAutoresizingMaskIntoConstraints = NO;
  [self.scroll addSubview:self.page];
  UILayoutGuide *content = self.scroll.contentLayoutGuide, *frame = self.scroll.frameLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [self.stage.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
    [self.stage.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
    [self.stage.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-32],
    [self.stage.heightAnchor constraintEqualToConstant:176],
    [self.page.topAnchor constraintEqualToAnchor:self.stage.bottomAnchor constant:20],
    [self.page.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
    [self.page.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
    [self.page.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
    [self.page.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-32]]];

  if (self.equips) {
    UIVisualEffectView *footer = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
    self.footer = footer;
    [self.view addSubview:footer];
    self.equip = [UIButton buttonWithType:UIButtonTypeSystem];
    self.equip.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.equip.layer.cornerRadius = 14;
    self.equip.layer.cornerCurve = kCACornerCurveContinuous;
    [self.equip addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    [footer.contentView addSubview:self.equip];
    [self paintEquip];
  }
  self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
  [self setBusy:YES];
  [self load];
}

- (void)setBusy:(BOOL)busy {
  _busy = busy;
  busy ? [self.spinner startAnimating] : [self.spinner stopAnimating];
  self.navigationItem.rightBarButtonItem = busy ? [[UIBarButtonItem alloc] initWithCustomView:self.spinner] : nil;
}

- (NSString *)scopeName {
  return self.scope > 0 ? AAT(@"This community's profile", @"Профиль в этом сообществе") : AAT(@"Global profile", @"Глобальный профиль");
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height, bottom = self.view.safeAreaInsets.bottom;
  CGFloat stage = w - 32;
  CGRect card = CGRectMake(0, 0, stage, 176);
  self.backdrop.frame = self.bannerView.frame = self.effectLayer.frame = card;
  self.avatar.frame = CGRectMake(stage / 2 - 42, 16, 84, 84);
  self.name.frame = CGRectMake(16, 108, stage - 32, 26);
  self.status.frame = CGRectMake(16, 138, stage - 32, 18);
  [self placeBadge];
  if (self.footer) {
    CGFloat height = 50 + 20 + bottom;
    self.footer.frame = CGRectMake(0, h - height, w, height);
    self.equip.frame = CGRectMake(16, 10, w - 32, 50);
    self.scroll.contentInset = self.scroll.verticalScrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 70, 0);
  }
  [self paintName];
}

// The badge follows the name, the way it does in chats.
- (void)placeBadge {
  if (!self.badge) return;
  CGFloat stage = self.stage.bounds.size.width, text = MIN(ceil([self.name sizeThatFits:CGSizeMake(CGFLOAT_MAX, 26)].width), stage - 32 - 28);
  CGFloat x = floor((stage - text - 28) / 2);
  self.name.frame = CGRectMake(x, 108, text, 26);
  self.badge.frame = CGRectMake(x + text + 6, 110, 22, 22);
}

- (void)paintEquip {
  BOOL ready = self.loaded && self.dirty;
  self.equip.enabled = ready;
  [self.equip setTitle:!self.loaded || self.dirty ? AAT(@"Equip", @"Применить") : AAT(@"Equipped", @"Применено") forState:UIControlStateNormal];
  self.equip.backgroundColor = ready ? UIColor.systemBlueColor : UIColor.tertiarySystemFillColor;
  self.equip.tintColor = UIColor.whiteColor;
  [self.equip setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
  [self.equip setTitleColor:UIColor.tertiaryLabelColor forState:UIControlStateDisabled];
}

- (BOOL)presentationControllerShouldDismiss:(UIPresentationController *)controller { return !(self.loaded && self.dirty); }
- (void)presentationControllerDidAttemptToDismiss:(UIPresentationController *)controller { [self close]; }

#pragma mark loading

- (void)get:(NSString *)path builder:(id<AABuilder>)builder done:(void (^)(NSDictionary *))done {
  if (!builder) { done(nil); return; }
  AARequestJSON([builder GET:path query:nil], done);
}

- (void)load {
  if (!self.builder || !self.uid.length) {
    [self setBusy:NO];
    self.status.text = AAT(@"Sign in to edit your profile style.", @"Войдите, чтобы изменить стиль профиля.");
    return;
  }
  dispatch_group_t group = dispatch_group_create();
  __weak AAProfileStudio *weakSelf = self;
  dispatch_group_enter(group);
  [self get:[@"user-profile/" stringByAppendingString:self.uid] builder:self.builder done:^(NSDictionary *r) {
    NSDictionary *profile = AADict(r[@"userProfile"]);
    if (AAStr(profile[@"nickname"]).length) weakSelf.name.text = profile[@"nickname"];
    if (AAStr(profile[@"icon"]).length) AAImage(weakSelf.avatar, profile[@"icon"]);
    dispatch_group_leave(group);
  }];
  __block BOOL failed = NO;
  void (^fetch)(NSString *, void (^)(NSDictionary *)) = ^(NSString *path, void (^use)(NSDictionary *)) {
    dispatch_group_enter(group);
    [weakSelf get:path builder:weakSelf.builder done:^(NSDictionary *r) {
      use(r);
      dispatch_group_leave(group);
    }];
  };
  if (self.equips) fetch(@"cosmetics/me", ^(NSDictionary *r) {
    weakSelf.cosmetics = AADict(r[@"cosmetics"]);
    failed = failed || !weakSelf.cosmetics.count;
  });
  else if (self.kind == AAPageBadge) fetch(@"profile-badge/me", ^(NSDictionary *r) {
    weakSelf.badgeState = AADict(r[@"badgeState"]);
    failed = failed || !weakSelf.badgeState.count;
  });
  else {
    fetch([NSString stringWithFormat:@"user-profile/%@/banner", self.uid], ^(NSDictionary *r) {
      weakSelf.card = r ?: @{};
      failed = failed || !r;
    });
    if (self.kind == AAPageCard) fetch(@"user-profile/me/card-color/options", ^(NSDictionary *r) {
      weakSelf.cardPresets = AAList(r[@"presets"]);
      weakSelf.cardCustom = [r[@"customAllowed"] boolValue];
    });
  }
  dispatch_group_notify(group, dispatch_get_main_queue(), ^{
    AAProfileStudio *studio = weakSelf;
    if (!studio) return;
    [studio setBusy:NO];
    if (failed) {
      studio.status.text = AAT(@"Couldn’t load your profile style.", @"Не удалось загрузить стиль профиля.");
      return;
    }
    studio.loaded = YES;
    [studio resetChoices];
    [studio rebuild];
  });
}

- (void)resetChoices {
  NSDictionary *c = self.cosmetics;
  if (self.scope > 0) {
    self.colorMode = AAStr(c[@"nameStyleMode"]).length ? c[@"nameStyleMode"] : @"inherit";
    self.effectMode = AAStr(c[@"profileEffectMode"]).length ? c[@"profileEffectMode"] : @"inherit";
  } else {
    self.colorMode = AADict(c[@"nameStyle"]).count ? @"custom" : @"inherit";
    self.effectMode = AADict(c[@"profileEffect"]).count ? @"custom" : @"inherit";
  }
  self.colors = AAList(AADict(c[@"nameStyle"])[@"colors"]);
  self.effect = AADict(c[@"profileEffect"]).count ? c[@"profileEffect"] : nil;
  self.savedColorMode = self.colorMode; self.savedColors = self.colors;
  self.savedEffectMode = self.effectMode; self.savedEffect = self.effect;
}

- (BOOL)dirty {
  return ![self.colorMode isEqual:self.savedColorMode] || ![self.effectMode isEqual:self.savedEffectMode] ||
      ([self.colorMode isEqual:@"custom"] && ![self.colors isEqual:self.savedColors]) ||
      ([self.effectMode isEqual:@"custom"] && ![AAStr(self.effect[@"effectId"]) isEqual:AAStr(self.savedEffect[@"effectId"])]);
}

#pragma mark preview

- (NSArray *)previewColors {
  NSDictionary *c = self.cosmetics;
  if ([self.colorMode isEqual:@"custom"]) return self.colors;
  if ([self.colorMode isEqual:@"none"]) return nil;
  if (self.scope > 0) return AAList(AADict(c[@"titleNameStyle"])[@"colors"]).count ?
      AADict(c[@"titleNameStyle"])[@"colors"] : AADict(AADict(c[@"global"])[@"nameStyle"])[@"colors"];
  return nil;
}
- (NSDictionary *)previewEffect {
  if ([self.effectMode isEqual:@"custom"]) return self.effect;
  if ([self.effectMode isEqual:@"none"] || self.scope == 0) return nil;
  return AADict(AADict(self.cosmetics[@"global"])[@"profileEffect"]).count ? AADict(self.cosmetics[@"global"])[@"profileEffect"] : nil;
}
- (void)paintName {
  if (self.equips) AAPaintLabel(self.name, AAColorsFromHex(self.previewColors));
}
- (void)refreshPreview {
  [self paintName];
  NSDictionary *effect = self.previewEffect;
  NSString *current = self.effectLayer.accessibilityIdentifier;
  if (![AAStr(effect[@"effectId"]) isEqual:AAStr(current)]) {
    [self.effectLayer removeFromSuperview];
    self.effectLayer = effect ? AAMakeEffectView(effect, YES, NO) : nil;
    self.effectLayer.accessibilityIdentifier = effect[@"effectId"];
    if (self.effectLayer) {
      self.effectLayer.frame = self.stage.bounds;
      self.effectLayer.userInteractionEnabled = NO;
      [self.stage insertSubview:self.effectLayer aboveSubview:self.bannerView];
    }
  }
  if (!self.equips && self.card) {
    NSString *color = AAStr(self.card[@"cardColor"]), *banner = AAStr(AADict(self.card[@"banner"])[@"url"]);
    NSArray *colors = AAColorsFromHex([color componentsSeparatedByString:@","]);
    self.backdrop.image = colors ? AAGradientImage(colors, CGSizeMake(320, 176), NO) : nil;
    self.bannerView.hidden = !banner.length;
    if (banner.length) AAImage(self.bannerView, banner);
    BOOL filled = colors || banner.length;
    self.name.textColor = filled ? UIColor.whiteColor : UIColor.labelColor;
    self.status.textColor = filled ? UIColor.whiteColor : UIColor.secondaryLabelColor;
    for (UILabel *label in @[self.name, self.status]) {
      label.layer.shadowOpacity = filled ? 0.5 : 0;
      label.layer.shadowRadius = 3;
      label.layer.shadowOffset = CGSizeMake(0, 1);
    }
  }
  if (self.kind == AAPageBadge) {
    [self.badge removeFromSuperview];
    self.badge = AABadgeView(AADict(self.badgeState[@"effectiveBadge"]), 22);
    if (self.badge) [self.stage addSubview:self.badge];
    [self placeBadge];
  }
  if (self.equips) [self paintEquip];
  for (AAAction paint in self.repaint) paint();
}

#pragma mark page building

- (void)rebuild {
  [self.repaint removeAllObjects];
  for (UIView *child in self.page.arrangedSubviews) [child removeFromSuperview];
  if (!self.loaded) return;
  switch (self.kind) {
  case AAPageName: [self buildName]; break;
  case AAPageEffect: [self buildEffect]; break;
  case AAPageBadge: [self buildBadge]; break;
  case AAPageBanner: [self buildBanner]; break;
  case AAPageCard: [self buildCard]; break;
  }
  [self refreshPreview];
  [self.view setNeedsLayout];
}
- (void)section:(NSString *)text {
  UILabel *label = [UILabel new];
  label.text = text;
  label.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
  label.textColor = UIColor.labelColor;
  label.accessibilityTraits = UIAccessibilityTraitHeader;
  UIView *above = self.page.arrangedSubviews.lastObject;
  if (above) [self.page setCustomSpacing:24 afterView:above];
  [self.page addArrangedSubview:label];
}
- (void)note:(NSString *)text {
  UILabel *label = [UILabel new];
  label.text = text;
  label.numberOfLines = 0;
  label.font = [UIFont systemFontOfSize:13];
  label.textColor = UIColor.secondaryLabelColor;
  [self.page addArrangedSubview:label];
}
- (void)grid:(NSArray<AATile *> *)tiles {
  CGFloat width = self.view.bounds.size.width - 32;
  NSInteger columns = width > 500 ? 6 : 3;
  CGFloat side = floor((width - (columns - 1) * 12) / columns);
  for (NSUInteger i = 0; i < tiles.count; i += columns) {
    UIStackView *row = [UIStackView new];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 12;
    row.alignment = UIStackViewAlignmentFill;
    row.distribution = UIStackViewDistributionFillEqually;
    [row.heightAnchor constraintEqualToConstant:side + 22].active = YES;
    for (NSUInteger j = i; j < i + columns; j++)
      [row addArrangedSubview:j < tiles.count ? tiles[j] : [UIView new]];
    [self.page addArrangedSubview:row];
  }
}
- (void)rows:(NSArray<AAChoiceRow *> *)rows {
  UIStackView *card = [[UIStackView alloc] initWithArrangedSubviews:rows];
  card.axis = UILayoutConstraintAxisVertical;
  UIView *back = [UIView new];
  back.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
  back.layer.cornerRadius = 12;
  back.layer.cornerCurve = kCACornerCurveContinuous;
  back.clipsToBounds = YES;
  card.translatesAutoresizingMaskIntoConstraints = NO;
  [back addSubview:card];
  [NSLayoutConstraint activateConstraints:@[
    [card.topAnchor constraintEqualToAnchor:back.topAnchor], [card.bottomAnchor constraintEqualToAnchor:back.bottomAnchor],
    [card.leadingAnchor constraintEqualToAnchor:back.leadingAnchor], [card.trailingAnchor constraintEqualToAnchor:back.trailingAnchor]]];
  for (NSUInteger i = 1; i < rows.count; i++) {
    UIView *line = [UIView new];
    line.backgroundColor = UIColor.separatorColor;
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [back addSubview:line];
    [NSLayoutConstraint activateConstraints:@[
      [line.topAnchor constraintEqualToAnchor:rows[i].topAnchor], [line.heightAnchor constraintEqualToConstant:1 / UIScreen.mainScreen.scale],
      [line.leadingAnchor constraintEqualToAnchor:back.leadingAnchor constant:58], [line.trailingAnchor constraintEqualToAnchor:back.trailingAnchor]]];
  }
  [self.page addArrangedSubview:back];
}
- (UIButton *)wideButton:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
  UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
  [button setTitle:[@"  " stringByAppendingString:title] forState:UIControlStateNormal];
  if (symbol) [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
  button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
  button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
  button.layer.cornerRadius = 12;
  button.layer.cornerCurve = kCACornerCurveContinuous;
  [button.heightAnchor constraintEqualToConstant:50].active = YES;
  if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  return button;
}

- (AATile *)colorTile:(NSArray *)hex title:(NSString *)title mode:(NSString *)mode locked:(BOOL)locked {
  AATile *tile = [[AATile alloc] initWithTitle:title];
  UILabel *plate = AAPlateText([mode isEqual:@"none"] ? @"" : @"Aa", 28);
  if ([mode isEqual:@"none"]) [tile.plate addSubview:AAPlateSymbol(@"nosign")];
  [tile.plate addSubview:plate];
  __weak AAProfileStudio *weakSelf = self;
  __weak AATile *weakTile = tile;
  __weak UILabel *weakPlate = plate;
  tile.action = ^{
    AAProfileStudio *studio = weakSelf;
    if (locked) { AANotice(studio, AAT(@"A custom color needs Amino+.", @"Свой цвет доступен с Amino+.")); return; }
    studio.colorMode = mode;
    if (hex) studio.colors = hex;
    [studio refreshPreview];
  };
  tile.paint = ^{ AAPaintLabel(weakPlate, hex ? AAColorsFromHex(hex) : nil); };
  [self.repaint addObject:^{
    AAProfileStudio *studio = weakSelf;
    BOOL selected = [studio.colorMode isEqual:mode] && (!hex || [studio.colors isEqual:hex]);
    BOOL inUse = [studio.savedColorMode isEqual:mode] && (!hex || [studio.savedColors isEqual:hex]);
    [weakTile mark:selected inUse:inUse locked:locked];
    if (weakTile.paint) weakTile.paint();
  }];
  return tile;
}

- (void)buildName {
  BOOL plus = [self.cosmetics[@"plus"] boolValue];
  NSMutableArray *tiles = [NSMutableArray array];
  [tiles addObject:[self colorTile:nil title:self.scope > 0 ? AAT(@"Use global", @"Как в глобальном") : AAT(@"Default", @"Обычный") mode:@"inherit" locked:NO]];
  if (self.scope > 0) [tiles addObject:[self colorTile:nil title:AAT(@"No color", @"Без цвета") mode:@"none" locked:NO]];
  [self section:AAT(@"Basics", @"Основные")];
  [self grid:tiles];
  [self section:AAT(@"Colors", @"Цвета")];
  tiles = [NSMutableArray array];
  for (NSArray *p in AASolidPresets()) [tiles addObject:[self colorTile:@[p[2]] title:AAT(p[0], p[1]) mode:@"custom" locked:NO]];
  [self grid:tiles];
  [self section:AAT(@"Gradients", @"Градиенты")];
  tiles = [NSMutableArray array];
  for (NSArray *p in AAGradientPresets()) [tiles addObject:[self colorTile:@[p[2], p[3]] title:AAT(p[0], p[1]) mode:@"custom" locked:NO]];
  [self grid:tiles];
  [self section:AAT(@"Custom", @"Свой")];
  AATile *custom = [[AATile alloc] initWithTitle:AAT(@"Custom", @"Свой")];
  UILabel *plusLabel = AAPlateText(@"+", 30);
  [custom.plate addSubview:plusLabel];
  __weak AAProfileStudio *weakSelf = self;
  __weak AATile *weakCustom = custom;
  __weak UILabel *weakPlus = plusLabel;
  custom.action = ^{ [weakSelf customColor:plus]; };
  [self.repaint addObject:^{
    AAProfileStudio *studio = weakSelf;
    BOOL preset = NO;
    for (NSArray *p in AASolidPresets()) if ([studio.colors isEqual:@[p[2]]]) preset = YES;
    for (NSArray *p in AAGradientPresets()) if ([studio.colors isEqual:@[p[2], p[3]]]) preset = YES;
    BOOL mine = [studio.colorMode isEqual:@"custom"] && !preset && studio.colors.count;
    [weakCustom mark:mine inUse:NO locked:!plus];
    weakPlus.text = mine ? @"Aa" : @"+";
    weakPlus.font = [UIFont systemFontOfSize:mine ? 28 : 30 weight:UIFontWeightBold];
    weakCustom.paint = ^{ AAPaintLabel(weakPlus, mine ? AAColorsFromHex(weakSelf.colors) : nil); };
    weakCustom.paint();
  }];
  [self grid:@[custom]];
  if (!plus) [self note:AAT(@"Ready-made colors and effects are free. A custom color needs Amino+.",
      @"Готовые цвета и эффекты бесплатны. Свой цвет доступен с Amino+.")];
  if (self.scope > 0) {
    NSDictionary *title = AADict(self.cosmetics[@"titleNameStyle"]);
    [self note:title.count ? [NSString stringWithFormat:AAT(@"Your name here uses the color of the title “%@”. Your title order decides which color shows.",
        @"Здесь ваше имя окрашено цветом титула «%@». Порядок титулов определяет цвет."), AAStr(title[@"title"])] :
      AAT(@"In this community the name color comes from titles leaders give. Without one, your global color shows.",
          @"В этом сообществе цвет имени задают титулы от лидеров. Без них виден глобальный цвет.")];
  } else {
    [self note:AAT(@"Shows in every community where you haven't picked another color.", @"Виден во всех сообществах, где не выбран другой цвет.")];
    [self note:AAT(@"Inside a community, the color leaders put on your titles comes first.", @"В сообществе приоритет у цвета титула от лидеров.")];
  }
}

- (void)customColor:(BOOL)plus {
  if (!plus) { AANotice(self, AAT(@"A custom color needs Amino+.", @"Свой цвет доступен с Amino+.")); return; }
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:AAT(@"Custom color", @"Свой цвет") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(menu, AAT(@"One color", @"Один цвет"), ^{ self.pendingGradient = nil; [self pickColor:AAT(@"Name color", @"Цвет имени") then:nil]; });
  AAChoice(menu, AAT(@"Gradient (two colors)", @"Градиент (два цвета)"), ^{
    self.pendingGradient = @[];
    [self pickColor:AAT(@"First color", @"Первый цвет") then:AAT(@"Second color", @"Второй цвет")];
  });
  AASheet(self, menu, self.view);
}

- (void)pickColor:(NSString *)title then:(NSString *)next {
  if (@available(iOS 14.0, *)) {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.title = title;
    picker.supportsAlpha = NO;
    picker.selectedColor = AAHexColor(self.colors.firstObject) ?: UIColor.systemPinkColor;
    AAStudioPickers *helper = [AAStudioPickers new];
    helper.studio = self;
    self.pickerHelper = helper;
    picker.delegate = helper;
    picker.accessibilityHint = next;
    [self presentViewController:picker animated:YES completion:nil];
    return;
  }
  UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:AAT(@"Enter a hex color like #FF4D6D", @"Введите цвет, например #FF4D6D") preferredStyle:UIAlertControllerStyleAlert];
  [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"#FF4D6D"; }];
  AAChoice(alert, AALocalizedString(@"button.ok"), ^{
    NSString *hex = alert.textFields.firstObject.text.uppercaseString;
    if (![hex hasPrefix:@"#"]) hex = [@"#" stringByAppendingString:hex];
    if (!AAHexColor(hex)) return;
    [self acceptColor:hex next:next];
  });
  AASheet(self, alert, nil);
}

- (void)acceptColor:(NSString *)hex next:(NSString *)next {
  if (self.pendingGradient && next) {
    self.pendingGradient = @[hex];
    dispatch_async(dispatch_get_main_queue(), ^{ [self pickColor:next then:nil]; });
    return;
  }
  NSArray *colors = self.pendingGradient.count ? [self.pendingGradient arrayByAddingObject:hex] : @[hex];
  self.pendingGradient = nil;
  self.colorMode = @"custom";
  self.colors = colors;
  [self refreshPreview];
}


- (AATile *)effectTile:(NSDictionary *)effect title:(NSString *)title mode:(NSString *)mode {
  AATile *tile = [[AATile alloc] initWithTitle:title];
  BOOL owned = !effect[@"price"] || [effect[@"owned"] boolValue] || [effect[@"price"] integerValue] == 0;
  if (effect) {
    UIView *preview = AAMakeEffectView(effect[@"previewUrl"] ? @{@"effectId": AAStr(effect[@"effectId"]), @"url": AAStr(effect[@"previewUrl"])} : effect, YES, YES);
    if (preview) [tile.plate addSubview:preview];
    UILabel *glyph = AAPlateText(@"Aa", 20);
    glyph.alpha = 0.35;
    [tile.plate addSubview:glyph];
  } else {
    [tile.plate addSubview:AAPlateSymbol([mode isEqual:@"none"] || self.scope <= 0 ? @"nosign" : @"globe")];
  }
  if (!owned) tile.caption.text = [NSString stringWithFormat:@"%@ · %@", title, effect[@"price"]];
  __weak AAProfileStudio *weakSelf = self;
  __weak AATile *weakTile = tile;
  NSDictionary *choice = effect ? @{@"effectId": AAStr(effect[@"effectId"])} : nil;
  NSMutableDictionary *shown = [choice mutableCopy];
  if (effect[@"url"]) { shown[@"url"] = effect[@"url"]; shown[@"kind"] = @"animation"; }
  tile.action = ^{
    AAProfileStudio *studio = weakSelf;
    if (!owned) { [studio buy:effect]; return; }
    studio.effectMode = mode;
    studio.effect = shown;
    [studio refreshPreview];
  };
  [self.repaint addObject:^{
    AAProfileStudio *studio = weakSelf;
    BOOL selected = [studio.effectMode isEqual:mode] && (!effect || [AAStr(studio.effect[@"effectId"]) isEqual:choice[@"effectId"]]);
    BOOL inUse = [studio.savedEffectMode isEqual:mode] && (!effect || [AAStr(studio.savedEffect[@"effectId"]) isEqual:choice[@"effectId"]]);
    [weakTile mark:selected inUse:inUse locked:!owned];
  }];
  return tile;
}

- (void)buildEffect {
  NSMutableArray *tiles = [NSMutableArray array];
  [tiles addObject:[self effectTile:nil title:self.scope > 0 ? AAT(@"Use global", @"Как в глобальном") : AAT(@"None", @"Нет") mode:@"inherit"]];
  if (self.scope > 0) [tiles addObject:[self effectTile:nil title:AAT(@"None", @"Нет") mode:@"none"]];
  for (NSString *identifier in AAEffectIDs())
    [tiles addObject:[self effectTile:@{@"effectId": identifier} title:AAEffectName(identifier) mode:@"custom"]];
  [self section:AAT(@"Effects", @"Эффекты")];
  [self grid:tiles];
  NSArray *store = AAList(self.cosmetics[@"storeEffects"]);
  if (store.count) {
    [self section:AAT(@"Store", @"Магазин")];
    tiles = [NSMutableArray array];
    for (NSDictionary *item in store)
      if ([item isKindOfClass:NSDictionary.class] && AAStr(item[@"effectId"]).length)
        [tiles addObject:[self effectTile:item title:AAStr(item[@"label"]) mode:@"custom"]];
    [self grid:tiles];
  }
  [self note:AAT(@"The effect plays once when someone opens your profile.", @"Эффект проигрывается один раз, когда открывают ваш профиль.")];
}

- (void)buy:(NSDictionary *)effect {
  NSString *title = [NSString stringWithFormat:AAT(@"Buy “%@” for %@ coins?", @"Купить «%@» за %@ монет?"), AAStr(effect[@"label"]), effect[@"price"]];
  UIAlertController *confirm = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
  AAChoice(confirm, AAT(@"Buy and equip", @"Купить и применить"), ^{
    NSString *path = [NSString stringWithFormat:@"cosmetics/effects/%@/purchase", AAStr(effect[@"effectId"])];
    AARequestJSON([AAProfileBuilder(0) POST:path body:@{}], ^(NSDictionary *result) {
      if (!AADict(result[@"cosmetics"]).count) { AAError(self, result); return; }
      AAHaptic(AAHapticSuccess);
      NSString *cm = self.colorMode, *em = self.effectMode;
      NSArray *colors = self.colors;
      self.cosmetics = [self mergeStore:result[@"cosmetics"]];
      self.colorMode = cm; self.colors = colors; self.effectMode = em;
      self.effectMode = @"custom";
      self.effect = @{@"effectId": AAStr(effect[@"effectId"]), @"kind": @"animation", @"url": AAStr(effect[@"url"])};
      [self rebuild];
    });
  });
  AASheet(self, confirm, nil);
}
- (NSDictionary *)mergeStore:(NSDictionary *)global {
  NSMutableDictionary *merged = [self.cosmetics mutableCopy];
  merged[@"storeEffects"] = AAList(global[@"storeEffects"]);
  return merged;
}

- (void)save {
  if (!self.dirty) return;
  NSMutableDictionary *body = [NSMutableDictionary dictionary];
  body[@"nameStyleMode"] = self.colorMode;
  body[@"nameStyle"] = [self.colorMode isEqual:@"custom"] ? @{@"colors": self.colors} : NSNull.null;
  body[@"profileEffectMode"] = self.effectMode;
  body[@"profileEffect"] = [self.effectMode isEqual:@"custom"] ? @{@"effectId": AAStr(self.effect[@"effectId"])} : NSNull.null;
  self.equip.enabled = NO;
  [self setBusy:YES];
  AAPost(self.builder, @"cosmetics/me", body, ^(NSDictionary *result) {
    [self setBusy:NO];
    NSDictionary *saved = AADict(result[@"cosmetics"]);
    if (!saved.count) { [self paintEquip]; AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    self.cosmetics = saved;
    [self resetChoices];
    [self rebuild];
  });
}

- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)close {
  if (!self.loaded || !self.dirty) { [self leave]; return; }
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:AAT(@"You haven't equipped your changes.", @"Изменения не применены.")
      message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(ask, AAT(@"Equip", @"Применить"), ^{ [self save]; });
  [ask addAction:[UIAlertAction actionWithTitle:AAT(@"Discard changes", @"Отменить изменения") style:UIAlertActionStyleDestructive
      handler:^(UIAlertAction *a) { [self leave]; }]];
  AASheet(self, ask, self.navigationController.navigationBar);
}

#pragma mark badges

- (void)selectBadge:(NSDictionary *)body {
  [self sendBadge:body to:self.scope];
}
- (void)sendBadge:(NSDictionary *)body to:(NSInteger)scope {
  if (self.busy) return;
  [self setBusy:YES];
  AAPost(AAProfileBuilder(scope), @"profile-badge/select", body, ^(NSDictionary *result) {
    [self setBusy:NO];
    NSDictionary *state = AADict(result[@"badgeState"]);
    if (!state.count) { AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    if (scope == self.scope) {
      self.badgeState = state;
      [self rebuild];
      self.status.text = AAT(@"Badge updated", @"Значок обновлён");
    } else self.status.text = AAT(@"Badge copied", @"Значок скопирован");
  });
}
- (BOOL)usesBadge:(NSDictionary *)body {
  NSDictionary *selection = AADict(self.badgeState[@"selection"]);
  for (NSString *key in body) if (![selection[key] isEqual:body[key]]) return NO;
  return YES;
}
- (AAChoiceRow *)badgeRow:(NSString *)title detail:(NSString *)detail icon:(UIView *)icon body:(NSDictionary *)body {
  __weak AAProfileStudio *weakSelf = self;
  return [[AAChoiceRow alloc] initWithTitle:title detail:detail icon:icon selected:[self usesBadge:body] opens:NO action:^{ [weakSelf selectBadge:body]; }];
}
- (AATile *)stickerTile:(NSDictionary *)sticker {
  NSDictionary *body = @{@"kind": @"sticker", @"stickerId": sticker[@"stickerId"]};
  AATile *tile = [[AATile alloc] initWithTitle:AAStr(sticker[@"label"])];
  UIView *icon = AABadgeView(@{@"kind": @"sticker", @"icon": AAStr(sticker[@"icon"])}, 48);
  icon.tag = 77;
  if (icon) [tile.plate addSubview:icon];
  BOOL selected = [self usesBadge:body];
  [tile mark:selected inUse:selected locked:NO];
  __weak AAProfileStudio *weakSelf = self;
  tile.action = ^{ [weakSelf selectBadge:body]; };
  return tile;
}
- (void)emojiBadge {
  UIAlertController *dialog = [UIAlertController alertControllerWithTitle:AAT(@"Emoji badge", @"Значок-эмодзи") message:AAT(@"Enter one emoji", @"Введите один эмодзи") preferredStyle:UIAlertControllerStyleAlert];
  NSDictionary *selection = AADict(self.badgeState[@"selection"]);
  [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) {
    if ([selection[@"kind"] isEqual:@"emoji"]) field.text = AAStr(selection[@"value"]);
  }];
  AAChoice(dialog, AALocalizedString(@"button.save"), ^{
    NSString *text = [dialog.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return;
    [self selectBadge:@{@"kind": @"emoji", @"value": [text substringWithRange:[text rangeOfComposedCharacterSequenceAtIndex:0]]}];
  });
  AASheet(self, dialog, nil);
}
- (void)switchBadgeTab:(UISegmentedControl *)tabs {
  self.badgeTab = tabs.selectedSegmentIndex;
  [self rebuild];
}
// Sends the badge used here to the global profile or everywhere at once.
- (void)copyBadge {
  NSDictionary *selection = AADict(self.badgeState[@"selection"]);
  NSMutableDictionary *body = [NSMutableDictionary dictionary];
  for (NSString *key in @[@"kind", @"badgeId", @"stickerId", @"value"]) if (AAStr(selection[key]).length) body[key] = selection[key];
  NSMutableDictionary *everywhere = [body mutableCopy];
  everywhere[@"applyToAll"] = @YES;
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:AAT(@"Where do you want to use this?", @"Где использовать значок?")
      message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  if (self.scope > 0) AAChoice(menu, AAT(@"Use on global profile", @"В глобальном профиле"), ^{ [self sendBadge:body to:0]; });
  AAChoice(menu, AAT(@"Use in all communities", @"Во всех сообществах"), ^{ [self sendBadge:everywhere to:0]; });
  AASheet(self, menu, self.page.arrangedSubviews.lastObject);
}
- (void)buildBadge {
  NSDictionary *state = self.badgeState;
  BOOL custom = [state[@"canUseCustom"] boolValue];
  __weak AAProfileStudio *weakSelf = self;
  [self section:AAT(@"Your collection", @"Ваша коллекция")];
  UISegmentedControl *tabs = [[UISegmentedControl alloc] initWithItems:@[AAT(@"Badges", @"Значки"), AAT(@"Stickers", @"Стикеры")]];
  tabs.selectedSegmentIndex = self.badgeTab;
  [tabs addTarget:self action:@selector(switchBadgeTab:) forControlEvents:UIControlEventValueChanged];
  [self.page addArrangedSubview:tabs];

  if (self.badgeTab == 0) {
    NSMutableArray *rows = [NSMutableArray array];
    [rows addObject:[self badgeRow:AAT(@"No badge", @"Без значка") detail:AAT(@"Keep your custom badge hidden", @"Не показывать значок")
        icon:AAPlateSymbol(@"nosign") body:@{@"kind": @"none"}]];
    if (self.scope > 0) [rows addObject:[self badgeRow:AAT(@"Use global profile", @"Как в глобальном профиле") detail:AAT(@"Follow your global profile's choice", @"Показывать тот же значок")
        icon:AAPlateSymbol(@"globe") body:@{@"kind": @"inherit"}]];
    if (custom) {
      NSDictionary *selection = AADict(state[@"selection"]);
      BOOL used = [selection[@"kind"] isEqual:@"emoji"];
      UIView *icon = AABadgeView(@{@"kind": @"emoji", @"value": used ? AAStr(selection[@"value"]) : @"😊"}, 28);
      [rows addObject:[[AAChoiceRow alloc] initWithTitle:AAT(@"Emoji", @"Эмодзи") detail:AAT(@"Choose an emoji from your keyboard", @"Выбрать эмодзи с клавиатуры")
          icon:icon ?: AAPlateSymbol(@"face.smiling") selected:used opens:YES action:^{ [weakSelf emojiBadge]; }]];
    }
    [self rows:rows];
    [self section:AAT(@"Awarded", @"Награды")];
    rows = [NSMutableArray array];
    for (NSDictionary *item in AAList(state[@"grantedBadges"])) {
      if (![item isKindOfClass:NSDictionary.class] || !AAStr(item[@"badgeId"]).length) continue;
      [rows addObject:[self badgeRow:AAStr(item[@"label"]) detail:nil icon:AABadgeView(item, 28) ?: AAPlateSymbol(@"rosette")
          body:@{@"kind": @"awarded", @"badgeId": item[@"badgeId"]}]];
    }
    if (rows.count) [self rows:rows];
    else [self note:AAT(@"Your awarded badges will appear here.", @"Здесь появятся ваши награды.")];
  } else {
    NSMutableArray *tiles = [NSMutableArray array];
    for (NSDictionary *item in AAList(state[@"stickers"]))
      if ([item isKindOfClass:NSDictionary.class] && AAStr(item[@"stickerId"]).length) [tiles addObject:[self stickerTile:item]];
    if (!custom) [self note:AAT(@"Customize with emoji and stickers using Amino+.", @"Эмодзи и стикеры доступны с Amino+.")];
    else if (tiles.count) [self grid:tiles];
    else [self note:AAT(@"Your saved stickers will appear here.", @"Здесь появятся ваши стикеры.")];
  }

  NSString *kind = AAStr(AADict(state[@"selection"])[@"kind"]);
  if (kind.length && ![kind isEqual:@"inherit"]) {
    [self section:AAT(@"Other profiles", @"Другие профили")];
    [self rows:@[[[AAChoiceRow alloc] initWithTitle:AAT(@"Copy to another profile", @"Скопировать в другой профиль") detail:AAT(@"Choose where to use this badge", @"Выберите, где использовать значок")
        icon:AAPlateSymbol(@"globe") selected:NO opens:YES action:^{ [weakSelf copyBadge]; }]]];
  }
  [self note:self.scope > 0 ? AAT(@"Your badge shows next to your name in this community.", @"Значок виден рядом с именем в этом сообществе.") :
      AAT(@"Your badge shows next to your name. Your communities keep their own choices.", @"Значок виден рядом с именем. В сообществах сохраняется свой выбор.")];
}

#pragma mark card and banner

- (void)setCardColor:(id)color {
  AAPost(self.builder, @"user-profile/me/card-color", @{@"color": color ?: NSNull.null}, ^(NSDictionary *result) {
    if (!result || ![result.allKeys containsObject:@"cardColor"]) { AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    NSMutableDictionary *card = [self.card mutableCopy] ?: [NSMutableDictionary dictionary];
    card[@"cardColor"] = result[@"cardColor"] ?: NSNull.null;
    self.card = card;
    [self rebuild];
    self.status.text = AAT(@"Card color updated", @"Цвет карточки обновлён");
  });
}
- (AATile *)cardTile:(NSString *)color title:(NSString *)title {
  AATile *tile = [[AATile alloc] initWithTitle:title];
  if (color) {
    UIImageView *fill = [UIImageView new];
    fill.image = AAGradientImage(AAColorsFromHex([color componentsSeparatedByString:@","]), CGSizeMake(80, 80), YES);
    [tile.plate addSubview:fill];
  } else [tile.plate addSubview:AAPlateSymbol(@"nosign")];
  NSString *current = [self.card[@"cardColor"] isKindOfClass:NSString.class] ? self.card[@"cardColor"] : nil;
  BOOL selected = color ? [current isEqual:color] : !current;
  [tile mark:selected inUse:selected locked:NO];
  __weak AAProfileStudio *weakSelf = self;
  tile.action = ^{ [weakSelf setCardColor:color]; };
  return tile;
}
- (void)buildBanner {
  NSString *banner = AAStr(AADict(self.card[@"banner"])[@"url"]);
  [self.page addArrangedSubview:[self wideButton:banner.length ? AAT(@"Change banner", @"Сменить баннер") : AAT(@"Choose banner", @"Выбрать баннер") symbol:@"photo" action:@selector(chooseBanner)]];
  if (banner.length) {
    UIButton *remove = [self wideButton:AAT(@"Remove banner", @"Убрать баннер") symbol:@"trash" action:@selector(removeBanner)];
    remove.tintColor = UIColor.systemRedColor;
    [self.page addArrangedSubview:remove];
  }
  [self note:AAT(@"The banner shows on your mini profile in chats.", @"Баннер виден в мини-профиле в чатах.")];
}
- (void)buildCard {
  NSMutableArray *tiles = [NSMutableArray arrayWithObject:[self cardTile:nil title:AAT(@"None", @"Нет")]];
  for (NSString *color in self.cardPresets) if ([color isKindOfClass:NSString.class]) [tiles addObject:[self cardTile:color title:@""]];
  NSString *current = [self.card[@"cardColor"] isKindOfClass:NSString.class] ? self.card[@"cardColor"] : nil;
  if (current && ![self.cardPresets containsObject:current]) [tiles addObject:[self cardTile:current title:AAT(@"Custom", @"Свой")]];
  [self grid:tiles];
  if (self.cardCustom) [self.page addArrangedSubview:[self wideButton:AAT(@"Custom gradient", @"Свой градиент") symbol:@"paintpalette" action:@selector(customCard)]];
  [self note:AAT(@"The color shows on your mini profile in chats.", @"Цвет виден в мини-профиле в чатах.")];
}
- (void)customCard {
  UIAlertController *dialog = [UIAlertController alertControllerWithTitle:AAT(@"Custom gradient", @"Свой градиент") message:AAT(@"Two hex colors, like #3A1C71 and #FF6B9D", @"Два цвета, например #3A1C71 и #FF6B9D") preferredStyle:UIAlertControllerStyleAlert];
  [dialog addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"#3A1C71"; }];
  [dialog addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"#FF6B9D"; }];
  AAChoice(dialog, AALocalizedString(@"button.save"), ^{
    NSMutableArray *values = [NSMutableArray array];
    for (UITextField *field in dialog.textFields) {
      NSString *hex = field.text.uppercaseString;
      if (hex.length && ![hex hasPrefix:@"#"]) hex = [@"#" stringByAppendingString:hex];
      if (AAHexColor(hex)) [values addObject:hex];
    }
    if (values.count) [self setCardColor:[values componentsJoinedByString:@","]];
  });
  AASheet(self, dialog, nil);
}
- (void)chooseBanner {
  if (@available(iOS 14.0, *)) {
    PHPickerConfiguration *config = [PHPickerConfiguration new];
    config.selectionLimit = 1;
    config.filter = PHPickerFilter.imagesFilter;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    AAStudioPickers *helper = [AAStudioPickers new];
    helper.studio = self;
    self.pickerHelper = helper;
    picker.delegate = helper;
    [self presentViewController:picker animated:YES completion:nil];
  } else AANotice(self, AAT(@"Requires iOS 14.", @"Требуется iOS 14."));
}
- (void)usePickedImage:(NSItemProvider *)provider {
  if (![provider canLoadObjectOfClass:UIImage.class]) return;
  [self setBusy:YES];
  [provider loadObjectOfClass:UIImage.class completionHandler:^(UIImage *image, NSError *error) {
    UIImage *scaled = nil;
    if ([image isKindOfClass:UIImage.class]) {
      CGFloat edge = MAX(image.size.width, image.size.height), factor = MIN(1, 1600 / MAX(edge, 1));
      CGSize size = CGSizeMake(round(image.size.width * factor), round(image.size.height * factor));
      UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
      format.scale = 1;
      scaled = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [image drawInRect:(CGRect){CGPointZero, size}];
      }];
    }
    NSData *data = scaled ? UIImageJPEGRepresentation(scaled, 0.85) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
      if (!data.length) { [self setBusy:NO]; return; }
      AARequestJSON([AAProfileBuilder(0) POST:@"media/upload" query:nil data:data contentType:@"image/jpg"], ^(NSDictionary *uploaded) {
        NSString *url = AAStr(uploaded[@"mediaValue"]);
        if (!url.length) { [self setBusy:NO]; AAError(self, uploaded); return; }
        [self setBanner:url];
      });
    });
  }];
}
- (void)setBanner:(NSString *)url {
  AAPost(self.builder, @"user-profile/me/banner", @{@"url": url ?: NSNull.null}, ^(NSDictionary *result) {
    [self setBusy:NO];
    if (!result || ![result.allKeys containsObject:@"banner"]) { AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    NSMutableDictionary *card = [self.card mutableCopy] ?: [NSMutableDictionary dictionary];
    card[@"banner"] = result[@"banner"] ?: NSNull.null;
    self.card = card;
    [self rebuild];
  });
}
- (void)removeBanner { [self setBanner:nil]; }
@end

void AAOpenProfilePage(UIViewController *owner, NSInteger community, AAProfilePage page) {
  UIViewController *host = owner.viewIfLoaded.window ? owner : AATopController();
  if (!host || host.presentedViewController) return;
  AAProfileStudio *studio = [AAProfileStudio new];
  studio.scope = MAX(0, community);
  studio.kind = page;
  UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:studio];
  nav.modalPresentationStyle = UIModalPresentationPageSheet;
  // The global profile is dark everywhere in the app; community pages follow the app.
  if (community <= 0) nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  nav.presentationController.delegate = studio;
  [host presentViewController:nav animated:YES completion:nil];
}

@interface AAProfilePageList : UITableViewController
@property(nonatomic) NSInteger scope;
@end
@implementation AAProfilePageList
- (NSArray<NSNumber *> *)pages { return @[@(AAPageEffect), @(AAPageName), @(AAPageBadge), @(AAPageBanner), @(AAPageCard)]; }
- (void)viewDidLoad {
  [super viewDidLoad];
  self.title = AAT(@"Profile style", @"Стиль профиля");
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(leave)];
}
- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.pages.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
  UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
  AAProfilePage page = self.pages[path.row].integerValue;
  cell.textLabel.text = AAProfilePageTitle(page);
  cell.imageView.image = [UIImage systemImageNamed:AAProfilePageSymbol(page)];
  cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
  return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
  [table deselectRowAtIndexPath:path animated:YES];
  AAOpenProfilePage(self, self.scope, self.pages[path.row].integerValue);
}
@end

void AAOpenProfileStudio(UIViewController *owner, NSInteger community) {
  UIViewController *host = owner.viewIfLoaded.window ? owner : AATopController();
  if (!host || host.presentedViewController) return;
  AAProfilePageList *list = [[AAProfilePageList alloc] initWithStyle:UITableViewStyleInsetGrouped];
  list.scope = MAX(0, community);
  UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:list];
  [host presentViewController:nav animated:YES completion:nil];
}

#pragma mark - note editor

@interface AANoteEditor : UIViewController <UITextFieldDelegate>
@property(nonatomic) NSInteger scope;
@property(nonatomic,copy) void (^done)(NSDictionary *);
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) UISegmentedControl *hours;
@property(nonatomic,strong) UISwitch *edge;
@property(nonatomic,strong) UILabel *counter;
@end

@implementation AANoteEditor
- (NSArray *)durations { return @[@1, @6, @24, @72, @168, @0]; }
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
  self.title = AAT(@"Note", @"Заметка");
  self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(post)];
  UIStackView *stack = [UIStackView new];
  stack.axis = UILayoutConstraintAxisVertical;
  stack.spacing = 14;
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[
    [stack.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:18],
    [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
    [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18]]];
  self.field = [UITextField new];
  self.field.placeholder = AAT(@"What's on your mind?", @"О чём вы думаете?");
  self.field.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
  self.field.layer.cornerRadius = 12;
  self.field.font = [UIFont systemFontOfSize:17];
  self.field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 10)];
  self.field.leftViewMode = UITextFieldViewModeAlways;
  self.field.clearButtonMode = UITextFieldViewModeWhileEditing;
  self.field.returnKeyType = UIReturnKeyDone;
  self.field.delegate = self;
  [self.field addTarget:self action:@selector(count) forControlEvents:UIControlEventEditingChanged];
  [self.field.heightAnchor constraintEqualToConstant:50].active = YES;
  [stack addArrangedSubview:self.field];
  self.counter = [UILabel new];
  self.counter.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
  self.counter.textColor = UIColor.secondaryLabelColor;
  self.counter.textAlignment = NSTextAlignmentRight;
  [stack addArrangedSubview:self.counter];
  UILabel *how = [UILabel new];
  how.text = AAT(@"Disappears after", @"Исчезнет через");
  how.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
  how.textColor = UIColor.secondaryLabelColor;
  [stack addArrangedSubview:how];
  self.hours = [[UISegmentedControl alloc] initWithItems:@[AAT(@"1 h", @"1 ч"), AAT(@"6 h", @"6 ч"), AAT(@"24 h", @"24 ч"),
      AAT(@"3 d", @"3 д"), AAT(@"7 d", @"7 д"), AAT(@"Never", @"Никогда")]];
  self.hours.selectedSegmentIndex = 2;
  [stack addArrangedSubview:self.hours];
  UIStackView *edgeRow = [UIStackView new];
  UILabel *edgeLabel = [UILabel new];
  edgeLabel.text = AAT(@"Colored edge", @"Цветная рамка");
  self.edge = [UISwitch new];
  self.edge.on = YES;
  self.edge.onTintColor = AAHexColor(@"#F2C14E");
  [edgeRow addArrangedSubview:edgeLabel];
  [edgeRow addArrangedSubview:self.edge];
  [stack addArrangedSubview:edgeRow];
  UILabel *help = [UILabel new];
  help.numberOfLines = 0;
  help.font = [UIFont systemFontOfSize:12];
  help.textColor = UIColor.tertiaryLabelColor;
  help.text = AAT(@"Shows in your mood cloud on this profile. Tap Done to post; clear the text to remove the note.",
      @"Видна в облачке настроения в этом профиле. Нажмите «Готово», чтобы опубликовать; очистите текст, чтобы удалить заметку.");
  [stack addArrangedSubview:help];
  AARequestJSON([AAProfileBuilder(self.scope) GET:@"profile-note" query:nil], ^(NSDictionary *result) {
    NSDictionary *note = AADict(result[@"note"]);
    if (!self.field.text.length) self.field.text = AAStr(note[@"text"]);
    self.edge.on = ![note[@"border"] isEqual:@"none"];
    NSUInteger index = [self.durations indexOfObject:@([note[@"hours"] integerValue])];
    if (note.count && index != NSNotFound) self.hours.selectedSegmentIndex = index;
    [self count];
  });
  [self count];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self.field becomeFirstResponder]; }
- (void)count { self.counter.text = [NSString stringWithFormat:@"%lu / 60", (unsigned long)self.field.text.length]; }
- (BOOL)textField:(UITextField *)field shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
  return [field.text stringByReplacingCharactersInRange:range withString:string].length <= 60;
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [self post]; return NO; }
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)post {
  NSString *text = [[self.field.text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
      componentsJoinedByString:@" "];
  while ([text containsString:@"  "]) text = [text stringByReplacingOccurrencesOfString:@"  " withString:@" "];
  text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  id note = text.length ? @{@"text": text, @"border": self.edge.on ? @"gold" : @"none",
                            @"hours": self.durations[self.hours.selectedSegmentIndex]} : NSNull.null;
  self.navigationItem.rightBarButtonItem.enabled = NO;
  AAPost(AAProfileBuilder(self.scope), @"profile-note", @{@"note": note}, ^(NSDictionary *result) {
    if (!result || ![result.allKeys containsObject:@"note"]) {
      self.navigationItem.rightBarButtonItem.enabled = YES;
      AAError(self, result);
      return;
    }
    AAHaptic(AAHapticSuccess);
    NSDictionary *saved = AADict(result[@"note"]);
    [NSNotificationCenter.defaultCenter postNotificationName:AANoteSaved object:nil
        userInfo:@{@"scope": @(self.scope), @"note": saved ?: @{}}];
    void (^done)(NSDictionary *) = self.done;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(saved.count ? saved : nil); }];
  });
}
@end

void AAOpenNoteEditor(UIViewController *owner, NSInteger community, void (^done)(NSDictionary *note)) {
  if (community <= 0 || owner.presentedViewController) return;
  AANoteEditor *editor = [AANoteEditor new];
  editor.scope = community;
  editor.done = done;
  UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
  [owner presentViewController:nav animated:YES completion:nil];
}
