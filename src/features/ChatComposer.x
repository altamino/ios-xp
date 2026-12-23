#import "AAChatUI.h"

// The attachment button builds the stock picker and shows it as a menu. Catch the picker
// on its way there and open our sheet with it.
static BOOL AACatching;
static id<AAStockPicker> AACaught;

%hook NDCImagePickerManager
- (void)showInViewController:(UIViewController *)controller {
  if (!AACatching) { %orig; return; }
  AACaught = (id<AAStockPicker>)self;
  [AACaught setParentViewController:controller];
}
%end

%hook NDCChatMessageListViewController
- (void)didClickAttachmentButton:(id)sender {
  if (![self shouldAllowUserInput] || !AABuild(self,nil) || self.presentedViewController) {
    %orig;
    return;
  }
  AACatching = YES;
  %orig;
  AACatching = NO;
  id<AAStockPicker> stock = AACaught;
  AACaught = nil;
  if (stock) AAOpenAttachments(self,stock);
}
%end
