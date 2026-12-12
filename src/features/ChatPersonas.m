#import "AAChatUI.h"

static BOOL AACanRoleplay(AAChat *chat) {
  id<AAThread> thread = chat.thread;
  return thread && (thread.type == 0 || [AADict(thread.extensions)[@"altaminoRpgMode"] isEqual:@YES]);
}

@interface AAWriter : UIViewController
@property(nonatomic,weak) AAChat *chat;
@property(nonatomic,copy) NSDictionary *persona;
@property(nonatomic) BOOL spoiler;
@property(nonatomic,strong) UITextView *input;
@end

@implementation AAWriter
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.systemBackgroundColor;
  self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
  self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:AAT(@"Send",@"Отправить") style:UIBarButtonItemStyleDone target:self action:@selector(send)];
  UITextView *text = [[UITextView alloc] initWithFrame:self.view.bounds];
  text.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  text.textContainerInset = UIEdgeInsetsMake(22,15,25,15);
  text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
  [self.view addSubview:text];
  self.input = text;
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboard:)
      name:UIKeyboardWillChangeFrameNotification object:nil];
}
- (void)keyboard:(NSNotification *)note {
  CGRect end = [self.view convertRect:[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
  self.input.contentInset = UIEdgeInsetsMake(0,0,MAX(0,CGRectGetMaxY(self.view.bounds)-end.origin.y),0);
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self.input becomeFirstResponder]; }
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)send {
  NSString *text = [self.input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (!text.length || !self.chat) return;
  if (self.spoiler) {
    if ([text containsString:@"||"]) {
      AANotice(self,AAT(@"Remove || inside the spoiler.",@"Уберите || внутри спойлера.")); return;
    }
    text = [NSString stringWithFormat:@"||%@||",text];
  }
  NSMutableDictionary *ext = [NSMutableDictionary dictionary];
  if (self.persona) {
    if (!AACanRoleplay(self.chat) || [text hasPrefix:@"/"]) {
      AANotice(self,AAT(@"Use plain text in a DM or RPG chat.",@"Используйте обычный текст в ЛС или RPG-чате.")); return;
    }
    ext[@"altaminoPersona"] = @{@"personaId":self.persona[@"personaId"]};
  }
  self.navigationItem.rightBarButtonItem.enabled = NO;
  NSDictionary *body = @{@"content":text,@"extensions":ext,@"type":@0,
                         @"clientRefId":@(1+arc4random_uniform(INT32_MAX-1))};
  AAPost(AABuild(self.chat,nil),AAPath(self.chat,@"message"),body,^(NSDictionary *result) {
    self.navigationItem.rightBarButtonItem.enabled = YES;
    NSDictionary *sent = AADict(result[@"message"]);
    if (!sent.count) { AAError(self,result); return; }
    BOOL dropped = self.persona && !AADict(sent[@"extensions"])[@"altaminoPersona"];
    AAChat *chat = self.chat;
    [self dismissViewControllerAnimated:YES completion:^{
      if (dropped) AANotice(chat,AAT(@"Server sent this as your regular profile.",@"Сервер отправил сообщение от вашего профиля."));
    }];
  });
}
@end

void AACompose(AAChat *chat, NSDictionary *persona, BOOL spoiler) {
  AAWriter *writer = [AAWriter new];
  writer.chat = chat;
  writer.persona = persona;
  writer.spoiler = spoiler;
  writer.title = spoiler ? AAT(@"Spoiler",@"Спойлер") : [@"🎭 " stringByAppendingString:AAStr(persona[@"name"])];
  [chat presentViewController:[[UINavigationController alloc] initWithRootViewController:writer] animated:YES completion:nil];
}

static void AAEditPersona(AAChat *chat, NSDictionary *persona, NSNumber *scope) {
  UIAlertController *form = [UIAlertController alertControllerWithTitle:AAT(@"Persona",@"Персонаж")
      message:AAT(@"Use an Alt Amino media link for the avatar.",@"Для аватара укажите ссылку на медиа Alt Amino.")
      preferredStyle:UIAlertControllerStyleAlert];
  NSArray *keys = @[@"name",@"bio",@"icon"];
  NSArray *labels = @[AAT(@"Name",@"Имя"),AAT(@"Bio",@"Описание"),AAT(@"Avatar URL",@"Ссылка на аватар")];
  for (NSUInteger i=0;i<keys.count;i++) {
    [form addTextFieldWithConfigurationHandler:^(UITextField *field) {
      field.placeholder = labels[i]; field.text = AAStr(persona[keys[i]]);
      if (i==2) { field.keyboardType = UIKeyboardTypeURL; field.autocapitalizationType = UITextAutocapitalizationTypeNone; }
    }];
  }
  NSArray<UITextField *> *fields = form.textFields;
  AAChoice(form,AALocalizedString(@"button.save"), ^{
    NSString *path = persona ? [@"chat-persona/" stringByAppendingString:persona[@"personaId"]] : @"chat-persona";
    NSDictionary *body = @{@"name":fields[0].text ?: @"",@"bio":fields[1].text ?: @"",
        @"icon":fields[2].text ?: @"",@"ndcId":scope ?: @0,@"attributes":AAList(persona[@"attributes"])};
    AAPost(AABuild(chat,nil),path,body,^(NSDictionary *result) {
      if (result[@"persona"]) AAPersonas(chat); else AAError(chat,result);
    });
  });
  AASheet(chat,form,nil);
}

static void AAChoosePersona(AAChat *chat, NSDictionary *persona) {
  BOOL allowed = AACanRoleplay(chat);
  NSString *note = allowed ? AAT(@"Your real profile remains accessible. The server can fall back to it if the persona becomes unavailable.",
      @"Ваш профиль остаётся доступным. Если персонаж недоступен, сервер может отправить сообщение от вашего профиля.") :
      AAT(@"Sending requires a DM or RPG group.",@"Отправка доступна в ЛС или RPG-группах.");
  UIAlertController *menu = [UIAlertController alertControllerWithTitle:persona[@"name"] message:note preferredStyle:UIAlertControllerStyleActionSheet];
  if (allowed) AAChoice(menu,AAT(@"Write as this persona",@"Написать от персонажа"), ^{ AACompose(chat,persona,NO); });
  AAChoice(menu,AAT(@"Edit",@"Изменить"), ^{ AAEditPersona(chat,persona,persona[@"ndcId"]); });
  [menu addAction:[UIAlertAction actionWithTitle:AAT(@"Delete…",@"Удалить…") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:AAT(@"Delete persona?",@"Удалить персонажа?")
        message:persona[@"name"] preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:AAT(@"Delete",@"Удалить") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *item) {
      NSString *path = [@"chat-persona/" stringByAppendingString:persona[@"personaId"]];
      AARequestJSON([AABuild(chat,nil) DELETE:path query:nil],^(NSDictionary *response) {
        if (response[@"personaList"]) AAPersonas(chat); else AAError(chat,response);
      });
    }]];
    AASheet(chat,confirm,nil);
  }]];
  AASheet(chat,menu,nil);
}

void AAPersonas(AAChat *chat) {
  id<AABuilder> builder = AABuild(chat,nil);
  AARequestJSON([builder GET:@"chat-persona" query:nil],^(NSDictionary *result) {
    if (!result[@"personaList"]) { AAError(chat,result); return; }
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:AAT(@"Chat personas",@"Персонажи чата")
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *p in AAList(result[@"personaList"])) {
      if (!AAStr(p[@"personaId"]).length || !AAStr(p[@"name"]).length) continue;
      if ([p[@"ndcId"] integerValue] && [p[@"ndcId"] integerValue]!=builder.communityID) continue;
      AAChoice(menu,p[@"name"],^{ AAChoosePersona(chat,p); });
    }
    AAChoice(menu,AAT(@"+ Global persona",@"+ Общий персонаж"),^{ AAEditPersona(chat,nil,@0); });
    if (builder.communityID>0) AAChoice(menu,AAT(@"+ Community persona",@"+ Персонаж сообщества"),^{
      AAEditPersona(chat,nil,@(builder.communityID));
    });
    AASheet(chat,menu,nil);
  });
}
