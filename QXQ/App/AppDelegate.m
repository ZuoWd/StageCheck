//
//  AppDelegate.m
//  WUHOIBDK
//
//  Created by WF Chat on 2017/11/5.
//  Copyright © 2024 WildFireChat. All rights reserved.
//


// VoIP feature removed

#import "AppDelegate.h"
#import <Contacts/Contacts.h>
#import <WFChatClient/WFCChatClient.h>
#import "FootChatLoginVC.h"
#import "WFCConfig.h"
//#import <WFChatUIKit/WFChatUIKit.h>
#import <UserNotifications/UserNotifications.h>
#import "PCLoginConfirmViewController.h"
#import "AppService.h"
#import "KeyChainTool.h"
#import "UIColor+YH.h"
#ifdef WFC_PTT
#import <PttClient/WFPttClient.h>
#endif

#import "OrgService.h"


#import "MBProgressHUD.h"

#import <objc/message.h>
#import <WFChatClient/FootChatSocketService.h>
#import <WFChatClient/FootChatConversationStore.h>
#import <WFChatClient/FootChatMessageStore.h>
#import "FootChatConversationDeleteManager.h"
#import <QXQAppServices/QXQAppServices.h>
#import <AudioToolbox/AudioToolbox.h>
#import "FootChatMessageVC.h"
#import "FootChatNewFriendVC.h"
#import "FootChatGroupNotificationVC.h"

@interface AppDelegate () <QXQApplicationCoordinatorDelegate, ConnectionStatusDelegate, ConnectToServerDelegate, ReceiveMessageDelegate,FootChatSocketStatusDelegate,
FootChatSocketConnectDelegate,FootChatSocketMessageDelegate,
UNUserNotificationCenterDelegate, QrCodeDelegate
#ifdef WFC_PTT
,WFPttDelegate
#endif
>{
    BOOL _isChinese;
}
@property(nonatomic, strong) AVAudioPlayer *audioPlayer;
@property(nonatomic, strong) UILocalNotification *localCallNotification;

@property(nonatomic, assign) BOOL firstConnected;
@property(nonatomic, assign) BOOL syncingPendingRequests;
@property(nonatomic, assign) NSTimeInterval lastPendingRequestSyncTime;
@property(nonatomic, strong) QXQApplicationCoordinator *applicationCoordinator;
@property(nonatomic, assign) BOOL badgeRefreshScheduled;
@property(nonatomic, assign) BOOL badgeRefreshInFlight;
@property(nonatomic, assign) BOOL badgeRefreshPending;
@property(nonatomic, assign) NSUInteger badgeRefreshRevision;
@end

NSString * const kGroupNotificationPendingChanged = @"kGroupNotificationPendingChanged";


#pragma mark - 应用内顶部横幅（好友申请 / 群邀请）

// 轻量横幅：状态栏下方滑入，3 秒后自动收起，可点击、可上滑关闭。只用系统控件，不依赖新文件。
@interface QXQInAppBanner : UIView
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation QXQInAppBanner {
    NSTimer *_timer;
}

static QXQInAppBanner *sQXQCurrentBanner;

+ (void)showInWindow:(UIWindow *)window title:(NSString *)title body:(NSString *)body
                icon:(NSString *)symbol onTap:(void (^)(void))onTap {
    if (!window) return;
    [sQXQCurrentBanner dismissAnimated:NO];
    QXQInAppBanner *banner = [[QXQInAppBanner alloc] init];
    banner.onTap = onTap;
    [banner buildWithTitle:title body:body icon:symbol];
    CGFloat top = window.safeAreaInsets.top + 6;
    CGFloat width = MIN(window.bounds.size.width - 16, 500);
    banner.frame = CGRectMake((window.bounds.size.width - width) / 2, -90, width, 68);
    [window addSubview:banner];
    sQXQCurrentBanner = banner;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, body.length ? body : title);
    [UIView animateWithDuration:0.3 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0.5
                        options:UIViewAnimationOptionAllowUserInteraction animations:^{
        banner.frame = CGRectMake(banner.frame.origin.x, top, width, 68);
    } completion:nil];
    banner->_timer = [NSTimer scheduledTimerWithTimeInterval:3.5 repeats:NO block:^(NSTimer *t) {
        [banner dismissAnimated:YES];
    }];
}

- (void)buildWithTitle:(NSString *)title body:(NSString *)body icon:(NSString *)symbol {
    self.backgroundColor = UIColor.clearColor;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.15;
    self.layer.shadowRadius = 10;
    self.layer.shadowOffset = CGSizeMake(0, 3);

    UIVisualEffectView *bg = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    bg.layer.cornerRadius = 14;
    bg.clipsToBounds = YES;
    bg.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:bg];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.tintColor = UIColor.systemBlueColor;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = title;
    titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    titleLabel.font = [UIFont systemFontOfSize:titleLabel.font.pointSize weight:UIFontWeightSemibold];
    titleLabel.textColor = UIColor.labelColor;
    UILabel *bodyLabel = [UILabel new];
    bodyLabel.text = body;
    bodyLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    bodyLabel.textColor = UIColor.secondaryLabelColor;
    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[titleLabel, bodyLabel]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.spacing = 2;
    texts.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
    chevron.tintColor = UIColor.tertiaryLabelColor;
    chevron.translatesAutoresizingMaskIntoConstraints = NO;

    [bg.contentView addSubview:icon];
    [bg.contentView addSubview:texts];
    [bg.contentView addSubview:chevron];
    [NSLayoutConstraint activateConstraints:@[
        [bg.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [bg.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [bg.topAnchor constraintEqualToAnchor:self.topAnchor],
        [bg.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [icon.leadingAnchor constraintEqualToAnchor:bg.contentView.leadingAnchor constant:14],
        [icon.centerYAnchor constraintEqualToAnchor:bg.contentView.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:26],
        [icon.heightAnchor constraintEqualToConstant:26],
        [texts.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:12],
        [texts.centerYAnchor constraintEqualToAnchor:bg.contentView.centerYAnchor],
        [texts.trailingAnchor constraintLessThanOrEqualToAnchor:chevron.leadingAnchor constant:-8],
        [chevron.trailingAnchor constraintEqualToAnchor:bg.contentView.trailingAnchor constant:-14],
        [chevron.centerYAnchor constraintEqualToAnchor:bg.contentView.centerYAnchor],
    ]];

    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = body.length ? [NSString stringWithFormat:@"%@，%@", title, body] : title;

    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap)]];
    UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipe)];
    swipe.direction = UISwipeGestureRecognizerDirectionUp;
    [self addGestureRecognizer:swipe];
}

- (void)handleTap {
    void (^tap)(void) = self.onTap;
    [self dismissAnimated:YES];
    if (tap) tap();
}

- (void)handleSwipe { [self dismissAnimated:YES]; }

- (void)dismissAnimated:(BOOL)animated {
    [_timer invalidate];
    _timer = nil;
    if (sQXQCurrentBanner == self) sQXQCurrentBanner = nil;
    if (!animated) { [self removeFromSuperview]; return; }
    [UIView animateWithDuration:0.25 animations:^{
        self.frame = CGRectOffset(self.frame, 0, -(CGRectGetMaxY(self.frame) + 10));
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];
}
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // UIScene 生命周期下，此时 window 还没有创建，启动逻辑放到 QXQSceneDelegate 中执行。
    return YES;
}

- (BOOL)qxq_startApplicationWithLaunchOptions:(NSDictionary *)launchOptions {
    if (self.applicationCoordinator) {
        return YES;
    }
    _isChinese = [CommonHelper.main isChinese];
    QXQRootRouter *rootRouter = [[QXQRootRouter alloc] initWithWindow:self.window];
    self.applicationCoordinator = [[QXQApplicationCoordinator alloc]
        initWithWindow:self.window
               delegate:self
             rootRouter:rootRouter
        serviceRegistry:[QXQServiceRegistry new]
         deepLinkRouter:[QXQDeepLinkRouter new]
  shareDataSynchronizer:[QXQShareDataSynchronizer new]
        pushTokenBinder:[QXQPushTokenBinder new]];
    return [self.applicationCoordinator startWithApplication:UIApplication.sharedApplication launchOptions:launchOptions];
}

