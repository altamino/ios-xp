#import "AAChatUI.h"

static NSString *AAReactionPath(AAChat *chat,NDCChatMessage *message) {
  return AAPath(chat,[NSString stringWithFormat:@"message/%@/reaction",message.messageID]);
}

void AAToggleReaction(AAChat *chat, NDCChatMessage *message, NSString *kind, NSString *value) {
  if (!value.length || !message.messageID.length) return;
  NSString *path = AAReactionPath(chat,message);
  id<AABuilder> builder = AABuild(chat,message);
  // Use the same selection the user sees. POST is idempotent for an existing key.
  NSString *remove = nil;
  for (NSDictionary *item in AACurrentReactions(message)) {
    if ([item[@"selected"] boolValue] && [item[@"kind"] isEqual:kind] && [item[@"value"] isEqual:value]) {
      remove = AAStr(item[@"key"]);
      break;
    }
  }
  id<AARequest> change;
  if (remove.length) {
    NSString *key = [remove stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    change = [builder DELETE:[path stringByAppendingFormat:@"/%@",key] query:nil];
  } else {
    change = [builder POST:path body:@{@"kind":kind,@"value":value}];
  }
  AARequestJSON(change,^(NSDictionary *result) {
    if ([result[@"reactionList"] isKindOfClass:NSArray.class]) AASetReactions(chat,message,result[@"reactionList"]);
    else AAError(chat,result);
  });
}

static void AAUsers(AAChat *chat,NDCChatMessage *message,NSDictionary *entry,NSInteger start) {
  NSString *path = [AAReactionPath(chat,message) stringByAppendingString:@"-users"];
  NSDictionary *query = @{@"key":entry[@"key"],@"start":@(start),@"size":@20};
  AARequestJSON([AABuild(chat,message) GET:path query:query],^(NSDictionary *result) {
    if (!result[@"userProfileList"]) { AAError(chat,result); return; }
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *user in AAList(result[@"userProfileList"])) [names addObject:AAStr(user[@"nickname"])];
    UIAlertController *list = [UIAlertController alertControllerWithTitle:AAT(@"Reactions",@"Реакции")
        message:[names componentsJoinedByString:@"\n"] preferredStyle:UIAlertControllerStyleAlert];
    if ([result[@"hasMore"] boolValue]) AAChoice(list,AAT(@"Next",@"Далее"),^{
      AAUsers(chat,message,entry,[result[@"nextStart"] integerValue]);
    });
    AAChoice(list,AALocalizedString(@"button.ok"),nil);
    [chat presentViewController:list animated:YES completion:nil];
  });
}

void AAReactionDetails(AAChat *chat,NDCChatMessage *message,NSDictionary *entry) {
  if (!entry[@"key"]) return;
  NSString *title = [entry[@"kind"] isEqual:@"emoji"] ? entry[@"value"] : AAT(@"Sticker",@"Стикер");
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(menu,[entry[@"selected"] boolValue] ? AAT(@"Remove reaction",@"Убрать реакцию") : AAT(@"React",@"Отреагировать"),^{
    AAToggleReaction(chat,message,entry[@"kind"],entry[@"value"]);
  });
  AAChoice(menu,AAT(@"See who reacted",@"Кто отреагировал"),^{ AAUsers(chat,message,entry,0); });
  AASheet(chat,menu,nil);
}

@interface AAReactionGrid : UICollectionViewController
@property(nonatomic,weak) AAChat *chat;
@property(nonatomic,strong) NDCChatMessage *message;
@property(nonatomic,copy) NSArray *emoji,*stickers;
@property(nonatomic,strong) UISegmentedControl *mode;
@end

