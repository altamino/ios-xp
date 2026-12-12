#import "AAChatUI.h"
#import "AAProfile.h"

// Floating message menu modeled on the Android MessageActionMenu: blurred chat, the lifted
// message, a reaction bar and an action card, all kept inside the safe area.
static NSArray<NSString *> *AAQuickReactions(void) { return @[@"❤️", @"😂", @"😮", @"😢", @"👍", @"🔥"]; }

@interface AAMenuRow : UIControl
@property(nonatomic,copy) AAAction action;
@property(nonatomic,strong) UIView *highlight;
@end

@implementation AAMenuRow
+ (instancetype)row:(NSString *)title symbol:(NSString *)symbol danger:(BOOL)danger action:(AAAction)action {
  AAMenuRow *row = [AAMenuRow new];
  row.action = action;
  row.highlight = [UIView new];
  row.highlight.backgroundColor = [UIColor.labelColor colorWithAlphaComponent:0.1];
  row.highlight.alpha = 0;
  row.highlight.userInteractionEnabled = NO;
  row.highlight.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [row addSubview:row.highlight];
  UILabel *label = [UILabel new];
  label.text = title;
  label.font = [UIFont systemFontOfSize:16];
  label.textColor = danger ? UIColor.systemRedColor : UIColor.labelColor;
  label.tag = 1;
  [row addSubview:label];
  UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
  icon.tintColor = danger ? UIColor.systemRedColor : UIColor.labelColor;
  icon.contentMode = UIViewContentModeCenter;
  icon.tag = 2;
  icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightRegular];
  [row addSubview:icon];
  row.isAccessibilityElement = YES;
  row.accessibilityLabel = title;
  row.accessibilityTraits = UIAccessibilityTraitButton;
  [row addTarget:row action:@selector(run) forControlEvents:UIControlEventTouchUpInside];
  return row;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
  self.highlight.frame = self.bounds;
  [self viewWithTag:1].frame = CGRectMake(16, 0, w - 60, h);
  [self viewWithTag:2].frame = CGRectMake(w - 44, 0, 30, h);
}
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  [UIView animateWithDuration:highlighted ? 0.05 : 0.2 animations:^{ self.highlight.alpha = highlighted; }];
}
- (void)run { if (self.action) self.action(); }
@end

@interface AAEmojiButton : UIButton
@property(nonatomic) BOOL chosen;
@end
@implementation AAEmojiButton
- (void)setHighlighted:(BOOL)highlighted {
  [super setHighlighted:highlighted];
  if (highlighted) AAHaptic(AAHapticSelection);
  [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.5 initialSpringVelocity:0.8 options:UIViewAnimationOptionAllowUserInteraction
      animations:^{ self.transform = highlighted ? CGAffineTransformMakeScale(1.35, 1.35) : CGAffineTransformIdentity; } completion:nil];
}
@end

@interface AAMessageOverlay : UIViewController
@property(nonatomic,weak) AAChat *chat;
@property(nonatomic,weak) AACell *cell;
@property(nonatomic,strong) NDCChatMessage *message;
@property(nonatomic) CGRect origin, target;
@property(nonatomic,strong) UIView *snapshot, *bar, *card, *dim;
@property(nonatomic,strong) UIVisualEffectView *blur;
@property(nonatomic) BOOL mine, closing;
@property(nonatomic,strong) NSMutableArray<AAMenuRow *> *rows;
@end

@implementation AAMessageOverlay

- (UIVisualEffectView *)material {
  UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
  view.clipsToBounds = YES;
  return view;
}

- (UIView *)shadowed:(UIView *)content radius:(CGFloat)radius {
  UIView *holder = [UIView new];
  holder.layer.shadowColor = UIColor.blackColor.CGColor;
  holder.layer.shadowOpacity = 0.22;
  holder.layer.shadowRadius = 18;
  holder.layer.shadowOffset = CGSizeMake(0, 8);
  content.layer.cornerRadius = radius;
  if (@available(iOS 13.0, *)) content.layer.cornerCurve = kCACornerCurveContinuous;
  content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [holder addSubview:content];
  return holder;
}

