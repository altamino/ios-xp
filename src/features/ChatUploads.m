#import "AAChatUI.h"
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

static char AAUploadKey;

// Shrinks a photo to what the server takes. GIFs go up as they are, or they'd stop moving.
static NSData *AAPhotoData(NSData *raw, NSUInteger limit, BOOL keepGIF) {
  if (keepGIF && raw.length > 4 && !memcmp(raw.bytes,"GIF8",4)) return raw;
  UIImage *image = raw.length ? [UIImage imageWithData:raw] : nil;
  if (!image) return nil;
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
  NSData *data = UIImageJPEGRepresentation(image,0.86);
  return data.length>limit ? UIImageJPEGRepresentation(image,0.62) : data;
}

// A photo or video to send: from the system picker or straight from the photo library.
@interface AAUploadItem : NSObject
@property(nonatomic,strong) NSItemProvider *provider;
@property(nonatomic,strong) PHAsset *asset;
@end

@implementation AAUploadItem
- (void)load:(BOOL)once done:(void (^)(NSData *data, BOOL video))done {
  BOOL video = self.asset ? self.asset.mediaType == PHAssetMediaTypeVideo : [self.provider hasItemConformingToTypeIdentifier:@"public.movie"];
  NSUInteger limit = (once ? (video ? 6 : 4) : 20)*1024*1024;
  void (^finish)(NSData *) = ^(NSData *data) {
    dispatch_async(dispatch_get_main_queue(), ^{ done(data.length<=limit ? data : nil,video); });
  };
  if (self.asset && video) {
    [self export:once ? @[AVAssetExportPreset960x540,AVAssetExportPreset640x480] : @[AVAssetExportPreset1280x720,AVAssetExportPreset960x540]
        limit:limit done:finish];
  } else if (self.asset) {
    PHImageRequestOptions *options = [PHImageRequestOptions new];
    options.networkAccessAllowed = YES;
    options.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
    [PHImageManager.defaultManager requestImageDataAndOrientationForAsset:self.asset options:options
        resultHandler:^(NSData *data, NSString *type, CGImagePropertyOrientation orientation, NSDictionary *info) {
      dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        @autoreleasepool { finish(AAPhotoData(data,limit,!once)); }
      });
    }];
  } else {
    [self.provider loadFileRepresentationForTypeIdentifier:video ? @"public.movie" : @"public.image"
        completionHandler:^(NSURL *file, NSError *error) {
      @autoreleasepool {
        NSNumber *length = nil;
        [file getResourceValue:&length forKey:NSURLFileSizeKey error:nil];
        if (!file || (video && length.unsignedLongLongValue > limit)) { finish(nil); return; }
        NSData *data = [NSData dataWithContentsOfURL:file];
        finish(video ? data : AAPhotoData(data,limit,!once));
      }
    }];
  }
}
// Tries each size in turn until the video fits.
- (void)export:(NSArray<NSString *> *)presets limit:(NSUInteger)limit done:(void (^)(NSData *))done {
  if (!presets.count) { done(nil); return; }
  PHVideoRequestOptions *options = [PHVideoRequestOptions new];
  options.networkAccessAllowed = YES;
  [PHImageManager.defaultManager requestExportSessionForVideo:self.asset options:options exportPreset:presets.firstObject
      resultHandler:^(AVAssetExportSession *session, NSDictionary *info) {
    if (!session) { done(nil); return; }
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mp4"]]];
    session.outputURL = file;
    session.outputFileType = AVFileTypeMPEG4;
    session.shouldOptimizeForNetworkUse = YES;
    [session exportAsynchronouslyWithCompletionHandler:^{
      NSNumber *length = nil;
      BOOL ready = session.status == AVAssetExportSessionStatusCompleted;
      [file getResourceValue:&length forKey:NSURLFileSizeKey error:nil];
      BOOL fits = length.unsignedLongLongValue <= limit;
      NSData *data = ready && fits ? [NSData dataWithContentsOfURL:file] : nil;
      [NSFileManager.defaultManager removeItemAtURL:file error:nil];
      if (ready && !fits) [self export:[presets subarrayWithRange:NSMakeRange(1,presets.count-1)] limit:limit done:done];
      else done(data);
    }];
  }];
}
@end

@interface AAUpload : NSObject
@property(nonatomic,weak) AAChat *chat;
@property(nonatomic,strong) id<AABuilder> builder;
@property(nonatomic,copy) NSString *thread, *albumID;
@property(nonatomic,copy) NSArray<AAUploadItem *> *items;
@property(nonatomic) NSUInteger index;
@property(nonatomic) BOOL once, spoiler;
@property(nonatomic,strong) UIAlertController *progress;
@end

