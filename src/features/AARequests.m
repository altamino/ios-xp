#import "AARequests.h"
#import "AALocalization.h"

void AAPost(id<AABuilder> builder, NSString *path, NSDictionary *body,
            void (^completion)(NSDictionary *response)) {
  AARequestJSON([builder POST:path body:body], completion);
}

void AARequestJSON(id<AARequest> request, void (^completion)(NSDictionary *response)) {
  if (![request respondsToSelector:@selector(sendWithVerifiedCompletionHandler:)]) {
    completion(nil);
    return;
  }
  [request setDisableLogging:YES];
  [request setIgnoresCache:YES];
  [request setNeedsVerifyResponseData:YES];
  [request setTimeoutInterval:40];
  [request sendWithVerifiedCompletionHandler:^(id root, id response, id error) {
    dispatch_async(dispatch_get_main_queue(), ^{
      completion([root isKindOfClass:NSDictionary.class] ? root : nil);
    });
  }];
}

void AANotice(UIViewController *controller, NSString *message) {
  if (!controller.viewIfLoaded.window || controller.presentedViewController) return;
  UIAlertController *alert = [UIAlertController
      alertControllerWithTitle:@"Alt Amino" message:message
      preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:AALocalizedString(@"button.ok")
                                            style:UIAlertActionStyleDefault handler:nil]];
  [controller presentViewController:alert animated:YES completion:nil];
}
