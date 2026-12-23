#import "AAProfile.h"
#import "AAChatUI.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

void AAHaptic(AAHapticKind kind) {
  switch (kind) {
  case AAHapticSelection: {
    UISelectionFeedbackGenerator *g = [UISelectionFeedbackGenerator new];
    [g selectionChanged];
    break;
  }
  case AAHapticSuccess: {
    UINotificationFeedbackGenerator *g = [UINotificationFeedbackGenerator new];
    [g notificationOccurred:UINotificationFeedbackTypeSuccess];
    break;
  }
  default: {
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc]
        initWithStyle:kind == AAHapticMedium ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleLight];
    [g impactOccurred];
  }
  }
}

UIColor *AAHexColor(NSString *hex) {
  if (![hex isKindOfClass:NSString.class] || hex.length != 7 || ![hex hasPrefix:@"#"]) return nil;
  unsigned value = 0;
  if (![[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&value]) return nil;
  return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0
                          blue:(value & 255) / 255.0 alpha:1];
}

NSDictionary *AAUserExt(id user) {
  if (![user respondsToSelector:@selector(extensions)]) return @{};
  return AADict([(id<AAUserRef>)user extensions]);
}

NSArray<UIColor *> *AAColorsFromHex(NSArray *hex) {
  NSMutableArray *colors = [NSMutableArray array];
  for (NSString *value in AAList(hex)) {
    UIColor *color = AAHexColor(value);
    if (color) [colors addObject:color];
    if (colors.count == 2) break;
  }
  return colors.count ? colors : nil;
}

NSArray<UIColor *> *AANameColors(NSDictionary *extensions) {
  return AAColorsFromHex(AADict(extensions[@"altaminoNameStyle"])[@"colors"]);
}

UIImage *AAGradientImage(NSArray<UIColor *> *colors, CGSize size, BOOL vertical) {
  if (!colors.count || size.width < 1 || size.height < 1) return nil;
  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    NSArray *refs = @[(id)colors.firstObject.CGColor, (id)colors.lastObject.CGColor];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)refs, NULL);
    CGPoint end = vertical ? CGPointMake(0, size.height) : CGPointMake(size.width, 0);
    CGContextDrawLinearGradient(context.CGContext, gradient, CGPointZero, end,
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
  }];
}

static char AAPaintedKey, AAOriginalKey;

void AAPaintLabel(UILabel *label, NSArray<UIColor *> *colors) {
  if (!label) return;
  UIColor *painted = objc_getAssociatedObject(label, &AAPaintedKey);
  if (!colors.count) {
    if (painted && label.textColor == painted) label.textColor = objc_getAssociatedObject(label, &AAOriginalKey);
    objc_setAssociatedObject(label, &AAPaintedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return;
  }
  if (!painted || label.textColor != painted)
    objc_setAssociatedObject(label, &AAOriginalKey, label.textColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  UIColor *color = colors.firstObject;
  CGSize box = label.bounds.size;
  if (colors.count > 1 && box.width >= 1 && box.height >= 1) {
    // Pattern colors tile from the label origin, so the gradient spans only the drawn text.
    CGFloat text = MIN(box.width, label.intrinsicContentSize.width);
    CGFloat start = 0;
    if (label.textAlignment == NSTextAlignmentCenter) start = (box.width - text) / 2;
    else if (label.textAlignment == NSTextAlignmentRight ||
             (label.textAlignment == NSTextAlignmentNatural &&
              label.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft))
      start = box.width - text;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
      NSArray *refs = @[(id)colors.firstObject.CGColor, (id)colors.lastObject.CGColor];
      CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
      CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)refs, NULL);
      CGContextDrawLinearGradient(context.CGContext, gradient, CGPointMake(start, 0),
          CGPointMake(start + MAX(text, 1), 0),
          kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
      CGGradientRelease(gradient);
      CGColorSpaceRelease(space);
    }];
    color = [UIColor colorWithPatternImage:image];
  }
  objc_setAssociatedObject(label, &AAPaintedKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  label.textColor = color;
}

UIView *AABadgeView(NSDictionary *badge, CGFloat side) {
  NSString *kind = AAStr(badge[@"kind"]);
  if ([kind isEqual:@"emoji"] && AAStr(badge[@"value"]).length) {
    UILabel *label = [UILabel new];
    label.text = badge[@"value"];
    label.font = [UIFont systemFontOfSize:side * 0.82];
    label.textAlignment = NSTextAlignmentCenter;
    label.frame = CGRectMake(0, 0, side, side);
    label.accessibilityLabel = AAStr(badge[@"label"]);
    return label;
  }
  NSString *icon = AAStr(badge[@"icon"]);
  if (([kind isEqual:@"sticker"] || [kind isEqual:@"awarded"]) && [icon hasPrefix:@"https://"]) {
    UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.accessibilityLabel = AAStr(badge[@"label"]);
    image.isAccessibilityElement = YES;
    AAImage(image, icon);
    return image;
  }
  return nil;
}

id<AABuilder> AAProfileBuilder(NSInteger community) {
  Class<AAContext> type = NSClassFromString(@"NDCContext");
  id<AAContext> context = [(id)type respondsToSelector:@selector(rootWindowTopVCContext)] ?
      [type rootWindowTopVCContext] : nil;
  if (!context) return nil;
  return community > 0 ? [context requestBuilderWithCommunityID:community] : context.globalRequestBuilder;
}

NSString *AACurrentUserID(void) {
  Class<AAContext> type = NSClassFromString(@"NDCContext");
  if (![(id)type respondsToSelector:@selector(rootWindowTopVCContext)]) return nil;
  return AAStr([type rootWindowTopVCContext].session.userID);
}

UIViewController *AATopController(void) {
  UIWindow *window = nil;
  for (UIWindow *candidate in UIApplication.sharedApplication.windows)
    if (candidate.isKeyWindow) { window = candidate; break; }
  UIViewController *top = window.rootViewController;
  while (top.presentedViewController && !top.presentedViewController.isBeingDismissed)
    top = top.presentedViewController;
  return top;
}