@implementation AAUpload
// One upload at a time per chat; nil while another is running.
+ (instancetype)uploadFor:(AAChat *)chat once:(BOOL)once spoiler:(BOOL)spoiler {
  if (!chat || objc_getAssociatedObject(chat,&AAUploadKey)) return nil;
  AAUpload *upload = [self new];
  upload.chat = chat; upload.builder = AABuild(chat,nil);
  upload.thread = chat.dataSource.threadID;
  upload.once = once; upload.spoiler = spoiler;
  upload.albumID = NSUUID.UUID.UUIDString.lowercaseString;
  objc_setAssociatedObject(chat,&AAUploadKey,upload,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return upload;
}
- (void)finish:(NSString *)error {
  AAChat *chat = self.chat;
  void (^done)(void) = ^{
    objc_setAssociatedObject(chat,&AAUploadKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (self.items.count>1 && [self.thread isEqual:chat.dataSource.threadID]) AARefreshAlbums(chat);
    if (error) AANotice(chat,error);
  };
  if (self.progress.presentingViewController) [self.progress dismissViewControllerAnimated:YES completion:done];
  else done();
}
- (void)start {
  self.progress = [UIAlertController alertControllerWithTitle:AAT(@"Sending…",@"Отправка…") message:@" " preferredStyle:UIAlertControllerStyleAlert];
  [self.chat presentViewController:self.progress animated:YES completion:^{ [self next]; }];
}
- (void)next {
  if (self.index >= self.items.count || ![self.thread isEqual:self.chat.dataSource.threadID]) {
    [self finish:nil]; return;
  }
  self.progress.message = [NSString stringWithFormat:@"%lu / %lu",(unsigned long)self.index+1,(unsigned long)self.items.count];
  [self.items[self.index] load:self.once done:^(NSData *data, BOOL video) {
    if (data.length) [self send:data video:video];
    else [self finish:AAT(@"File unreadable or too large. Use a smaller photo or a shorter video.",
        @"Файл слишком большой или недоступен. Выберите фото меньше или видео короче.")];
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
    if (self.items.count>1) AARememberTile(self.chat,AADict(response[@"message"]),body);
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
  if (self.items.count>1) ext[@"altaminoAlbum"] = @{@"id":self.albumID,@"index":@(self.index),@"size":@(self.items.count)};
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

API_AVAILABLE(ios(14.0))
@interface AAUploadPicker : NSObject <PHPickerViewControllerDelegate>
@property(nonatomic,strong) AAUpload *upload;
@end

@implementation AAUploadPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
  NSMutableArray *items = [NSMutableArray array];
  for (PHPickerResult *result in results) {
    AAUploadItem *item = [AAUploadItem new];
    item.provider = result.itemProvider;
    [items addObject:item];
  }
  AAUpload *upload = self.upload;
  upload.items = items;
  [picker dismissViewControllerAnimated:YES completion:^{
    if (!results.count) { [upload finish:nil]; return; }
    NSString *title = upload.once ? AAT(@"Send for one view?",@"Отправить для одного просмотра?") :
      [NSString stringWithFormat:AAT(@"Send %lu items?",@"Отправить файлов: %lu?"),(unsigned long)results.count];
    NSString *note = upload.once ? AAT(@"Photo up to 4 MB or video up to 6 MB. Recipients can still capture the screen.",
        @"Фото до 4 МБ или видео до 6 МБ. Получатели могут сделать снимок экрана.") :
      (upload.spoiler ? AAT(@"Hidden until tapped",@"Скрыто до нажатия") : AAT(@"Visible to the chat",@"Видно всем участникам"));
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:title message:note preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.cancel") style:UIAlertActionStyleCancel
        handler:^(UIAlertAction *a) { [upload finish:nil]; }]];
    AAChoice(confirm,AAT(@"Send",@"Отправить"),^{ [upload start]; });
    [upload.chat presentViewController:confirm animated:YES completion:nil];
  }];
}
@end

void AASendAssets(AAChat *chat, NSArray<PHAsset *> *assets, BOOL once, BOOL spoiler) {
  AAUpload *upload = assets.count ? [AAUpload uploadFor:chat once:once spoiler:spoiler] : nil;
  if (!upload) return;
  NSMutableArray *items = [NSMutableArray array];
  for (PHAsset *asset in assets) {
    AAUploadItem *item = [AAUploadItem new];
    item.asset = asset;
    [items addObject:item];
  }
  upload.items = items;
  [upload start];
}

void AAChooseMedia(AAChat *chat, BOOL once, BOOL spoiler) {
  if (@available(iOS 14.0,*)) {
    AAUpload *upload = [AAUpload uploadFor:chat once:once spoiler:spoiler];
    if (!upload) return;
    PHPickerConfiguration *config = [PHPickerConfiguration new];
    config.selectionLimit = once ? 1 : 10;
    config.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter,PHPickerFilter.videosFilter]];
    config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCompatible;
    if (@available(iOS 15.0,*)) config.selection = PHPickerConfigurationSelectionOrdered;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    AAUploadPicker *helper = [AAUploadPicker new];
    helper.upload = upload;
    picker.delegate = helper;
    objc_setAssociatedObject(picker,&AAUploadKey,helper,OBJC_ASSOCIATION_RETAIN_NONATOMIC); // delegates are weak
    [chat presentViewController:picker animated:YES completion:nil];
  } else AANotice(chat,AAT(@"Requires iOS 14.",@"Требуется iOS 14."));
}
