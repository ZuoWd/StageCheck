//
//  FootChatSocketService.h
//  WFChatClient
//
//  Created by wtb on 2025/8/14.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatMessage.h"

NS_ASSUME_NONNULL_BEGIN


static NSString *kGroupInfoUpdatedByWs = @"kGroupInfoUpdatedByWs";
static NSString *kGroupMuteMemberWs = @"kGroupMuteMemberWs";  //单独对群成员禁言
static NSString * const FootChatRemoteHistoryProgressNotification = @"FootChatRemoteHistoryProgressNotification";


#pragma mark - 连接状态&消息监听
/**
 连接状态的监听
 */
@protocol FootChatSocketStatusDelegate <NSObject>

/**
 连接状态变化的回调

 @param status 连接状态
 */
- (void)onConnectionStatusChanged:(int)status;
@end


/**
 连接状态的监听
 */
@protocol FootChatSocketConnectDelegate <NSObject>


/**
 成功连到某个服务的回调

 @param host  服务Host
 @param ip       服务ip
 @param port   服务端口
 */
- (void)onConnectToServer:(NSString *)host ip:(NSString *)ip port:(int)port;
@end


@protocol FootChatSocketTrafficDelegate <NSObject>
- (void)onTrafficData:(int64_t)send recv:(int64_t)recv;
@end

/**
 消息接收的监听
 */
@protocol FootChatSocketMessageDelegate <NSObject>

/**
 接收消息的回调

 @param messages 收到的消息
 @param hasMore 是否还有待接受的消息，UI可以根据此参数决定刷新的时机
 */
- (void)onReceiveMessage:(NSArray *)messages hasMore:(BOOL)hasMore;
@optional
- (void)onRecallMessage:(long long)messageUid;
- (void)onDeleteMessage:(long long)messageUid;

/**
消息已送达到目标用户的回调

@param delivereds 送达报告
*/
- (void)onMessageDelivered:(NSArray *)delivereds;

/**
消息已读的监听
*/
- (void)onMessageReaded:(NSArray *)readeds;
@end


/**
 在线事件的监听
 */
/**
 2026-12-08 WS 每次连接成功后在主线程发出。断线期间的在线事件服务端不补发，
 显示在线状态的可见页面收到后查一次 /queryOtherDevices。在线状态不做定时轮询。
 */
extern NSString *const kQXQPresenceResyncNotification;

/**
 2026-12-08 群被解散，主线程发出。object 为群 ID，userInfo[@"isOwner"] 表示自己是否群主。
 普通成员：会话和聊天记录已删除，聊天页、群设置页应退出。群主：会话保留，聊天页禁止发送。
 */
extern NSString *const kQXQGroupDismissedNotification;

@protocol FootChatSocketOnlineEventDelegate <NSObject>

/**
 在线事件的回调

 @param events 事件
 */
- (void)onOnlineEvent:(NSArray<NSDictionary *> *)events;
@end



/**
 接收消息前的拦截Filter
 */

@protocol FootChatSocketMessageFilter <NSObject>

/**
 是否拦截收到的消息

 @param message 消息
 @return 是否拦截，如果拦截该消息，则ReceiveMessageDelegate回调不会再收到此消息
 */
- (BOOL)onReceiveMessage:(id)message;
@end

@interface FootChatSocketService : NSObject

/**
 连接服务单例

 @return 连接服务单例
 */
+ (instancetype)sharedInstance;


/**
 2026-12-08 kUserOnlineStateUpdated 通知是否为 WS 推送的「userId 上线」事件。
 推送不带设备，显示「在线（设备）」的页面收到后单独查一次该用户，补上设备名。
 HTTP 查询完成后发出的同名通知（模型数组）返回 NO，不会循环查询。
 */
+ (BOOL)isPresenceOnlineNotification:(NSNotification *)notification forUser:(NSString *)userId;

/**
 2026-12-08 群已解散的统一处理：普通成员删除群、会话和聊天记录且之后不再写入；群主保留会话只读。
 ownerUid 为空时用本地群信息判断群主。返回自己是否群主。发出 kQXQGroupDismissedNotification。
 */
- (BOOL)applyGroupDismissed:(NSString *)groupId ownerUid:(NSString *)ownerUid;

/**
 连接状态监听
 */
@property(nonatomic, weak) id<FootChatSocketStatusDelegate> connectionStatusDelegate;

