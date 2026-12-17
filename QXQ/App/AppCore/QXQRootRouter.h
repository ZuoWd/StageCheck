//
//  QXQRootRouter.h
//  QXQ
//
//  Owns root-controller transitions without coupling feature screens to AppDelegate.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const QXQAuthenticationDidCompleteNotification;

@interface QXQRootRouter : NSObject

- (instancetype)initWithWindow:(UIWindow *)window NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Selects the initial screen, including the existing application-lock flow.
- (void)showInitialRoute;

/// Restores the stored session or falls back to the login screen.
- (void)showProject;

/// Displays the authenticated application shell without reconnecting services.
- (void)showMainInterface;

- (void)showLogin;
- (void)showLoginForKickedOff:(BOOL)isKickedOff;

@end

NS_ASSUME_NONNULL_END
