#import <UIKit/UIKit.h>
#import <objc/runtime.h>

//
// Removes the "Free Coins" offers.
//
// They open ad offer walls run for the original Amino, which can't credit coins
// on AltAmino. Buying coins, the balance and the daily draw stay as they are.
//
@interface UIViewController (AAFreeCoins)
- (id)sectionedViewModels;
- (void)removeSectionForKey:(NSString *)key;
- (UIButton *)goToWalletButton;
- (UIButton *)earnFreeCoinButton;
@end

static Class AAFreeCoinsButton(void) {
    return objc_getClass("_TtC4Main18NDCFreeCoinsButton");
}

// top bar of your own global profile
%hook NDCCurrentGlobalUserProfileViewController

- (void)updateRightBarButtonItems {
    %orig;
    UINavigationItem *bar = ((UIViewController *)self).navigationItem;
    NSMutableArray *items = [NSMutableArray array];
    for (UIBarButtonItem *item in bar.rightBarButtonItems) {
        if (![item.customView isKindOfClass:AAFreeCoinsButton()]) [items addObject:item];
    }
    if (items.count != bar.rightBarButtonItems.count) bar.rightBarButtonItems = items;
}

%end

%group Swift

// button floating over the store
%hook AAStoreViewController

- (void)viewDidLoad {
    %orig;
    for (UIView *view in ((UIViewController *)self).view.subviews) {
        if ([view isKindOfClass:AAFreeCoinsButton()]) [view removeFromSuperview];
    }
}

%end

// ad earnings and offer wall rows in the wallet
%hook AAWalletViewController

- (void)viewDidLoad {
    %orig;
    id sections = [(UIViewController *)self sectionedViewModels];
    if ([sections respondsToSelector:@selector(removeSectionForKey:)]) [sections removeSectionForKey:@"gaincoin"];
}

%end

%hook AASubscribeByCoinViewController

- (void)viewDidLoad {
    %orig;
    [(UIViewController *)self earnFreeCoinButton].hidden = YES;
}

%end

%end

// "Get More Free Coins" after the daily draw. The app shows the button again when
// the draw ends and lines other views up with it, so empty it instead of removing it.
%hook NDCLotteryViewController

- (void)viewDidLoad {
    %orig;
    UIButton *button = [(UIViewController *)self goToWalletButton];
    [button setTitle:nil forState:UIControlStateNormal];
    [button setBackgroundImage:nil forState:UIControlStateNormal];
    button.userInteractionEnabled = NO;
    button.accessibilityElementsHidden = YES;
}

%end

// "Earn Free Coins with Ads" pop-up
%hook NDCOptInAdModalActivity

- (void)checkShouldPromptWithPromptedActivities:(id)activities completion:(void (^)(BOOL))completion {
    if (completion) completion(NO);
}

%end

%ctor {
    %init;
    Class store = objc_getClass("_TtC4Main22NDCStoreViewController");
    Class wallet = objc_getClass("_TtC4Main29NDCWalletDetailViewController");
    Class subscribe = objc_getClass("_TtC4Main32NDCSubscribeByCoinViewController");
    if (store && wallet && subscribe) {
        %init(Swift, AAStoreViewController = store, AAWalletViewController = wallet, AASubscribeByCoinViewController = subscribe);
    }
}
