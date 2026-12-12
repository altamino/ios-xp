#import <objc/runtime.h>
#import "AARequests.h"
#import "AALocalization.h"

static void AAClaimPage(id<AABuilder> builder, NSInteger start, NSInteger claimed,
                        NSInteger already, NSInteger failed, NSInteger pages,
                        void (^finish)(NSString *)) {
  AAPost(builder, @"check-in/all", @{@"start":@(start)}, ^(NSDictionary *result) {
    if (![result[@"checkInCount"] isKindOfClass:NSNumber.class]) {
      finish(AALocalizedString(@"checkin.failed"));
      return;
    }
    NSInteger total = claimed + [result[@"checkInCount"] integerValue];
    NSInteger done = already + [result[@"alreadyCheckedInCount"] integerValue];
    NSInteger missed = failed + [result[@"failedCount"] integerValue];
    NSInteger remaining = [result[@"remainingCount"] integerValue];
    NSInteger next = [result[@"nextStart"] integerValue];
    // The API limits bulk check-in to three requests per minute.
    if (remaining > 0 && next > start && pages < 3) {
      AAClaimPage(builder, next, total, done, missed, pages + 1, finish);
      return;
    }
    finish([NSString stringWithFormat:AALocalizedString(@"checkin.result"),
            (long)total, (long)done, (long)missed, (long)remaining]);
  });
}

@protocol AASectionLoader <NSObject>
- (NSArray *)headViewModels;
@end

@protocol AACommunitySection <NSObject>
- (id<AASectionLoader>)contentLoader;
@end

@interface NDCHallwayMyAminosViewController : UIViewController
- (id<AACommunitySection>)joinedCommunitiesSection;
- (NSUInteger)joinedCommunityCount;
@end

@interface NDCDiscoverFeedSectionHeader : UIView
- (id)dtk_viewModel;
- (UIStackView *)stackContainerView;
@end

@interface AABulkCheckInButton : UIButton
@property(nonatomic, weak) NDCHallwayMyAminosViewController *owner;
- (void)refreshTitle;
@end

@implementation AABulkCheckInButton

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.backgroundColor = [UIColor colorWithRed:0.42 green:0.22 blue:0.87 alpha:1];
    self.layer.cornerRadius = 17;
    self.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    self.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.titleLabel.minimumScaleFactor = 0.8;
    self.accessibilityLabel = AALocalizedString(@"checkin.all");
    [self setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [self setTitle:AALocalizedString(@"checkin.busy") forState:UIControlStateDisabled];
    [self setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh + 1
                                          forAxis:UILayoutConstraintAxisHorizontal];
    [self addTarget:self action:@selector(checkIn) forControlEvents:UIControlEventTouchUpInside];
  }
  return self;
}

- (CGSize)intrinsicContentSize {
  return CGSizeMake(MIN(158, [super intrinsicContentSize].width + 20), 34);
}

- (void)refreshTitle {
  NSUInteger count = self.owner.joinedCommunityCount;
  NSString *title = AALocalizedString(@"checkin.short");
  if (count) title = [title stringByAppendingFormat:@" (%lu)", (unsigned long)count];
  if (![title isEqualToString:[self titleForState:UIControlStateNormal]]) {
    [self setTitle:title forState:UIControlStateNormal];
  }
}

- (void)checkIn {
  Class<AAContext> contextClass = NSClassFromString(@"NDCContext");
  id<AAContext> context = [contextClass rootWindowTopVCContext];
  if (!context.session.userID.length) {
    AANotice(self.owner, AALocalizedString(@"checkin.failed"));
    return;
  }
  self.enabled = NO;
  AAClaimPage(context.globalRequestBuilder, 0, 0, 0, 0, 1, ^(NSString *message) {
    self.enabled = YES;
    [self refreshTitle];
    AANotice(self.owner, message);
  });
}

@end

static char AAHeaderButtonKey;

%hook NDCHallwayMyAminosViewController
- (void)setupJoinedCommunitiesSection {
  %orig;
  // Only the joined section owns the button. Discover reuses the same header class.
  id header = self.joinedCommunitiesSection.contentLoader.headViewModels.firstObject;
  if (![header isKindOfClass:%c(NDCDiscoverFeedSectionHeaderModel)]) return;
  AABulkCheckInButton *button = [[AABulkCheckInButton alloc] initWithFrame:CGRectZero];
  button.owner = self;
  objc_setAssociatedObject(header, &AAHeaderButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end

%hook NDCDiscoverFeedSectionHeader
- (void)layoutSubviews {
  %orig;
  UIStackView *stack = [self stackContainerView];
  AABulkCheckInButton *button = objc_getAssociatedObject([self dtk_viewModel], &AAHeaderButtonKey);
  for (UIView *child in stack.arrangedSubviews) {
    if ([child isKindOfClass:AABulkCheckInButton.class] && child != button) {
      [child removeFromSuperview];
    }
  }
  if (button) {
    [button refreshTitle];
    if (button.superview != stack) [stack addArrangedSubview:button];
  }
}
%end
