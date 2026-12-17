//
//  QXQApplicationCoordinator.m
//  QXQ
//

#import "QXQApplicationCoordinator.h"

#import <UserNotifications/UserNotifications.h>

#import "QXQDeepLinkRouter.h"
#import "QXQPushTokenBinder.h"
#import "QXQRootRouter.h"
#import "QXQServiceRegistry.h"
#import "QXQShareDataSynchronizer.h"

NSNotificationName const QXQAuthenticationDidCompleteNotification = @"QXQAuthenticationDidCompleteNotification";

@interface QXQApplicationCoordinator ()
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, weak) id<QXQApplicationCoordinatorDelegate> delegate;
@property (nonatomic, strong) QXQRootRouter *rootRouter;
@property (nonatomic, strong) QXQServiceRegistry *serviceRegistry;
@property (nonatomic, strong) QXQDeepLinkRouter *deepLinkRouter;
@property (nonatomic, strong) QXQShareDataSynchronizer *shareDataSynchronizer;
@property (nonatomic, strong) QXQPushTokenBinder *pushTokenBinder;
@end

@implementation QXQApplicationCoordinator

- (instancetype)initWithWindow:(UIWindow *)window
                       delegate:(id<QXQApplicationCoordinatorDelegate>)delegate
                     rootRouter:(QXQRootRouter *)rootRouter
                serviceRegistry:(QXQServiceRegistry *)serviceRegistry
                 deepLinkRouter:(QXQDeepLinkRouter *)deepLinkRouter
          shareDataSynchronizer:(QXQShareDataSynchronizer *)shareDataSynchronizer
                pushTokenBinder:(QXQPushTokenBinder *)pushTokenBinder {
    self = [super init];
    if (self) {
        _window = window;
        _delegate = delegate;
        _rootRouter = rootRouter;
        _serviceRegistry = serviceRegistry;
        _deepLinkRouter = deepLinkRouter;
        _shareDataSynchronizer = shareDataSynchronizer;
        _pushTokenBinder = pushTokenBinder;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)startWithApplication:(UIApplication *)application
               launchOptions:(NSDictionary<UIApplicationLaunchOptionsKey,id> *)launchOptions {
    [self.serviceRegistry configureCoreServicesWithDelegate:self.delegate];
    [self registerApplicationObservers];
    [self.delegate setupNavBar];

    [self.delegate prepareApplicationEnvironment];

    self.window.backgroundColor = UIColor.whiteColor;
    [self requestRemoteNotificationAuthorizationForApplication:application];
    [self.delegate ensurePersistentDeviceIdentifier];
    [self.rootRouter showInitialRoute];
    [self configureDefaultPreferences];
    [self.serviceRegistry startAuxiliaryServices];
    [self removeLegacyCountlyDataIfNeeded];
    return YES;
}

- (void)stop {
    [self.serviceRegistry stopServices];
}

- (void)showProject {
    [self.rootRouter showProject];
}

- (void)showLogin {
    [self.rootRouter showLogin];
}

- (void)showLoginForKickedOff:(BOOL)isKickedOff {
    [self.rootRouter showLoginForKickedOff:isKickedOff];
}

- (void)prepareShareExtensionData {
    // 2026-11-28 停用：原来给系统分享扩展往 App Group 写登录凭证、会话列表、群头像，
    // 但工程里没有分享扩展，数据从没被读过；App Groups 授权也已删除。每次进后台还要读整张会话表，白白耗时。
    // [self.shareDataSynchronizer synchronizeForShareExtension];
}

- (void)registerRemoteNotificationDeviceToken:(NSData *)deviceToken {
    [self.pushTokenBinder registerDeviceToken:deviceToken];
}

- (BOOL)handleURLString:(NSString *)urlString
   navigationController:(UINavigationController *)navigationController {
    return [self.deepLinkRouter handleURLString:urlString navigationController:navigationController];
}

- (void)showQRCodeFromNavigationController:(UINavigationController *)navigationController
                                      type:(int)type
                                    target:(NSString *)target {
    [self.deepLinkRouter showQRCodeFromNavigationController:navigationController type:type target:target];
}

- (void)scanQRCodeFromNavigationController:(UINavigationController *)navigationController {
    [self.deepLinkRouter scanQRCodeFromNavigationController:navigationController];
}

- (void)registerApplicationObservers {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self.delegate selector:@selector(onFriendRequestUpdated:) name:kFriendRequestUpdated object:nil];
    // 新的好友申请：SDK 只发这个通知（object 为 "1"），kFriendRequestUpdated 实际从未被发出。
    if ([self.delegate respondsToSelector:@selector(onIncomingFriendRequest:)]) {
        [center addObserver:self.delegate selector:@selector(onIncomingFriendRequest:) name:@"kTabBarClearBadgeNotification" object:nil];
    }
    // 新的群邀请（FootChatSocketService 收到 WS 群邀请时发出）
    if ([self.delegate respondsToSelector:@selector(onIncomingGroupInvitation:)]) {
        [center addObserver:self.delegate selector:@selector(onIncomingGroupInvitation:) name:@"kQXQIncomingGroupInvitation" object:nil];
    }
    [center addObserver:self.delegate selector:@selector(onRecallMessageNotif:) name:kRecallMessages object:nil];
    [center addObserver:self.delegate selector:@selector(onRecallMessage:) name:kDeleteMessages object:nil];
    [center addObserver:self
               selector:@selector(authenticationDidComplete:)
                   name:QXQAuthenticationDidCompleteNotification
                 object:nil];
}

