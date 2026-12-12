#import "AAChatUI.h"

%hook NDCChatMessageListViewController
- (void)didClickAttachmentButton:(id)sender {
  if (![self shouldAllowUserInput] || !AABuild(self,nil) || self.presentedViewController) {
    %orig;
    return;
  }
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:nil message:nil
      preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(menu, AAT(@"Attachments",@"Вложения"), ^{ %orig(sender); });
  AAChoice(menu, AAT(@"Spoiler text",@"Текст под спойлером"), ^{ AACompose(self,nil,YES); });
  AAChoice(menu, AAT(@"Spoiler photos or videos",@"Медиа под спойлером"), ^{ AAChooseMedia(self,NO,YES); });
  AAChoice(menu, AAT(@"Send an album",@"Отправить альбом"), ^{ AAChooseMedia(self,NO,NO); });
  AAChoice(menu, AAT(@"View once",@"Однократный просмотр"), ^{ AAChooseMedia(self,YES,NO); });
  AAChoice(menu, AAT(@"Chat personas",@"Персонажи чата"), ^{ AAPersonas(self); });
  AASheet(self,menu,[sender isKindOfClass:UIView.class] ? sender : self.view);
}
%end
