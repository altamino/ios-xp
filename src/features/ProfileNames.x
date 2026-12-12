#import "AAProfile.h"
#import "AAChatUI.h"
#import <objc/runtime.h>

@interface NDCNameStripView : UIView
- (id<AAUserRef>)displayedUser;
- (UILabel *)nameLabel;
- (UIStackView *)containerStackView;
@end

@interface NDCUsernameView : UIView
- (UIButton *)nameButton;
- (UIView *)badgeView;
@end

@interface NDCChatMessage (AAProfile)
- (id<AAUserRef>)author;
@end

@interface NDCChatMessageBaseTableCell (AAProfile)
- (NDCUsernameView *)userNicknameLabel;
@end

static char AABadgeKey, AABadgeSignatureKey, AAButtonColorKey;

// Server-projected profiles carry the badge; awarded ones fall back when Amino+ ends.
static NSDictionary *AABadgeFor(NSDictionary *ext) {
  NSDictionary *badge = AADict(ext[@"profileBadge"]);
  return badge.count ? badge : nil;
}

static void AAStripDecorate(NDCNameStripView *strip) {
  NSDictionary *ext = AAUserExt(strip.displayedUser);
  AAPaintLabel(strip.nameLabel, AANameColors(ext));
  NSDictionary *badge = AABadgeFor(ext);
  NSDictionary *old = objc_getAssociatedObject(strip, &AABadgeSignatureKey);
  UIView *current = objc_getAssociatedObject(strip, &AABadgeKey);
  if ((badge == old || [badge isEqual:old]) && (current.superview || !badge)) return;
  [current removeFromSuperview];
  objc_setAssociatedObject(strip, &AABadgeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(strip, &AABadgeSignatureKey, badge, OBJC_ASSOCIATION_COPY_NONATOMIC);
  UIStackView *stack = strip.containerStackView;
  UILabel *name = strip.nameLabel;
  if (!badge || ![stack isKindOfClass:UIStackView.class] || name.superview != stack) return;
  CGFloat side = ceil(MAX(14, MIN(26, name.font.lineHeight)));
  UIView *view = AABadgeView(badge, side);
  if (!view) return;
  view.translatesAutoresizingMaskIntoConstraints = NO;
  [NSLayoutConstraint activateConstraints:@[[view.widthAnchor constraintEqualToConstant:side],
                                            [view.heightAnchor constraintEqualToConstant:side]]];
  NSUInteger index = [stack.arrangedSubviews indexOfObject:name];
  [stack insertArrangedSubview:view atIndex:index == NSNotFound ? stack.arrangedSubviews.count : index + 1];
  objc_setAssociatedObject(strip, &AABadgeKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [strip invalidateIntrinsicContentSize];
}

%hook NDCNameStripView
- (void)updateWithUser:(id)user displayNameAsMe:(BOOL)me displayNonAminoTagIfNeeded:(BOOL)tag levelIconURL:(id)level isPostAuthor:(BOOL)author {
  %orig;
  AAStripDecorate(self);
}
- (void)updateWithUser:(id)user displayNameAsMe:(BOOL)me levelIconURL:(id)level isPostAuthor:(BOOL)author {
  %orig;
  AAStripDecorate(self);
}
- (void)layoutSubviews {
  %orig;
  AAStripDecorate(self);
}
%end

static void AAPaintButton(UIButton *button, NSArray<UIColor *> *colors) {
  if (!button) return;
  UIColor *original = objc_getAssociatedObject(button, &AAButtonColorKey);
  if (!colors.count) {
    if (original) [button setTitleColor:original forState:UIControlStateNormal];
    objc_setAssociatedObject(button, &AAButtonColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return;
  }
  if (!original) objc_setAssociatedObject(button, &AAButtonColorKey,
      [button titleColorForState:UIControlStateNormal] ?: UIColor.labelColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  UIColor *color = colors.firstObject;
  CGSize size = button.titleLabel.intrinsicContentSize;
  if (colors.count > 1 && size.width >= 1 && size.height >= 1) {
    UIImage *image = AAGradientImage(colors, CGSizeMake(ceil(size.width), ceil(size.height)), NO);
    if (image) color = [UIColor colorWithPatternImage:image];
  }
  [button setTitleColor:color forState:UIControlStateNormal];
}

%hook NDCChatMessageBaseTableCell
- (void)layoutSubviews {
  %orig;
  NDCChatMessage *message = self.message;
  NDCUsernameView *name = [self respondsToSelector:@selector(userNicknameLabel)] ? self.userNicknameLabel : nil;
  if (![name isKindOfClass:%c(NDCUsernameView)]) return;
  BOOL persona = AAExtras(message)[@"persona"] != nil;
  id author = [message respondsToSelector:@selector(author)] ? message.author : nil;
  NSDictionary *ext = persona ? @{} : AAUserExt(author);
  AAPaintButton(name.nameButton, AANameColors(ext));
  NSDictionary *badge = AABadgeFor(ext);
  UIView *current = objc_getAssociatedObject(name, &AABadgeKey);
  NSDictionary *old = objc_getAssociatedObject(name, &AABadgeSignatureKey);
  if (!((badge == old || [badge isEqual:old]) && (current.superview || !badge))) {
    [current removeFromSuperview];
    current = badge ? AABadgeView(badge, 15) : nil;
    if (current) [name addSubview:current];
    objc_setAssociatedObject(name, &AABadgeKey, current, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(name, &AABadgeSignatureKey, badge, OBJC_ASSOCIATION_COPY_NONATOMIC);
  }
  if (!current) return;
  name.clipsToBounds = NO;
  UIView *level = name.badgeView;
  CGRect title = [name.nameButton.titleLabel convertRect:name.nameButton.titleLabel.bounds toView:name];
  CGFloat x = CGRectGetMaxX(title) + 4;
  if (level && !level.hidden && level.alpha > 0 && CGRectGetWidth(level.frame) > 0)
    x = MAX(x, CGRectGetMaxX(level.frame) + 4);
  current.frame = CGRectMake(x, CGRectGetMidY(title) - 7.5, 15, 15);
}
%end
