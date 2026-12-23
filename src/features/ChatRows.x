#import "AAChatUI.h"
#import "AAProfile.h"
#import <objc/runtime.h>

static const NSTimeInterval AAHoldTime = 0.3;

@protocol AAItem <NSObject>
- (NDCChatMessage *)message;
- (BOOL)showsTimeStamp;
- (BOOL)showNickname;
- (UIEdgeInsets)imageInsets;
- (UIEdgeInsets)bubbleInsetsFromCellForWidth:(CGFloat)width;
@end

@interface NDCChatMessage (AATime)
- (NSDate *)createdTime;
@end

@interface NDCChatMessageTimeView : UIView
+ (CGFloat)heightForDate:(NSDate *)date withWidth:(CGFloat)width;
@end

@interface NDCChatMessageBubbleGenericTableCell : NDCChatMessageBaseTableCell
@end
@interface NDCChatMessageMediaBaseTableCell : NDCChatMessageBaseTableCell
@end
@interface NDCChatMessageBubbleMediaTableCell : NDCChatMessageMediaBaseTableCell
@end

@interface AAThreadUI : NSObject
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSCache *sentTiles;
@property(nonatomic,strong) NSMutableOrderedSet<NDCChatMessage *> *selection;
@property(nonatomic,strong) UIStackView *toolbar;
@property(nonatomic,strong) NSMutableSet *revealed;
@property(nonatomic) BOOL loading;
@property(nonatomic) NSUInteger revision;
@end
@implementation AAThreadUI
- (instancetype)init {
  if ((self = [super init])) _revealed = [NSMutableSet set];
  return self;
}
- (void)dealloc { [_timer invalidate]; }
@end