- (void)prepareApplicationEnvironment {
#if DEBUG
    if ([IM_SERVER_HOST rangeOfString:@"http"].location != NSNotFound ||
        [IM_SERVER_HOST rangeOfString:@":"].location != NSNotFound) {
        NSLog(@"IM_SERVER_HOST只能填写IP或者域名，不能带HTTP头或者端口！！！");
        exit(-1);
    }
#endif
    setQrCodeDelegate((id<QrCodeDelegate>)self);
    [CommonHelper.main updateAppSuccess:^(__unused BOOL isUpdate) {
    }];
    [SVProgressHUD setDefaultMaskType:SVProgressHUDMaskTypeClear];
}

- (void)ensurePersistentDeviceIdentifier {
    NSString *savedUUID = (NSString *)[KeyChainTool readData:kUUIDStringValue];
    if (savedUUID.length == 0) {
        NSString *identifier = UIDevice.currentDevice.identifierForVendor.UUIDString;
        if (identifier.length > 0) {
            [KeyChainTool saveData:identifier withIdentifier:kUUIDStringValue];
        }
    }
}

- (void)enterProject {
    [self.applicationCoordinator showProject];
}

- (void)enterLogin {
    [self.applicationCoordinator showLogin];
}

// 程序进入后台
- (void)applicationDidEnterBackground:(UIApplication *)application {
    [self updateBadgeNumber];
    [self prepardDataForShareExtension];
}
// 程序回到app
- (void)applicationWillEnterForeground:(UIApplication *)application {
    
}

- (void)requestAuthorizationForAddressBook {
    CNAuthorizationStatus authorizationStatus = [CNContactStore authorizationStatusForEntityType:CNEntityTypeContacts];
    if (authorizationStatus == CNAuthorizationStatusNotDetermined) {
        [CNContactStore.new requestAccessForEntityType:CNEntityTypeContacts completionHandler:^(BOOL granted, NSError * _Nullable error) {
            if (granted) {
                [CommonHelper.main getMyAddressBook];
            }else {
                NSLog(@"授权失败===error=%@", error);
            }
        }];
    }else {
        [CommonHelper.main getMyAddressBook];
    }
}

- (void)application:(UIApplication *)application didRegisterUserNotificationSettings:(UIUserNotificationSettings *)notificationSettings {
    // register to receive notifications
    [application registerForRemoteNotifications];
}

//会议需要支持方向旋转
-(UIInterfaceOrientationMask)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    if([NSStringFromClass([window.rootViewController class]) isEqualToString:@"KUHIOJNRVConferenceVC"]) {
        return UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskLandscapeLeft | UIInterfaceOrientationMaskLandscapeRight;
    }
    return UIInterfaceOrientationMaskPortrait;
}

- (void)application:(UIApplication *)application didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)deviceToken {
    [self.applicationCoordinator registerRemoteNotificationDeviceToken:deviceToken];
}

- (void)applicationWillResignActive:(UIApplication *)application {
    // Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
    // Use this method to pause ongoing tasks, disable timers, and invalidate graphics rendering callbacks. Games should use this method to pause the game.
}



- (void)applicationDidBecomeActive:(UIApplication *)application {
    // Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
}


- (void)applicationWillTerminate:(UIApplication *)application {
    // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
    [self.applicationCoordinator stop];
}

- (void)prepardDataForShareExtension {
    [self.applicationCoordinator prepareShareExtensionData];
}

// 当前最上层的页面（跳过弹出层，进入 Tab 和导航栈）
- (UIViewController *)qxq_topViewController {
    UIViewController *top = self.window.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    if ([top isKindOfClass:UITabBarController.class]) top = ((UITabBarController *)top).selectedViewController;
    if ([top isKindOfClass:UINavigationController.class]) top = ((UINavigationController *)top).topViewController;
    return top;
}

// 点横幅：在弹出横幅的那个页面上直接进入目标页，返回时回到原来的页面（如原来的聊天页）。
// 取当前最上层的导航控制器（含弹出的导航页）；没有导航控制器时以弹出方式打开。
- (void)qxq_openFromBanner:(UIViewController *)target {
    UIViewController *top = self.window.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    if ([top isKindOfClass:UITabBarController.class]) top = ((UITabBarController *)top).selectedViewController;
    UINavigationController *nav = [top isKindOfClass:UINavigationController.class] ? (UINavigationController *)top : top.navigationController;
    target.hidesBottomBarWhenPushed = YES;
    if (nav) {
        [nav pushViewController:target animated:YES];
    } else {
        UINavigationController *wrap = [[UINavigationController alloc] initWithRootViewController:target];
        wrap.modalPresentationStyle = UIModalPresentationFullScreen;
        [top presentViewController:wrap animated:YES completion:nil];
    }
}

- (BOOL)qxq_canShowInAppBanner {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    return [self qxq_topViewController].view.window != nil;
}

// 新的好友申请（WS type==2、request.type==0，FootChatSocketService 发 kTabBarClearBadgeNotification 且 object 为 "1"）。
// 在聊天页里底部栏是隐藏的，看不到通讯录角标。前台时显示顶部横幅，点击进入"新的朋友"，返回消息页；按消息提示音规则响一声。
- (void)onIncomingFriendRequest:(NSNotification *)notification {
    if ([notification.object intValue] != 1) return;
    // 自己发出的好友申请服务器也会推回来（发起人是自己），不提示"新的好友申请"。
    NSString *from = [notification.userInfo[@"from"] isKindOfClass:NSString.class] ? notification.userInfo[@"from"] : nil;
    NSString *me = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (from.length && me.length && [from isEqualToString:me]) return;
    // 兜底：推送里没有发起人时，刚发出好友申请（15 秒内）收到的这条视为自己那次申请的回推，不提示。
    if (from.length == 0) {
        double sentAt = [[NSUserDefaults standardUserDefaults] doubleForKey:@"qxq_lastOutgoingFriendRequestAt"];
        if (sentAt > 0 && NSDate.date.timeIntervalSince1970 - sentAt < 15) return;
    }
    if (![self qxq_canShowInAppBanner]) return;
    // 停留在"新的朋友"页时也照样响提示音、弹横幅（列表由该页监听同一推送自己刷新；原来以为"列表自己会刷新"
    // 而直接 return，实际该页并不刷新）。点横幅只收起、不跳转，否则会再压一层"新的朋友"页。
    BOOL onNewFriendPage = [[self qxq_topViewController] isKindOfClass:FootChatNewFriendVC.class];

    if (![NSUserDefaults.standardUserDefaults boolForKey:kIsAllowNotification] && ![self shouldMuteNotification]) {
        [self playMessageAlert];
    }
    __weak typeof(self) ws = self;
    [QXQInAppBanner showInWindow:self.window
                           title:(_isChinese ? @"新的好友申请" : @"New friend request")
                            body:(onNewFriendPage ? (_isChinese ? @"收到新的好友申请" : @"New friend request")
                                                  : LLLLLL(@"FriendRequestReceivedTip"))
                            icon:@"person.badge.plus"
                           onTap:(onNewFriendPage ? nil : ^{
        [ws qxq_openFromBanner:[[FootChatNewFriendVC alloc] init]];
    })];
}

