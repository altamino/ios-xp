#import <UIKit/UIKit.h>

// Drawing for AltMark effects that plain text attributes can't express,
// ported from the Android span classes (AltMark.java, AltMarkFx.java).

// Effects drawn by the layout manager: CARD/BOX line backgrounds, long gradients.
// Value: NSDictionary {@"k": kind, @"color": UIColor, @"colors": NSArray<UIColor *>, @"w": NSNumber}
extern NSString *const AAFxAttributeName;
// Tap behaviors (NOTE, COPY, SECRET, SPOILER). Value: NSDictionary {@"k", @"text", @"color"}
extern NSString *const AATapAttributeName;
// On a run attachment: the full drawing with room for effects that reach outside the run.
// Value: NSDictionary {@"image": UIImage, @"margin": NSNumber, @"up": NSNumber}
extern NSString *const AARunAttributeName;

// A short run drawn by itself, like an Android ReplacementSpan: one attachment
// character that doesn't wrap. fx: {@"k", @"color", @"colors", @"value", @"extra"}
NSAttributedString *AARunAttachment(NSAttributedString *run, NSDictionary *fx);

// Lets a text view draw the effects above and handle taps on them. Safe to call repeatedly.
void AAFxInstall(UITextView *textView);
// A short message near the bottom of from's window.
void AAToast(UIView *from, NSString *text);
// YES if the string has anything AAFxInstall is needed for.
BOOL AAFxNeeded(NSAttributedString *s);
// YES if a tap at p (in the text view) hits a NOTE, COPY, SECRET or SPOILER the view handles.
BOOL AAFxTapAt(UITextView *textView, CGPoint p);