static char AAStateKey, AAReactionKey, AAGroupKey, AAControlsKey;
static AAThreadUI *AAState(AAChat *chat) {
  if (!chat) return nil;
  AAThreadUI *state = objc_getAssociatedObject(chat,&AAStateKey);
  if (!state) {
    state = [AAThreadUI new];
    objc_setAssociatedObject(chat,&AAStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  return state;
}

static BOOL AALive(NDCChatMessage *m) {
  return m.messageID.length && !m.isDeleted && !m.isHidden && m.type < 100;
}
NSArray *AACurrentReactions(NDCChatMessage *m) { return objc_getAssociatedObject(m,&AAReactionKey); }
static NSArray *AAGroup(NDCChatMessage *m) { return objc_getAssociatedObject(m,&AAGroupKey); }

// Android ChatAlbums layout: rows of up to three, 2 pt gaps, tile height clamped to 92–184.
static NSArray<NSValue *> *AAAlbumFrames(NSUInteger count, CGFloat width, CGFloat *height) {
  NSMutableArray *frames = [NSMutableArray array];
  NSUInteger rows = MAX(1, (count + 2) / 3), base = count / rows, extra = count % rows, index = 0;
  CGFloat y = 0, gap = 2;
  for (NSUInteger row = 0; row < rows; row++) {
    NSUInteger columns = base + (row < extra ? 1 : 0);
    CGFloat tile = floor((width - (columns - 1) * gap) / columns);
    CGFloat tall = MAX(92, MIN(184, round(tile * 0.94)));
    if (columns == 1) tall = MIN(220, round(width * 0.75));
    for (NSUInteger column = 0; column < columns && index < count; column++, index++) {
      CGFloat w = column + 1 == columns ? width - column * (tile + gap) : tile;
      [frames addObject:[NSValue valueWithCGRect:CGRectMake(column * (tile + gap), y, w, tall)]];
    }
    y += tall + gap;
  }
  if (height) *height = MAX(0, y - gap);
  return frames;
}

static CGFloat AAAlbumWidth(void) {
  return MIN(300, UIScreen.mainScreen.bounds.size.width - 104);
}

static CGFloat AAAlbumHeight(NSUInteger count) {
  CGFloat height = 0;
  AAAlbumFrames(count, AAAlbumWidth(), &height);
  return height + 22;
}

// The time above a message, when the app shows one there.
static CGFloat AATimeHeight(id<AAItem> item, CGFloat width) {
  if (![item respondsToSelector:@selector(showsTimeStamp)] || !item.showsTimeStamp) return 0;
  return [%c(NDCChatMessageTimeView) heightForDate:item.message.createdTime withWidth:width];
}

// What the app keeps free around the picture or bubble: time, name and margins.
static CGFloat AAAround(id<AAItem> item, CGFloat width) {
  if ([item respondsToSelector:@selector(bubbleInsetsFromCellForWidth:)]) {
    UIEdgeInsets insets = [item bubbleInsetsFromCellForWidth:width];
    return insets.top + insets.bottom;
  }
  UIEdgeInsets insets = [item respondsToSelector:@selector(imageInsets)] ? item.imageInsets : UIEdgeInsetsMake(8,0,8,0);
  CGFloat name = [item respondsToSelector:@selector(showNickname)] && item.showNickname ? 15 : 0;
  return AATimeHeight(item,width) + name + insets.top + insets.bottom;
}

static CGFloat AAHeight(UITableView *table, id<AAItem> item, CGFloat original) {
  if (![item respondsToSelector:@selector(message)]) return original;
  NDCChatMessage *m = item.message;
  NSArray *album = AAGroup(m);
  CGFloat width = table.bounds.size.width;
  // The time is outside the content view, so it stays when the rest of the row is hidden.
  if (album && !album.count) return MAX(0.01,AATimeHeight(item,width));
  if (album.count) original = ceil(AAAlbumHeight(album.count) + AAAround(item,width));
  return original + (AACurrentReactions(m).count ? 36 : 0);
}

static void AAResize(AAChat *chat) {
  UITableView *table = chat.tableView;
  if (!table.window || table.hasUncommittedUpdates) return;
  [UIView performWithoutAnimation:^{ [table beginUpdates]; [table endUpdates]; }];
}

void AARefreshCells(AAChat *chat) {
  for (UITableViewCell *cell in chat.tableView.visibleCells) [cell setNeedsLayout];
}

void AASetReactions(AAChat *chat,NDCChatMessage *m,NSArray *entries) {
  if (!chat || ![chat.dataSource.threadID isEqual:m.threadID]) return;
  AAState(chat).revision++;
  BOOL resize = (AACurrentReactions(m).count > 0) != (entries.count > 0);
  objc_setAssociatedObject(m,&AAReactionKey,entries,OBJC_ASSOCIATION_COPY_NONATOMIC);
  if (resize) AAResize(chat);
  AARefreshCells(chat);
}

// The native message store can rebuild rows without custom extensions.
void AARememberTile(AAChat *chat, NSDictionary *message, NSDictionary *body) {
  NSString *mid = AAStr(message[@"messageId"]), *uid = AAStr(message[@"uid"]);
  NSString *thread = AAStr(message[@"threadId"]), *url = AAStr(message[@"mediaValue"]);
  NSDictionary *ext = AADict(body[@"extensions"]);
  if (!mid.length || !uid.length || !url.length || ![thread isEqual:chat.dataSource.threadID] ||
      !ext[@"altaminoAlbum"]) return;
  AAThreadUI *state = AAState(chat);
  if (!state.sentTiles) {
    state.sentTiles = [NSCache new];
    state.sentTiles.countLimit = 100;
  }
  NSMutableDictionary *tile = [@{@"album":ext[@"altaminoAlbum"],@"url":url} mutableCopy];
  if (ext[@"altaminoSpoiler"]) tile[@"spoiler"] = @YES;
  if ([body[@"mediaType"] isEqual:@123]) tile[@"video"] = @YES;
  [state.sentTiles setObject:tile forKey:@[thread,uid,mid]];
}

static NSDictionary *AATileInfo(AAChat *chat, NDCChatMessage *m) {
  NSDictionary *info = AAExtras(m);
  if ((info[@"album"] && AAStr(info[@"url"]).length) || !m.threadID || !m.userID || !m.messageID) return info;
  return [AAState(chat).sentTiles objectForKey:@[m.threadID,m.userID,m.messageID]] ?: info;
}

// Native chat rows can include separators and other messages between uploads.
static BOOL AAGroupRows(AAChat *chat) {
  NSArray *items = AAList(chat.dataSource.items);
  NSMutableDictionary *albums = [NSMutableDictionary dictionary];
  NSMutableArray *candidates = [NSMutableArray array];
  for (id<AAItem> item in items) {
    if (![item respondsToSelector:@selector(message)]) continue;
    NDCChatMessage *m = item.message;
    NSDictionary *meta = AATileInfo(chat,m)[@"album"];
    if (!meta && !AAGroup(m)) continue;
    [candidates addObject:m];
    if (!AALive(m) || !m.userID.length || !AAStr(meta[@"id"]).length) continue;
    NSArray *key = @[m.userID,meta[@"id"]];
    if (!albums[key]) albums[key] = [NSMutableArray array];
    [albums[key] addObject:m];
  }

  NSMapTable *groups = [NSMapTable strongToStrongObjectsMapTable];
  for (NSArray *members in albums.allValues) {
    NSUInteger count = members.count;
    if (count<2 || count>10) continue;
    NSMutableIndexSet *seen = [NSMutableIndexSet indexSet];
    NSMutableSet *ids = [NSMutableSet set];
    NSMutableArray *tiles = [NSMutableArray array];
    for (NDCChatMessage *part in members) {
      NSDictionary *info = AATileInfo(chat,part);
      NSDictionary *meta = info[@"album"];
      if (![meta[@"size"] isEqual:@(count)] || ![meta[@"index"] isKindOfClass:NSNumber.class] ||
          !AAStr(info[@"url"]).length || [ids containsObject:part.messageID]) break;
      NSUInteger position = [meta[@"index"] unsignedIntegerValue];
      if (position>=count || [seen containsIndex:position]) break;
      [seen addIndex:position];
      [ids addObject:part.messageID];
      NSMutableDictionary *tile = [info mutableCopy];
      tile[@"messageID"] = part.messageID;
      [tiles addObject:tile];
    }
    if (tiles.count!=count) continue;
    [tiles sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
      return [a[@"album"][@"index"] compare:b[@"album"][@"index"]];
    }];
    for (NDCChatMessage *part in members)
      [groups setObject:part == members.firstObject ? tiles : @[] forKey:part];
  }

  BOOL changed = NO;
  for (NDCChatMessage *m in candidates) {
    NSArray *group = [groups objectForKey:m];
    NSArray *old = AAGroup(m);
    if (old == group || [old isEqual:group]) continue;
    objc_setAssociatedObject(m,&AAGroupKey,group,OBJC_ASSOCIATION_COPY_NONATOMIC);
    changed = YES;
  }
  return changed;
}

void AARefreshAlbums(AAChat *chat) {
  if (AAGroupRows(chat)) { AAResize(chat); AARefreshCells(chat); }
}

static void AAPoll(AAChat *chat) {
  if (!chat.viewIfLoaded.window ||
      UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
      !AABuild(chat,nil) || chat.tableView.dragging || chat.tableView.decelerating) return;
  AAThreadUI *state = AAState(chat);
  AARefreshAlbums(chat);
  if (chat.presentedViewController || state.loading) return;
  NSMutableDictionary *messages = [NSMutableDictionary dictionary];
  for (AACell *cell in chat.tableView.visibleCells) {
    if (![cell isKindOfClass:%c(NDCChatMessageBaseTableCell)]) continue;
    NDCChatMessage *m = cell.message;
    if (AALive(m) && (!AAGroup(m) || AAGroup(m).count)) messages[m.messageID] = m;
    if (messages.count==100) break;
  }
  if (!messages.count) return;
  state.loading = YES;
  NSUInteger revision = state.revision;
  NSString *thread = chat.dataSource.threadID;
  NSDictionary *query = @{@"messageIds":[messages.allKeys componentsJoinedByString:@","]};
  id<AABuilder> builder = AABuild(chat,messages.allValues.firstObject);
  __weak AAChat *weakChat = chat;
  AARequestJSON([builder GET:AAPath(chat,@"reaction-summary") query:query],^(NSDictionary *result) {
    state.loading = NO;
    AAChat *owner = weakChat;
    if (!owner.viewIfLoaded.window || revision!=state.revision || ![owner.dataSource.threadID isEqual:thread]) return;
    NSDictionary *summary = AADict(result[@"reactionSummary"]);
    BOOL resize = NO, changed = NO;
    for (NSString *key in messages) {
      NDCChatMessage *m = messages[key];
      NSArray *entries = summary[key];
      if (![entries isKindOfClass:NSArray.class] || [AAList(AACurrentReactions(m)) isEqual:entries]) continue;
      if ((AACurrentReactions(m).count > 0) != (entries.count > 0)) resize = YES;
      objc_setAssociatedObject(m,&AAReactionKey,entries,OBJC_ASSOCIATION_COPY_NONATOMIC);
      changed = YES;
    }
    if (resize) AAResize(owner);
    if (changed) AARefreshCells(owner);
  });
}

static void AAEndSelection(AAChat *chat,BOOL copy) {
  AAThreadUI *state = AAState(chat);
  if (copy) {
    NSMutableArray *lines = [NSMutableArray array];
    for (NDCChatMessage *m in state.selection)
      if (AALive(m) && m.content.length && !AAIsViewOnce(m)) [lines addObject:m.content];
    if (lines.count) UIPasteboard.generalPasteboard.string = [lines componentsJoinedByString:@"\n"];
    else AANotice(chat,AAT(@"No text selected.",@"Текст не выбран."));
  }
  [state.toolbar removeFromSuperview];
  state.toolbar = nil; state.selection = nil;
  AARefreshCells(chat);
}

static NSUInteger AASelected(AAThreadUI *state,NDCChatMessage *m) {
  return [state.selection.array indexOfObjectPassingTest:^BOOL(NDCChatMessage *other,NSUInteger i,BOOL *stop) {
    return [other.messageID isEqual:m.messageID];
  }];
}

void AASelect(AAChat *chat,NDCChatMessage *m) {
  AAThreadUI *state = AAState(chat);
  if (!state.selection) {
    [chat.view endEditing:YES];
    state.selection = [NSMutableOrderedSet orderedSet];
    __weak AAChat *weakChat = chat;
    UIButton *cancel = [AAChatButton button:AALocalizedString(@"button.cancel") action:^{ AAEndSelection(weakChat,NO); }];
    UIButton *copy = [AAChatButton button:@"" action:^{ AAEndSelection(weakChat,YES); }];
    UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[cancel,copy]];
    bar.backgroundColor = UIColor.secondarySystemBackgroundColor;
    bar.distribution = UIStackViewDistributionFillEqually;
    bar.layer.cornerRadius = 16;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [chat.view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
      [bar.centerXAnchor constraintEqualToAnchor:chat.view.centerXAnchor],
      [bar.bottomAnchor constraintEqualToAnchor:chat.view.safeAreaLayoutGuide.bottomAnchor constant:-8],
      [bar.widthAnchor constraintEqualToConstant:286],[bar.heightAnchor constraintEqualToConstant:50]]];
    state.toolbar = bar;
  }
  NSUInteger index = AASelected(state,m);
  if (index!=NSNotFound) [state.selection removeObjectAtIndex:index];
  else if (state.selection.count<100) [state.selection addObject:m];
  else { AANotice(chat,AAT(@"Select up to 100 messages.",@"Выберите до 100 сообщений.")); return; }
  UIButton *copy = (UIButton *)state.toolbar.arrangedSubviews.lastObject;
  [copy setTitle:[NSString stringWithFormat:AAT(@"Copy (%lu)",@"Копировать (%lu)"),(unsigned long)state.selection.count] forState:UIControlStateNormal];
  AARefreshCells(chat);
}

