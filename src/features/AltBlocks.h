#import <UIKit/UIKit.h>

// AltBlocks: AltAmino's native blocks ([BOX;...]...[/BOX], [TABLE], [COLS], [PIC]...),
// ported from the Android client's AltBlocks.java. Blocks are parsed into a tree and
// drawn with CoreGraphics/TextKit into images; text inside a block goes through
// AltMark (AAMarkParse/AAMarkApply) unless the host supplies its own text renderer.
// Everything here is safe to call off the main thread.

NS_ASSUME_NONNULL_BEGIN

// Text attribute naming what a tap on that text does ("link:<url>", "copy:<text>", "note:<text>").
// Hosts that supply their own inlineText may set it too.
extern NSAttributedStringKey const AABlockActionAttributeName;

@interface AABlockNode : NSObject
// nil for text, @"ROOT" for the root, otherwise the upper-case block name (BOX, COLS...).
@property(nonatomic, copy, readonly, nullable) NSString *name;
// Attributes from [NAME;key=value;...]; keys lower-case, values raw (may be empty).
@property(nonatomic, copy, readonly) NSDictionary<NSString *, NSString *> *attrs;
@property(nonatomic, readonly) NSArray<AABlockNode *> *children;
// Raw text (AltMark and legacy markup intact) for text nodes.
@property(nonatomic, copy, readonly, nullable) NSString *text;
// Stable for the same source text: "<source hash>:<n-th block in source order>". Empty for text/root.
@property(nonatomic, copy, readonly) NSString *nodeId;
// UTF-16 range in the source: opening tag start .. closing tag end (opening tag end when unclosed).
@property(nonatomic, readonly) NSInteger start, end;
@end

@interface AABlockEnv : NSObject
@property(nonatomic) BOOL dark;
// Post background; when opaque it decides dark/light like Android does. nil = default page color.
@property(nonatomic, strong, nullable) UIColor *background;
// nil = Android's default (#F1F1F1 dark, #333333 light).
@property(nonatomic, strong, nullable) UIColor *textColor;
// Family/descriptor used for all block text (sizes come from the block); nil = system font.
@property(nonatomic, strong, nullable) UIFont *baseFont;
// Image scale for AABlockRender; default 3.
@property(nonatomic) CGFloat scale;
// Width used by COLS to decide stacking (Android uses the screen width). 0 = the width given to the outermost call.
@property(nonatomic) CGFloat screenWidth;
// Styled text for the raw text inside a block. nil = AABlockDefaultText.
@property(nonatomic, copy, nullable) NSAttributedString *_Nullable (^inlineText)(NSString *raw, UIFont *font, UIColor *color);
// Loaded image for an [IMG=ref], or nil while it is not loaded (a placeholder is drawn).
@property(nonatomic, copy, nullable) UIImage *_Nullable (^image)(NSString *ref);
// Known pixel size for a ref, or CGSizeZero.
@property(nonatomic, copy, nullable) CGSize (^imageSize)(NSString *ref);
// Optional: NO for refs the post's media list doesn't have; Android skips those. nil = every ref exists.
@property(nonatomic, copy, nullable) BOOL (^imageExists)(NSString *ref);
// Optional: the media caption Android shows under a plain [IMG] inside a block.
@property(nonatomic, copy, nullable) NSString *_Nullable (^imageCaption)(NSString *ref);
// Optional: draws a play mark over videos.
@property(nonatomic, copy, nullable) BOOL (^imageIsVideo)(NSString *ref);
// COLLAPSE state: holds nodeId for sections the user opened and "!"+nodeId for open=true sections the user closed.
// Use AABlockToggle to change it. Read under @synchronized(openSections).
@property(nonatomic, strong) NSMutableSet<NSString *> *openSections;
@end

// Port of AltBlocks.hasMarkup: the text has block tags (strip candidates).
BOOL AABlocksHasMarkup(NSString *_Nullable s);
// Port of AltBlocks.parse: the root node (name ROOT) or nil when the text has no real block. Cached (48 entries).
AABlockNode *_Nullable AABlocksParse(NSString *_Nullable s);
// Content split for the post/wiki/bio pipeline: NSString pieces (legacy markup and [IMG=..] outside blocks intact,
// hugging newlines removed like Android) and AABlockNode top-level blocks, in order. No blocks -> @[content].
NSArray *AABlocksSplit(NSString *_Nullable content);

// Height of a node drawn at width (top-level blocks include Android's 4pt vertical and margin= horizontal margins;
// the ROOT node lays out everything like AltBlocks.view; a text node like a top-level text line).
CGFloat AABlockHeight(id node, CGFloat width, AABlockEnv *env);
// The node drawn at width, transparent outside its own shapes, at env.scale. nil for zero height.
UIImage *_Nullable AABlockRender(id node, CGFloat width, AABlockEnv *env);
// What a tap at p (in the rendered image's points) hits: "toggle:<nodeId>", "img:<ref>", "link:<url>",
// "copy:<text>", "note:<text>", "reveal:<key>" (spoiler/secret; the host flips the key in openSections), or nil.
NSString *_Nullable AABlockActionAt(id node, CGFloat width, AABlockEnv *env, CGPoint p);
// Applies a "toggle:<id>" action to env.openSections. Returns NO for other actions.
BOOL AABlockToggle(AABlockEnv *env, NSString *action);
// Every [IMG=ref] inside the node, in order, without duplicates.
NSArray<NSString *> *AABlockImageRefs(id node);
// A text node for drawing a plain text piece the same way blocks draw top-level text.
AABlockNode *AABlockTextNode(NSString *text);
// The default inlineText: AltMark spans, the old [BCIUS] line markers, links and [COPY]/[NOTE] actions.
NSAttributedString *AABlockDefaultText(NSString *raw, UIFont *_Nullable font, UIColor *_Nullable color);

NS_ASSUME_NONNULL_END
