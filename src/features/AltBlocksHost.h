#import <UIKit/UIKit.h>

// Native blocks in posts, wikis and bios: the app's content pipeline sees each
// top-level block as a token line, which becomes a self-sizing attachment.

// YES if s has block tokens to turn into attachments.
BOOL AABlocksHasToken(NSString *s);
// Replaces block tokens with block attachments. color: the text color the app asked for.
NSAttributedString *AABlocksWithAttachments(NSAttributedString *s, UIColor *color);
// YES if a tap at p (in the text view) hits something in a block (a section toggle, image, link, copy or note).
BOOL AABlocksTapAt(UITextView *textView, CGPoint p);