- (void)addRow:(NSString *)title symbol:(NSString *)symbol danger:(BOOL)danger action:(AAAction)action {
  __weak AAMessageOverlay *weakSelf = self;
  [self.rows addObject:[AAMenuRow row:title symbol:symbol danger:danger action:^{
    AAHaptic(AAHapticLight);
    [weakSelf close:action];
  }]];
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.clearColor;
  self.view.accessibilityViewIsModal = YES;
  self.blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
  self.blur.frame = self.view.bounds;
  self.blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.view addSubview:self.blur];
  self.dim = [[UIView alloc] initWithFrame:self.view.bounds];
  self.dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
  self.dim.autoresizingMask = self.blur.autoresizingMask;
  [self.view addSubview:self.dim];
  UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backgroundTap)];
  [self.dim addGestureRecognizer:tap];
  if (self.snapshot) {
    self.snapshot.frame = self.origin;
    self.snapshot.layer.shadowColor = UIColor.blackColor.CGColor;
    self.snapshot.layer.shadowOpacity = 0.25;
    self.snapshot.layer.shadowRadius = 14;
    self.snapshot.layer.shadowOffset = CGSizeMake(0, 6);
    self.snapshot.isAccessibilityElement = NO;
    [self.view addSubview:self.snapshot];
  }

  __weak AAMessageOverlay *weakSelf = self;
  UIVisualEffectView *barMaterial = [self material];
  UIStackView *emoji = [UIStackView new];
  emoji.axis = UILayoutConstraintAxisHorizontal;
  emoji.distribution = UIStackViewDistributionFillEqually;
  emoji.frame = CGRectMake(6, 0, 7 * 42, 50);
  NSMutableSet *chosen = [NSMutableSet set];
  for (NSDictionary *entry in AACurrentReactions(self.message))
    if ([entry isKindOfClass:NSDictionary.class] && [entry[@"selected"] boolValue] && [entry[@"kind"] isEqual:@"emoji"])
      [chosen addObject:AAStr(entry[@"value"])];
  for (NSString *value in AAQuickReactions()) {
    AAEmojiButton *button = [AAEmojiButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:value forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:27];
    button.accessibilityLabel = value;
    if ([chosen containsObject:value]) {
      UIView *ring = [[UIView alloc] initWithFrame:CGRectMake(2, 6, 38, 38)];
      ring.backgroundColor = [UIColor.systemIndigoColor colorWithAlphaComponent:0.28];
      ring.layer.cornerRadius = 19;
      ring.userInteractionEnabled = NO;
      [button insertSubview:ring atIndex:0];
      button.accessibilityValue = AAT(@"Your reaction", @"Ваша реакция");
    }
    [button addTarget:self action:@selector(react:) forControlEvents:UIControlEventTouchUpInside];
    [emoji addArrangedSubview:button];
  }
  UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
  [more setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
  [more setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold] forImageInState:UIControlStateNormal];
  more.tintColor = UIColor.secondaryLabelColor;
  more.accessibilityLabel = AAT(@"More reactions", @"Другие реакции");
  [more addTarget:self action:@selector(moreReactions) forControlEvents:UIControlEventTouchUpInside];
  [emoji addArrangedSubview:more];
  [barMaterial.contentView addSubview:emoji];
  self.bar = [self shadowed:barMaterial radius:25];
  self.bar.bounds = CGRectMake(0, 0, 7 * 42 + 12, 50);
  [self.view addSubview:self.bar];

  self.rows = [NSMutableArray array];
  NDCChatMessage *message = self.message;
  AAChat *chat = self.chat;
  AACell *cell = self.cell;
  [self addRow:AAT(@"Reply", @"Ответить") symbol:@"arrowshape.turn.up.left" danger:NO action:^{
    if (cell.message == message) [cell replyChatMessage:nil];
  }];
  if (message.content.length && !AAIsViewOnce(message)) {
    [self addRow:AAT(@"Copy text", @"Скопировать текст") symbol:@"doc.on.doc" danger:NO action:^{
      UIPasteboard.generalPasteboard.string = message.content;
    }];
    if (!message.media && message.type == 0 && self.mine)
      [self addRow:AALocalizedString(@"chat.edit") symbol:@"pencil" danger:NO action:^{ AAEditMessage(chat, message); }];
  }
  [self addRow:AAT(@"Select", @"Выбрать") symbol:@"checkmark.circle" danger:NO action:^{ AASelect(chat, message); }];
  [self addRow:AAT(@"More…", @"Ещё…") symbol:@"ellipsis.circle" danger:NO action:^{
    if (cell.message == message) [cell showMoreActionSheet:nil];
  }];
  UIVisualEffectView *cardMaterial = [self material];
  CGFloat y = 0;
  for (NSUInteger i = 0; i < self.rows.count; i++) {
    AAMenuRow *row = self.rows[i];
    row.frame = CGRectMake(0, y, 250, 46);
    row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [cardMaterial.contentView addSubview:row];
    y += 46;
    if (i + 1 < self.rows.count) {
      UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, y - 0.5, 250, 0.5)];
      line.backgroundColor = UIColor.separatorColor;
      line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
      [cardMaterial.contentView addSubview:line];
    }
  }
  self.card = [self shadowed:cardMaterial radius:14];
  self.card.bounds = CGRectMake(0, 0, 250, y);
  [self.view addSubview:self.card];
  (void)weakSelf;
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  if (self.closing || !CGRectIsEmpty(self.target)) return;
  UIEdgeInsets safe = self.view.safeAreaInsets;
  CGRect area = UIEdgeInsetsInsetRect(self.view.bounds, UIEdgeInsetsMake(safe.top + 8, safe.left + 8, safe.bottom + 8, safe.right + 8));
  CGFloat barH = self.bar.bounds.size.height, cardH = self.card.bounds.size.height, gap = 8;
  CGRect snap = self.origin;
  // Shrink the lifted message when it is taller than the space left after the controls.
  CGFloat room = area.size.height - barH - cardH - gap * 2;
  if (snap.size.height > room) snap.size.height = MAX(60, room);
  CGFloat block = barH + gap + snap.size.height + gap + cardH;
  CGFloat top = MAX(CGRectGetMinY(area), MIN(CGRectGetMinY(self.origin) - barH - gap, CGRectGetMaxY(area) - block));
  snap.origin.y = top + barH + gap;
  self.target = snap;
  if (snap.size.height < self.origin.size.height) {
    self.snapshot.layer.masksToBounds = YES;
    self.snapshot.layer.cornerRadius = 16;
  }
  CGFloat barW = MIN(self.bar.bounds.size.width, area.size.width), cardW = MIN(250, area.size.width);
  CGFloat anchorX = self.mine ? CGRectGetMaxX(snap) : CGRectGetMinX(snap);
  CGFloat barX = self.mine ? anchorX - barW : anchorX;
  CGFloat cardX = self.mine ? anchorX - cardW : anchorX;
  barX = MAX(CGRectGetMinX(area), MIN(barX, CGRectGetMaxX(area) - barW));
  cardX = MAX(CGRectGetMinX(area), MIN(cardX, CGRectGetMaxX(area) - cardW));
  [self setAnchorFor:self.bar frame:CGRectMake(barX, top, barW, barH) anchorX:anchorX bottom:YES];
  [self setAnchorFor:self.card frame:CGRectMake(cardX, CGRectGetMaxY(snap) + gap, cardW, cardH) anchorX:anchorX bottom:NO];
  [self animateIn];
}