@interface AARowDecoration : NSObject
@property(nonatomic,copy) NSArray *signature;
@property(nonatomic,strong) NSMutableArray<UIView *> *views;
@property(nonatomic,strong) NSHashTable<UIView *> *covered;
@property(nonatomic) CGRect focus;
@end
@implementation AARowDecoration
- (void)clear {
  for (UIView *view in self.views) [view removeFromSuperview];
  for (UIView *view in self.covered) view.alpha = 1;
  self.views = nil;
  self.covered = nil;
}
@end

// The old decoration can outlive this call, so it is undone here and not when it goes away:
// otherwise it brings the native picture back after the new one has hidden it.
static void AASetRow(UIView *cell, AARowDecoration *row) {
  [(AARowDecoration *)objc_getAssociatedObject(cell,&AAControlsKey) clear];
  objc_setAssociatedObject(cell,&AAControlsKey,row,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

CGRect AAFocusRect(AACell *cell) {
  AARowDecoration *row = objc_getAssociatedObject(cell,&AAControlsKey);
  if (row && !CGRectIsEmpty(row.focus)) return row.focus;
  UIView *bubble = [cell respondsToSelector:@selector(imageButton)] ? cell.imageButton :
      ([cell respondsToSelector:@selector(bubbleBox)] ? cell.bubbleBox : nil);
  return bubble.window ? [bubble convertRect:bubble.bounds toView:cell.contentView] : CGRectZero;
}

static void AAAdd(AARowDecoration *row, UIView *parent,UIView *child,CGRect frame) {
  child.frame = frame;
  [parent addSubview:child];
  [row.views addObject:child];
}

static void AABlur(UIView *parent, NSString *key, AAChat *chat, AARowDecoration *row, CGRect frame) {
  if ([AAState(chat).revealed containsObject:key]) return;
  UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
      [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterialDark]];
  blur.layer.cornerRadius = 13;
  blur.clipsToBounds = YES;
  AAAdd(row,parent,blur,frame);
  __weak UIVisualEffectView *weakBlur = blur;
  __weak AAChat *weakChat = chat;
  UIButton *reveal = [AAChatButton button:AAT(@"Tap to reveal",@"Показать") action:^{
    [AAState(weakChat).revealed addObject:key];
    [UIView animateWithDuration:0.22 animations:^{ weakBlur.alpha = 0; }
        completion:^(BOOL finished) { [weakBlur removeFromSuperview]; }];
  }];
  reveal.titleLabel.adjustsFontSizeToFitWidth = YES;
  reveal.tintColor = UIColor.whiteColor;
  reveal.frame = blur.bounds;
  reveal.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [blur.contentView addSubview:reveal];
}

@interface AAAlbumGrid : UIView
@property(nonatomic,weak) AACell *cell;
@end
@implementation AAAlbumGrid
- (void)press:(UILongPressGestureRecognizer *)press {
  AACell *cell = self.cell;
  AAChat *chat = AAParent(cell);
  if (press.state == UIGestureRecognizerStateBegan && chat && cell) AAMessageMenu(chat,cell);
}
@end

static CGRect AAAlbum(AAChat *chat, AACell *cell, NSArray *tiles, UIView *parent, CGRect bubble, BOOL mine, AARowDecoration *row) {
  CGFloat width = AAAlbumWidth(), height = 0;
  NSArray *frames = AAAlbumFrames(tiles.count,width,&height);
  CGFloat x = mine ? CGRectGetMaxX(bubble) - width : CGRectGetMinX(bubble);
  x = MAX(4,MIN(x,parent.bounds.size.width-width-4));
  CGRect frame = CGRectMake(x,CGRectGetMinY(bubble),width,height);
  AAAlbumGrid *grid = [AAAlbumGrid new];
  grid.cell = cell;
  grid.layer.cornerRadius = 16;
  if (@available(iOS 13.0,*)) grid.layer.cornerCurve = kCACornerCurveContinuous;
  grid.clipsToBounds = YES;
  UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:grid action:@selector(press:)];
  hold.minimumPressDuration = AAHoldTime;
  [grid addGestureRecognizer:hold];
  AAAdd(row,parent,grid,frame);
  UILabel *caption = [UILabel new];
  caption.text = [NSString stringWithFormat:AAT(@"Album · %lu",@"Альбом · %lu"),(unsigned long)tiles.count];
  caption.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
  // Chats can have any wallpaper, so the text brings its own background.
  caption.textColor = UIColor.whiteColor;
  caption.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
  caption.textAlignment = NSTextAlignmentCenter;
  caption.layer.cornerRadius = 8;
  caption.clipsToBounds = YES;
  CGFloat label = ceil([caption sizeThatFits:CGSizeMake(CGFLOAT_MAX,16)].width) + 14;
  AAAdd(row,parent,caption,CGRectMake(mine ? CGRectGetMaxX(frame)-label : x,CGRectGetMaxY(frame)+4,label,16));
  __weak AAChat *weakChat = chat;
  NSArray *gallery = [tiles copy];
  [tiles enumerateObjectsUsingBlock:^(NSDictionary *tile,NSUInteger index,BOOL *stop) {
    CGRect rect = [frames[index] CGRectValue];
    BOOL video = [tile[@"video"] boolValue];
    AAChatButton *button = [AAChatButton button:@"" action:^{
      AAHaptic(AAHapticLight);
      AAShowAlbum(weakChat,gallery,index);
    }];
    button.backgroundColor = UIColor.tertiarySystemFillColor;
    button.frame = rect; button.clipsToBounds = YES;
    button.accessibilityLabel = [NSString stringWithFormat:AAT(@"%@ %lu of %lu",@"%@ %lu из %lu"),
        video ? AAT(@"Video",@"Видео") : AAT(@"Photo",@"Фото"),(unsigned long)index+1,(unsigned long)tiles.count];
    [grid addSubview:button];
    UIImageView *placeholder = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:video ? @"video" : @"photo"]];
    placeholder.tintColor = UIColor.tertiaryLabelColor;
    placeholder.center = CGPointMake(rect.size.width/2,rect.size.height/2);
    placeholder.userInteractionEnabled = NO;
    [button addSubview:placeholder];
    if (!video) {
      UIImageView *photo = [[UIImageView alloc] initWithFrame:button.bounds];
      photo.contentMode = UIViewContentModeScaleAspectFill;
      photo.userInteractionEnabled = NO;
      [button addSubview:photo];
      AAImage(photo,tile[@"url"]);
    } else {
      UIView *disc = [[UIView alloc] initWithFrame:CGRectMake(0,0,44,44)];
      disc.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
      disc.layer.cornerRadius = 22;
      disc.userInteractionEnabled = NO;
      disc.center = placeholder.center;
      UIImageView *play = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.fill"]];
      play.tintColor = UIColor.whiteColor;
      play.center = CGPointMake(23,22);
      [disc addSubview:play];
      [button addSubview:disc];
    }
    if (tile[@"spoiler"]) {
      CGRect inParent = [grid convertRect:rect toView:parent];
      AABlur(parent,tile[@"messageID"],chat,row,inParent);
    }
  }];
  return CGRectUnion(frame,CGRectMake(x,CGRectGetMaxY(frame),width,22));
}

