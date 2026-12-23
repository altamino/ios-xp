#import "AAProfile.h"
#import "AAChatUI.h"
#import <objc/message.h>

// Adds the profile style pages to the two stock edit screens, as rows that look like their neighbours.

@protocol AAEditTable <NSObject>
- (void)dtk_registerViewModelViewClass:(Class)view reusableViewClass:(Class)reusable withReuseIdentifier:(NSString *)identifier;
- (BOOL)dtk_hasViewMappedForViewModel:(id)model;
@end

@protocol AAEditSource <NSObject>
- (NSArray *)items;
- (void)setItems:(NSArray *)items;
@end

@protocol AAEditSection <NSObject>
- (NSArray *)viewModels;
- (void)insertViewModel:(id)model atIndex:(NSUInteger)index;
@end

@protocol AAEditHandler <NSObject>
+ (id)eventHandlerWithBlock:(id)block;
@end

@interface UIView (AAEditRow)
- (id)dtk_viewModel;
- (void)dtk_updateBindings;
@end
@interface NSObject (AAEditRow)
- (void)setDtk_viewModelDidSelect:(id)handler;
- (void)setDtk_autodeselect:(BOOL)autodeselect;
@end
@interface UIColor (AAEditRow)
+ (UIColor *)contentTextColor;
@end

@interface NDCComposeUserProfileViewController : UIViewController
- (id<AAUserRef>)editedUser;
- (id<AAEditSource>)dataSource;
- (UITableView *)tableView;
- (id)backgroundStyleModel;
- (void)switchOnlineStatus:(id)sender;
@end

@interface NDCGlobalProfileEditViewController : UIViewController
- (UIView *)listView;
@end

@interface AAEditRowModel : NSObject
@property(nonatomic) AAProfilePage page;
@property(nonatomic) BOOL global;
@end
@implementation AAEditRowModel
@end

@interface AAEditRowView : UIView
@property(nonatomic,strong) UIImageView *icon, *arrow;
@property(nonatomic,strong) UILabel *title;
@end

@implementation AAEditRowView
+ (CGFloat)viewHeightForWidth:(CGFloat)width withViewModel:(id)model {
  Class stock = NSClassFromString([model isKindOfClass:AAEditRowModel.class] && ((AAEditRowModel *)model).global ?
      @"NDCGlobalProfileEditBackgroundView" : @"NDCBackgroundStyleCell");
  SEL measure = @selector(viewHeightForWidth:withViewModel:);
  CGFloat height = [stock respondsToSelector:measure] ?
      ((CGFloat (*)(Class, SEL, CGFloat, id))objc_msgSend)(stock, measure, width, nil) : 0;
  return height >= 36 && height <= 90 ? height : 50;
}
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    _icon = [UIImageView new];
    _icon.contentMode = UIViewContentModeCenter;
    _title = [UILabel new];
    _title.adjustsFontSizeToFitWidth = YES;
    _title.minimumScaleFactor = 0.8;
    _arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];
    _arrow.contentMode = UIViewContentModeCenter;
    [self addSubview:_icon]; [self addSubview:_title]; [self addSubview:_arrow];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
  }
  return self;
}
- (void)dtk_updateBindings {
  if ([UIView instancesRespondToSelector:@selector(dtk_updateBindings)]) [super dtk_updateBindings];
  [self fill];
}
- (void)fill {
  AAEditRowModel *model = [self respondsToSelector:@selector(dtk_viewModel)] ? [self dtk_viewModel] : nil;
  if (![model isKindOfClass:AAEditRowModel.class]) return;
  UIColor *ink = model.global ? UIColor.whiteColor :
      [UIColor respondsToSelector:@selector(contentTextColor)] ? UIColor.contentTextColor : UIColor.labelColor;
  self.title.text = AAProfilePageTitle(model.page);
  self.title.textColor = ink;
  self.title.font = [UIFont systemFontOfSize:16];
  self.title.textAlignment = model.global ? NSTextAlignmentNatural : NSTextAlignmentCenter;
  self.icon.image = [UIImage systemImageNamed:AAProfilePageSymbol(model.page)
      withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightRegular]];
  self.icon.tintColor = model.global ? ink : [ink colorWithAlphaComponent:0.7];
  self.arrow.tintColor = [ink colorWithAlphaComponent:0.4];
  self.arrow.hidden = !model.global;
  self.accessibilityLabel = self.title.text;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  [self fill];
  CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
  self.icon.frame = CGRectMake(12, 0, 30, h);
  self.title.frame = CGRectMake(54, 0, w - 108, h);
  self.arrow.frame = CGRectMake(w - 32, 0, 20, h);
  if (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
    for (UIView *view in @[self.icon, self.title, self.arrow]) {
      CGRect frame = view.frame;
      frame.origin.x = w - CGRectGetMaxX(frame);
      view.frame = frame;
    }
}
@end