- (void)setAnchorFor:(UIView *)view frame:(CGRect)frame anchorX:(CGFloat)x bottom:(BOOL)bottom {
  CGFloat px = MAX(0, MIN(1, (x - frame.origin.x) / MAX(1, frame.size.width)));
  view.layer.anchorPoint = CGPointMake(px, bottom ? 1 : 0);
  view.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
  view.center = CGPointMake(frame.origin.x + px * frame.size.width, bottom ? CGRectGetMaxY(frame) : frame.origin.y);
}

- (void)animateIn {
  self.blur.alpha = 0; self.dim.alpha = 0;
  self.bar.alpha = 0; self.card.alpha = 0;
  self.bar.transform = CGAffineTransformMakeScale(0.6, 0.6);
  self.card.transform = CGAffineTransformMakeScale(0.86, 0.86);
  UIStackView *emoji = (UIStackView *)[[(UIVisualEffectView *)self.bar.subviews.firstObject contentView] subviews].firstObject;
  NSArray *buttons = emoji.arrangedSubviews;
  for (UIView *button in buttons) { button.transform = CGAffineTransformMakeScale(0.3, 0.3); button.alpha = 0; }
  [UIView animateWithDuration:0.2 animations:^{ self.blur.alpha = 1; self.dim.alpha = 1; }];
  [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.3 options:0 animations:^{
    self.snapshot.frame = self.target;
  } completion:nil];
  [UIView animateWithDuration:0.38 delay:0.02 usingSpringWithDamping:0.72 initialSpringVelocity:0.4 options:0 animations:^{
    self.bar.alpha = 1; self.bar.transform = CGAffineTransformIdentity;
    self.card.alpha = 1; self.card.transform = CGAffineTransformIdentity;
  } completion:nil];
  [buttons enumerateObjectsUsingBlock:^(UIView *button, NSUInteger i, BOOL *stop) {
    [UIView animateWithDuration:0.4 delay:0.05 + i * 0.025 usingSpringWithDamping:0.55 initialSpringVelocity:0.6 options:0 animations:^{
      button.alpha = 1; button.transform = CGAffineTransformIdentity;
    } completion:nil];
  }];
  UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, self.bar);
}