static void AADecorate(AACell *cell) {
  AAChat *chat = AAParent(cell);
  NDCChatMessage *m = cell.message;
  AARowDecoration *old = objc_getAssociatedObject(cell,&AAControlsKey);
  if (!chat || !AALive(m) || ![m.threadID isEqual:chat.dataSource.threadID]) {
    if (old) {
      cell.contentView.hidden = NO;
      AASetRow(cell,nil);
    }
    return;
  }
  AAThreadUI *state = AAState(chat);
  UIView *host = cell.contentView;
  UIView *bubble = [cell respondsToSelector:@selector(imageButton)] ? cell.imageButton :
      ([cell respondsToSelector:@selector(bubbleBox)] ? cell.bubbleBox : nil);
  CGRect rect = bubble ? [bubble convertRect:bubble.bounds toView:host] : host.bounds;
  NSDictionary *info = AAExtras(m);
  NSArray *album = AAGroup(m);
  NSArray *entries = AACurrentReactions(m);
  BOOL selecting = state.selection != nil;
  BOOL selected = selecting && AASelected(state,m)!=NSNotFound;
  BOOL collapsed = (album && !album.count);
  NSArray *signature = @[m,info,[NSValue valueWithCGRect:rect],[NSValue valueWithCGRect:host.bounds],
      album ?: @[],@(collapsed),@(AAOnceConsumed(m)),entries ?: @[],@(selecting),@(selected),@(state.revealed.count)];
  if (old.signature.firstObject == m && [old.signature isEqual:signature]) return;
  AARowDecoration *row = [AARowDecoration new];
  row.signature = signature;
  row.views = [NSMutableArray array];
  AASetRow(cell,row);
  __weak AAChat *weakChat = chat;
  if (collapsed) {
    host.hidden = YES;
    return;
  }
  host.hidden = NO;
  if (CGRectIsEmpty(rect)) return;
  NSString *icon = AAStr(info[@"persona"][@"icon"]);
  UIView *avatar = cell.avatarButton;
  if ([icon hasPrefix:@"https://media.altamino.top/"] && avatar && !avatar.hidden) {
    UIImageView *portrait = [UIImageView new];
    portrait.contentMode = UIViewContentModeScaleAspectFill;
    portrait.clipsToBounds = YES; portrait.layer.cornerRadius = avatar.bounds.size.width/2;
    portrait.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    AAAdd(row,avatar,portrait,avatar.bounds);
    AAImage(portrait,icon);
  }
  BOOL mine = [chat.dataSource.context.session.userID isEqual:m.userID];
  row.focus = rect;
  if (album.count) {
    row.focus = AAAlbum(chat,cell,album,host,rect,mine,row);
    // The album takes the place of the native picture and its outline.
    row.covered = [NSHashTable weakObjectsHashTable];
    if (bubble) [row.covered addObject:bubble];
    UIView *outline = [cell respondsToSelector:@selector(bubbleOutlineView)] ? cell.bubbleOutlineView : nil;
    if (outline) [row.covered addObject:outline];
    for (UIView *view in row.covered) view.alpha = 0;
  } else if (AAIsViewOnce(m)) {
    UIButton *open = [AAChatButton button:@"" action:^{ AAOpenOnce(weakChat,m); }];
    open.accessibilityLabel = AAT(@"Tap to view once",@"Открыть один раз");
    if (AAOnceConsumed(m)) {
      [open setTitle:AAT(@"Opened",@"Открыто") forState:UIControlStateNormal];
      open.backgroundColor = UIColor.secondarySystemBackgroundColor;
      open.layer.cornerRadius = 12;
      open.accessibilityLabel = open.currentTitle;
    }
    AAAdd(row,host,open,rect);
  } else if (info[@"spoiler"]) {
    AABlur(host,m.messageID,chat,row,rect);
  } else if (info[@"raw"]) {
    UIButton *reveal = [AAChatButton button:@"" action:^{
      NSString *full = [AAOriginalText(m) stringByReplacingOccurrencesOfString:@"||" withString:@""];
      AANotice(weakChat,full);
    }];
    reveal.accessibilityLabel = AAT(@"Reveal spoiler",@"Показать спойлер");
    AAAdd(row,host,reveal,rect);
  }
  if (entries.count) {
    UIScrollView *strip = [UIScrollView new];
    strip.showsHorizontalScrollIndicator = NO;
    strip.clipsToBounds = NO;
    CGFloat cursor = 0;
    NSMutableArray *chips = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
      if (![entry isKindOfClass:NSDictionary.class] || !AAStr(entry[@"key"]).length) continue;
      BOOL sticker = [entry[@"kind"] isEqual:@"sticker"], chosen = [entry[@"selected"] boolValue];
      NSString *count = [NSString stringWithFormat:@"%@",entry[@"count"] ?: @1];
      UIButton *chip = [AAChatButton button:@"" action:^{
        AAHaptic(AAHapticLight);
        AAToggleReaction(weakChat,m,entry[@"kind"],entry[@"value"]);
      }];
      UILabel *glyph = [UILabel new];
      glyph.text = sticker ? @"" : AAStr(entry[@"value"]);
      glyph.font = [UIFont systemFontOfSize:15];
      [glyph sizeToFit];
      UILabel *number = [UILabel new];
      number.text = count;
      number.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
      number.textColor = chosen ? UIColor.whiteColor : UIColor.labelColor;
      [number sizeToFit];
      CGFloat icon = sticker ? 20 : glyph.bounds.size.width;
      CGFloat width = 10 + icon + 4 + number.bounds.size.width + 10;
      chip.frame = CGRectMake(cursor,2,MAX(44,width),28);
      chip.backgroundColor = chosen ? AAHexColor(@"#2779B4") : UIColor.secondarySystemFillColor;
      chip.layer.cornerRadius = 14;
      chip.layer.borderWidth = 1;
      chip.layer.borderColor = (chosen ? AAHexColor(@"#84C6F0") : [UIColor.separatorColor colorWithAlphaComponent:0.4]).CGColor;
      CGFloat start = (chip.bounds.size.width - width)/2 + 10;
      if (sticker) {
        UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(start,4,20,20)];
        image.contentMode = UIViewContentModeScaleAspectFit;
        image.userInteractionEnabled = NO;
        [chip addSubview:image]; AAImage(image,entry[@"icon"]);
      } else {
        glyph.frame = CGRectMake(start,0,icon,28);
        [chip addSubview:glyph];
      }
      number.frame = CGRectMake(start+icon+4,0,number.bounds.size.width,28);
      [chip addSubview:number];
      chip.accessibilityLabel = [NSString stringWithFormat:@"%@, %@%@",sticker ? AAT(@"Sticker",@"Стикер") : AAStr(entry[@"value"]),count,
          chosen ? AAT(@", your reaction",@", ваша реакция") : @""];
      [chip addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:chip action:@selector(aa_details:)]];
      objc_setAssociatedObject(chip,&AAReactionKey,@[m,entry],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      [strip addSubview:chip];
      [chips addObject:chip];
      cursor += chip.bounds.size.width + 6;
    }
    CGFloat width = MIN(host.bounds.size.width-16,MAX(0,cursor-6));
    CGRect focus = row.focus;
    CGFloat x = mine ? CGRectGetMaxX(focus) - width : CGRectGetMinX(focus);
    x = MAX(8,MIN(x,host.bounds.size.width-width-8));
    AAAdd(row,host,strip,CGRectMake(x,MAX(0,host.bounds.size.height-34),width,32));
    strip.contentSize = CGSizeMake(MAX(0,cursor-6),32);
    if (mine && cursor - 6 > width) strip.contentOffset = CGPointMake(cursor - 6 - width,0);
  }
  if (selecting) {
    UIButton *toggle = [AAChatButton button:selected ? @"  ✓  " : @"  ○  " action:^{ AASelect(weakChat,m); }];
    toggle.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    toggle.titleLabel.font = [UIFont boldSystemFontOfSize:23];
    toggle.tintColor = UIColor.systemIndigoColor;
    toggle.backgroundColor = [UIColor.systemIndigoColor colorWithAlphaComponent:selected ? 0.26 : 0.04];
    AAAdd(row,host,toggle,host.bounds);
  }
}

