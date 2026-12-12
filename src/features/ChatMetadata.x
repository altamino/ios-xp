#import "AAChatUI.h"
#import <objc/runtime.h>

@interface NDCMedia : NSObject
+ (instancetype)imageMediaWithURL:(NSString *)url;
@end

static char AADataKey;

NSDictionary *AAExtras(NDCChatMessage *message) {
  return objc_getAssociatedObject(message, &AADataKey) ?: @{};
}
BOOL AAIsEdited(NDCChatMessage *message) { return [AAExtras(message)[@"edited"] isEqual:@YES]; }
NSNumber *AACommunityScope(NDCChatMessage *message) { return AAExtras(message)[@"scope"]; }
BOOL AAIsViewOnce(NDCChatMessage *message) { return AAExtras(message)[@"once"] != nil; }
NSString *AAOriginalText(NDCChatMessage *message) { return AAExtras(message)[@"raw"] ?: message.content; }
BOOL AAHasSpoiler(NDCChatMessage *message) {
  return AAExtras(message)[@"raw"] || [AAExtras(message)[@"spoiler"] isEqual:@YES];
}

NSString *AASpoilerPreview(NSString *text) {
  if (!text.length || ![text containsString:@"||"]) return text;
  static NSRegularExpression *pattern;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    pattern = [NSRegularExpression regularExpressionWithPattern:@"[|][|].*?[|][|]"
        options:NSRegularExpressionDotMatchesLineSeparators error:nil];
  });
  return [pattern stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0,text.length)
      withTemplate:AAT(@"[Spoiler]",@"[Спойлер]")];
}

// Redact before native previews, accessibility and reply models see the text.
%hook NDCChatMessage
- (void)setValuesFromDict:(NSDictionary *)dict {
  if (![dict isKindOfClass:NSDictionary.class]) { %orig; return; }
  NSMutableDictionary *info = [AAExtras(self) mutableCopy];
  NSDictionary *ext = AADict(dict[@"extensions"]);
  if (dict[@"extensions"]) {
    info[@"spoiler"] = [ext[@"altaminoSpoiler"] isEqual:@YES] ? @YES : nil;
    info[@"album"] = AADict(ext[@"altaminoAlbum"]).count ? ext[@"altaminoAlbum"] : nil;
    info[@"persona"] = AAStr(AADict(ext[@"altaminoPersona"])[@"name"]).length ? ext[@"altaminoPersona"] : nil;
    info[@"once"] = AAStr(AADict(ext[@"viewOnce"])[@"id"]).length ? ext[@"viewOnce"] : nil;
  }
  if (dict[@"isEdited"]) info[@"edited"] = [dict[@"isEdited"] isEqual:@YES] ? @YES : nil;
  if ([dict[@"ndcId"] isKindOfClass:NSNumber.class]) info[@"scope"] = dict[@"ndcId"];
  if (dict[@"mediaValue"]) info[@"url"] = AAStr(dict[@"mediaValue"]);
  if (dict[@"mediaType"]) info[@"video"] = [@[@102,@123] containsObject:dict[@"mediaType"]] ? @YES : nil;
  NSString *text = AAStr(dict[@"content"]);
  NSString *preview = AASpoilerPreview(text);
  if (dict[@"content"]) info[@"raw"] = [text isEqual:preview] ? nil : text;
  if (info[@"once"] || info[@"raw"]) {
    NSMutableDictionary *safe = [dict mutableCopy];
    safe[@"content"] = info[@"once"] ? AAT(@"① View once", @"① Однократный просмотр") : preview;
    if (info[@"once"] && [info[@"once"][@"hasCaption"] isEqual:@YES] && preview.length)
      safe[@"content"] = [safe[@"content"] stringByAppendingFormat:@"\n%@",preview];
    dict = safe;
  }
  objc_setAssociatedObject(self, &AADataKey, [info copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  %orig(dict);
}

- (id)copyWithZone:(NSZone *)zone {
  id copy = %orig;
  NSDictionary *info = objc_getAssociatedObject(self,&AADataKey);
  if (copy && info) objc_setAssociatedObject(copy,&AADataKey,info,OBJC_ASSOCIATION_COPY_NONATOMIC);
  return copy;
}

- (NSString *)displayUserName {
  NSString *name = AAStr(AAExtras(self)[@"persona"][@"name"]);
  if (name.length && !self.isHidden && !self.isDeleted) return [@"🎭 " stringByAppendingString:name];
  return %orig;
}

- (id)displayUserIcon {
  NSString *url = AAStr(AAExtras(self)[@"persona"][@"icon"]);
  if ([url hasPrefix:@"https://media.altamino.top/"] && !self.isHidden && !self.isDeleted) {
    id icon = [%c(NDCMedia) imageMediaWithURL:url];
    if (icon) return icon;
  }
  return %orig;
}

- (NSArray *)previewMediaList {
  if (AAIsViewOnce(self) || AAExtras(self)[@"spoiler"]) return nil;
  return %orig;
}

- (NSString *)previewBody {
  id body = %orig;
  return [body isKindOfClass:NSString.class] ? AASpoilerPreview(body) : body;
}
%end
