#import "../features/AAProfile.h"

//
// Sticker packs showed up empty, or not at all, in the sticker panel.
//
// 1. The app lists packs without their stickers and loads those when a pack is
//    opened, but only if the pack came without a "stickerList". The server sends an
//    empty list instead, which the app takes for a loaded pack with nothing in it.
//    Every pack list goes through the same request, so it asks for the stickers too.
//    The server also stops at 20 packs unless told otherwise, and the app never asks
//    for a second page.
//
// 2. The panel only asks for packs once your profile in that community is loaded,
//    which happens when you open the community. Chats opened from the chats tab and
//    global chats were left with just the emoji.
//
static NSDictionary *AAPackQuery(NSString *path, NSDictionary *query) {
    if (![path isKindOfClass:NSString.class] || ![path.lastPathComponent isEqualToString:@"sticker-collection"]) return query;
    NSMutableDictionary *full = [NSMutableDictionary dictionaryWithDictionary:query ?: @{}];
    full[@"includeStickers"] = @"true";
    if (!full[@"size"]) full[@"size"] = @100;
    return full;
}

%hook NDCRequestBuilder

- (id)GET:(NSString *)path query:(NSDictionary *)query {
    return %orig(path, AAPackQuery(path, query));
}

%end

%hook NDCStickerGalleryViewController

- (BOOL)canShowStickerPacksInCurrentCommunity {
    return %orig || AACurrentUserID().length > 0;
}

%end