%hook NDCChatMessageListViewController
- (void)viewDidAppear:(BOOL)animated {
  %orig;
  AAThreadUI *state = AAState(self);
  [state.timer invalidate];
  __weak AAChat *chat = self;
  state.timer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *timer) {
    if (!chat) { [timer invalidate]; return; }
    AAPoll(chat);
  }];
  dispatch_async(dispatch_get_main_queue(), ^{ AAPoll(chat); });
}
- (void)viewDidDisappear:(BOOL)animated {
  %orig;
  AAThreadUI *state = AAState(self);
  [state.timer invalidate]; state.timer = nil;
  [state.revealed removeAllObjects];
  AARefreshCells(self);
  if (state.selection) AAEndSelection(self,NO);
}
%end

// Amino's bubble long press uses the 0.5 s default; make the message menu open sooner.
static void AAQuickHold(UIView *view, NSInteger depth) {
  for (UIGestureRecognizer *gesture in view.gestureRecognizers)
    if ([gesture isKindOfClass:UILongPressGestureRecognizer.class] &&
        ((UILongPressGestureRecognizer *)gesture).minimumPressDuration > AAHoldTime)
      ((UILongPressGestureRecognizer *)gesture).minimumPressDuration = AAHoldTime;
  if (depth > 0) for (UIView *child in view.subviews) AAQuickHold(child, depth - 1);
}

