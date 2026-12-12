#import "AAProfile.h"
#import "AAChatUI.h"
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

// Mirrors the Android Profile Studio: a dark preview stage over a sheet of tiles.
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
    _plate.backgroundColor = AAHexColor(@"#2B2B30");
    _plate.layer.cornerRadius = 14;
    _plate.clipsToBounds = YES;
    _plate.userInteractionEnabled = NO;
    [self addSubview:_plate];
    _caption = [UILabel new];
    _caption.font = [UIFont systemFontOfSize:11];
    _caption.textAlignment = NSTextAlignmentCenter;
    _caption.textColor = UIColor.secondaryLabelColor;
    _caption.text = title;
    _caption.adjustsFontSizeToFitWidth = YES;
    _caption.minimumScaleFactor = 0.8;
    [self addSubview:_caption];
    _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
    _check.tintColor = UIColor.whiteColor;
    _check.backgroundColor = UIColor.systemIndigoColor;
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
  self.plate.layer.borderWidth = selected ? 2.5 : 0;
  self.plate.layer.borderColor = UIColor.systemIndigoColor.CGColor;
  self.caption.text = inUse ? AAT(@"In use", @"Используется") : self.title;
  self.caption.textColor = inUse ? UIColor.systemIndigoColor : UIColor.secondaryLabelColor;
  self.caption.font = inUse ? [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold] : [UIFont systemFontOfSize:11];
  self.accessibilityLabel = selected ? [self.title stringByAppendingString:AAT(@", selected", @", выбрано")] : self.title;
}
- (void)run { AAHaptic(AAHapticSelection); if (self.action) self.action(); }
@end

static UILabel *AAPlateText(NSString *text, CGFloat size) {
  UILabel *label = [UILabel new];
  label.text = text;
  label.textAlignment = NSTextAlignmentCenter;
  label.font = [UIFont systemFontOfSize:size weight:UIFontWeightBold];
  label.textColor = UIColor.whiteColor;
  label.adjustsFontSizeToFitWidth = YES;
  return label;
}

#pragma mark - studio

typedef NS_ENUM(NSInteger, AAStudioTab) { AATabName, AATabEffect, AATabBadge, AATabNote, AATabMusic, AATabCard };

@interface AAProfileStudio : UIViewController <UISearchBarDelegate>
@property(nonatomic) NSInteger scope;
@property(nonatomic,strong) id<AABuilder> builder;
@property(nonatomic,copy) NSString *uid;
@property(nonatomic,copy) NSDictionary *cosmetics, *badgeState, *note, *music, *card;
@property(nonatomic,copy) NSArray *cardPresets, *searchResults;
@property(nonatomic) BOOL cardCustom, loaded;
@property(nonatomic,copy) NSString *colorMode, *effectMode, *savedColorMode, *savedEffectMode;
@property(nonatomic,copy) NSArray *colors, *savedColors;
@property(nonatomic,copy) NSDictionary *effect, *savedEffect;
@property(nonatomic) AAStudioTab tab;
@property(nonatomic,strong) UIView *stage, *backdrop, *sheet, *effectLayer;
@property(nonatomic,strong) UIImageView *avatar;
@property(nonatomic,strong) UILabel *name, *status, *scopeLabel;
@property(nonatomic,strong) UIButton *equip;
@property(nonatomic,strong) UIScrollView *tabs, *scroll;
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

