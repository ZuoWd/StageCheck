//
//  QXQRootRouter.m
//  QXQ
//

#import "QXQRootRouter.h"

#import <WFChatClient/FootChatConversationStore.h>
#import <WFChatClient/FootChatMessageStore.h>
#import <WFChatClient/FootChatSocketService.h>
#import <WFChatClient/WKDB.h>

#import "FootChatLoginVC.h"
#import "FootChatNumberVC.h"
#import "QABWJEFDOCYTabBarVC.h"
#import "WFCConfig.h"

@interface QXQRootRouter ()
@property (nonatomic, weak) UIWindow *window;
@end

@implementation QXQRootRouter

- (instancetype)initWithWindow:(UIWindow *)window {
    self = [super init];
    if (self) {
        _window = window;
    }
    return self;
}

- (void)showInitialRoute {
    if (FootChatLockStatusManager.main.lockStatus.status != 1) {
        [self showProject];
        return;
    }

    [FootChatLockStatusManager.main reWriteLockInfo:@(0) ForKey:@"backgroundTime"];
    FootChatNumberVC *controller = FootChatNumberVC.new;
    controller.type = 4;

    __weak typeof(self) weakSelf = self;
    [controller setPswBlock:^(NSString * _Nonnull result) {
        if ([result isEqualToString:@"OK"]) {
            [weakSelf showProject];
        } else if ([result isEqualToString:@"ACCOUNT"] || [result isEqualToString:@"FORGET"]) {
            [weakSelf showLogin];
        }
    }];

    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:controller];
}

- (void)showProject {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *websocketToken = [defaults stringForKey:@"savedwebsocketToken"];
    NSString *userId = [defaults stringForKey:@"savedUserId"];

    if (websocketToken.length == 0 || userId.length == 0) {
        [defaults removeObjectForKey:@"lastLoadRemoteMessageTs"];
        [self showLogin];
        return;
    }

    if ([[WKDB sharedDB] needSwitchDB:userId]) {
        [[WKDB sharedDB] switchDB:userId];
        [[FootChatMessageStore sharedManager] setupDB];
        [[FootChatConversationStore sharedManager] setupDB];
        [[FootChatGroupStore sharedManager] setupDB];
        [[FootChatUserStore sharedManager] setupDB];
    }

    [FootChatNetworkService sharedInstance].userId = userId;
    [[FootChatSocketService sharedInstance] connect:userId token:websocketToken];
    [self showMainInterface];
}

- (void)showMainInterface {
    self.window.rootViewController = [QABWJEFDOCYTabBarVC new];
}

- (void)showLogin {
    [self showLoginForKickedOff:NO];
}

- (void)showLoginForKickedOff:(BOOL)isKickedOff {
    FootChatLoginVC *loginController = [[FootChatLoginVC alloc] init];
    loginController.isKickedOff = isKickedOff;
    loginController.isPwdLogin = isKickedOff ? YES : Prefer_Password_Login;
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:loginController];
}

@end
