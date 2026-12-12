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

void AAOpenProfileStudio(UIViewController *owner, NSInteger community);
void AAOpenNoteEditor(UIViewController *owner, NSInteger community, void (^done)(NSDictionary *note));

// Profile music playback shared by profile headers and the studio.
UIView *AAMusicPill(NSDictionary *music);
// Round play/pause control for previews.
UIButton *AAMusicButton(NSDictionary *music);
void AAStopProfileMusic(void);