- (NSArray<NSNumber *> *)tabList {
  return self.scope > 0 ? @[@(AATabName), @(AATabEffect), @(AATabBadge), @(AATabNote), @(AATabMusic), @(AATabCard)]
                        : @[@(AATabName), @(AATabEffect), @(AATabBadge), @(AATabMusic), @(AATabCard)];
}
- (NSString *)tabTitle:(AAStudioTab)tab {
  switch (tab) {
  case AATabName: return AAT(@"Name color", @"Цвет имени");
  case AATabEffect: return AAT(@"Effect", @"Эффект");
  case AATabBadge: return AAT(@"Badge", @"Значок");
  case AATabNote: return AAT(@"Note", @"Заметка");
  case AATabMusic: return AAT(@"Music", @"Музыка");
  default: return AAT(@"Card", @"Карточка");
  }
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  self.view.backgroundColor = UIColor.blackColor;
  self.repaint = [NSMutableArray array];
  self.uid = AACurrentUserID();
  self.builder = AAProfileBuilder(self.scope);

  self.stage = [UIView new];
  self.backdrop = [UIView new];
  self.backdrop.userInteractionEnabled = NO;
  CAGradientLayer *gradient = [CAGradientLayer layer];
  gradient.colors = @[(id)AAHexColor(@"#2A2A2E").CGColor, (id)AAHexColor(@"#141414").CGColor];
  [self.backdrop.layer addSublayer:gradient];
  [self.stage addSubview:self.backdrop];
  self.stage.clipsToBounds = YES;
  [self.view addSubview:self.stage];
  self.scopeLabel = [UILabel new];
  self.scopeLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
  self.scopeLabel.textColor = [UIColor colorWithWhite:1 alpha:0.7];
  self.scopeLabel.textAlignment = NSTextAlignmentCenter;
  self.scopeLabel.text = self.scope > 0 ? AAT(@"This community's profile", @"Профиль в этом сообществе") : AAT(@"Global profile", @"Глобальный профиль");
  [self.stage addSubview:self.scopeLabel];
  self.avatar = [UIImageView new];
  self.avatar.contentMode = UIViewContentModeScaleAspectFill;
  self.avatar.clipsToBounds = YES;
  self.avatar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
  self.avatar.image = [UIImage systemImageNamed:@"person.fill"];
  self.avatar.tintColor = [UIColor colorWithWhite:1 alpha:0.5];
  self.avatar.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor;
  self.avatar.layer.borderWidth = 3;
  [self.stage addSubview:self.avatar];
  self.name = [UILabel new];
  self.name.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
  self.name.textColor = UIColor.whiteColor;
  self.name.textAlignment = NSTextAlignmentCenter;
  self.name.text = AAT(@"Your name", @"Ваше имя");
  [self.stage addSubview:self.name];
  self.status = [UILabel new];
  self.status.font = [UIFont systemFontOfSize:12];
  self.status.textColor = [UIColor colorWithWhite:1 alpha:0.8];
  self.status.textAlignment = NSTextAlignmentCenter;
  [self.stage addSubview:self.status];

  self.sheet = [UIView new];
  self.sheet.backgroundColor = UIColor.systemBackgroundColor;
  self.sheet.layer.cornerRadius = 18;
  self.sheet.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
  [self.view addSubview:self.sheet];
  UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
  [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
  close.tintColor = UIColor.labelColor;
  close.accessibilityLabel = AAT(@"Close", @"Закрыть");
  close.frame = CGRectMake(8, 6, 40, 40);
  [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
  [self.sheet addSubview:close];
  UILabel *title = [UILabel new];
  title.text = AAT(@"Profile style", @"Стиль профиля");
  title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
  title.textAlignment = NSTextAlignmentCenter;
  title.tag = 11;
  [self.sheet addSubview:title];
  self.equip = [UIButton buttonWithType:UIButtonTypeSystem];
  [self.equip setImage:[UIImage systemImageNamed:@"checkmark"] forState:UIControlStateNormal];
  self.equip.accessibilityLabel = AAT(@"Equip", @"Применить");
  [self.equip addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
  [self.sheet addSubview:self.equip];

  self.tabs = [UIScrollView new];
  self.tabs.showsHorizontalScrollIndicator = NO;
  [self.sheet addSubview:self.tabs];
  self.scroll = [UIScrollView new];
  self.scroll.alwaysBounceVertical = YES;
  self.scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
  [self.sheet addSubview:self.scroll];
  self.page = [UIStackView new];
  self.page.axis = UILayoutConstraintAxisVertical;
  self.page.spacing = 14;
  self.page.translatesAutoresizingMaskIntoConstraints = NO;
  [self.scroll addSubview:self.page];
  UILayoutGuide *content = self.scroll.contentLayoutGuide, *frame = self.scroll.frameLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [self.page.topAnchor constraintEqualToAnchor:content.topAnchor constant:6],
    [self.page.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
    [self.page.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
    [self.page.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
    [self.page.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-32]]];
  self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
  [self.sheet addSubview:self.spinner];
  [self.spinner startAnimating];
  [self buildTabs];
  [self load];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  CGFloat w = self.view.bounds.size.width, h = self.view.bounds.size.height;
  CGFloat top = self.view.safeAreaInsets.top;
  CGFloat stage = MAX(250, h * 0.38);
  self.stage.frame = CGRectMake(0, 0, w, stage + 18);
  self.backdrop.frame = self.stage.bounds;
  self.backdrop.layer.sublayers.firstObject.frame = self.backdrop.bounds;
  self.effectLayer.frame = self.stage.bounds;
  self.scopeLabel.frame = CGRectMake(0, top + 10, w, 16);
  CGFloat mid = top + (stage - top) / 2 + 4;
  self.avatar.frame = CGRectMake(w / 2 - 52, mid - 72, 104, 104);
  self.avatar.layer.cornerRadius = 52;
  self.name.frame = CGRectMake(24, CGRectGetMaxY(self.avatar.frame) + 10, w - 48, 28);
  self.status.frame = CGRectMake(24, CGRectGetMaxY(self.name.frame) + 4, w - 48, 16);
  self.sheet.frame = CGRectMake(0, stage, w, h - stage);
  [self.sheet viewWithTag:11].frame = CGRectMake(56, 6, w - 112, 40);
  self.equip.frame = CGRectMake(w - 48, 6, 40, 40);
  self.tabs.frame = CGRectMake(0, 48, w, 40);
  CGFloat bottom = self.view.safeAreaInsets.bottom;
  self.scroll.frame = CGRectMake(0, 92, w, self.sheet.bounds.size.height - 92);
  self.scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
  self.scroll.contentInset = UIEdgeInsetsMake(0, 0, bottom + 28, 0);
  self.scroll.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, bottom, 0);
  self.spinner.center = CGPointMake(w / 2, 160);
  [self paintName];
}

- (void)buildTabs {
  for (UIView *child in self.tabs.subviews) [child removeFromSuperview];
  CGFloat x = 12;
  for (NSNumber *value in self.tabList) {
    AAStudioTab tab = value.integerValue;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:[self tabTitle:tab] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:tab == self.tab ? UIFontWeightSemibold : UIFontWeightRegular];
    button.tintColor = tab == self.tab ? UIColor.whiteColor : UIColor.secondaryLabelColor;
    button.backgroundColor = tab == self.tab ? UIColor.systemIndigoColor : UIColor.secondarySystemBackgroundColor;
    button.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
    [button sizeToFit];
    button.frame = CGRectMake(x, 4, button.bounds.size.width, 32);
    button.layer.cornerRadius = 16;
    button.tag = tab;
    [button addTarget:self action:@selector(pickTab:) forControlEvents:UIControlEventTouchUpInside];
    [self.tabs addSubview:button];
    x += button.bounds.size.width + 8;
  }
  self.tabs.contentSize = CGSizeMake(x + 4, 40);
}

- (void)pickTab:(UIButton *)button {
  if (button.tag == self.tab) return;
  AAHaptic(AAHapticSelection);
  self.tab = button.tag;
  [self buildTabs];
  [self rebuild];
  [self.scroll setContentOffset:CGPointMake(0, -self.scroll.contentInset.top) animated:NO];
}

#pragma mark loading

- (void)get:(NSString *)path builder:(id<AABuilder>)builder done:(void (^)(NSDictionary *))done {
  if (!builder) { done(nil); return; }
  AARequestJSON([builder GET:path query:nil], done);
}

- (void)load {
  if (!self.builder || !self.uid.length) {
    [self.spinner stopAnimating];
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
  dispatch_group_enter(group);
  [self get:@"cosmetics/me" builder:self.builder done:^(NSDictionary *r) {
    weakSelf.cosmetics = AADict(r[@"cosmetics"]);
    dispatch_group_leave(group);
  }];
  dispatch_group_enter(group);
  [self get:@"profile-badge/me" builder:self.builder done:^(NSDictionary *r) {
    weakSelf.badgeState = AADict(r[@"badgeState"]);
    dispatch_group_leave(group);
  }];
  if (self.scope > 0) {
    dispatch_group_enter(group);
    [self get:@"profile-note" builder:self.builder done:^(NSDictionary *r) {
      weakSelf.note = AADict(r[@"note"]);
      dispatch_group_leave(group);
    }];
  }
  dispatch_group_enter(group);
  [self get:[NSString stringWithFormat:@"user-profile/%@/music", self.uid] builder:self.builder done:^(NSDictionary *r) {
    weakSelf.music = AADict(r[@"music"]);
    dispatch_group_leave(group);
  }];
  dispatch_group_enter(group);
  [self get:[NSString stringWithFormat:@"user-profile/%@/banner", self.uid] builder:self.builder done:^(NSDictionary *r) {
    weakSelf.card = r ?: @{};
    dispatch_group_leave(group);
  }];
  dispatch_group_enter(group);
  [self get:@"user-profile/me/card-color/options" builder:self.builder done:^(NSDictionary *r) {
    weakSelf.cardPresets = AAList(r[@"presets"]);
    weakSelf.cardCustom = [r[@"customAllowed"] boolValue];
    dispatch_group_leave(group);
  }];
  dispatch_group_notify(group, dispatch_get_main_queue(), ^{
    AAProfileStudio *studio = weakSelf;
    if (!studio) return;
    [studio.spinner stopAnimating];
    if (!studio.cosmetics.count) {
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
  AAPaintLabel(self.name, AAColorsFromHex(self.previewColors));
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
      [self.stage insertSubview:self.effectLayer aboveSubview:self.backdrop];
    }
  }
  if (self.tab == AATabName || self.tab == AATabEffect)
    self.status.text = self.dirty ? AAT(@"Preview — tap ✓ to equip", @"Предпросмотр — нажмите ✓, чтобы применить") : AAT(@"Equipped", @"Применено");
  self.equip.enabled = self.dirty;
  self.equip.tintColor = self.dirty ? UIColor.systemIndigoColor : UIColor.tertiaryLabelColor;
  for (AAAction paint in self.repaint) paint();
}

#pragma mark page building

- (void)rebuild {
  [self.repaint removeAllObjects];
  for (UIView *child in self.page.arrangedSubviews) [child removeFromSuperview];
  if (!self.loaded) return;
  switch (self.tab) {
  case AATabName: [self buildName]; break;
  case AATabEffect: [self buildEffect]; break;
  case AATabBadge: [self buildBadge]; break;
  case AATabNote: [self buildNote]; break;
  case AATabMusic: [self buildMusic]; break;
  default: [self buildCard];
  }
  if (self.tab != AATabName && self.tab != AATabEffect) self.status.text = @"";
  [self refreshPreview];
  [self.view setNeedsLayout];
}
- (void)section:(NSString *)text {
  UILabel *label = [UILabel new];
  label.text = text.uppercaseString;
  label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
  label.textColor = UIColor.secondaryLabelColor;
  [self.page addArrangedSubview:label];
}
- (void)note:(NSString *)text {
  UILabel *label = [UILabel new];
  label.text = text;
  label.numberOfLines = 0;
  label.font = [UIFont systemFontOfSize:12];
  label.textColor = UIColor.tertiaryLabelColor;
  [self.page addArrangedSubview:label];
}
- (void)grid:(NSArray<AATile *> *)tiles {
  CGFloat width = self.view.bounds.size.width - 32;
  NSInteger columns = width > 500 ? 6 : 4;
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
- (UIButton *)wideButton:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
  UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
  [button setTitle:[@"  " stringByAppendingString:title] forState:UIControlStateNormal];
  if (symbol) [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
  button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
  button.backgroundColor = UIColor.secondarySystemBackgroundColor;
  button.layer.cornerRadius = 12;
  [button.heightAnchor constraintEqualToConstant:46].active = YES;
  if (action) [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  return button;
}

- (AATile *)colorTile:(NSArray *)hex title:(NSString *)title mode:(NSString *)mode locked:(BOOL)locked {
  AATile *tile = [[AATile alloc] initWithTitle:title];
  UILabel *plate = AAPlateText(hex ? @"Aa" : ([mode isEqual:@"none"] ? @"⌀" : @"Aa"), 24);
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
    weakPlus.font = [UIFont systemFontOfSize:mine ? 24 : 30 weight:UIFontWeightBold];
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
    [tile.plate addSubview:AAPlateText(@"⌀", 26)];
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
  AAPost(self.builder, @"cosmetics/me", body, ^(NSDictionary *result) {
    NSDictionary *saved = AADict(result[@"cosmetics"]);
    if (!saved.count) { self.equip.enabled = YES; AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    self.cosmetics = saved;
    [self resetChoices];
    self.status.text = AAT(@"Profile style equipped", @"Стиль профиля применён");
    [self rebuild];
  });
}

- (void)close {
  if (!self.dirty) { AAStopProfileMusic(); [self dismissViewControllerAnimated:YES completion:nil]; return; }
  UIAlertController *ask = [UIAlertController alertControllerWithTitle:AAT(@"You haven't equipped your changes.", @"Изменения не применены.")
      message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(ask, AAT(@"Equip", @"Применить"), ^{ [self save]; });
  [ask addAction:[UIAlertAction actionWithTitle:AAT(@"Discard changes", @"Отменить изменения") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
    AAStopProfileMusic();
    [self dismissViewControllerAnimated:YES completion:nil];
  }]];
  AASheet(self, ask, self.equip);
}

#pragma mark badges

- (void)selectBadge:(NSDictionary *)body {
  AAPost(self.builder, @"profile-badge/select", body, ^(NSDictionary *result) {
    NSDictionary *state = AADict(result[@"badgeState"]);
    if (!state.count) { AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    self.badgeState = state;
    [self rebuild];
    self.status.text = AAT(@"Badge updated", @"Значок обновлён");
  });
}
- (AATile *)badgeTile:(NSDictionary *)badge title:(NSString *)title body:(NSDictionary *)body locked:(BOOL)locked {
  AATile *tile = [[AATile alloc] initWithTitle:title];
  UIView *icon = badge ? AABadgeView(badge, 40) : nil;
  if (icon) {
    icon.tag = 77;
    [tile.plate addSubview:icon];
  } else [tile.plate addSubview:AAPlateText(body[@"kind"] ? @"⌀" : @"+", 26)];
  NSDictionary *selection = AADict(self.badgeState[@"selection"]);
  BOOL selected = [selection[@"kind"] isEqual:body[@"kind"]] &&
      (!body[@"badgeId"] || [selection[@"badgeId"] isEqual:body[@"badgeId"]]) &&
      (!body[@"stickerId"] || [selection[@"stickerId"] isEqual:body[@"stickerId"]]) &&
      (!body[@"value"] || [selection[@"value"] isEqual:body[@"value"]]);
  [tile mark:selected inUse:selected locked:locked];
  __weak AAProfileStudio *weakSelf = self;
  tile.action = ^{
    if (locked) { AANotice(weakSelf, AAT(@"You don't have this badge yet.", @"У вас пока нет этого значка.")); return; }
    if (!body) { [weakSelf emojiBadge]; return; }
    [weakSelf selectBadge:body];
  };
  return tile;
}
- (void)emojiBadge {
  if (![self.badgeState[@"canUseCustom"] boolValue]) {
    AANotice(self, AAT(@"Emoji and sticker badges need Amino+.", @"Значки-эмодзи и стикеры доступны с Amino+."));
    return;
  }
  UIAlertController *dialog = [UIAlertController alertControllerWithTitle:AAT(@"Emoji badge", @"Значок-эмодзи") message:AAT(@"Enter one emoji", @"Введите один эмодзи") preferredStyle:UIAlertControllerStyleAlert];
  [dialog addTextFieldWithConfigurationHandler:nil];
  AAChoice(dialog, AALocalizedString(@"button.save"), ^{
    NSString *text = dialog.textFields.firstObject.text;
    if (!text.length) return;
    [self selectBadge:@{@"kind": @"emoji", @"value": [text substringWithRange:[text rangeOfComposedCharacterSequenceAtIndex:0]]}];
  });
  AASheet(self, dialog, nil);
}
- (void)buildBadge {
  NSDictionary *state = self.badgeState;
  NSMutableArray *tiles = [NSMutableArray array];
  if (self.scope > 0) [tiles addObject:[self badgeTile:nil title:AAT(@"Use global", @"Как в глобальном") body:@{@"kind": @"inherit"} locked:NO]];
  [tiles addObject:[self badgeTile:nil title:AAT(@"None", @"Нет") body:@{@"kind": @"none"} locked:NO]];
  [tiles addObject:[self badgeTile:nil title:AAT(@"Emoji", @"Эмодзи") body:nil locked:![state[@"canUseCustom"] boolValue]]];
  [self section:AAT(@"Badge", @"Значок")];
  [self grid:tiles];
  NSArray *catalog = AAList(state[@"catalog"]);
  if (catalog.count) {
    [self section:AAT(@"Awards", @"Награды")];
    tiles = [NSMutableArray array];
    for (NSDictionary *item in catalog)
      if ([item isKindOfClass:NSDictionary.class])
        [tiles addObject:[self badgeTile:item title:AAStr(item[@"label"]) body:@{@"kind": @"awarded", @"badgeId": AAStr(item[@"badgeId"])} locked:![item[@"owned"] boolValue]]];
    [self grid:tiles];
  }
  NSArray *stickers = AAList(state[@"stickers"]);
  if (stickers.count && [state[@"canUseCustom"] boolValue]) {
    [self section:AAT(@"Stickers", @"Стикеры")];
    tiles = [NSMutableArray array];
    for (NSDictionary *item in stickers)
      if ([item isKindOfClass:NSDictionary.class] && AAStr(item[@"stickerId"]).length)
        [tiles addObject:[self badgeTile:@{@"kind": @"sticker", @"icon": AAStr(item[@"icon"])} title:AAStr(item[@"label"])
                                    body:@{@"kind": @"sticker", @"stickerId": item[@"stickerId"]} locked:NO]];
    [self grid:tiles];
  }
  [self note:AAT(@"Your badge shows next to your name in chats, profiles and member lists.", @"Значок виден рядом с именем в чатах, профилях и списках.")];
}

#pragma mark note

- (void)buildNote {
  [self section:AAT(@"Note", @"Заметка")];
  UIView *card = [UIView new];
  card.backgroundColor = UIColor.secondarySystemBackgroundColor;
  card.layer.cornerRadius = 14;
  UILabel *text = [UILabel new];
  text.numberOfLines = 0;
  text.font = [UIFont systemFontOfSize:15];
  text.text = AAStr(self.note[@"text"]).length ? self.note[@"text"] : AAT(@"No note yet.", @"Заметки пока нет.");
  text.textColor = AAStr(self.note[@"text"]).length ? UIColor.labelColor : UIColor.tertiaryLabelColor;
  text.translatesAutoresizingMaskIntoConstraints = NO;
  [card addSubview:text];
  if (![self.note[@"border"] isEqual:@"none"] && AAStr(self.note[@"text"]).length) {
    card.layer.borderWidth = 2;
    card.layer.borderColor = AAHexColor(@"#F2C14E").CGColor;
  }
  [NSLayoutConstraint activateConstraints:@[
    [text.topAnchor constraintEqualToAnchor:card.topAnchor constant:14], [text.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    [text.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14], [text.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]]];
  [self.page addArrangedSubview:card];
  [self.page addArrangedSubview:[self wideButton:AAT(@"Edit note", @"Изменить заметку") symbol:@"square.and.pencil" action:@selector(editNote)]];
  [self note:AAT(@"Shows in your mood cloud on this community profile.", @"Видна в облачке настроения в профиле этого сообщества.")];
}
- (void)editNote {
  AAOpenNoteEditor(self, self.scope, ^(NSDictionary *note) {
    self.note = note ?: @{};
    [self rebuild];
  });
}

#pragma mark music

- (void)buildMusic {
  [self section:AAT(@"Profile music", @"Музыка профиля")];
  UIView *pill = AAMusicPill(self.music);
  if (pill) {
    UIView *holder = [UIView new];
    [holder.heightAnchor constraintEqualToConstant:46].active = YES;
    pill.frame = CGRectMake(0, 0, 230, 46);
    [holder addSubview:pill];
    [self.page addArrangedSubview:holder];
    UIButton *remove = [self wideButton:AAT(@"Remove music", @"Убрать музыку") symbol:@"trash" action:@selector(removeMusic)];
    remove.tintColor = UIColor.systemRedColor;
    [self.page addArrangedSubview:remove];
  } else [self note:AAT(@"No music on this profile yet.", @"На этом профиле пока нет музыки.")];
  UISearchBar *search = [UISearchBar new];
  search.placeholder = AAT(@"Search songs", @"Поиск песен");
  search.searchBarStyle = UISearchBarStyleMinimal;
  search.delegate = self;
  [self.page addArrangedSubview:search];
  for (NSDictionary *track in self.searchResults) [self.page addArrangedSubview:[self trackRow:track]];
  [self.page addArrangedSubview:[self wideButton:AAT(@"Add from a link", @"Добавить по ссылке") symbol:@"link" action:@selector(musicLink)]];
  [self note:AAT(@"Search uses Audius. Links can be YouTube, Spotify or an uploaded audio file.", @"Поиск через Audius. Ссылки: YouTube, Spotify или загруженный файл.")];
}
- (UIView *)trackRow:(NSDictionary *)track {
  UIControl *row = [UIControl new];
  row.backgroundColor = UIColor.secondarySystemBackgroundColor;
  row.layer.cornerRadius = 12;
  [row.heightAnchor constraintEqualToConstant:60].active = YES;
  UIImageView *cover = [[UIImageView alloc] initWithFrame:CGRectMake(8, 8, 44, 44)];
  cover.layer.cornerRadius = 8; cover.clipsToBounds = YES;
  cover.contentMode = UIViewContentModeScaleAspectFill;
  cover.backgroundColor = UIColor.tertiarySystemBackgroundColor;
  if (AAStr(track[@"cover"]).length) AAImage(cover, track[@"cover"]);
  [row addSubview:cover];
  UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(62, 10, 200, 20)];
  title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
  title.text = AAStr(track[@"title"]);
  title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
  UILabel *artist = [[UILabel alloc] initWithFrame:CGRectMake(62, 31, 200, 18)];
  artist.font = [UIFont systemFontOfSize:12];
  artist.textColor = UIColor.secondaryLabelColor;
  NSInteger seconds = [track[@"duration"] integerValue];
  artist.text = seconds > 0 ? [NSString stringWithFormat:@"%@ · %ld:%02ld", AAStr(track[@"artist"]), (long)seconds / 60, (long)seconds % 60] : AAStr(track[@"artist"]);
  artist.autoresizingMask = UIViewAutoresizingFlexibleWidth;
  [row addSubview:title]; [row addSubview:artist];
  UIButton *clip = AAMusicButton(@{@"kind": @"audius", @"url": [NSString stringWithFormat:@"https://api.audius.co/v1/tracks/%@/stream?app_name=AltAmino", AAStr(track[@"trackId"])],
                                    @"updatedTime": @"preview"});
  clip.frame = CGRectMake(0, 7, 46, 46);
  [row addSubview:clip];
  CGFloat w = self.view.bounds.size.width - 32;
  row.frame = CGRectMake(0, 0, w, 60);
  clip.frame = CGRectMake(w - 52, 7, 46, 46);
  clip.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
  title.frame = CGRectMake(62, 10, w - 120, 20);
  artist.frame = CGRectMake(62, 31, w - 120, 18);
  __weak AAProfileStudio *weakSelf = self;
  NSString *trackID = AAStr(track[@"trackId"]);
  objc_setAssociatedObject(row, @selector(aa_noop), ^{
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:title.text message:AAT(@"Set as your profile music?", @"Сделать музыкой профиля?") preferredStyle:UIAlertControllerStyleAlert];
    AAChoice(ask, AAT(@"Set music", @"Установить"), ^{ [weakSelf applyMusic:@{@"source": @"audius", @"trackId": trackID}]; });
    AASheet(weakSelf, ask, nil);
  }, OBJC_ASSOCIATION_COPY_NONATOMIC);
  [row addTarget:self action:@selector(trackTapped:) forControlEvents:UIControlEventTouchUpInside];
  return row;
}
- (void)aa_noop {}
- (void)trackTapped:(UIControl *)row {
  AAAction action = objc_getAssociatedObject(row, @selector(aa_noop));
  AAHaptic(AAHapticLight);
  if (action) action();
}
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
  NSString *query = [bar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  [bar resignFirstResponder];
  if (!query.length) return;
  [self.spinner startAnimating];
  AARequestJSON([AAProfileBuilder(0) GET:@"music/search" query:@{@"q": query}], ^(NSDictionary *result) {
    [self.spinner stopAnimating];
    self.searchResults = AAList(result[@"trackList"]);
    if (!self.searchResults.count) AANotice(self, AAT(@"No songs found.", @"Песни не найдены."));
    [self rebuild];
  });
}
- (void)applyMusic:(NSDictionary *)body {
  AAPost(self.builder, @"user-profile/me/music", body, ^(NSDictionary *result) {
    if (!result || ![result.allKeys containsObject:@"music"]) { AAError(self, result); return; }
    AAHaptic(AAHapticSuccess);
    AAStopProfileMusic();
    self.music = AADict(result[@"music"]);
    self.searchResults = nil;
    [self rebuild];
    self.status.text = AAT(@"Music updated", @"Музыка обновлена");
    [NSNotificationCenter.defaultCenter postNotificationName:@"AAProfileChanged" object:nil];
  });
}
- (void)removeMusic { [self applyMusic:@{@"url": NSNull.null}]; }
- (void)musicLink {
  UIAlertController *dialog = [UIAlertController alertControllerWithTitle:AAT(@"Music link", @"Ссылка на музыку") message:AAT(@"YouTube, Spotify or an uploaded audio link", @"YouTube, Spotify или ссылка на загруженный файл") preferredStyle:UIAlertControllerStyleAlert];
  [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"https://"; field.keyboardType = UIKeyboardTypeURL; }];
  [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = AAT(@"Title (optional)", @"Название (необязательно)"); }];
  AAChoice(dialog, AALocalizedString(@"button.save"), ^{
    NSString *url = [dialog.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!url.length) return;
    NSMutableDictionary *body = [@{@"url": url} mutableCopy];
    if (dialog.textFields.lastObject.text.length) body[@"title"] = dialog.textFields.lastObject.text;
    [self applyMusic:body];
  });
  AASheet(self, dialog, nil);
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
  } else [tile.plate addSubview:AAPlateText(@"⌀", 26)];
  NSString *current = [self.card[@"cardColor"] isKindOfClass:NSString.class] ? self.card[@"cardColor"] : nil;
  BOOL selected = color ? [current isEqual:color] : !current;
  [tile mark:selected inUse:selected locked:NO];
  __weak AAProfileStudio *weakSelf = self;
  tile.action = ^{ [weakSelf setCardColor:color]; };
  return tile;
}
- (void)buildCard {
  [self section:AAT(@"Banner", @"Баннер")];
  NSString *banner = AAStr(AADict(self.card[@"banner"])[@"url"]);
  if (banner.length) {
    UIImageView *preview = [UIImageView new];
    preview.contentMode = UIViewContentModeScaleAspectFill;
    preview.clipsToBounds = YES;
    preview.layer.cornerRadius = 14;
    [preview.heightAnchor constraintEqualToConstant:120].active = YES;
    AAImage(preview, banner);
    [self.page addArrangedSubview:preview];
  }
  [self.page addArrangedSubview:[self wideButton:banner.length ? AAT(@"Change banner", @"Сменить баннер") : AAT(@"Choose banner", @"Выбрать баннер") symbol:@"photo" action:@selector(chooseBanner)]];
  if (banner.length) {
    UIButton *remove = [self wideButton:AAT(@"Remove banner", @"Убрать баннер") symbol:@"trash" action:@selector(removeBanner)];
    remove.tintColor = UIColor.systemRedColor;
    [self.page addArrangedSubview:remove];
  }
  [self section:AAT(@"Card color", @"Цвет карточки")];
  NSMutableArray *tiles = [NSMutableArray arrayWithObject:[self cardTile:nil title:AAT(@"None", @"Нет")]];
  for (NSString *color in self.cardPresets) if ([color isKindOfClass:NSString.class]) [tiles addObject:[self cardTile:color title:@""]];
  NSString *current = [self.card[@"cardColor"] isKindOfClass:NSString.class] ? self.card[@"cardColor"] : nil;
  if (current && ![self.cardPresets containsObject:current]) [tiles addObject:[self cardTile:current title:AAT(@"Custom", @"Свой")]];
  [self grid:tiles];
  if (self.cardCustom) [self.page addArrangedSubview:[self wideButton:AAT(@"Custom gradient", @"Свой градиент") symbol:@"paintpalette" action:@selector(customCard)]];
  [self note:AAT(@"The banner and card color show on your mini profile in chats.", @"Баннер и цвет карточки видны в мини-профиле в чатах.")];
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
  [self.spinner startAnimating];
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
      if (!data.length) { [self.spinner stopAnimating]; return; }
      AARequestJSON([AAProfileBuilder(0) POST:@"media/upload" query:nil data:data contentType:@"image/jpg"], ^(NSDictionary *uploaded) {
        NSString *url = AAStr(uploaded[@"mediaValue"]);
        if (!url.length) { [self.spinner stopAnimating]; AAError(self, uploaded); return; }
        [self setBanner:url];
      });
    });
  }];
}
- (void)setBanner:(NSString *)url {
  AAPost(self.builder, @"user-profile/me/banner", @{@"url": url ?: NSNull.null}, ^(NSDictionary *result) {
    [self.spinner stopAnimating];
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

void AAOpenProfileStudio(UIViewController *owner, NSInteger community) {
  UIViewController *host = owner.viewIfLoaded.window ? owner : AATopController();
  if (!host || host.presentedViewController) return;
  AAProfileStudio *studio = [AAProfileStudio new];
  studio.scope = MAX(0, community);
  studio.modalPresentationStyle = UIModalPresentationFullScreen;
  [host presentViewController:studio animated:YES completion:nil];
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