// Rows for every page, or nil when this screen can't show them.
static NSArray *AAEditRows(UIViewController *owner, UIView *list, NSInteger scope, BOOL global) {
  Class<AAEditHandler> handler = NSClassFromString(@"DTKUIEventHandler");
  id<AAEditTable> table = (id<AAEditTable>)list;
  if (![(id)handler respondsToSelector:@selector(eventHandlerWithBlock:)] ||
      ![list respondsToSelector:@selector(dtk_registerViewModelViewClass:reusableViewClass:withReuseIdentifier:)] ||
      ![list respondsToSelector:@selector(dtk_hasViewMappedForViewModel:)] ||
      ![AAEditRowModel instancesRespondToSelector:@selector(setDtk_viewModelDidSelect:)] ||
      ![AAEditRowView instancesRespondToSelector:@selector(dtk_viewModel)]) return nil;
  // The app looks a row's view up under this name, built from the model's class.
  NSString *identifier = [@"DTKViewModelIDFromClassName." stringByAppendingString:NSStringFromClass(AAEditRowModel.class)];
  [table dtk_registerViewModelViewClass:AAEditRowView.class reusableViewClass:Nil withReuseIdentifier:identifier];
  if (![table dtk_hasViewMappedForViewModel:[AAEditRowModel new]]) {
    NSLog(@"[aa-xp] profile rows left out: the list doesn't know their view");
    return nil;
  }
  NSMutableArray *rows = [NSMutableArray array];
  __weak UIViewController *weakOwner = owner;
  for (NSNumber *value in @[@(AAPageEffect), @(AAPageName), @(AAPageBadge), @(AAPageBanner), @(AAPageCard)]) {
    AAProfilePage page = value.integerValue;
    AAEditRowModel *row = [AAEditRowModel new];
    row.page = page;
    row.global = global;
    if ([row respondsToSelector:@selector(setDtk_autodeselect:)]) [row setDtk_autodeselect:YES];
    [row setDtk_viewModelDidSelect:[(id)handler eventHandlerWithBlock:^{
      UIViewController *controller = weakOwner;
      [controller.view endEditing:YES];
      AAHaptic(AAHapticLight);
      AAOpenProfilePage(controller, scope, page);
    }]];
    [rows addObject:row];
  }
  return rows;
}

static BOOL AAEditsSelf(NDCComposeUserProfileViewController *controller) {
  NSString *uid = AAStr(controller.editedUser.userID);
  return uid.length && [uid isEqual:AACurrentUserID()] && controller.editedUser.ndcID > 0;
}

static void AAAddCommunityRows(NDCComposeUserProfileViewController *controller) {
  if (!controller.isViewLoaded || !AAEditsSelf(controller)) return;
  id<AAEditSource> source = controller.dataSource;
  id background = controller.backgroundStyleModel;
  if (!background || ![source respondsToSelector:@selector(items)] || ![source respondsToSelector:@selector(setItems:)]) return;
  NSMutableArray *groups = [source.items mutableCopy];
  for (NSUInteger i = 0; i < groups.count; i++) {
    NSArray *group = groups[i];
    if (![group isKindOfClass:NSArray.class] || [group indexOfObjectIdenticalTo:background] == NSNotFound) continue;
    for (id item in group) if ([item isKindOfClass:AAEditRowModel.class]) return;
    NSArray *rows = AAEditRows(controller, controller.tableView, controller.editedUser.ndcID, NO);
    if (!rows.count) return;
    groups[i] = [[group arrayByAddingObjectsFromArray:rows] mutableCopy];
    source.items = groups;
    [controller.tableView reloadData];
    return;
  }
}

%hook NDCComposeUserProfileViewController
- (void)createModel {
  %orig;
  AAAddCommunityRows(self);
}
- (void)viewDidLoad {
  %orig;
  AAAddCommunityRows(self);
}
// The mood bubble on the avatar.
- (void)switchOnlineStatus:(id)sender {
  if (!AAEditsSelf(self) || self.presentedViewController) { %orig; return; }
  void (^stock)(void) = ^{ %orig(sender); };
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  AAChoice(menu, AAT(@"Edit note", @"Изменить заметку"), ^{ AAOpenNoteEditor(self, self.editedUser.ndcID, nil); });
  AAChoice(menu, AAT(@"Mood and online status", @"Настроение и статус"), stock);
  AASheet(self, menu, [sender isKindOfClass:UIView.class] ? sender : nil);
}
%end

%hook NDCGlobalProfileEditViewController
- (id)makeGlobalProfileEditSection {
  id<AAEditSection> section = %orig;
  if (![section respondsToSelector:@selector(insertViewModel:atIndex:)] || ![section respondsToSelector:@selector(viewModels)]) return section;
  Class after = NSClassFromString(@"NDCGlobalProfileEditBackgroundViewModel");
  NSUInteger index = [section.viewModels indexOfObjectPassingTest:^BOOL(id model, NSUInteger i, BOOL *stop) {
    return after && [model isKindOfClass:after];
  }];
  if (index == NSNotFound) return section;
  for (id row in AAEditRows(self, self.listView, 0, YES)) [section insertViewModel:row atIndex:++index];
  return section;
}
%end