- (void)authenticationDidComplete:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.rootRouter showMainInterface];
    });
}

- (void)requestRemoteNotificationAuthorizationForApplication:(UIApplication *)application {
    if (@available(iOS 10.0, *)) {
        UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
        center.delegate = (id<UNUserNotificationCenterDelegate>)self.delegate;
        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound | UNAuthorizationOptionBadge)
                              completionHandler:^(BOOL granted, NSError * _Nullable error) {
            if (!error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [application registerForRemoteNotifications];
                });
            }
        }];
    } else {
        UIUserNotificationSettings *settings = [UIUserNotificationSettings settingsForTypes:(UIUserNotificationTypeBadge |
                                                                                               UIUserNotificationTypeSound |
                                                                                               UIUserNotificationTypeAlert)
                                                                                   categories:nil];
        [application registerUserNotificationSettings:settings];
    }
}

// 2026-12-03 Countly 已整体移除。老版本在 Application Support 下留有 Countly.dat（排队未发的统计请求）、
// CountlyCustomCrash.log，UserDefaults 里有 kCountly 开头的键（设备 ID、配置等）。现在的代码都不再读取，只跑一次清掉。
- (void)removeLegacyCountlyDataIfNeeded {
    static NSString *const doneKey = @"QXQLegacyCountlyDataRemoved";
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:doneKey]) {
        return;
    }
    for (NSString *key in defaults.dictionaryRepresentation.allKeys) {
        if ([key hasPrefix:@"kCountly"]) {
            [defaults removeObjectForKey:key];
        }
    }
    [defaults setBool:YES forKey:doneKey];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSFileManager *fileManager = NSFileManager.defaultManager;
        NSURL *directory = [fileManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].lastObject;
        for (NSString *name in @[@"Countly.dat", @"CountlyCustomCrash.log"]) {
            NSURL *url = [directory URLByAppendingPathComponent:name];
            if ([fileManager fileExistsAtPath:url.path]) {
                [fileManager removeItemAtURL:url error:nil];
            }
        }
    });
}

- (void)configureDefaultPreferences {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults integerForKey:@"kFontSize"] > 0) {
        return;
    }

    [defaults setInteger:14 forKey:@"kFontSize"];
    [defaults synchronize];
    [[FootChatIMService sharedWFCIMService] setEnableSyncDraft:NO success:^{
    } error:^(int error_code) {
    }];
}

@end