// 新的群邀请（WS 推送）：顶部横幅，点击进入"群通知"，返回消息页。
- (void)onIncomingGroupInvitation:(NSNotification *)notification {
    // 群通知的红色数字取 pendingGroupNotificationCount，原来只有 syncPendingRequestLists（30 秒节流、
    // 基本只在重连时触发）才会更新，所以横幅出来了而会话列表里的群通知要等很久、甚至不出现。
    // 收到推送就立刻重新拉一次待处理群邀请列表，不受节流限制；放在横幅的前置判断之前，
    // 后台 / 已在群通知页时也要刷新。
    [self refreshPendingGroupNotificationsNow];

    if (![self qxq_canShowInAppBanner]) return;
    // 停留在群通知页时也照样响提示音、弹横幅（列表由该页自己静默刷新），但点横幅只收起、不跳转，
    // 否则会在本页上再压一层同样的群通知页。
    BOOL onGroupNotificationPage = [[self qxq_topViewController] isKindOfClass:FootChatGroupNotificationVC.class];

    if (![NSUserDefaults.standardUserDefaults boolForKey:kIsAllowNotification] && ![self shouldMuteNotification]) {
        [self playMessageAlert];
    }
    NSString *text = [notification.userInfo[@"text"] isKindOfClass:NSString.class] ? notification.userInfo[@"text"] : nil;
    NSString *fallbackBody = onGroupNotificationPage
        ? (_isChinese ? @"有人邀请你加入群聊" : @"You were invited to a group")
        : (_isChinese ? @"有人邀请你加入群聊，点击查看" : @"You were invited to a group. Tap to view");
    __weak typeof(self) ws = self;
    [QXQInAppBanner showInWindow:self.window
                           title:(_isChinese ? @"群邀请" : @"Group invitation")
                            body:(text.length ? text : fallbackBody)
                            icon:@"person.3.fill"
                           onTap:(onGroupNotificationPage ? nil : ^{
        [ws qxq_openFromBanner:[[FootChatGroupNotificationVC alloc] init]];
    })];
}

- (void)onFriendRequestUpdated:(NSNotification *)notification {
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground) {
        NSArray<NSString *> *newRequests = notification.object;
        
        if (!newRequests.count) {
            return;
        }
        
        UILocalNotification *localNote = [[UILocalNotification alloc] init];
        if (@available(iOS 8.2, *)) {
            localNote.alertTitle = (_isChinese?@"收到好友邀请":@"Receive a Friend invitation");
        }
        
        if (newRequests.count == 1) {
            [[FootChatUserService shared] getUserInfo:newRequests[0] refresh:NO success:^(FootChatUserInfo * _Nonnull userInfo) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    FootChatFriendRequest *request = [[FootChatIMService sharedWFCIMService] getFriendRequest:newRequests[0] direction:1];
                    localNote.alertBody = [NSString stringWithFormat:@"%@:%@", (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName), request.reason];
                    [[UIApplication sharedApplication] scheduleLocalNotification:localNote];
                });

            } error:^(int errorCode, NSString * _Nonnull message) {
                
            }];
        } else if(newRequests.count > 1) {
            if (_isChinese) {
                localNote.alertBody = [NSString stringWithFormat:@"您收到 %ld 条好友请求", newRequests.count];
            }else {
                localNote.alertBody = [NSString stringWithFormat:@"You received %ld friend requests", newRequests.count];
            }
            [[UIApplication sharedApplication] scheduleLocalNotification:localNote];
        }
    }
}

- (NSString *)pendingRequestSignatureKey {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (userId.length == 0) {
        userId = @"unknown";
    }
    return [NSString stringWithFormat:@"kPendingGroupRequestSignature_%@", userId];
}

- (NSString *)pendingGroupNotificationKey {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return [NSString stringWithFormat:@"kHasPendingGroupNotification_%@", userId.length > 0 ? userId : @"unknown"];
}

- (NSString *)pendingGroupNotificationCountKey {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    return [NSString stringWithFormat:@"kPendingGroupNotificationCount_%@", userId.length > 0 ? userId : @"unknown"];
}

- (NSInteger)pendingGroupNotificationCount {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults objectForKey:[self pendingGroupNotificationCountKey]]) {
        return [defaults integerForKey:[self pendingGroupNotificationCountKey]];
    }
    // 升级前只存了"有/没有"，还没重新拉列表时至少显示 1
    return [defaults boolForKey:[self pendingGroupNotificationKey]] ? 1 : 0;
}

- (BOOL)hasPendingGroupNotification {
    return [self pendingGroupNotificationCount] > 0;
}

// 记录未处理群邀请数量；数量变化时通知会话列表刷新
- (void)setPendingGroupNotificationCount:(NSInteger)count {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    BOOL stored = [defaults objectForKey:[self pendingGroupNotificationCountKey]] != nil;
    if (stored && count == [defaults integerForKey:[self pendingGroupNotificationCountKey]]) {
        return;
    }
    [defaults setInteger:count forKey:[self pendingGroupNotificationCountKey]];
    [defaults setBool:count > 0 forKey:[self pendingGroupNotificationKey]];
    [[NSNotificationCenter defaultCenter] postNotificationName:kGroupNotificationPendingChanged object:nil];
}

- (FootChatConversation *)groupNotificationConversation {
    FootChatConversation *conversation = [[FootChatConversation alloc] init];
    conversation.type = Single_Type;
    conversation.line = 0;
    conversation.target = @"group_message";
    return conversation;
}

// 不走 30 秒节流，只拉群邀请列表，用于"刚收到群邀请推送"这一时刻立即更新群通知红点。
- (void)refreshPendingGroupNotificationsNow {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (userId.length == 0) return;
    __weak typeof(self) weakSelf = self;
    [[AppService sharedAppService] groupWaitAcceptList:^(NSArray<WaitAcceptList *> * _Nonnull groups) {
        [weakSelf updateGroupNotificationConversationWithWaitAcceptList:groups];
    } error:^(int errCode, NSString * _Nonnull message) {
    }];
}

- (void)syncPendingRequestLists {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    if (userId.length == 0 || self.syncingPendingRequests) {
        return;
    }

    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    // 原来 3 秒。网络抖动时会连续断开重连，每次都请求好友申请和群邀请列表；改为 30 秒内只请求一次。
    // 新的好友申请、群邀请在线时由 WebSocket 推送，不依赖这里。
    if (now - self.lastPendingRequestSyncTime < 30) {
        return;
    }
    self.lastPendingRequestSyncTime = now;
    self.syncingPendingRequests = YES;

    __block NSInteger pendingCount = 2;
    __weak typeof(self) weakSelf = self;
    void (^finishOne)(void) = ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        pendingCount--;
        if (pendingCount <= 0) {
            strongSelf.syncingPendingRequests = NO;
        }
    };

    [[AppService sharedAppService] friendReqList:^(NSArray<FootChatFriendRequest *> * _Nonnull friends) {
        int count = 0;
        for (FootChatFriendRequest *friendRequest in friends) {
            BOOL expired = NSDate.date.timeIntervalSince1970 * 1000 - friendRequest.dt > 7 * 24 * 60 * 60 * 1000;
            if (friendRequest.status == 0 && !expired) {
                count++;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:@"kNewFriendRequest" object:@(count)];
            // 原来这里只更新"新的朋友"那一行的数字，通讯录 tab 角标不变：离线期间收到/被处理的好友申请，
            // 重连后两处数字对不上，要等进通讯录才一致。这里一并更新 tab 角标（与 TabBar friendReqList 计数规则相同）。
            UIViewController *root = weakSelf.window.rootViewController;
            if ([root isKindOfClass:UITabBarController.class]) {
                [((UITabBarController *)root).tabBar showBadgeOnItemIndex:1 badgeValue:count];
            }
            finishOne();
        });
    } error:^(int errCode, NSString * _Nonnull message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            finishOne();
        });
    }];

    [[AppService sharedAppService] groupWaitAcceptList:^(NSArray<WaitAcceptList *> * _Nonnull groups) {
        [weakSelf updateGroupNotificationConversationWithWaitAcceptList:groups];
        dispatch_async(dispatch_get_main_queue(), ^{
            finishOne();
        });
    } error:^(int errCode, NSString * _Nonnull message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            finishOne();
        });
    }];
}