@property(nonatomic, weak) id<FootChatSocketConnectDelegate> connectToServerDelegate;

@property(nonatomic, weak) id<FootChatSocketTrafficDelegate> trafficDataDelegate;

/**
 消息接收监听
 */
@property(nonatomic, weak) id<FootChatSocketMessageDelegate> receiveMessageDelegate;

/**
在线事件监听
*/
@property(nonatomic, weak) id<FootChatSocketOnlineEventDelegate> onlineEventDelegate;

/**
 当前是否处于登录状态
 */
@property(nonatomic, assign, readonly, getter=isLogined) BOOL logined;

/**
 当前的连接状态
 */

@property(nonatomic, assign) int currentConnectionStatus;

// 仅表示正在处理服务端历史流，与 offset 暂存状态分开；UI/好友刷新可据此合并工作。
@property(nonatomic, readonly) BOOL processingRemoteHistory;
// UI-only snapshot: state (running/finished/interrupted), processed, total. Not a sync cursor.
@property(nonatomic, copy, readonly) NSDictionary<NSString *, id> *remoteHistoryProgress;

/**
 当前登录的用户ID
 */
@property(nonatomic, copy, readonly) NSString * _Nullable userId;

// 连接配置
- (void)setServerAddress:(NSString *)host port:(NSInteger)port;
- (NSString *)getClientId;

// 登录/连接
- (int64_t)connect:(NSString *)userId token:(NSString *)token;

// 2026-12-03 备用线路（与 PC BackupLineService 一致）：
// 连接前把完整 WS 地址改写到当前线路的 WS 主机（服务端返回的 token 里带主机，线路切换后要换掉）。
@property (nonatomic, copy) NSString * (^webSocketURLRewriter)(NSString *url);
// 连续自动重连失败达到次数时回调（参数为失败次数），由上层决定是否切到备用线路；连接成功后计数清零。
@property (nonatomic, copy) void (^reconnectFailureHandler)(NSUInteger attempts);
// 回前台恢复连接：不打断 CONNECTING/OPEN，退出登录后不自动恢复。
- (void)resumeConnectionIfNeeded;
// 用户点"未连接"时调用：丢掉当前连接（包括卡在连接中、或已失效的旧连接），立即重连，重连间隔清零。
// 退出登录、被踢（logined = NO）后不重连。
- (void)reconnectNow;
- (void)disconnect:(BOOL)disablePush clearSession:(BOOL)clearSession;
- (void)forceConnect:(NSUInteger)second; // 后台短连
- (void)cancelForceConnect;
- (void)retryConnect;

// 离线消息补拉期间暂存游标，只有收到服务端的补拉结束标记后才提交。
- (void)beginRemoteMessageSync;
- (void)cancelRemoteMessageSync;

// 2026-12-08 SEQ 阶段（参照 Mac RecentHistorySync / ENSURE_HISTORY_MESSAGES）
/// 进入 App / 重连后发起全会话最近消息任务（/message/loadAllHistoryAsync，每会话 20 条），消息走 WS 的 888888/888889。
/// 结束（收到结束标记、任务状态结束或超时）后用 /conversation/list 刷新服务端未读。
/// completion（主线程）：发起请求返回后回调（与原 /loadRemoteMessage 成功回调时机相同），不等消息收完。
/// 接口未部署（code 404）时回调 unavailable（主线程），调用方走原来的 /loadRemoteMessage。
- (void)startRecentHistorySync:(void(^)(void))completion unavailable:(void(^)(void))unavailable;
/// 聊天页翻页补缺口：/message/loadHistoryMessage 拉一页并落库（不响提示音、不算新消息）。
/// msgId：0 最新；>0 锚点 uid。offset：-20~20，负数往更老。completion（主线程）：fetched 返回条数，<0 表示请求失败。
- (void)loadHistoryMessages:(FootChatConversation *)conversation msgId:(long long)msgId offset:(NSInteger)offset
                 completion:(void(^)(NSInteger fetched, BOOL hasMore))completion;

// 消息发送（底层透传）
- (void)sendJSON:(NSDictionary *)json;
- (void)sendMessage:(id)message;
- (void)sendData:(NSData *)data;

- (void)addReceiveMessageFilter:(id<FootChatSocketMessageFilter>)filter;
- (void)removeReceiveMessageFilter:(id<FootChatSocketMessageFilter>)filter;

@end

NS_ASSUME_NONNULL_END
