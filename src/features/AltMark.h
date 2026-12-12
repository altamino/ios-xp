#import <UIKit/UIKit.h>

// AltMark: AltAmino's text formatting, ported from the Android client.
// Inline pairs ([COLOR=pink]text[/COLOR]), line prefixes ([H1], [QUOTE]...),
// roleplay lines and generated lines ([DIV], [BAR]...) on top of the old
// [BCIUS] markers, which are left in place for the app's own renderer.

// One style over a range of the parsed text.
@interface AAMarkSpan : NSObject
@property(nonatomic) NSInteger start, end;
@property(nonatomic) BOOL inclusive;
@property(nonatomic, copy) NSString *kind;
@property(nonatomic, strong) id value;
@end

// Text with AltMark tags removed and the styles they asked for.
@interface AAMarked : NSObject
@property(nonatomic, copy) NSString *text;
@property(nonatomic, copy) NSArray<AAMarkSpan *> *spans;
@end

// Parses AltMark; old [BCIUS] line markers stay in the returned text.
AAMarked *AAMarkParse(NSString *source);
// Plain text for previews and notifications.
NSString *AAMarkStrip(NSString *source);
// Puts the parsed styles on the app's rendering of the parsed text.
void AAMarkApply(NSMutableAttributedString *rendered, AAMarked *marked, UIColor *base);