- (void)updateGroupNotificationConversationWithWaitAcceptList:(NSArray<WaitAcceptList *> *)groups {
    NSMutableArray<WaitAcceptList *> *pendingGroups = [NSMutableArray array];
    WaitAcceptList *latest = nil;
    for (WaitAcceptList *item in groups) {
        if (item.accept != 0 || [item isExpiredGroupInvitation]) {
            continue;
        }
        [pendingGroups addObject:item];
        if (!latest || item.updateTime > latest.updateTime) {
            latest = item;
        }
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        FootChatConversation *conversation = [self groupNotificationConversation];
        NSString *signatureKey = [self pendingRequestSignatureKey];
        // WSRefrshGroup 会让会话页重新请求 /friend/list。原来每次连接都无条件发出，
        // 即使群邀请没有任何变化。现在只在群邀请状态真的变了时才发。
        BOOL hadPendingSignature = [[NSUserDefaults standardUserDefaults] stringForKey:signatureKey].length > 0;
        // 红色数字 = 未处理群邀请数量，全部处理（接受/拒绝/删除/过期）后才消失。
        [self setPendingGroupNotificationCount:(NSInteger)pendingGroups.count];
        if (pendingGroups.count == 0) {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:signatureKey];
            [[NSUserDefaults standardUserDefaults] synchronize];
            [[FootChatIMService sharedWFCIMService] clearUnreadStatus:conversation];
            // 2026-12-08 群通知已全部清空（列表为空）：删掉会话列表的「群通知」行和它的摘要，否则还显示「xxx 邀请您加入群聊」。
            // 有新群邀请时 WS 推送会重新生成这一行。
            if (groups.count == 0 &&
                [[FootChatConversationStore sharedManager] getConversationInfo:conversation]) {
                [[FootChatConversationStore sharedManager] removeConversation:conversation clearMessage:YES];
                [[NSNotificationCenter defaultCenter] postNotificationName:kSettingUpdated object:conversation];
            }
            if (hadPendingSignature) {
                [[NSNotificationCenter defaultCenter] postNotificationName:@"WSRefrshGroup" object:nil];
            }
            return;
        }

        NSString *latestId = latest.id.length > 0 ? latest.id : @"";
        NSString *signature = [NSString stringWithFormat:@"%lu_%@_%lld", (unsigned long)pendingGroups.count, latestId, latest.updateTime];
        NSString *lastSignature = [[NSUserDefaults standardUserDefaults] stringForKey:signatureKey];
        FootChatConversationInfo *conversationInfo = [[FootChatConversationStore sharedManager] getConversationInfo:conversation];
        if ([signature isEqualToString:lastSignature] && conversationInfo.lastMessage) {
            // 群邀请与上次完全相同，不需要刷新。
            return;
        }

        FootChatMessage *message = [[FootChatMessage alloc] init];
        message.fromUser = @"group_message";
        long long updateTimeMs = latest.updateTime > 100000000000LL ? latest.updateTime : latest.updateTime * 1000; // 兼容秒级旧数据
        message.serverTime = updateTimeMs > 0 ? updateTimeMs : (long long)([[NSDate date] timeIntervalSince1970] * 1000);
        // messageUid 要和 WS 群邀请推送、clearUnreadStatus 写入的 readed 同为雪花 ID 量级（起始 2021-01-01，左移 22 位）。
        // 原来直接用毫秒时间戳，点开过一次群通知后 readed 远大于它，新的群邀请永远不计未读。
        // 同一条最新邀请得到同一个 uid，重复同步只会更新这条消息，不会重复加未读。
        message.messageUid = (message.serverTime - 1609459200000LL) << 22;
        message.status = Message_Status_Sent;
        message.direction = MessageDirection_Receive;
        message.conversation = conversation;

        FootChatTextMessageContent *content = [[FootChatTextMessageContent alloc] init];
        content.text = pendingGroups.count > 1 ?
        [NSString stringWithFormat:(_isChinese ? @"您有%lu条群邀请待处理" : @"You have %lu pending group invitations"), (unsigned long)pendingGroups.count] :
        (_isChinese ? @"您有一条群邀请待处理" : @"You have a pending group invitation");
        message.content = content;

        [[FootChatMessageStore sharedManager] storeMessageAndUpdateConversation:message];
        [[NSUserDefaults standardUserDefaults] setObject:signature forKey:signatureKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"WSRefrshGroup" object:nil];
    });
}

// 我的 → 通知 → 系统通知 → "声音"关闭（profile extra.sound == 0）。
- (BOOL)isMessageSoundOff {
    FootChatUserInfo *me = [[FootChatAppCache sharedAppCache] getMyInfo];
    return [FootChatUserProfileExtra mj_objectWithKeyValues:me.extra].sound == 0;
}

// "震动"开关（profile extra.shake == 1 为开）。
- (BOOL)isMessageVibrationOn {
    FootChatUserInfo *me = [[FootChatAppCache sharedAppCache] getMyInfo];
    return [FootChatUserProfileExtra mj_objectWithKeyValues:me.extra].shake == 1;
}

// 前台提示：声音开 → 系统提示音（静音键打开时系统只震动）；声音关、震动开 → 只震动；都关 → 不提示。
- (void)playMessageAlert {
    if (![self isMessageSoundOff]) {
        AudioServicesPlayAlertSound(1007);
    } else if ([self isMessageVibrationOn]) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    }
}

- (BOOL)shouldMuteNotification {
    BOOL isNoDisturbing = [[FootChatIMService sharedWFCIMService] isNoDisturbing];
    
    
    //免打扰
    if (isNoDisturbing) {
        return YES;
    }
    
    //全局静音
    if ([[FootChatIMService sharedWFCIMService] isGlobalSilent]) {
        return YES;
    }
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
//    [[AppService sharedAppService] getUserInfo:userId
//                                       success:^(FootChatUserInfo * _Nonnull userInfo) {
//        if (userInfo.userExtra.sound == 0) {
//            return;
//        }
//    } error:^(int errCode, NSString * _Nonnull message) {
//        
//    }];
    // "声音"开关只控制提示音，不再决定是否通知。原来声音关闭时这里返回 YES，
    // 后台本地通知、前台提示整个不出现，表现为"关掉声音就收不到消息推送"。声音判断见 isMessageSoundOff。

    BOOL pcOnline = [[FootChatIMService sharedWFCIMService] getPCOnlineInfos].count > 0;
    BOOL muteWhenPcOnline = [[FootChatIMService sharedWFCIMService] isMuteNotificationWhenPcOnline];
    
    if(pcOnline && muteWhenPcOnline) {
        return YES;
    }
    
    return NO;
}

// 前台收到新消息时的提示音和震动。原项目只在后台弹本地通知时响铃，前台没有任何提示。
// 规则与后台通知一致：遵守全局免打扰/静音（shouldMuteNotification）、声音/震动开关（playMessageAlert）、会话免打扰（isSilent）、
// 系统通知总开关（kIsAllowNotification）；只提示别人发来、需要计数的新消息；
// 正在查看的那个会话不提示；历史补拉、超过 3 秒的旧消息不提示；2 秒内最多一次，避免批量到达时连响。
// 使用系统提示音 + 震动（AudioServicesPlayAlertSound），会遵守手机的静音键：静音时只震动。
- (void)playForegroundAlertForMessages:(NSArray<FootChatMessage *> *)messages {
    if (messages.count == 0 || [FootChatSocketService sharedInstance].processingRemoteHistory) return;
    if ([NSUserDefaults.standardUserDefaults boolForKey:kIsAllowNotification]) return; // YES 为关闭
    if ([self shouldMuteNotification]) return;

    static CFAbsoluteTime lastAlert = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - lastAlert < 2.0) return;

    FootChatConversation *viewing = nil;
    UIViewController *top = self.window.rootViewController;
    while (top.presentedViewController) top = top.presentedViewController;
    if ([top isKindOfClass:UITabBarController.class]) top = ((UITabBarController *)top).selectedViewController;
    if ([top isKindOfClass:UINavigationController.class]) top = ((UINavigationController *)top).topViewController;
    if ([top isKindOfClass:FootChatMessageVC.class]) viewing = ((FootChatMessageVC *)top).conversation;

    NSString *me = [FootChatNetworkService sharedInstance].userId;
    for (FootChatMessage *msg in messages) {
        if (msg.direction != MessageDirection_Receive || [msg.fromUser isEqualToString:me]) continue;
        int flag = (int)[msg.content.class performSelector:@selector(getContentFlags)];
        if (!(flag & 0x02)) continue; // 只提示计入未读的消息（控制类、正在输入等不响）
        if ([[NSDate date] timeIntervalSince1970] - (msg.serverTime - [FootChatNetworkService sharedInstance].serverDeltaTime) / 1000 > 3) continue;
        if (viewing && viewing.type == msg.conversation.type && [viewing.target isEqualToString:msg.conversation.target]) continue;
        FootChatConversationInfo *info = [[FootChatIMService sharedWFCIMService] getConversationInfo:msg.conversation];
        if (info.isSilent) continue;
        lastAlert = now;
        [self playMessageAlert];
        return;
    }
}

