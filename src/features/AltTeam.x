#import <UIKit/UIKit.h>
#import "AALocalization.h"

@protocol AAProfileUser <NSObject>
- (NSInteger)role;
@end
@protocol AAProfileModel <NSObject>
- (id<AAProfileUser>)user;
@end
@interface NDCGlobalUserProfileHeaderView : UIView
- (id<AAProfileModel>)dtk_viewModel;
- (UILabel *)aminoIDLabel;
@end

%hook NDCGlobalUserProfileHeaderView
- (void)layoutSubviews {
  %orig;
  UILabel *label = [self aminoIDLabel];
  NSInteger role = [[[self dtk_viewModel] user] role];
  BOOL staff = role == 200 || role == 201 || role == 555;
  NSString *badge = [@"  •  " stringByAppendingString:AALocalizedString(@"profile.team")];
  NSString *text = label.text;
  if (!text.length || staff == [text hasSuffix:badge]) return;
  label.adjustsFontSizeToFitWidth = YES;
  label.text = staff ? [text stringByAppendingString:badge]
                     : [text substringToIndex:text.length - badge.length];
}
%end