@implementation AAReactionGrid
- (void)viewDidLoad {
  [super viewDidLoad];
  self.collectionView.backgroundColor = UIColor.systemBackgroundColor;
  [self.collectionView registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"reaction"];
  self.emoji = [@"❤️ 😂 🔥 😭 👍 👎 🥰 💀 👀 😍 😮 💜 😅 😎 🎉 🤣 😢 😡 🤔 😴 😳 😈 🥺 ✨ 💯 🙏 👏 💔 😱 🤯 🫶 🥳 😆 😋 🥲 🙃 🫡 🥹 🤝 🤍 🌹 🐱 🦋 🤗 🤡 🌈 😇 💕" componentsSeparatedByString:@" "];
  self.mode = [[UISegmentedControl alloc] initWithItems:@[AAT(@"Emoji",@"Эмодзи"),AAT(@"Stickers",@"Стикеры")]];
  self.mode.selectedSegmentIndex = 0;
  [self.mode addTarget:self action:@selector(updateMode) forControlEvents:UIControlEventValueChanged];
  self.navigationItem.titleView = self.mode;
  self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(close)];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(custom)];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)choose:(NSString *)value kind:(NSString *)kind {
  AAChat *chat = self.chat;
  NDCChatMessage *message = self.message;
  [self dismissViewControllerAnimated:YES completion:^{ AAToggleReaction(chat,message,kind,value); }];
}
- (void)custom {
  UIAlertController *dialog = [UIAlertController alertControllerWithTitle:AAT(@"Enter an emoji",@"Введите эмодзи") message:nil preferredStyle:UIAlertControllerStyleAlert];
  [dialog addTextFieldWithConfigurationHandler:nil];
  UITextField *field = dialog.textFields.firstObject;
  AAChoice(dialog,AALocalizedString(@"button.ok"),^{
    NSString *text = field.text;
    if (text.length) [self choose:[text substringWithRange:[text rangeOfComposedCharacterSequenceAtIndex:0]] kind:@"emoji"];
  });
  AASheet(self,dialog,nil);
}
- (void)updateMode {
  [self.collectionView reloadData];
  if (self.mode.selectedSegmentIndex==0 || self.stickers) return;
  NSDictionary *query = @{@"includeStickers":@"true",@"size":@100,@"type":@"my-active-collection"};
  AARequestJSON([AABuild(self.chat,self.message) GET:@"sticker-collection" query:query],^(NSDictionary *response) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *pack in AAList(response[@"stickerCollectionList"]))
      for (NSDictionary *s in AAList(pack[@"stickerList"]))
        if (AAStr(s[@"stickerId"]).length && AAStr(s[@"icon"]).length) [items addObject:s];
    self.stickers = items;
    [self.collectionView reloadData];
    if (!items.count && self.mode.selectedSegmentIndex)
      AANotice(self,AAT(@"No active stickers found.",@"Нет активных стикеров."));
  });
}
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
  return self.mode.selectedSegmentIndex ? self.stickers.count : self.emoji.count;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
  UICollectionViewCell *cell = [view dequeueReusableCellWithReuseIdentifier:@"reaction" forIndexPath:path];
  for (UIView *child in cell.contentView.subviews) [child removeFromSuperview];
  if (self.mode.selectedSegmentIndex) {
    UIImageView *image = [[UIImageView alloc] initWithFrame:cell.contentView.bounds];
    image.contentMode = UIViewContentModeScaleAspectFit;
    [cell.contentView addSubview:image];
    AAImage(image,self.stickers[path.item][@"icon"]);
  } else {
    UILabel *label = [[UILabel alloc] initWithFrame:cell.contentView.bounds];
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont systemFontOfSize:30];
    label.text = self.emoji[path.item];
    [cell.contentView addSubview:label];
  }
  return cell;
}
- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
  if (self.mode.selectedSegmentIndex) [self choose:self.stickers[path.item][@"stickerId"] kind:@"sticker"];
  else [self choose:self.emoji[path.item] kind:@"emoji"];
}
@end

void AAReactionPicker(AAChat *chat,NDCChatMessage *message) {
  UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
  layout.itemSize = CGSizeMake(50,50);
  layout.sectionInset = UIEdgeInsetsMake(16,16,16,16);
  AAReactionGrid *grid = [[AAReactionGrid alloc] initWithCollectionViewLayout:layout];
  grid.chat = chat; grid.message = message;
  [chat presentViewController:[[UINavigationController alloc] initWithRootViewController:grid] animated:YES completion:nil];
}