%hook NDCChatMessageBaseTableCell
- (void)didMoveToWindow {
  %orig;
  if (self.window) AAQuickHold(self.contentView, 4);
}
- (void)didLongPressOnBubbleBox:(UILongPressGestureRecognizer *)press {
  AAChat *chat = AAParent(self);
  if (!chat || !AALive(self.message) || !AABuild(chat,self.message)) { %orig; return; }
  if (press.state == UIGestureRecognizerStateBegan) AAMessageMenu(chat,self);
}
- (void)prepareForReuse {
  if (objc_getAssociatedObject(self,&AAControlsKey)) {
    AASetRow(self,nil);
    self.contentView.hidden = NO;
  }
  %orig;
}
%end

%hook NDCChatMessageBubbleGenericTableCell
+ (CGFloat)tableView:(UITableView *)table rowHeightForObject:(id)item {
  CGFloat height = %orig;
  return AAHeight(table,item,height);
}
- (void)layoutSubviews {
  %orig;
  AADecorate(self);
}
%end

%hook NDCChatMessageMediaBaseTableCell
+ (CGFloat)tableView:(UITableView *)table rowHeightForObject:(id)item {
  CGFloat height = %orig;
  return AAHeight(table,item,height);
}
- (void)layoutSubviews {
  %orig;
  AADecorate(self);
}
%end

%hook NDCChatMessageBubbleMediaTableCell
- (void)layoutSubviews {
  %orig;
  AADecorate(self);
}
%end

@implementation UIButton (AAReactionDetails)
- (void)aa_details:(UILongPressGestureRecognizer *)press {
  if (press.state != UIGestureRecognizerStateBegan) return;
  NSArray *pair = objc_getAssociatedObject(self,&AAReactionKey);
  AAChat *chat = AAParent(self);
  if (pair.count != 2 || !chat) return;
  AAHaptic(AAHapticMedium);
  AAReactionDetails(chat,pair[0],pair[1]);
}
@end