- (BOOL)accessibilityPerformEscape { [self close:nil]; return YES; }
- (void)backgroundTap { [self close:nil]; }

- (void)close:(AAAction)after {
  if (self.closing) return;
  self.closing = YES;
  [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
    self.blur.alpha = 0; self.dim.alpha = 0;
    self.bar.alpha = 0; self.card.alpha = 0;
    self.bar.transform = CGAffineTransformMakeScale(0.8, 0.8);
    self.card.transform = CGAffineTransformMakeScale(0.9, 0.9);
    self.snapshot.frame = self.origin;
  } completion:^(BOOL done) {
    [self dismissViewControllerAnimated:NO completion:after];
  }];
}

- (void)react:(UIButton *)button {
  NSString *value = [button titleForState:UIControlStateNormal];
  AAChat *chat = self.chat;
  NDCChatMessage *message = self.message;
  AAHaptic(AAHapticMedium);
  [self close:^{ AAToggleReaction(chat, message, @"emoji", value); }];
}

- (void)moreReactions {
  AAChat *chat = self.chat;
  NDCChatMessage *message = self.message;
  [self close:^{ AAReactionPicker(chat, message); }];
}
@end

static BOOL AAEditing(UIView *view) {
  if (view.isFirstResponder && ([view isKindOfClass:UITextView.class] || [view isKindOfClass:UITextField.class])) return YES;
  for (UIView *child in view.subviews) if (AAEditing(child)) return YES;
  return NO;
}

void AAMessageMenu(AAChat *chat, AACell *cell) {
  NDCChatMessage *message = cell.message;
  if (chat.presentedViewController || !message.messageID.length || !cell.window) return;
  BOOL keyboard = AAEditing(chat.view);
  [chat.view endEditing:YES];
  AAHaptic(AAHapticMedium);
  void (^present)(void) = ^{
    if (!cell.window || chat.presentedViewController || cell.message != message) return;
    AAMessageOverlay *menu = [AAMessageOverlay new];
    menu.chat = chat; menu.cell = cell; menu.message = message;
    menu.mine = [chat.dataSource.context.session.userID isEqual:message.userID];
    CGRect focus = AAFocusRect(cell);
    if (CGRectIsEmpty(focus)) focus = cell.contentView.bounds;
    UIView *copy = [cell.contentView resizableSnapshotViewFromRect:focus afterScreenUpdates:NO withCapInsets:UIEdgeInsetsZero];
    menu.snapshot = copy;
    menu.origin = [cell.contentView convertRect:focus toView:nil];
    menu.modalPresentationStyle = UIModalPresentationOverFullScreen;
    menu.modalPresentationCapturesStatusBarAppearance = NO;
    [chat presentViewController:menu animated:NO completion:nil];
  };
  // Let the keyboard finish hiding so the snapshot and layout use the final positions.
  if (keyboard) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.32 * NSEC_PER_SEC)), dispatch_get_main_queue(), present);
  else present();
}