- (void)onReceiveMessage:(NSArray<FootChatMessage *> *)messages hasMore:(BOOL)hasMore {
    // 前台历史同步不需要每批同步读库；后台通知仍使用即时、准确的角标。
    BOOL isBackground = UIApplication.sharedApplication.applicationState == UIApplicationStateBackground;
    NSInteger count = isBackground ? [self updateBadgeNumber] : 0;
    if (!isBackground) [self scheduleBadgeRefresh];
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground) {
        if([self shouldMuteNotification]) {
            return;
        }
        
        for (FootChatMessage *msg in messages) {
            [self notificationForMessage:msg badgeCount:count];
        }
        
    } else if([UIApplication sharedApplication].applicationState == UIApplicationStateActive) {
        [self playForegroundAlertForMessages:messages];
        FootChatPCLoginRequestMessageContent *pcLoginRequest;
        for (FootChatMessage *msg in messages) {
            if (([[NSDate date] timeIntervalSince1970] - (msg.serverTime - [FootChatNetworkService sharedInstance].serverDeltaTime)/1000) < 60) {
                if ([msg.content isKindOfClass:[FootChatPCLoginRequestMessageContent class]]) {
                    pcLoginRequest = (FootChatPCLoginRequestMessageContent *)msg.content;
                }
            }
        }
        if (pcLoginRequest) {
            __block UINavigationController *nav;
            if ([self.window.rootViewController isKindOfClass:[UINavigationController class]]) {
                nav = (UINavigationController *)self.window.rootViewController;
            } else if ([self.window.rootViewController isKindOfClass:[UITabBarController class]]) {
                UITabBarController *tab = (UITabBarController *)self.window.rootViewController;
                [tab.viewControllers enumerateObjectsUsingBlock:^(__kindof UIViewController * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                    if ([obj isKindOfClass:[UINavigationController class]]) {
                        nav = obj;
                        *stop = YES;
                    }
                }];
            }
            
            if (nav) {
                PCLoginConfirmViewController *vc2 = [[PCLoginConfirmViewController alloc] init];
                vc2.sessionId = pcLoginRequest.sessionId;
                vc2.platform = pcLoginRequest.platform;
                vc2.modalPresentationStyle = UIModalPresentationFullScreen;
                [self.window.rootViewController presentViewController:vc2 animated:YES completion:nil];
            } else {
                NSLog(@"怎么样才能模态弹出PC登录确认画面呢？");
            }
            
        }
    }
}

- (void)applyApplicationBadgeNumber:(NSInteger)count {
    NSInteger safeCount = MAX(0, count);
    dispatch_block_t updateBlock = ^{
        if (@available(iOS 16.0, *)) {
            [[UNUserNotificationCenter currentNotificationCenter] setBadgeCount:safeCount
                                                           withCompletionHandler:^(NSError * _Nullable error) {
                if (error) {
                    NSLog(@"更新桌面角标失败: %@", error);
                }
            }];
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [UIApplication sharedApplication].applicationIconBadgeNumber = safeCount;
#pragma clang diagnostic pop
        }
    };

    if (NSThread.isMainThread) {
        updateBlock();
    } else {
        dispatch_async(dispatch_get_main_queue(), updateBlock);
    }
}

// 该方法是收到消息后的推送推送 applicationIconBadgeNumber
- (void)notificationForMessage:(FootChatMessage *)msg badgeCount:(NSInteger)count {
    //当在后台活跃时收到新消息，需要弹出本地通知。有一种可能时客户端已经收到远程推送，然后由于voip/backgroud fetch在后台拉活了应用，此时会收到接收下来消息，因此需要避免重复通知
    if (([[NSDate date] timeIntervalSince1970] - (msg.serverTime - [FootChatNetworkService sharedInstance].serverDeltaTime)/1000) > 3) {
        return;
    }
    
    if (msg.direction == MessageDirection_Send) {
        return;
    }
    
    // NO 是开启  YES 为关闭 0730
    if ([NSUserDefaults.standardUserDefaults boolForKey:kIsAllowNotification] == YES ||
        [NSUserDefaults.standardUserDefaults boolForKey:kSuspensionNotice] == YES) {
        return; // 有其中一个为关闭状态，则不允许通知 0730
    }
    
    int flag = (int)[msg.content.class performSelector:@selector(getContentFlags)];
    FootChatConversationInfo *info = [[FootChatIMService sharedWFCIMService] getConversationInfo:msg.conversation];
    if(((flag & 0x03) || [msg.content isKindOfClass:[FootChatRecallMessageContent class]]) && !info.isSilent && ![msg.content isKindOfClass:[FootChatCallStartMessageContent class]]) {

      UILocalNotification *localNote = [[UILocalNotification alloc] init];
        if([[FootChatIMService sharedWFCIMService] isHiddenNotificationDetail] && ![msg.content isKindOfClass:[FootChatRecallMessageContent class]]) {
            localNote.alertBody = (_isChinese?@"您收到了新消息":@"You have received a new message");
        } else {
            localNote.alertBody = [msg digest];
            // 2026-11-27 群里 @ 人时文字里存的是 @{uid} 占位符，原来直接当正文弹出，通知里显示成 uid。
            // 和聊天页一样换成群昵称/昵称；不是群消息或没有占位符时原样返回。
            if (msg.conversation.type == Group_Type) {
                localNote.alertBody = [FootChatTextCell resolveMentionTokens:localNote.alertBody inGroup:msg.conversation.target];
            }
        }
        if(msg.conversation.type == SecretChat_Type) {
            localNote.alertBody = (_isChinese?@"您收到了新的密聊消息":@"You have received a new secret chat message");
        }
      if (msg.conversation.type == Single_Type) {
          FootChatUserInfo *sender = [[FootChatUserStore sharedManager] getUserInfo:msg.conversation.target];
        if (sender.displayName) {
            if (@available(iOS 8.2, *)) {
                localNote.alertTitle = sender.displayName;
            } else {
                // Fallback on earlier versions
            }
        }
      } else if(msg.conversation.type == Group_Type) {
          FootChatGroupInfo *group = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:msg.conversation.target];
          FootChatUserInfo *sender = [[FootChatUserStore sharedManager] getUserInfo:msg.fromUser];
          if (sender.displayName && group.displayName) {
              if (@available(iOS 8.2, *)) {
                  localNote.alertTitle = [NSString stringWithFormat:@"%@@%@:", sender.displayName, group.displayName];
              } else {
                  // Fallback on earlier versions
              }
          }else if (sender.displayName) {
              if (@available(iOS 8.2, *)) {
                  localNote.alertTitle = sender.displayName;
              } else {
                  // Fallback on earlier versions
              }
          }
          if (msg.status == Message_Status_Mentioned || msg.status == Message_Status_AllMentioned) {
              if (sender.displayName) {
                  if (_isChinese) {
                      localNote.alertBody = [NSString stringWithFormat:@"%@在群里@了你", sender.displayName];
                  }else {
                      localNote.alertBody = [NSString stringWithFormat:@"%@ @ in the group of you", sender.displayName];
                  }
              } else {
                  if (_isChinese) {
                      localNote.alertBody = @"有人在群里@了你";
                  }else {
                      localNote.alertBody = @"Someone in the group @you";
                  }
              }
                  
          }
      } else if (msg.conversation.type == SecretChat_Type) {
          NSString *userId = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:msg.conversation.target].userId;
          FootChatUserInfo *sender = [[FootChatUserStore sharedManager] getUserInfo:userId];
          if (sender.displayName) {
              if (@available(iOS 8.2, *)) {
                  localNote.alertTitle = sender.displayName;
              } else {
                  // Fallback on earlier versions
              }
          }
      } else if(msg.conversation.type == Channel_Type) {
          FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:msg.conversation.target refresh:NO];
          localNote.alertTitle = channelInfo.name;
      }
        if ([NSUserDefaults.standardUserDefaults boolForKey:kDesktopCornerMark] == YES) { // NO 是开启  YES 为关闭 0730 关闭了角标
            localNote.applicationIconBadgeNumber = 0;
        }else {
            localNote.applicationIconBadgeNumber = count;
        }
        localNote.userInfo = @{@"conversationType" : @(msg.conversation.type), @"conversationTarget" : msg.conversation.target, @"conversationLine" : @(msg.conversation.line), @"messageUid":@(msg.messageUid) };
        // 免打扰/全局静音已在调用前由 shouldMuteNotification 和 isSilent 过滤。"声音"关闭时仍弹通知，只是不响。
        localNote.soundName = [self isMessageSoundOff] ? nil : UILocalNotificationDefaultSoundName;
    
      
        dispatch_async(dispatch_get_main_queue(), ^{
          [[UIApplication sharedApplication] scheduleLocalNotification:localNote];
        });
    }
}
// delegate 未读数量
- (NSInteger)updateBadgeNumber {
    self.badgeRefreshRevision++;
    if ([self isApplicationBadgeDisabled]) {
        [self applyApplicationBadgeNumber:0];
        return 0;
    }
    NSArray<NSDictionary *> *rows = [[FootChatConversationStore sharedManager]
        getBadgeUnreadCounts:@[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type), @(Chatroom_Type), @(Things_Type)]];
    return [self applyBadgeUnreadRows:rows];
}

