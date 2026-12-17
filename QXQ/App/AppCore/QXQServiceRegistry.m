//
//  QXQServiceRegistry.m
//  QXQ
//

#import "QXQServiceRegistry.h"

#import <SDWebImage/SDWebImage.h>
#import <WFChatClient/FootChatSocketService.h>
#import <WFChatClient/WFCChatClient.h>

#import "AppService.h"
@import Sentry;
#import <QXQCommunityKit/QXQCommunityService.h>
#import <QXQUIKitExtensions/QXQContactsService.h>
#import "OrgService.h"
#import "WFCConfig.h"

#ifdef WFC_PTT
#import <PttClient/WFPttClient.h>
#endif

@implementation QXQServiceRegistry

// 崩溃与错误上报：Sentry SDK，上报到自建 Rustrak（兼容 Sentry 协议）。
// 必须最先启动，才能捕获后续初始化过程中的崩溃。崩溃只交给 Sentry。
- (void)startCrashReporting {
    [SentrySDK startWithConfigureOptions:^(SentryOptions *options) {
        options.dsn = @"https://783ac3e33e4248c0b22bda1a8541e1a6@ingest.im2026test.shop/8";
#if DEBUG
        options.environment = @"debug";
#else
        options.environment = @"production";
#endif
        // 只上报崩溃和错误，不开性能追踪：Rustrak 对 iOS 的支持未确认，先控制数据量。
        options.tracesSampleRate = @0;
        // 不附带 IP、设备名等个人信息，不截图、不录屏。
        options.sendDefaultPii = NO;
        options.attachScreenshot = NO;
        options.attachViewHierarchy = NO;
    }];
    // 2026-11-17 把当前登录的 IM 用户 ID 挂到 Sentry，方便在 Rustrak 上定位是哪个账号。
    // 仅 user.id，不带昵称/手机/邮箱；未登录时跳过。登录 / 退出登录时会再调用这个方法更新。
    [QXQServiceRegistry updateSentryUserFromCurrentLogin];
}

+ (void)updateSentryUserFromCurrentLogin {
    NSString *uid = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"];
    if (uid.length > 0) {
        SentryUser *user = [[SentryUser alloc] init];
        user.userId = uid;
        [SentrySDK setUser:user];
    } else {
        [SentrySDK setUser:nil];
    }
}

- (void)configureCoreServicesWithDelegate:(id)delegate {
    [self startCrashReporting];
    QXQApplySavedEnvironment();
    [QXQCommunityEnvironment setService:(id<QXQCommunityService>)[AppService sharedAppService]];
    [QXQContactsEnvironment setService:(id<QXQContactsService>)[AppService sharedAppService]];

    FootChatNetworkService *networkService = [FootChatNetworkService sharedInstance];
    networkService.sendLogCommand = Send_Log_Command;
    [FootChatNetworkService startLog];
    networkService.connectToServerDelegate = delegate;
    networkService.receiveMessageDelegate = delegate;
    [networkService setServerAddress:IM_SERVER_HOST];
    [networkService setBackupAddressStrategy:0];
    networkService.defaultPortraitProvider = [AppService sharedAppService];

    FootChatSocketService *socketService = [FootChatSocketService sharedInstance];
    socketService.connectionStatusDelegate = delegate;
    socketService.connectToServerDelegate = delegate;
    socketService.receiveMessageDelegate = delegate;

    FootChatConfigManager *configManager = [FootChatConfigManager globalManager];
    configManager.appServiceProvider = [AppService sharedAppService];
    configManager.fileTransferId = FILE_TRANSFER_ID;
    configManager.orgServiceProvider = [OrgService sharedOrgService];

#ifdef WFC_PTT
    [WFPttClient sharedClient].delegate = delegate;
    BOOL keepBackgroundAlive = [[NSUserDefaults standardUserDefaults] boolForKey:@"WFC_PTT_BACKGROUND_KEEPALIVE"];
    if (keepBackgroundAlive) {
        [[WFPttClient sharedClient] setPlaySilent:@(YES)];
    }
    [WFPttClient sharedClient].enablePtt = [[NSUserDefaults standardUserDefaults] boolForKey:@"WFC_PTT_ENABLED"];
#endif
}

- (void)startAuxiliaryServices {
    // 通知权限和推送注册由 QXQApplicationCoordinator 负责。

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(clearImageCache)
                                                 name:UIApplicationDidReceiveMemoryWarningNotification
                                               object:nil];
}

- (void)stopServices {
    [FootChatNetworkService stopLog];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)clearImageCache {
    [[SDImageCache sharedImageCache] clearMemory];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
