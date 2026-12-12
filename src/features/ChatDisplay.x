#import <objc/runtime.h>
#import "AALocalization.h"

#import "AAChatMessage.h"

@interface NDCChatMessageInfoTableItem : NSObject
- (instancetype)initWithMessage:(NDCChatMessage *)message;
- (NDCChatMessage *)message;
@end

@interface NDCChatMessageBubbleGenericTableItem : NSObject
- (NDCChatMessage *)message;
@end

@protocol AATextModel <NSObject>
@property(nonatomic, copy) NSString *plainText;
@end

%hook NDCChatMessageTableItemFactory
+ (id)tableItemWithMessage:(NDCChatMessage *)message showNickname:(BOOL)show
         userLevelBadgeURL:(id)badge isLeftSide:(BOOL)left isOutBound:(BOOL)outbound
             masksIfNeeded:(BOOL)mask thread:(id)thread {
  if (message.type == 200 && !message.isHidden && message.content.length) {
    return [[%c(NDCChatMessageInfoTableItem) alloc] initWithMessage:message];
  }
  if (AAExtras(message)[@"persona"] && !message.isHidden && !message.isDeleted) {
    return %orig(message, YES, badge, left, outbound, mask, thread);
  }
  return %orig;
}
%end

%hook NDCChatMessageInfoTableItem
- (NSString *)contentText {
  NDCChatMessage *message = [self message];
  if (message.type == 200) return message.content;
  return %orig;
}
%end

%hook NDCChatMessageBubbleGenericTableItem
- (NSArray *)buildContentViewModels {
  NSArray *models = %orig;
  NDCChatMessage *message = [self message];
  if (message.type == 0 && AAIsEdited(message) && !message.isHidden) {
    // Keep the original content intact for editing and replies.
    for (id<AATextModel> model in models) {
      if ([model isKindOfClass:%c(NDCChatTextModel)] &&
          model.plainText.length) {
        model.plainText = [model.plainText stringByAppendingFormat:@"  ·  %@",
                            AALocalizedString(@"chat.edited")];
        break;
      }
    }
  }
  return models;
}
%end
