//
//  FootChatConversationStore.h
//  WFChatClient
//
//  Created by wtb on 2025/8/30.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatConversationInfo.h"
#import "WKDB.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatConversationStore : NSObject

+ (instancetype)sharedManager;

// 初始化数据库
- (void)setupDB;

- (FootChatMessage *)insert:(FootChatConversation *)conversation
                 sender:(NSString *)sender
                content:(FootChatMessageContent *)content
                 status:(FootChatMessageStatus)status
                 notify:(BOOL)notify
                toUsers:(NSArray<NSString *> *)toUsers
             serverTime:(long long)serverTime;

- (NSArray<FootChatConversationInfo *> *)getConversationInfos:(NSArray<NSNumber *> *)conversationTypes
                                                    lines:(NSArray<NSNumber *> *)lines;

/// 仅用于数字角标，不读取消息正文或创建会话/消息模型；排除免打扰会话。
- (NSArray<NSDictionary *> *)getBadgeUnreadCounts:(NSArray<NSNumber *> *)conversationTypes;

- (FootChatConversationInfo *)getConversationInfo:(FootChatConversation *)conversation;

- (void)setConversation:(FootChatConversation *)conversation top:(BOOL)isTop;

- (void)setConversation:(FootChatConversation *)conversation silent:(BOOL)isSilent;

/// 使用服务器返回的完整快照替换单聊、群聊会话设置。
- (void)replaceConversationSettingsWithFriends:(NSArray<NSDictionary *> *)friends
                                        groups:(NSArray<NSDictionary *> *)groups;

/// 应用服务器控制消息或写接口成功后的单条设置。fullState=YES 时缺失字段按关闭处理。
- (void)applyConversationSettingForType:(FootChatConversationType)type
                                 target:(NSString *)target
                                setting:(NSDictionary *)setting
                              fullState:(BOOL)fullState;

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                           contentTypes:(NSArray<NSNumber *> *)contentTypes
                                   from:(NSUInteger)fromIndex
                                   count:(NSInteger)count
                               withUser:(NSString *)user;

/// 2026-11-11 按"时间 + messageId"游标读取会话消息（不限类型），返回时间正序。
/// older=YES 取游标之前（不含游标本身），older=NO 取游标之后；includeCursor=YES 时包含 messageId 等于游标的那条。
- (NSArray<FootChatMessage *> *)qxq_getMessages:(FootChatConversation *)conversation
  cursorTime:(long long)cursorTime
    cursorMessageId:(long long)cursorMessageId
       older:(BOOL)older
      includeCursor:(BOOL)includeCursor
       limit:(NSUInteger)limit
    withUser:(nullable NSString *)user;

/// 按消息时间游标分页读取会话中的媒体消息。older=YES 读取游标之前，NO 读取游标之后。
- (NSArray<FootChatMessage *> *)getMediaMessages:(FootChatConversation *)conversation
                                     contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       cursorTime:(long long)cursorTime
                                  cursorMessageId:(long long)cursorMessageId
                                            older:(BOOL)older
                                            limit:(NSUInteger)limit
                                         withUser:(nullable NSString *)user;

- (void)getMessagesV2:(FootChatConversation *)conversation
          contentTypes:(NSArray<NSNumber *> *)contentTypes
                  from:(NSUInteger)fromIndex
                 count:(NSInteger)count
              withUser:(NSString *)user
               success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock;

- (void)getMentionedMessages:(FootChatConversation *)conversation
                        from:(NSUInteger)fromIndex
                       count:(NSInteger)count
                     success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                       error:(void(^)(int error_code))errorBlock;

- (void)removeConversation:(FootChatConversation *)conversation clearMessage:(BOOL)clearMessage;

- (void)clearMessages:(FootChatConversation *)conversation before:(int64_t)before;

- (void)clearMessages:(FootChatConversation *)conversation;

/// 删除所有消息。removeConversation=YES 时（2026-11-11 起）不再删除会话行：保留置顶/免打扰，
/// 非置顶会话隐藏（会话列表不显示，收到或发出新消息时自动显示）。
- (void)clearAllMessages:(BOOL)removeConversation;

- (void)setConversation:(FootChatConversation *)conversation
              timestamp:(long long)timestamp;

- (long)getFirstUnreadMessageId:(FootChatConversation *)conversation;

- (void)setConversation:(FootChatConversation *)conversation draft:(NSString *)draft;

- (NSString *)getDraft:(FootChatConversation *)conversation;

- (BOOL)markAsUnRead:(FootChatConversation *)conversation syncToOtherClient:(BOOL)sync;

- (NSMutableDictionary<NSString *, NSNumber *> *)getConversationRead:(FootChatConversation *)conversation;
- (void)saveReadDict:(NSDictionary *)dict forConversation:(FootChatConversation *)conversation;
- (void)syncReadTime:(long long)readTime forConversation:(FootChatConversation *)conversation;

// 2026-12-08 SEQ 阶段：服务端未读数（参照 Mac applyMessageUnread / applyServerUnread）。返回红点是否有变化。
/// WS 消息带的未读：seq 比已套用的大才写入。
- (BOOL)applyServerUnread:(NSInteger)unreadCount seq:(long long)seq forConversation:(FootChatConversation *)conversation;
/// /conversation/list、110001 带的未读：本地已读到更新的消息时跳过（lastSendTime<=0 不判断）。
- (BOOL)applyServerUnread:(NSInteger)unreadCount lastSendTime:(long long)lastSendTime forConversation:(FootChatConversation *)conversation;
/// 可见消息缺 seq/unreadCount：回落本地计算。
- (BOOL)resetServerUnreadForConversation:(FootChatConversation *)conversation;
@end

NS_ASSUME_NONNULL_END
