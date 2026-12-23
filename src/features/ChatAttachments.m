#import "AAChatUI.h"
#import "AAProfile.h"
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

static const NSUInteger AAMaxPicked = 10;

static UIImage *AASymbol(NSArray<NSString *> *names, CGFloat size) {
  UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightRegular];
  for (NSString *name in names) {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:config];
    if (image) return image;
  }
  return nil;
}

#pragma mark - dice

static void AARoll(AAChat *chat, NSString *command) {
  NSString *language = [NSLocale.preferredLanguages.firstObject ?: @"en" componentsSeparatedByString:@"-"].firstObject;
  NSDictionary *body = @{@"type":@0, @"content":command, @"altaminoDiceLanguage":language, @"clientRefId":@(1+arc4random_uniform(INT32_MAX-1))};
  AAPost(AABuild(chat,nil),AAPath(chat,@"message"),body,^(NSDictionary *result) {
    if (!AADict(result[@"message"]).count) AAError(chat,result);
  });
}
static void AADiceMenu(AAChat *chat) {
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:nil
      message:AAT(@"You can also type /dice 20 or /coin",@"Можно также написать /dice 20 или /coin") preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(menu,AAT(@"Flip a coin",@"Подбросить монету"),^{ AARoll(chat,@"/coin"); });
  AAChoice(menu,AAT(@"6-sided die",@"Кубик с 6 гранями"),^{ AARoll(chat,@"/dice 6"); });
  AAChoice(menu,AAT(@"20-sided die",@"Кубик с 20 гранями"),^{ AARoll(chat,@"/dice 20"); });
  AAChoice(menu,AAT(@"100-sided die",@"Кубик со 100 гранями"),^{ AARoll(chat,@"/dice 100"); });
  AASheet(chat,menu,nil);
}

#pragma mark - cells

@interface AAPhotoCell : UICollectionViewCell
@property(nonatomic,strong) UIImageView *image;
@property(nonatomic,strong) UILabel *mark, *length;
@property(nonatomic,copy) NSString *asset;
@property(nonatomic) PHImageRequestID request;
@end

@implementation AAPhotoCell
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.contentView.backgroundColor = UIColor.tertiarySystemFillColor;
    self.contentView.layer.cornerRadius = 8;
    self.contentView.layer.cornerCurve = kCACornerCurveContinuous;
    self.contentView.clipsToBounds = YES;
    _image = [[UIImageView alloc] initWithFrame:self.contentView.bounds];
    _image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _image.tintColor = UIColor.secondaryLabelColor;
    [self.contentView addSubview:_image];
    _mark = [UILabel new];
    _mark.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _mark.textColor = UIColor.whiteColor;
    _mark.textAlignment = NSTextAlignmentCenter;
    _mark.layer.cornerRadius = 12;
    _mark.layer.borderWidth = 1.5;
    _mark.layer.borderColor = UIColor.whiteColor.CGColor;
    _mark.clipsToBounds = YES;
    [self.contentView addSubview:_mark];
    _length = [UILabel new];
    _length.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _length.textColor = UIColor.whiteColor;
    _length.layer.shadowOpacity = 0.7; _length.layer.shadowRadius = 2; _length.layer.shadowOffset = CGSizeZero;
    [self.contentView addSubview:_length];
    self.isAccessibilityElement = YES;
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGSize size = self.contentView.bounds.size;
  self.mark.frame = CGRectMake(size.width - 30, 6, 24, 24);
  self.length.frame = CGRectMake(8, size.height - 22, size.width - 16, 16);
}
- (void)prepareForReuse {
  [super prepareForReuse];
  if (self.request) [PHImageManager.defaultManager cancelImageRequest:self.request];
  self.request = 0;
  self.asset = nil;
  self.image.image = nil;
}
- (void)number:(NSUInteger)number {
  self.mark.text = number ? [NSString stringWithFormat:@"%lu",(unsigned long)number] : nil;
  self.mark.backgroundColor = number ? UIColor.systemBlueColor : [UIColor colorWithWhite:0 alpha:0.25];
  self.image.alpha = number ? 0.75 : 1;
  self.accessibilityTraits = UIAccessibilityTraitButton | (number ? UIAccessibilityTraitSelected : 0);
}
@end