// 底部"消息"红点在主线程同步查角标（getBadgeUnreadCounts 统计所有会话未读），会话多时卡 5 秒以上（Rustrak QXQ-IOS-1-1）。
// 改为后台查询，回主线程更新。切账号 / 期间有更新的快照时丢弃旧结果，与 scheduleBadgeRefresh 一致。
- (void)updateBadgeNumberAsync:(void (^)(NSInteger count))completion {
    NSUInteger revision = ++self.badgeRefreshRevision;
    if ([self isApplicationBadgeDisabled]) {
        [self applyApplicationBadgeNumber:0];
        if (completion) completion(0);
        return;
    }
    NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
    id databaseQueue = [WKDB sharedDB].dbQueue;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            NSArray *rows = nil;
            if (databaseQueue == [WKDB sharedDB].dbQueue) {
                rows = [[FootChatConversationStore sharedManager] getBadgeUnreadCounts:
                    @[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type), @(Chatroom_Type), @(Things_Type)]];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!rows || revision != self.badgeRefreshRevision ||
                    databaseQueue != [WKDB sharedDB].dbQueue ||
                    ![userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]]) return;
                NSInteger count = [self applyBadgeUnreadRows:rows];
                if (completion) completion(count);
            });
        }
    });
}

- (BOOL)isApplicationBadgeDisabled {
    return [NSUserDefaults.standardUserDefaults boolForKey:kIsAllowNotification] ||
           [NSUserDefaults.standardUserDefaults boolForKey:kDesktopCornerMark];
}

- (NSInteger)applyBadgeUnreadRows:(NSArray<NSDictionary *> *)rows {
    // NO 是开启  YES 为关闭 0730
    if ([self isApplicationBadgeDisabled]) {
        
        [self applyApplicationBadgeNumber:0];
        return 0;
    }
    NSInteger count = 0;
    for (NSDictionary *row in rows) {
        if ([[FootChatConversationDeleteManager shared] shouldDeleteScheduleWithTarget:row[@"target"]]) continue;
        count += [row[@"unread"] integerValue];
    }
    [self applyApplicationBadgeNumber:count];
    return count;
}

- (NSInteger)updateBadgeNumberWithConversations:(NSArray<FootChatConversationInfo *> *)conversations {
    self.badgeRefreshRevision++;
    NSInteger count = 0;
    if (![self isApplicationBadgeDisabled]) {
        for (FootChatConversationInfo *info in conversations) {
            if (!info.isSilent) count += info.unreadCount.unread;
        }
    }
    [self applyApplicationBadgeNumber:count];
    return count;
}

- (void)scheduleBadgeRefresh {
    self.badgeRefreshPending = YES;
    if (self.badgeRefreshScheduled || self.badgeRefreshInFlight) return;
    self.badgeRefreshScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        self.badgeRefreshScheduled = NO;
        self.badgeRefreshPending = NO;
        if ([self isApplicationBadgeDisabled]) {
            [self applyApplicationBadgeNumber:0];
            return;
        }
        self.badgeRefreshInFlight = YES;
        NSUInteger revision = self.badgeRefreshRevision;
        NSString *userId = [NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"];
        id databaseQueue = [WKDB sharedDB].dbQueue;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                NSArray *rows = nil;
                if (databaseQueue == [WKDB sharedDB].dbQueue) {
                    rows = [[FootChatConversationStore sharedManager] getBadgeUnreadCounts:
                        @[@(Single_Type), @(Group_Type), @(Channel_Type), @(SecretChat_Type), @(Chatroom_Type), @(Things_Type)]];
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.badgeRefreshInFlight = NO;
                    // 切账号或列表已应用更新快照时，不让旧查询覆盖新角标。
                    if (rows && revision == self.badgeRefreshRevision &&
                        databaseQueue == [WKDB sharedDB].dbQueue &&
                        [userId isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:@"savedUserId"]]) {
                        [self applyBadgeUnreadRows:rows];
                    }
                    if (self.badgeRefreshPending) [self scheduleBadgeRefresh];
                });
            }
        });
    });
}

- (void)onRecallMessageNotif:(NSNotification *)notif {
    [self onRecallMessage:[[notif object] longLongValue]];
}

- (void)onRecallMessage:(long long)messageUid {
    [self cancelNotification:messageUid];
    BOOL isBackground = UIApplication.sharedApplication.applicationState == UIApplicationStateBackground;
    NSInteger count = isBackground ? [self updateBadgeNumber] : 0;
    if (!isBackground) [self scheduleBadgeRefresh];
    
    if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground) {
        if([self shouldMuteNotification]) {
            return;
        }
        FootChatMessage *msg = [[FootChatIMService sharedWFCIMService] getMessageByUid:messageUid];
        if(msg) {
            [self notificationForMessage:msg badgeCount:count];
        }
    }
}

- (void)onDeleteMessageNotif:(NSNotification *)notif {
    [self onDeleteMessage:[[notif object] longLongValue]];
}

- (void)onDeleteMessage:(long long)messageUid {
    [self cancelNotification:messageUid];
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) [self updateBadgeNumber];
    else [self scheduleBadgeRefresh];
}

- (BOOL)cancelNotification:(long long)messageUid {
    __block BOOL canceled = NO;
    [[[UIApplication sharedApplication] scheduledLocalNotifications] enumerateObjectsUsingBlock:^(UILocalNotification * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if([obj.userInfo[@"messageUid"] longLongValue] == messageUid) {
            [[UIApplication sharedApplication] cancelLocalNotification:obj];
            *stop = YES;
            canceled = YES;
        }
    }];
    return YES;
}

