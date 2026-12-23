#import "AAChatMessage.h"
#import "AARequests.h"
#import "AALocalization.h"

@class PHAsset;

@protocol AAChatSource <NSObject>
- (id<AAContext>)context;
- (NSString *)threadID;
- (NSArray *)items;
- (NSInteger)forcedCommunityID;
- (void)updateMessage:(NDCChatMessage *)message;
@end

@protocol AAThread <NSObject>
- (NSInteger)type;
- (NSDictionary *)extensions;
@end

@interface NDCChatMessageListViewController : UIViewController
- (id<AAChatSource>)dataSource;
- (id<AAThread>)thread;
- (UITableView *)tableView;
- (BOOL)shouldAllowUserInput;
@end

@interface NDCChatMessageBaseTableCell : UITableViewCell
- (NDCChatMessage *)message;
- (void)replyChatMessage:(id)sender;
- (void)showMoreActionSheet:(id)sender;
- (void)aa_swipe:(UISwipeGestureRecognizer *)gesture;
- (UIView *)avatarButton;
- (UIView *)bubbleBox;
- (UIView *)imageButton;
- (UIView *)bubbleOutlineView;
@end

typedef NDCChatMessageListViewController AAChat;
typedef NDCChatMessageBaseTableCell AACell;
typedef void (^AAAction)(void);
@interface AAChatButton : UIButton
@property(nonatomic,copy) AAAction action;
+ (instancetype)button:(NSString *)title action:(AAAction)action;
@end

static inline NSString *AAT(NSString *en, NSString *ru) {
  return [AALocalizationLanguage() isEqual:@"ru"] ? ru : en;
}
static inline NSString *AAStr(id value) {
  return [value isKindOfClass:NSString.class] ? value : @"";
}
static inline NSDictionary *AADict(id value) {
  return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
static inline NSArray *AAList(id value) {
  return [value isKindOfClass:NSArray.class] ? value : @[];
}

AAChat *AAParent(UIResponder *view);
id<AABuilder> AABuild(AAChat *chat, NDCChatMessage *message);
NSString *AAPath(AAChat *chat, NSString *suffix);
void AAChoice(UIAlertController *menu, NSString *title, AAAction action);
void AASheet(UIViewController *owner, UIAlertController *menu, UIView *anchor);
void AAError(UIViewController *owner, NSDictionary *response);
void AAImage(UIImageView *target, NSString *url);
void AAEditMessage(AAChat *chat, NDCChatMessage *message);
void AAPersonas(AAChat *chat);
void AACompose(AAChat *chat, NSDictionary *persona, BOOL spoiler);
void AAChooseMedia(AAChat *chat, BOOL once, BOOL spoiler);
void AASendAssets(AAChat *chat, NSArray<PHAsset *> *assets, BOOL once, BOOL spoiler);
// The stock picker the attachment button would have opened, for its camera, library and GIF screens.
@protocol AAStockPicker <NSObject>
- (void)setParentViewController:(UIViewController *)controller;
- (id)settings;
- (void)didClickCameraButton;
- (void)didClickPhotoLibraryButton;
- (void)didClickAddSearchGIFsButton;
- (void)didClickAddYouTubeButton;
@end
void AAOpenAttachments(AAChat *chat, id<AAStockPicker> stock);
void AAOpenOnce(AAChat *chat, NDCChatMessage *message);
void AAShowMedia(UIViewController *owner, NSURL *url, BOOL video);
void AAReactionPicker(AAChat *chat, NDCChatMessage *message);
void AAToggleReaction(AAChat *chat, NDCChatMessage *message, NSString *kind, NSString *value);
void AAReactionDetails(AAChat *chat, NDCChatMessage *message, NSDictionary *entry);
NSArray *AACurrentReactions(NDCChatMessage *message);
void AARememberTile(AAChat *chat, NSDictionary *message, NSDictionary *body);
void AARefreshAlbums(AAChat *chat);
void AASetReactions(AAChat *chat, NDCChatMessage *message, NSArray *entries);
void AAMessageMenu(AAChat *chat, AACell *cell);
// Visible message area in the cell's content view: the album grid or bubble.
CGRect AAFocusRect(AACell *cell);
void AAShowAlbum(UIViewController *owner, NSArray<NSDictionary *> *tiles, NSUInteger index);
void AASelect(AAChat *chat, NDCChatMessage *message);
void AARefreshCells(AAChat *chat);

BOOL AAOnceConsumed(NDCChatMessage *message);
