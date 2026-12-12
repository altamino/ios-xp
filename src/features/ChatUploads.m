#import "AAChatUI.h"
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

static char AAUploadKey;

API_AVAILABLE(ios(14.0))
@interface AAUpload : NSObject <PHPickerViewControllerDelegate>
@property(nonatomic,weak) AAChat *chat;
@property(nonatomic,strong) id<AABuilder> builder;
@property(nonatomic,copy) NSString *thread, *albumID;
@property(nonatomic,copy) NSArray<PHPickerResult *> *results;
@property(nonatomic) NSUInteger index;
@property(nonatomic) BOOL once, spoiler;
@property(nonatomic,strong) UIAlertController *progress;
@end

@implementation AAUpload
- (void)finish:(NSString *)error {
  AAChat *chat = self.chat;
  void (^done)(void) = ^{
    objc_setAssociatedObject(chat,&AAUploadKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (self.results.count>1 && [self.thread isEqual:chat.dataSource.threadID]) AARefreshAlbums(chat);
    if (error) AANotice(chat,error);
  };
  if (self.progress.presentingViewController) [self.progress dismissViewControllerAnimated:YES completion:done];
  else done();
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
  self.results = results;
  [picker dismissViewControllerAnimated:YES completion:^{
    if (!results.count) { [self finish:nil]; return; }
    NSString *title = self.once ? AAT(@"Send for one view?",@"Отправить для одного просмотра?") :
      [NSString stringWithFormat:AAT(@"Send %lu items?",@"Отправить файлов: %lu?"),(unsigned long)results.count];
    NSString *note = self.once ? AAT(@"Photo up to 4 MB or video up to 6 MB. Recipients can still capture the screen.",
        @"Фото до 4 МБ или видео до 6 МБ. Получатели могут сделать снимок экрана.") :
      (self.spoiler ? AAT(@"Hidden until tapped",@"Скрыто до нажатия") : AAT(@"Visible to the chat",@"Видно всем участникам"));
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:title message:note preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.cancel") style:UIAlertActionStyleCancel
        handler:^(UIAlertAction *a) { [self finish:nil]; }]];
    AAChoice(confirm,AAT(@"Send",@"Отправить"),^{
      self.progress = [UIAlertController alertControllerWithTitle:AAT(@"Sending…",@"Отправка…") message:@" " preferredStyle:UIAlertControllerStyleAlert];
      [self.chat presentViewController:self.progress animated:YES completion:^{ [self next]; }];
    });
    [self.chat presentViewController:confirm animated:YES completion:nil];
  }];
}
- (void)next {
  if (self.index >= self.results.count || ![self.thread isEqual:self.chat.dataSource.threadID]) {
    [self finish:nil]; return;
  }
  self.progress.message = [NSString stringWithFormat:@"%lu / %lu",(unsigned long)self.index+1,(unsigned long)self.results.count];
  NSItemProvider *provider = self.results[self.index].itemProvider;
  BOOL video = [provider hasItemConformingToTypeIdentifier:@"public.movie"];
  [provider loadFileRepresentationForTypeIdentifier:video ? @"public.movie" : @"public.image"
      completionHandler:^(NSURL *file, NSError *error) {
    @autoreleasepool {
      NSNumber *length = nil;
      [file getResourceValue:&length forKey:NSURLFileSizeKey error:nil];
      NSUInteger limit = (self.once ? (video ? 6 : 4) : 20)*1024*1024;
      NSData *data = nil;
      if (video && length.unsignedLongLongValue <= limit && file) data = [NSData dataWithContentsOfURL:file];
      if (!video && file) {
        UIImage *image = [UIImage imageWithContentsOfFile:file.path];
        if (image) {
          CGFloat edge = MAX(image.size.width,image.size.height);
          if (edge>2560) {
            CGSize size = CGSizeMake(image.size.width*2560/edge,image.size.height*2560/edge);
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
            format.scale = 1;
            UIImage *original = image;
            image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
              [original drawInRect:(CGRect){CGPointZero,size}];
            }];
          }
          data = UIImageJPEGRepresentation(image,0.86);
          if (data.length>limit) data = UIImageJPEGRepresentation(image,0.62);
        }
      }
      dispatch_async(dispatch_get_main_queue(), ^{
        if (!data.length || data.length>limit) {
          [self finish:AAT(@"File unreadable or too large. Use a smaller photo or MP4.",
              @"Файл слишком большой или недоступен. Выберите фото или MP4 меньшего размера.")];
        } else [self send:data video:video];
      });
    }
  }];
}
- (void)post:(NSDictionary *)body {
  NSString *path = AAPath(self.chat,self.once ? @"view-once" : @"message");
  AAPost(self.builder,path,body,^(NSDictionary *response) {
    if (!AADict(response[@"message"]).count && !response[@"viewOnceId"]) {
      NSString *error = AAStr(response[@"api:message"]);
      [self finish:error.length ? error : AAT(@"Upload failed. Check the chat before retrying.",
          @"Ошибка отправки. Проверьте чат перед повторной попыткой.")];
      return;
    }
    if (self.results.count>1) AARememberTile(self.chat,AADict(response[@"message"]),body);
    self.index++;
    [self next];
  });
}
- (void)send:(NSData *)data video:(BOOL)video {
  if (![self.thread isEqual:self.chat.dataSource.threadID]) { [self finish:nil]; return; }
  NSNumber *ref = @(1+arc4random_uniform(INT32_MAX-1));
  if (self.once) {
    [self post:@{@"data":[data base64EncodedStringWithOptions:0],@"video":@(video),@"clientRefId":ref}];
    return;
  }
  NSMutableDictionary *ext = [NSMutableDictionary dictionary];
  if (self.spoiler) ext[@"altaminoSpoiler"] = @YES;
  if (self.results.count>1) ext[@"altaminoAlbum"] = @{@"id":self.albumID,@"index":@(self.index),@"size":@(self.results.count)};
  NSMutableDictionary *body = [@{@"type":video ? @4 : @0,@"mediaType":video ? @123 : @100,
      @"extensions":ext,@"clientRefId":ref} mutableCopy];
  if (!video) {
    body[@"mediaUploadValue"] = [data base64EncodedStringWithOptions:0];
    [self post:body]; return;
  }
  NSString *boundary = NSUUID.UUID.UUIDString;
  NSString *header = [NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"video\"; filename=\"video.mp4\"\r\nContent-Type: video/mp4\r\n\r\n",boundary];
  NSMutableData *multipart = [[header dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
  [multipart appendData:data];
  [multipart appendData:[[NSString stringWithFormat:@"\r\n--%@--\r\n",boundary] dataUsingEncoding:NSUTF8StringEncoding]];
  NSString *type = [@"multipart/form-data; boundary=" stringByAppendingString:boundary];
  AARequestJSON([self.builder POST:@"media/upload" query:nil data:multipart contentType:type],^(NSDictionary *response) {
    if (!AAStr(response[@"mediaValue"]).length) {
      [self finish:AAT(@"Couldn’t upload video. Try a short MP4.",@"Не удалось загрузить видео. Попробуйте короткий MP4.")];
      return;
    }
    body[@"mediaValue"] = response[@"mediaValue"];
    [self post:body];
  });
}
@end

void AAChooseMedia(AAChat *chat, BOOL once, BOOL spoiler) {
  if (@available(iOS 14.0,*)) {
    if (objc_getAssociatedObject(chat,&AAUploadKey)) return;
    AAUpload *upload = [AAUpload new];
    upload.chat = chat; upload.builder = AABuild(chat,nil);
    upload.thread = chat.dataSource.threadID;
    upload.once = once; upload.spoiler = spoiler;
    upload.albumID = NSUUID.UUID.UUIDString.lowercaseString;
    objc_setAssociatedObject(chat,&AAUploadKey,upload,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    PHPickerConfiguration *config = [PHPickerConfiguration new];
    config.selectionLimit = once ? 1 : 10;
    config.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter,PHPickerFilter.videosFilter]];
    config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCompatible;
    if (@available(iOS 15.0,*)) config.selection = PHPickerConfigurationSelectionOrdered;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = upload;
    [chat presentViewController:picker animated:YES completion:nil];
  } else AANotice(chat,AAT(@"Requires iOS 14.",@"Требуется iOS 14."));
}