- (void)jumpToLoginViewController:(BOOL)isKickedOff {
    [self.applicationCoordinator showLoginForKickedOff:isKickedOff];
}

- (void)onConnectionStatusChanged:(ConnectionStatus)status {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (status == kConnectionStatusRejected || status == kConnectionStatusTokenIncorrect ||
            status == kConnectionStatusSecretKeyMismatch || status == kConnectionStatusKickedoff) {
            if(status == kConnectionStatusKickedoff) {
                [self jumpToLoginViewController:YES];
            }
            
            [[FootChatNetworkService sharedInstance] disconnect:YES clearSession:NO];
            [[FootChatSocketService sharedInstance] disconnect:YES clearSession:NO];

            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedToken"];
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedUserId"];
            [[AppService sharedAppService] clearAppServiceAuthInfos];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
//            [KeyChainTool saveData:UNString(@"%.03lf", [NSDate.date timeIntervalSince1970]) withIdentifier:@"kCustomerService_TimeInterval"];
        } else if (status == kConnectionStatusLogout) {
            BOOL alreadyShowLoginVC = NO;
            if([self.window.rootViewController isKindOfClass:UINavigationController.class]) {
                UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
                if(nav.viewControllers.count == 1 && [nav.viewControllers[0] isKindOfClass:FootChatLoginVC.class]) {
                    alreadyShowLoginVC = YES;
                }
            }
            
            if(!alreadyShowLoginVC) {
                [self jumpToLoginViewController:NO];
            }
            
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedToken"];
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"savedUserId"];
            [[AppService sharedAppService] clearAppServiceAuthInfos];
            [[OrgService sharedOrgService] clearOrgServiceAuthInfos];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
            self.firstConnected = NO;
        } else if(status == kConnectionStatusConnected) {
            // 每次 WebSocket 连接成功都补拉一次，不能依赖会话列表页面是否已创建。
            // 2026-12-08 SEQ 阶段（与 Mac 一致）：先用 /message/loadAllHistoryAsync 补每个会话最近 20 条，结束后按 /conversation/list 刷新服务端未读；
            // 更早的消息在聊天页翻页时按 seq 补缺口。接口未部署（正式服）时走原来的 /loadRemoteMessage，旧接口不动。
            void (^syncSettings)(void) = ^{
                [[AppService sharedAppService] syncConversationSettings:nil error:^(int errCode, NSString *message) {
                    NSLog(@"sync conversation settings failed, code: %d, message: %@", errCode, message);
                }];
            };
            [[FootChatSocketService sharedInstance] startRecentHistorySync:syncSettings unavailable:^{
                [[AppService sharedAppService] loadRemoteMessage:^(NSArray<FootChatConversationInfo *> *groups) {
                    syncSettings();
                } error:^(int errCode, NSString *message) {
                    NSLog(@"load remote message failed, code: %d, message: %@", errCode, message);
                    syncSettings();
                }];
            }];
            [self syncPendingRequestLists];
            if(!self.firstConnected) {
                self.firstConnected = YES;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self prepardDataForShareExtension];
                });
                
                [[OrgService sharedOrgService] login:^{
                    NSLog(@"on org service login success");
                    [[FootChatOrganizationCache sharedCache] loadMyOrganizationInfos];
                } error:^(int errCode) {
                    NSLog(@"on org service login failure");
                }];
            }
        } else if(status == kConnectionStatusNotLicensed) {
            NSLog(@"专业版IM服务没有授权或者授权过期！！！");
            [self.window.rootViewController.view makeToast:(self->_isChinese?@"专业版IM服务没有授权或者授权过期！！！":@"Pro IM service is not authorized or expired!!") duration:3 position:CSToastPositionCenter];
        } else if(status == kConnectionStatusTimeInconsistent) {
            NSLog(@"服务器和客户端时间相差太大！！！");
            [self.window.rootViewController.view makeToast:(self->_isChinese?@"服务器和客户端时间相差太大！！！":@"Server and client time difference is too big!!") duration:3 position:CSToastPositionCenter];
        }
    });
}

- (void)onConnectToServer:(NSString *)host ip:(NSString *)ip port:(int)port {
    NSLog(@"connect to server %@,%@,%d", host, ip, port);
}

- (void)setupNavBar {
    [FootChatConfigManager.globalManager setSelectedTheme:ThemeType_White];
//    [[FootChatConfigManager globalManager] setupNavBar];
    [self setupNaviTabbar];
}
/**
 * navi  tabber  setup
 */
- (void)setupNaviTabbar {
    [UINavigationBar.appearance setTintColor:UIColor.blackColor];
    [UINavigationBar.appearance setBarTintColor:UIColor.whiteColor];
    [UINavigationBar.appearance setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor}];
    [UIApplication sharedApplication].statusBarStyle = UIStatusBarStyleDefault;
    [UITabBar appearance].backgroundColor = UIColor.whiteColor;
//    [UITabBar appearance].backgroundImage = UIImage.new;
//    [UITabBar appearance].translucent = NO;
    if (@available(iOS 13.0, *)) {
        self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        UINavigationBarAppearance *navBar = [[UINavigationBarAppearance alloc] init];
        navBar.backgroundColor = UIColor.whiteColor;
        navBar.shadowColor = UIColor.clearColor;
        [navBar setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor}];
        UINavigationBar.appearance.standardAppearance = navBar;
        UINavigationBar.appearance.scrollEdgeAppearance = navBar;
    }
    
    [[UINavigationBar appearance] setBackgroundImage:[[UIImage alloc] init] forBarMetrics:UIBarMetricsDefault];
    [[UINavigationBar appearance] setShadowImage:[[UIImage alloc] init]];
}

- (BOOL)application:(UIApplication *)application handleOpenURL:(NSURL *)url {
    return [self.applicationCoordinator handleURLString:url.absoluteString
                                   navigationController:application.delegate.window.rootViewController.navigationController];
}

- (BOOL)handleUrl:(NSString *)str withNav:(UINavigationController *)navigator {
    return [self.applicationCoordinator handleURLString:str navigationController:navigator];
}
- (MBProgressHUD *)startProgress:(NSString *)text inView:(UIView *)view {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:view animated:YES];
    hud.label.text = text;
    [hud showAnimated:YES];
    return hud;
}

- (MBProgressHUD *)stopProgress:(MBProgressHUD *)hud inView:(UIView *)view finishText:(NSString *)text {
    [hud hideAnimated:YES];
    if(text) {
        hud = [MBProgressHUD showHUDAddedTo:view animated:YES];
        hud.mode = MBProgressHUDModeText;
        hud.label.text = text;
        hud.offset = CGPointMake(0.f, MBProgressMaxOffset);
        [hud hideAnimated:YES afterDelay:1.f];
    }
    return hud;
}


#pragma mark - UNUserNotificationCenterDelegate
//将要推送
- (void)userNotificationCenter:(UNUserNotificationCenter *)center willPresentNotification:(UNNotification *)notification withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler API_AVAILABLE(ios(10.0)){
    NSLog(@"----------willPresentNotification");
    // 前台由本地按会话（排除免打扰）计算角标；采用推送 payload 的 badge 会覆盖本地值，把免打扰会话也计入。
    completionHandler(UNNotificationPresentationOptionNone);
    [self scheduleBadgeRefresh];
}
//已经完成推送
- (void)userNotificationCenter:(UNUserNotificationCenter *)center didReceiveNotificationResponse:(UNNotificationResponse *)response withCompletionHandler:(void (^)(void))completionHandler API_AVAILABLE(ios(10.0)){
    NSLog(@"============didReceiveNotificationResponse");
    // 原来点击通知什么都不做，只回到 App 上次的位置。现在点击（默认动作）打开对应会话。
    if ([response.actionIdentifier isEqualToString:UNNotificationDefaultActionIdentifier]) {
        [self openConversationFromNotification:response.notification.request.content.userInfo attempt:0];
    }
    NSString *categoryID = response.notification.request.content.categoryIdentifier;
    if ([categoryID isEqualToString:@"categoryIdentifier"]) {
        if ([response.actionIdentifier isEqualToString:@"enterApp"]) {
            if (@available(iOS 10.0, *)) {
                
            } else {
                // Fallback on earlier versions
            }
        }else{
            NSLog(@"No======");
        }
    }
    completionHandler();
}