// One entry of the bottom row: a rounded square with its name below.
@interface AATool : UIControl
@property(nonatomic,copy) AAAction action;
@property(nonatomic,strong) UIView *plate;
@end

@implementation AATool
- (instancetype)initWithTitle:(NSString *)title icon:(UIImage *)icon text:(NSString *)text action:(AAAction)action {
  if ((self = [super initWithFrame:CGRectZero])) {
    _action = [action copy];
    _plate = [UIView new];
    _plate.backgroundColor = UIColor.tertiarySystemFillColor;
    _plate.layer.cornerRadius = 14;
    _plate.layer.cornerCurve = kCACornerCurveContinuous;
    _plate.userInteractionEnabled = NO;
    UIView *glyph;
    if (icon) {
      glyph = [[UIImageView alloc] initWithImage:icon];
      glyph.contentMode = UIViewContentModeCenter;
      glyph.tintColor = UIColor.labelColor;
    } else {
      UILabel *label = [UILabel new];
      label.text = text;
      label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
      label.textAlignment = NSTextAlignmentCenter;
      glyph = label;
    }
    UILabel *caption = [UILabel new];
    caption.text = title;
    caption.font = [UIFont systemFontOfSize:12];
    caption.textAlignment = NSTextAlignmentCenter;
    caption.adjustsFontSizeToFitWidth = YES;
    caption.minimumScaleFactor = 0.75;
    for (UIView *view in @[_plate, caption]) { view.translatesAutoresizingMaskIntoConstraints = NO; [self addSubview:view]; }
    glyph.translatesAutoresizingMaskIntoConstraints = NO;
    [_plate addSubview:glyph];
    [NSLayoutConstraint activateConstraints:@[
      [_plate.topAnchor constraintEqualToAnchor:self.topAnchor],
      [_plate.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
      [_plate.widthAnchor constraintEqualToConstant:52], [_plate.heightAnchor constraintEqualToConstant:52],
      [glyph.centerXAnchor constraintEqualToAnchor:_plate.centerXAnchor], [glyph.centerYAnchor constraintEqualToAnchor:_plate.centerYAnchor],
      [caption.topAnchor constraintEqualToAnchor:_plate.bottomAnchor constant:6],
      [caption.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:2],
      [caption.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-2],
      [caption.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]]];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
  }
  return self;
}
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  [UIView animateWithDuration:0.15 animations:^{
    self.plate.transform = highlighted ? CGAffineTransformMakeScale(0.92,0.92) : CGAffineTransformIdentity;
    self.plate.alpha = highlighted ? 0.6 : 1;
  }];
}
- (void)run { AAHaptic(AAHapticLight); if (self.action) self.action(); }
@end

#pragma mark - sheet

// The stock menu retains the picker when it opens, and the picker releases itself once
// something is picked or cancelled. Our sheet replaces that menu, so it has to retain it too.
static id<AAStockPicker> AAHeld(id<AAStockPicker> stock) {
  if (stock) CFRetain((__bridge CFTypeRef)stock);
  return stock;
}

@interface AAAttachments : UIViewController <UICollectionViewDataSource, UICollectionViewDelegate,
    PHPhotoLibraryChangeObserver>
@property(nonatomic,weak) AAChat *chat;
@property(nonatomic,strong) id<AAStockPicker> stock;
@property(nonatomic,strong) PHAssetCollection *album;
@property(nonatomic,strong) PHFetchResult<PHAsset *> *assets;
@property(nonatomic,strong) NSMutableArray<PHAsset *> *picked;
@property(nonatomic,strong) UICollectionView *grid;
@property(nonatomic,strong) UIButton *source, *all, *spoiler, *once, *send;
@property(nonatomic,strong) UIStackView *tools, *blocked;
@property(nonatomic,strong) UIScrollView *toolRow;
@property(nonatomic,strong) UIView *sendRow;
@property(nonatomic,strong) UILabel *hint;
@property(nonatomic) BOOL denied, watching;
@end

@implementation AAAttachments

- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.systemBackgroundColor;
  self.picked = [NSMutableArray array];

  UILabel *title = [UILabel new];
  title.text = AAT(@"Attachments",@"Вложения");
  title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
  title.accessibilityTraits = UIAccessibilityTraitHeader;
  UIButton *close = [UIButton buttonWithType:UIButtonTypeClose];
  [close addTarget:self action:@selector(leave) forControlEvents:UIControlEventTouchUpInside];

  self.source = [UIButton buttonWithType:UIButtonTypeSystem];
  self.source.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
  self.source.tintColor = UIColor.labelColor;
  self.source.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft; // arrow after the name
  [self nameSource];
  self.all = [UIButton buttonWithType:UIButtonTypeSystem];
  self.all.titleLabel.font = [UIFont systemFontOfSize:15];
  [self.all setTitle:AAT(@"View all",@"Показать все") forState:UIControlStateNormal];
  [self.all addTarget:self action:@selector(expand) forControlEvents:UIControlEventTouchUpInside];

  UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
  layout.minimumInteritemSpacing = layout.minimumLineSpacing = 4;
  layout.sectionInset = UIEdgeInsetsMake(0,12,8,12);
  self.grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
  self.grid.backgroundColor = UIColor.clearColor;
  self.grid.alwaysBounceVertical = YES;
  self.grid.dataSource = self; self.grid.delegate = self;
  [self.grid registerClass:AAPhotoCell.class forCellWithReuseIdentifier:@"photo"];

  UIView *line = [UIView new];
  line.backgroundColor = UIColor.separatorColor;
  UIView *bottom = [UIView new];
  [self buildTools:bottom];
  [self buildSend:bottom];

  for (UIView *view in @[title,close,self.source,self.all,self.grid,line,bottom]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:view];
  }
  UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:20],
    [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
    [close.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
    [close.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
    [self.source.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:6],
    [self.source.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
    [self.source.heightAnchor constraintEqualToConstant:40],
    [self.source.trailingAnchor constraintLessThanOrEqualToAnchor:self.all.leadingAnchor constant:-12],
    [self.all.centerYAnchor constraintEqualToAnchor:self.source.centerYAnchor],
    [self.all.trailingAnchor constraintEqualToAnchor:close.trailingAnchor],
    [self.all.heightAnchor constraintEqualToConstant:40],
    [self.grid.topAnchor constraintEqualToAnchor:self.source.bottomAnchor constant:2],
    [self.grid.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
    [self.grid.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
    [self.grid.bottomAnchor constraintEqualToAnchor:line.topAnchor],
    [line.heightAnchor constraintEqualToConstant:1/UIScreen.mainScreen.scale],
    [line.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [line.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [line.bottomAnchor constraintEqualToAnchor:bottom.topAnchor],
    [bottom.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [bottom.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [bottom.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
    [bottom.heightAnchor constraintEqualToConstant:104]]];
  [self.all setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  [self checkAccess];
}

- (void)dealloc { if (_watching) [PHPhotoLibrary.sharedPhotoLibrary unregisterChangeObserver:self]; }
- (void)leave { [self dismissViewControllerAnimated:YES completion:nil]; }
// Runs once the sheet is gone, so the next screen can open from the chat.
- (void)leaveFor:(AAAction)action { [self dismissViewControllerAnimated:YES completion:action]; }

#pragma mark tools

- (void)addTool:(NSString *)title icons:(NSArray *)icons text:(NSString *)text action:(void (^)(AAChat *chat, id<AAStockPicker> stock))action {
  AAChat *chat = self.chat;
  id<AAStockPicker> stock = self.stock;
  __weak AAAttachments *weakSelf = self;
  [self.tools addArrangedSubview:[[AATool alloc] initWithTitle:title icon:icons ? AASymbol(icons,21) : nil text:text action:^{
    [weakSelf leaveFor:^{ action(chat,stock); }];
  }]];
}
- (void)buildTools:(UIView *)bottom {
  self.toolRow = [UIScrollView new];
  self.toolRow.showsHorizontalScrollIndicator = NO;
  self.toolRow.alwaysBounceHorizontal = YES;
  self.toolRow.translatesAutoresizingMaskIntoConstraints = NO;
  self.tools = [UIStackView new];
  self.tools.distribution = UIStackViewDistributionFillEqually;
  self.tools.translatesAutoresizingMaskIntoConstraints = NO;
  [self.toolRow addSubview:self.tools];
  [bottom addSubview:self.toolRow];

  [self addTool:AAT(@"Gallery",@"Галерея") icons:@[@"photo.on.rectangle"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { [AAHeld(s) didClickPhotoLibraryButton]; }];
  [self addTool:AAT(@"Camera",@"Камера") icons:@[@"camera"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { [AAHeld(s) didClickCameraButton]; }];
  [self addTool:AAT(@"GIFs",@"GIF") icons:nil text:@"GIF" action:^(AAChat *c, id<AAStockPicker> s) { [AAHeld(s) didClickAddSearchGIFsButton]; }];
  [self addTool:@"YouTube" icons:@[@"play.rectangle"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { [AAHeld(s) didClickAddYouTubeButton]; }];
  void (^bubbles)(void) = self.bubbleAction;
  if (bubbles) [self addTool:AAT(@"Bubbles",@"Облачка") icons:@[@"text.bubble"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { bubbles(); }];
  [self addTool:AAT(@"Dice",@"Кубики") icons:@[@"die.face.5",@"dice",@"cube"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { AADiceMenu(c); }];
  [self addTool:AAT(@"Spoiler text",@"Спойлер") icons:@[@"eye.slash"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { AACompose(c,nil,YES); }];
  [self addTool:AAT(@"Personas",@"Персонажи") icons:@[@"theatermasks",@"person.2"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { AAPersonas(c); }];

  // Five and a half fit, so the cut-off one shows there's more.
  [NSLayoutConstraint activateConstraints:@[
    [self.toolRow.topAnchor constraintEqualToAnchor:bottom.topAnchor constant:14],
    [self.toolRow.bottomAnchor constraintEqualToAnchor:bottom.bottomAnchor],
    [self.toolRow.leadingAnchor constraintEqualToAnchor:bottom.leadingAnchor],
    [self.toolRow.trailingAnchor constraintEqualToAnchor:bottom.trailingAnchor],
    [self.tools.topAnchor constraintEqualToAnchor:self.toolRow.contentLayoutGuide.topAnchor],
    [self.tools.leadingAnchor constraintEqualToAnchor:self.toolRow.contentLayoutGuide.leadingAnchor constant:6],
    [self.tools.trailingAnchor constraintEqualToAnchor:self.toolRow.contentLayoutGuide.trailingAnchor constant:-6],
    [self.tools.bottomAnchor constraintEqualToAnchor:self.toolRow.contentLayoutGuide.bottomAnchor],
    [self.tools.arrangedSubviews.firstObject.widthAnchor constraintEqualToAnchor:self.toolRow.frameLayoutGuide.widthAnchor multiplier:1/5.5 constant:-1]]];
}
// The stock menu's own "Chat Bubble Style" entry.
- (AAAction)bubbleAction {
  id settings = self.stock.settings;
  NSArray *buttons = [settings respondsToSelector:NSSelectorFromString(@"headSheetButtons")] ? AAList([settings valueForKey:@"headSheetButtons"]) : @[];
  id button = buttons.firstObject;
  return [button respondsToSelector:@selector(action)] ? [button valueForKey:@"action"] : nil;
}

#pragma mark sending

- (UIButton *)chip:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
  UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
  [chip setTitle:[@" " stringByAppendingString:title] forState:UIControlStateNormal];
  [chip setImage:AASymbol(@[symbol],14) forState:UIControlStateNormal];
  chip.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
  chip.contentEdgeInsets = UIEdgeInsetsMake(0,12,0,12);
  chip.layer.cornerRadius = 18;
  chip.adjustsImageWhenHighlighted = NO;
  [chip.heightAnchor constraintEqualToConstant:36].active = YES;
  [chip addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  return chip;
}
- (void)buildSend:(UIView *)bottom {
  self.spoiler = [self chip:AAT(@"Spoiler",@"Спойлер") symbol:@"eye.slash" action:@selector(toggleSpoiler)];
  self.once = [self chip:AAT(@"View once",@"Один просмотр") symbol:@"timer" action:@selector(toggleOnce)];
  self.send = [UIButton buttonWithType:UIButtonTypeSystem];
  self.send.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
  self.send.backgroundColor = UIColor.systemBlueColor;
  self.send.tintColor = UIColor.whiteColor;
  self.send.layer.cornerRadius = 20;
  self.send.contentEdgeInsets = UIEdgeInsetsMake(0,20,0,20);
  [self.send.heightAnchor constraintEqualToConstant:40].active = YES;
  [self.send addTarget:self action:@selector(sendPicked) forControlEvents:UIControlEventTouchUpInside];
  [self.send setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  UIView *space = [UIView new];
  [space setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];
  UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[self.spoiler,self.once,space,self.send]];
  row.spacing = 8;
  row.alignment = UIStackViewAlignmentCenter;
  self.hint = [UILabel new];
  self.hint.font = [UIFont systemFontOfSize:12];
  self.hint.textColor = UIColor.secondaryLabelColor;
  self.hint.numberOfLines = 2;
  UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[row,self.hint]];
  column.axis = UILayoutConstraintAxisVertical;
  column.spacing = 6;
  column.translatesAutoresizingMaskIntoConstraints = NO;
  column.hidden = YES;
  self.sendRow = column;
  [bottom addSubview:column];
  [NSLayoutConstraint activateConstraints:@[
    [column.topAnchor constraintEqualToAnchor:bottom.topAnchor constant:14],
    [column.leadingAnchor constraintEqualToAnchor:bottom.leadingAnchor constant:16],
    [column.trailingAnchor constraintEqualToAnchor:bottom.trailingAnchor constant:-16]]];
}
- (void)toggleSpoiler { AAHaptic(AAHapticSelection); self.spoiler.selected = !self.spoiler.selected; if (self.spoiler.selected) self.once.selected = NO; [self refresh]; }
- (void)toggleOnce { AAHaptic(AAHapticSelection); self.once.selected = !self.once.selected; if (self.once.selected) self.spoiler.selected = NO; [self refresh]; }
- (void)refresh {
  NSUInteger count = self.picked.count;
  if (count != 1) self.once.selected = NO;
  self.once.hidden = count > 1;
  self.toolRow.hidden = count > 0;
  self.sendRow.hidden = count == 0;
  for (UIButton *chip in @[self.spoiler,self.once]) {
    UIColor *ink = chip.selected ? UIColor.whiteColor : UIColor.labelColor;
    chip.backgroundColor = chip.selected ? UIColor.systemBlueColor : UIColor.tertiarySystemFillColor;
    chip.tintColor = ink;
    [chip setTitleColor:ink forState:UIControlStateNormal];
    chip.accessibilityTraits = UIAccessibilityTraitButton | (chip.selected ? UIAccessibilityTraitSelected : 0);
  }
  self.hint.text = self.once.selected ? AAT(@"Opens one time. People can still take a screenshot.",@"Откроется один раз. Снимок экрана всё равно можно сделать.") :
      self.spoiler.selected ? AAT(@"Hidden until tapped.",@"Скрыто до нажатия.") :
      count > 1 ? AAT(@"Sent together as an album.",@"Отправится одним альбомом.") : nil;
  [UIView performWithoutAnimation:^{
    [self.send setTitle:count > 1 ? [NSString stringWithFormat:AAT(@"Send %lu",@"Отправить %lu"),(unsigned long)count] : AAT(@"Send",@"Отправить") forState:UIControlStateNormal];
    [self.send layoutIfNeeded];
  }];
  for (AAPhotoCell *cell in self.grid.visibleCells) if (cell.asset) [cell number:[self numberOf:cell.asset]];
}
- (NSUInteger)numberOf:(NSString *)identifier {
  NSUInteger index = [self.picked indexOfObjectPassingTest:^BOOL(PHAsset *asset, NSUInteger i, BOOL *stop) { return [asset.localIdentifier isEqual:identifier]; }];
  return index == NSNotFound ? 0 : index + 1;
}
- (void)sendPicked {
  if (!self.picked.count) return;
  NSArray *picked = [self.picked copy];
  BOOL once = self.once.selected, spoiler = self.spoiler.selected;
  AAChat *chat = self.chat;
  AAHaptic(AAHapticMedium);
  [self leaveFor:^{ AASendAssets(chat,picked,once,spoiler); }];
}

#pragma mark photos

- (BOOL)limited {
  if (@available(iOS 14.0,*)) return [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelReadWrite] == PHAuthorizationStatusLimited;
  return NO;
}
- (void)checkAccess {
  __weak AAAttachments *weakSelf = self;
  void (^use)(PHAuthorizationStatus) = ^(PHAuthorizationStatus status) {
    dispatch_async(dispatch_get_main_queue(), ^{
      BOOL allowed = status == PHAuthorizationStatusAuthorized;
      if (@available(iOS 14.0,*)) allowed = allowed || status == PHAuthorizationStatusLimited;
      allowed ? [weakSelf startPhotos] : [weakSelf showDenied];
    });
  };
  if (@available(iOS 14.0,*)) [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:use];
  else [PHPhotoLibrary requestAuthorization:use];
}
- (void)startPhotos {
  if (!self.watching) [PHPhotoLibrary.sharedPhotoLibrary registerChangeObserver:self];
  self.watching = YES;
  [self loadPhotos];
  [self loadAlbums];
}
- (void)showDenied {
  if (self.denied) return;
  self.denied = YES;
  self.source.hidden = self.all.hidden = YES;
  UILabel *text = [UILabel new];
  text.text = AAT(@"Allow photo access to pick from your recent photos here.",@"Разрешите доступ к фото, чтобы выбирать недавние снимки здесь.");
  text.numberOfLines = 0;
  text.textAlignment = NSTextAlignmentCenter;
  text.font = [UIFont systemFontOfSize:15];
  text.textColor = UIColor.secondaryLabelColor;
  AAChatButton *settings = [AAChatButton button:AAT(@"Open Settings",@"Открыть настройки") action:^{
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
  }];
  self.blocked = [[UIStackView alloc] initWithArrangedSubviews:@[text,settings]];
  self.blocked.axis = UILayoutConstraintAxisVertical;
  self.blocked.spacing = 8;
  self.blocked.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:self.blocked];
  [NSLayoutConstraint activateConstraints:@[
    [self.blocked.centerYAnchor constraintEqualToAnchor:self.grid.centerYAnchor],
    [self.blocked.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:40],
    [self.blocked.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-40]]];
  // Without the grid these need the system picker, which works without access.
  [self addTool:AAT(@"Album",@"Альбом") icons:@[@"square.stack"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { AAChooseMedia(c,NO,NO); }];
  [self addTool:AAT(@"Hidden media",@"Скрытые фото") icons:@[@"eye.slash"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { AAChooseMedia(c,NO,YES); }];
  [self addTool:AAT(@"View once",@"Один раз") icons:@[@"timer"] text:nil action:^(AAChat *c, id<AAStockPicker> s) { AAChooseMedia(c,YES,NO); }];
  [self.grid reloadData];
}
- (void)loadPhotos {
  PHAssetCollection *album = self.album;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
    PHFetchOptions *options = [PHFetchOptions new];
    options.sortDescriptors = @[[NSSortDescriptor sortDescriptorWithKey:@"creationDate" ascending:NO]];
    options.predicate = [NSPredicate predicateWithFormat:@"mediaType = %d OR mediaType = %d",PHAssetMediaTypeImage,PHAssetMediaTypeVideo];
    PHFetchResult *found = album ? [PHAsset fetchAssetsInAssetCollection:album options:options] : [PHAsset fetchAssetsWithOptions:options];
    dispatch_async(dispatch_get_main_queue(), ^{
      if (album != self.album) return;
      self.assets = found;
      [self.grid reloadData];
    });
  });
}
- (void)photoLibraryDidChange:(PHChange *)change {
  dispatch_async(dispatch_get_main_queue(), ^{
    PHFetchResultChangeDetails *details = self.assets ? [change changeDetailsForFetchResult:self.assets] : nil;
    if (!details) return;
    self.assets = details.fetchResultAfterChanges;
    for (PHAsset *asset in [self.picked copy])
      if (![PHAsset fetchAssetsWithLocalIdentifiers:@[asset.localIdentifier] options:nil].count) [self.picked removeObject:asset];
    [self.grid reloadData];
    [self refresh];
  });
}
- (void)nameSource {
  NSString *name = self.album.localizedTitle ?: AAT(@"Recent photos",@"Недавние фото");
  [self.source setTitle:[name stringByAppendingString:@" "] forState:UIControlStateNormal];
}
- (void)useAlbum:(PHAssetCollection *)album {
  self.album = album;
  [self nameSource];
  [self loadPhotos];
  [self.grid setContentOffset:CGPointZero animated:NO];
}
- (void)loadAlbums {
  if (@available(iOS 14.0,*)) {
    __weak AAAttachments *weakSelf = self;
    BOOL limited = self.limited;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
      NSMutableArray<PHAssetCollection *> *albums = [NSMutableArray array];
      void (^add)(PHFetchResult<PHAssetCollection *> *) = ^(PHFetchResult<PHAssetCollection *> *found) {
        for (PHAssetCollection *album in found) if ([PHAsset fetchAssetsInAssetCollection:album options:nil].count) [albums addObject:album];
      };
      for (NSNumber *type in @[@(PHAssetCollectionSubtypeSmartAlbumFavorites),@(PHAssetCollectionSubtypeSmartAlbumVideos),
          @(PHAssetCollectionSubtypeSmartAlbumScreenshots),@(PHAssetCollectionSubtypeSmartAlbumAnimated)])
        add([PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum subtype:type.integerValue options:nil]);
      add([PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeAlbum subtype:PHAssetCollectionSubtypeAny options:nil]);
      dispatch_async(dispatch_get_main_queue(), ^{
        AAAttachments *sheet = weakSelf;
        if (!sheet) return;
        NSMutableArray *entries = [NSMutableArray arrayWithObject:[UIAction actionWithTitle:AAT(@"Recent photos",@"Недавние фото")
            image:nil identifier:nil handler:^(UIAction *a) { [weakSelf useAlbum:nil]; }]];
        for (PHAssetCollection *album in albums) [entries addObject:[UIAction actionWithTitle:album.localizedTitle ?: @"" image:nil identifier:nil
            handler:^(UIAction *a) { [weakSelf useAlbum:album]; }]];
        if (limited) [entries addObject:[UIAction actionWithTitle:AAT(@"Choose which photos AltAmino sees…",@"Выбрать доступные фото…") image:AASymbol(@[@"plus"],15) identifier:nil
            handler:^(UIAction *a) { [PHPhotoLibrary.sharedPhotoLibrary presentLimitedLibraryPickerFromViewController:weakSelf]; }]];
        if (entries.count < 2) return;
        [sheet.source setImage:AASymbol(@[@"chevron.down"],11) forState:UIControlStateNormal];
        sheet.source.menu = [UIMenu menuWithTitle:@"" children:entries];
        sheet.source.showsMenuAsPrimaryAction = YES;
      });
    });
  }
}
- (void)expand {
  if (@available(iOS 15.0,*)) {
    UISheetPresentationController *sheet = self.sheetPresentationController;
    [sheet animateChanges:^{ sheet.selectedDetentIdentifier = UISheetPresentationControllerDetentIdentifierLarge; }];
  }
}
- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  // Nothing left to expand once the sheet fills the screen.
  BOOL full = self.view.bounds.size.height > UIScreen.mainScreen.bounds.size.height*0.75;
  self.all.hidden = self.denied || full;
  UICollectionViewFlowLayout *layout = (UICollectionViewFlowLayout *)self.grid.collectionViewLayout;
  if (layout.itemSize.width != self.side) layout.itemSize = CGSizeMake(self.side,self.side);
}

#pragma mark grid

- (NSInteger)collectionView:(UICollectionView *)grid numberOfItemsInSection:(NSInteger)section {
  return self.denied ? 0 : 1 + (NSInteger)self.assets.count;
}
- (CGFloat)side {
  CGFloat width = self.grid.bounds.size.width - 24;
  NSInteger columns = width > 500 ? 6 : 3;
  return MAX(1,floor((width - (columns-1)*4)/columns));
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)grid cellForItemAtIndexPath:(NSIndexPath *)path {
  AAPhotoCell *cell = [grid dequeueReusableCellWithReuseIdentifier:@"photo" forIndexPath:path];
  BOOL camera = path.item == 0;
  cell.mark.hidden = camera;
  cell.image.contentMode = camera ? UIViewContentModeCenter : UIViewContentModeScaleAspectFill;
  if (camera) {
    cell.image.image = AASymbol(@[@"camera"],26);
    cell.image.alpha = 1;
    cell.length.text = nil;
    cell.accessibilityLabel = AAT(@"Camera",@"Камера");
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    return cell;
  }
  PHAsset *asset = self.assets[path.item-1];
  BOOL video = asset.mediaType == PHAssetMediaTypeVideo;
  long seconds = lround(asset.duration);
  cell.asset = asset.localIdentifier;
  cell.length.text = video ? [NSString stringWithFormat:@"%ld:%02ld",seconds/60,seconds%60] : nil;
  cell.accessibilityLabel = video ? AAT(@"Video",@"Видео") : AAT(@"Photo",@"Фото");
  [cell number:[self numberOf:asset.localIdentifier]];
  [self thumbnail:asset cell:cell];
  return cell;
}
- (void)thumbnail:(PHAsset *)asset cell:(AAPhotoCell *)cell {
  PHImageRequestOptions *options = [PHImageRequestOptions new];
  options.networkAccessAllowed = YES;
  CGFloat side = self.side*UIScreen.mainScreen.scale;
  NSString *identifier = asset.localIdentifier;
  __weak AAPhotoCell *weakCell = cell;
  cell.request = [PHImageManager.defaultManager requestImageForAsset:asset targetSize:CGSizeMake(side,side)
      contentMode:PHImageContentModeAspectFill options:options resultHandler:^(UIImage *image, NSDictionary *info) {
    if (image && [weakCell.asset isEqual:identifier]) weakCell.image.image = image;
  }];
}
- (void)collectionView:(UICollectionView *)grid didSelectItemAtIndexPath:(NSIndexPath *)path {
  [grid deselectItemAtIndexPath:path animated:NO];
  if (path.item == 0) {
    id<AAStockPicker> stock = self.stock;
    [self leaveFor:^{ [AAHeld(stock) didClickCameraButton]; }];
    return;
  }
  PHAsset *asset = self.assets[path.item-1];
  NSUInteger number = [self numberOf:asset.localIdentifier];
  if (number) [self.picked removeObjectAtIndex:number-1];
  else if (self.picked.count >= AAMaxPicked) {
    AANotice(self,[NSString stringWithFormat:AAT(@"You can send up to %lu at a time.",@"За раз можно отправить не больше %lu."),(unsigned long)AAMaxPicked]);
    return;
  } else [self.picked addObject:asset];
  AAHaptic(AAHapticSelection);
  [self refresh];
}
@end

void AAOpenAttachments(AAChat *chat, id<AAStockPicker> stock) {
  static char stockKey;
  // The stock picker's screens only hold it weakly.
  objc_setAssociatedObject(chat,&stockKey,stock,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  AAAttachments *sheet = [AAAttachments new];
  sheet.chat = chat;
  sheet.stock = stock;
  sheet.modalPresentationStyle = UIModalPresentationPageSheet;
  if (@available(iOS 15.0,*)) {
    UISheetPresentationController *controller = sheet.sheetPresentationController;
    UISheetPresentationControllerDetent *half = UISheetPresentationControllerDetent.mediumDetent;
    if (@available(iOS 16.0,*)) half = [UISheetPresentationControllerDetent customDetentWithIdentifier:@"attachments"
        resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) { return round(context.maximumDetentValue*0.62); }];
    controller.detents = @[half,UISheetPresentationControllerDetent.largeDetent];
    controller.prefersGrabberVisible = YES;
    controller.preferredCornerRadius = 20;
  }
  [chat presentViewController:sheet animated:YES completion:nil];
}
