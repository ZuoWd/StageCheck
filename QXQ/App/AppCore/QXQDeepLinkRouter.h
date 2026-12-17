//
//  QXQDeepLinkRouter.h
//  QXQ
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Handles QR-code presentation, scanning, and application deep links.
@interface QXQDeepLinkRouter : NSObject

- (BOOL)handleURLString:(NSString *)urlString
   navigationController:(nullable UINavigationController *)navigationController;
- (void)showQRCodeFromNavigationController:(UINavigationController *)navigationController
                                      type:(int)type
                                    target:(NSString *)target;
- (void)scanQRCodeFromNavigationController:(UINavigationController *)navigationController;

@end

NS_ASSUME_NONNULL_END
