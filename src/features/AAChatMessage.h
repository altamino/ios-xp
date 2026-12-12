#import <Foundation/Foundation.h>

@interface NDCChatMessage : NSObject
@property(nonatomic, readonly) NSString *messageID, *threadID, *userID, *content;
@property(nonatomic, readonly) NSInteger type;
@property(nonatomic, readonly) id media;
- (BOOL)isDeleted;
- (BOOL)isHidden;
- (instancetype)initFromDict:(NSDictionary *)dict;
@end

BOOL AAIsEdited(NDCChatMessage *message);
NSNumber *AACommunityScope(NDCChatMessage *message);
BOOL AAIsViewOnce(NDCChatMessage *message);

NSDictionary *AAExtras(NDCChatMessage *message);
NSString *AAOriginalText(NDCChatMessage *message);
NSString *AASpoilerPreview(NSString *text);
BOOL AAHasSpoiler(NDCChatMessage *message);
