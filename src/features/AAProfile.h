#import <UIKit/UIKit.h>
#import "AARequests.h"

@protocol AAMediaRef <NSObject>
- (NSURL *)mediaURL;
@end

@protocol AAUserRef <NSObject>
- (NSString *)userID;
- (NSInteger)ndcID;
- (NSString *)userNickname;
- (NSDictionary *)extensions;
- (id<AAMediaRef>)userIcon;
@end

typedef NS_ENUM(NSInteger, AAHapticKind) {
  AAHapticLight,
  AAHapticMedium,
  AAHapticSelection,
  AAHapticSuccess,
};

void AAHaptic(AAHapticKind kind);
UIColor *AAHexColor(NSString *hex);
NSDictionary *AAUserExt(id user);
// One or two colors from altaminoNameStyle; nil when the name has no style.
NSArray<UIColor *> *AANameColors(NSDictionary *extensions);
NSArray<UIColor *> *AAColorsFromHex(NSArray *hex);
// Paints the label text; nil colors restore the label's own color.
void AAPaintLabel(UILabel *label, NSArray<UIColor *> *colors);
UIImage *AAGradientImage(NSArray<UIColor *> *colors, CGSize size, BOOL vertical);
// Emoji, sticker or awarded badge from extensions.profileBadge.
UIView *AABadgeView(NSDictionary *badge, CGFloat side);

id<AABuilder> AAProfileBuilder(NSInteger community);
NSString *AACurrentUserID(void);
UIViewController *AATopController(void);

// Particle effects that match the Android presets.
NSArray<NSString *> *AAEffectIDs(void);
NSString *AAEffectName(NSString *effectID);
UIView *AAMakeEffectView(NSDictionary *effect, BOOL loop, BOOL mini);
void AAPlayEffectOnce(UIView *anchor, NSDictionary *effect, NSString *key);

typedef NS_ENUM(NSInteger, AAProfilePage) {
  AAPageName,
  AAPageEffect,
  AAPageBadge,
  AAPageBanner,
  AAPageCard,
};

NSString *AAProfilePageTitle(AAProfilePage page);
NSString *AAProfilePageSymbol(AAProfilePage page);
void AAOpenProfilePage(UIViewController *owner, NSInteger community, AAProfilePage page);
// List of all the pages above, for the tweak settings.
void AAOpenProfileStudio(UIViewController *owner, NSInteger community);
void AAOpenNoteEditor(UIViewController *owner, NSInteger community, void (^done)(NSDictionary *note));
// Posted after a note changes; userInfo holds scope and note.
extern NSString *const AANoteSaved;

// The Music block above the bio: a player card, or an invitation on your own profile.
@interface AAMusicSection : UIView
@property(nonatomic,strong) UIColor *ink;
@property(nonatomic) CGFloat inset, bandHeight;
@property(nonatomic,readonly) CGFloat height;
@property(nonatomic,copy) void (^onResize)(void);
- (void)showUser:(NSString *)uid scope:(NSInteger)scope mine:(BOOL)mine;
- (void)reload;
// Copies the look of the Bio heading and the divider above it.
- (void)matchHeading:(UILabel *)label band:(UIView *)band;
@end

void AAOpenMusicPicker(UIViewController *owner, NSInteger community, BOOL hasMusic);
void AAStopProfileMusic(void);