// 从通知 userInfo 取出会话：
// - App 自己弹的本地通知：conversationType / conversationTarget / conversationLine（notificationForMessage:）。
// - 苹果推送：兼容野火推送服务的 wfc 字段（convType/target/line/sender），以及常见的顶层字段名。
- (FootChatConversation *)conversationFromNotificationUserInfo:(NSDictionary *)userInfo {
    if (![userInfo isKindOfClass:NSDictionary.class]) return nil;
    NSMutableArray<NSDictionary *> *sources = [NSMutableArray arrayWithObject:userInfo];
    for (NSString *key in @[@"wfc", @"data", @"payload", @"message"]) {
        id v = userInfo[key];
        if ([v isKindOfClass:NSString.class]) {
            NSData *d = [(NSString *)v dataUsingEncoding:NSUTF8StringEncoding];
            v = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        }
        if ([v isKindOfClass:NSDictionary.class]) [sources addObject:v];
    }
    id (^pick)(NSArray<NSString *> *) = ^id(NSArray<NSString *> *keys) {
        for (NSDictionary *src in sources) for (NSString *k in keys) {
            id v = src[k];
            if (v && v != NSNull.null && [[v description] length] > 0) return v;
        }
        return nil;
    };
    id typeValue = pick(@[@"conversationType", @"convType", @"conversation_type", @"chatType", @"direction"]);
    NSString *target = [pick(@[@"conversationTarget", @"target", @"targetId", @"gid", @"groupId"]) description];
    if (typeValue == nil) return nil;
    int type = [typeValue intValue];
    if (type != Single_Type && type != Group_Type && type != Channel_Type) return nil;
    // 单聊推送里 target 常是接收者（自己），会话对象应是发送者。
    NSString *myId = [FootChatNetworkService sharedInstance].userId;
    if (type == Single_Type && (target.length == 0 || [target isEqualToString:myId])) {
        target = [pick(@[@"sender", @"fromUser", @"from", @"senderId"]) description];
    }
    if (target.length == 0) return nil;
    int line = [pick(@[@"conversationLine", @"line"]) intValue];
    return [FootChatConversation conversationWithType:type target:target line:line];
}

- (void)openConversationFromNotification:(NSDictionary *)userInfo attempt:(NSUInteger)attempt {
    FootChatConversation *conversation = [self conversationFromNotificationUserInfo:userInfo];
#if DEBUG
    if (attempt == 0) {
        // 只打印字段名，不打印取值，用来确认推送服务实际下发了哪些字段。
        NSMutableArray *nested = [NSMutableArray array];
        for (NSString *k in userInfo.allKeys) {
            if ([userInfo[k] isKindOfClass:NSDictionary.class]) {
                [nested addObject:[NSString stringWithFormat:@"%@{%@}", k, [[userInfo[k] allKeys] componentsJoinedByString:@","]]];
            }
        }
        NSLog(@"[Notif open] keys=%@ nested=%@ resolved=%d type=%d",
              [userInfo.allKeys componentsJoinedByString:@","], [nested componentsJoinedByString:@" "],
              conversation != nil, conversation ? (int)conversation.type : -1);
    }
#endif
    if (!conversation) return;

    UITabBarController *tab = [self.window.rootViewController isKindOfClass:UITabBarController.class]
        ? (UITabBarController *)self.window.rootViewController : nil;
    UINavigationController *nav = tab.viewControllers.count > 0 && [tab.viewControllers[0] isKindOfClass:UINavigationController.class]
        ? (UINavigationController *)tab.viewControllers[0] : nil;
    Class lockClass = NSClassFromString(@"FootChatNumberVC");
    BOOL locked = NO;
    for (UIViewController *vc in tab.viewControllers) {
        UIViewController *top = [vc isKindOfClass:UINavigationController.class] ? ((UINavigationController *)vc).topViewController : vc;
        if (lockClass && [top isKindOfClass:lockClass]) locked = YES;
    }
    // 冷启动时主界面还没建好、或正在显示应用锁密码页：稍后再试，不绕过应用锁。
    if (!nav || locked || tab.presentedViewController) {
        if (attempt < 20) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self openConversationFromNotification:userInfo attempt:attempt + 1];
            });
        }
        return;
    }
    // 已经在这个会话里就不重复打开。
    FootChatMessageVC *current = [nav.topViewController isKindOfClass:FootChatMessageVC.class] ? (FootChatMessageVC *)nav.topViewController : nil;
    tab.selectedIndex = 0;
    if (current && current.conversation.type == conversation.type && [current.conversation.target isEqualToString:conversation.target]) {
        return;
    }
    FootChatMessageVC *mvc = [[FootChatMessageVC alloc] init];
    mvc.conversation = conversation;
    mvc.hidesBottomBarWhenPushed = YES;
    [nav popToRootViewControllerAnimated:NO];
    [nav pushViewController:mvc animated:YES];
}

#pragma mark - QrCodeDelegate
- (void)showQrCodeViewController:(UINavigationController *)navigator type:(int)type target:(NSString *)target {
    [self.applicationCoordinator showQRCodeFromNavigationController:navigator type:type target:target];
}

- (void)scanQrCode:(UINavigationController *)navigator {
    [self.applicationCoordinator scanQRCodeFromNavigationController:navigator];
}

#ifdef WFC_PTT
- (void)playPttRing:(NSString *)ring {
    NSURL *url = [[NSBundle mainBundle] URLForResource:ring withExtension:@"m4a"];
    NSError *error = nil;
    self.audioPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&error];
    if (!error) {
        self.audioPlayer.numberOfLoops = 0;
        self.audioPlayer.volume = 1.0;
        [self.audioPlayer prepareToPlay];
        [self.audioPlayer play];
    }
}

#pragma - mark WFPttDelegate
- (void)didConversation:(FootChatConversation *)conversation startTalkingUser:(NSString *)userId {
    [self playPttRing:@"ptt_begin"];
}

- (void)didConversation:(FootChatConversation *)conversation endTalkingUser:(NSString *)userId {
    [self playPttRing:@"ptt_end"];
}
- (void)didConversation:(FootChatConversation *)conversation amplitudeUpdate:(int)amplitude ofUser:(NSString *)userId {
    NSLog(@"on ptt user %@ speak %d", userId, amplitude);
}
#endif
@end

#pragma mark - UIScene 生命周期

@interface QXQSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation QXQSceneDelegate

- (AppDelegate *)appDelegate {
    id delegate = UIApplication.sharedApplication.delegate;
    return [delegate isKindOfClass:[AppDelegate class]] ? delegate : nil;
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) return;
    AppDelegate *app = self.appDelegate;
    if (!self.window) {
        self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    }
    app.window = self.window;
    [app qxq_startApplicationWithLaunchOptions:nil];
    [self.window makeKeyAndVisible];
    for (UIOpenURLContext *context in connectionOptions.URLContexts) {
        [app application:UIApplication.sharedApplication handleOpenURL:context.URL];
    }
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    [self.appDelegate applicationDidBecomeActive:UIApplication.sharedApplication];
}

- (void)sceneWillResignActive:(UIScene *)scene {
    [self.appDelegate applicationWillResignActive:UIApplication.sharedApplication];
}

- (void)sceneWillEnterForeground:(UIScene *)scene {
    [self.appDelegate applicationWillEnterForeground:UIApplication.sharedApplication];
}

- (void)sceneDidEnterBackground:(UIScene *)scene {
    [self.appDelegate applicationDidEnterBackground:UIApplication.sharedApplication];
}

@end
