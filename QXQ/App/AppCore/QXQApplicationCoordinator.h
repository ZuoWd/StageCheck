//
//  QXQApplicationCoordinator.h
//  QXQ
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class QXQRootRouter;
@class QXQServiceRegistry;
@class QXQDeepLinkRouter;
@class QXQShareDataSynchronizer;
@class QXQPushTokenBinder;

@protocol QXQApplicationCoordinatorDelegate <NSObject>
- (void)setupNavBar;
- (void)prepareApplicationEnvironment;
- (void)ensurePersistentDeviceIdentifier;
- (void)onFriendRequestUpdated:(NSNotification *)notification;
@optional
// 收到新的好友申请（kTabBarClearBadgeNotification，object 为 "1"）。
- (void)onIncomingFriendRequest:(NSNotification *)notification;
- (void)onIncomingGroupInvitation:(NSNotification *)notification;
@required
- (void)onRecallMessageNotif:(NSNotification *)notification;
- (void)onRecallMessage:(long long)messageUid;
@end

@interface QXQApplicationCoordinator : NSObject

- (instancetype)initWithWindow:(UIWindow *)window
                       delegate:(id<QXQApplicationCoordinatorDelegate>)delegate
                     rootRouter:(QXQRootRouter *)rootRouter
                serviceRegistry:(QXQServiceRegistry *)serviceRegistry
                 deepLinkRouter:(QXQDeepLinkRouter *)deepLinkRouter
          shareDataSynchronizer:(QXQShareDataSynchronizer *)shareDataSynchronizer
                pushTokenBinder:(QXQPushTokenBinder *)pushTokenBinder NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

- (BOOL)startWithApplication:(UIApplication *)application
               launchOptions:(nullable NSDictionary<UIApplicationLaunchOptionsKey, id> *)launchOptions;
- (void)stop;

- (void)showProject;
- (void)showLogin;
- (void)showLoginForKickedOff:(BOOL)isKickedOff;

- (void)prepareShareExtensionData;
- (void)registerRemoteNotificationDeviceToken:(NSData *)deviceToken;
- (BOOL)handleURLString:(NSString *)urlString
   navigationController:(nullable UINavigationController *)navigationController;
- (void)showQRCodeFromNavigationController:(UINavigationController *)navigationController
                                      type:(int)type
                                    target:(NSString *)target;
- (void)scanQRCodeFromNavigationController:(UINavigationController *)navigationController;

@end

NS_ASSUME_NONNULL_END
