//
//  AppDelegate.h
//  WUHOIBDK
//
//  Created by WF Chat on 2017/11/5.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
@class FootChatConversationInfo;
@class WaitAcceptList;

/// 未处理群邀请的有无发生变化（会话列表据此刷新群通知红点）。
extern NSString * const kGroupNotificationPendingChanged;

@interface AppDelegate : UIResponder <UIApplicationDelegate>

@property (strong, nonatomic) UIWindow *window;

/// Scene 连接后调用，完成原有 didFinishLaunching 中的启动逻辑（只执行一次）。
- (BOOL)qxq_startApplicationWithLaunchOptions:(NSDictionary *)launchOptions;
- (BOOL)application:(UIApplication *)application handleOpenURL:(NSURL *)url;

- (NSInteger)updateBadgeNumber;
/// 后台线程查询未读数，主线程更新 App 角标后回调（不阻塞主线程）。
- (void)updateBadgeNumberAsync:(void (^)(NSInteger count))completion;
/// 会话列表已经读库时复用快照，避免为角标再查一次数据库。
- (NSInteger)updateBadgeNumberWithConversations:(NSArray<FootChatConversationInfo *> *)conversations;

/// 是否还有未处理（未接受/拒绝且未过期）的群邀请。群通知红点只看这个，点进群通知页不会消除。
- (BOOL)hasPendingGroupNotification;
/// 未处理（未接受、未拒绝、未过期）的群邀请数量，群通知会话显示为红色数字
- (NSInteger)pendingGroupNotificationCount;
/// 立即（不节流）重新拉取待处理群邀请列表并刷新群通知红点。收到群邀请推送时调用。
- (void)refreshPendingGroupNotificationsNow;
/// 用最新的群邀请列表刷新群通知会话和红点状态。
- (void)updateGroupNotificationConversationWithWaitAcceptList:(NSArray<WaitAcceptList *> *)groups;

@end

