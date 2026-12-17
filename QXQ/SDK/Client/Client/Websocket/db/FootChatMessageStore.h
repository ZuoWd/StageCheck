//
//  FootChatMessageStore.h
//  WFChatClient
//
//  Created by wtb on 2025/8/30.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "FootChatMessage.h"
#import "WKDB.h"
#import "FootChatUnreadCount.h"
#import "FootChatConversationSearchInfo.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FootChatMessagePosition) {
    FootChatMessagePositionNew,      // 新消息（serverTime 比已存的最大值大）
    FootChatMessagePositionHistory,  // 历史消息（serverTime 比已存的最小值小）
    FootChatMessagePositionMiddle,   // 介于最小和最大之间（补齐/同步时可能出现）
    FootChatMessagePositionFirst     // 表中没有消息，第一条
};


@interface FootChatMessageStore : NSObject

+ (instancetype)sharedManager;

// 初始化数据库
- (void)setupDB;

- (long)insertMessage:(FootChatMessage *)message;

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                           contentTypes:(NSArray<NSNumber *> *)contentTypes
                               fromTime:(NSUInteger)fromTime
                                  count:(NSInteger)count
                               withUser:(NSString *)user;

- (void)getMessagesV2:(FootChatConversation *)conversation
         contentTypes:(NSArray<NSNumber *> *)contentTypes
             fromTime:(NSUInteger)fromTime
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock;

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                          messageStatus:(NSArray<NSNumber *> *)messageStatus
                                   from:(NSUInteger)fromIndex
                                  count:(NSInteger)count
                               withUser:(NSString *)user;

- (void)getMessagesV2:(FootChatConversation *)conversation
        messageStatus:(NSArray<NSNumber *> *)messageStatus
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock;

- (NSArray<FootChatMessage *> *)getMessages:(NSArray<NSNumber *> *)conversationTypes
                                 lines:(NSArray<NSNumber *> *)lines
                          contentTypes:(NSArray<NSNumber *> *)contentTypes
                                  from:(NSUInteger)fromIndex
                                 count:(NSInteger)count
                               withUser:(NSString *)user;

- (void)getMessagesV2:(NSArray<NSNumber *> *)conversationTypes
                lines:(NSArray<NSNumber *> *)lines
         contentTypes:(NSArray<NSNumber *> *)contentTypes
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock;

- (NSArray<FootChatMessage *> *)getMessages:(NSArray<NSNumber *> *)conversationTypes
                                 lines:(NSArray<NSNumber *> *)lines
                         messageStatus:(NSArray<NSNumber *> *)messageStatus
                                  from:(NSUInteger)fromIndex
                                 count:(NSInteger)count
                               withUser:(NSString *)user;

- (void)getUserMessagesV2:(NSString *)userId
             conversation:(FootChatConversation *)conversation
             contentTypes:(NSArray<NSNumber *> *)contentTypes
                     from:(NSUInteger)fromIndex
                    count:(NSInteger)count
                  success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                    error:(void(^)(int error_code))errorBlock;

- (void)getMessagesV2:(NSArray<NSNumber *> *)conversationTypes
                lines:(NSArray<NSNumber *> *)lines
        messageStatus:(NSArray<NSNumber *> *)messageStatus
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock;

- (NSArray<FootChatMessage *> *)getUserMessages:(NSString *)userId
                               conversation:(FootChatConversation *)conversation
                               contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       from:(NSUInteger)fromIndex
                                      count:(NSInteger)count;

- (NSArray<FootChatMessage *> *)getUserMessages:(NSString *)userId
                          conversationTypes:(NSArray<NSNumber *> *)conversationTypes
                                      lines:(NSArray<NSNumber *> *)lines
                               contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       from:(NSUInteger)fromIndex
                                      count:(NSInteger)count;

- (void)getUserMessagesV2:(NSString *)userId
          conversationTypes:(NSArray<NSNumber *> *)conversationTypes
                      lines:(NSArray<NSNumber *> *)lines
               contentTypes:(NSArray<NSNumber *> *)contentTypes
                       from:(NSUInteger)fromIndex
                      count:(NSInteger)count
                    success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                    error:(void(^)(int error_code))errorBlock;

- (FootChatMessage *)getMessage:(long)messageId db:(FMDatabase *)db;

- (FootChatMessage *)getDBMessage:(long)messageId;
- (BOOL)deleteMessageByUid:(long)messageUid;

/// 2026-12-03 删除时留"墓碑"（t_message_tombstone）：服务端重推、补拉同一条时不再写回来。
/// state 同 PC del_state：1 本地删除、2 撤回、3 服务端删除。原消息还没到时也会留墓碑，到达时被拦下。
typedef NS_ENUM(NSInteger, FootChatTombstoneState) {
    FootChatTombstoneLocalDelete = 1,
    FootChatTombstoneRecall = 2,
    FootChatTombstoneServerDelete = 3,
};
- (BOOL)deleteMessageByUid:(long long)messageUid tombstone:(FootChatTombstoneState)state;
/// 去掉已留墓碑的消息（按 messageUid；自己发出的回显再按本地 messageId）。命中本地 messageId 的回显会把它的 uid 也记成墓碑。
- (NSArray<FootChatMessage *> *)filterTombstonedMessages:(NSArray<FootChatMessage *> *)messages;


- (FootChatMessage *)getMessageByUid:(long long)messageUid db:(FMDatabase *)db;

- (FootChatMessage *)getDBMessageByUid:(long long)messageUid;

/// 2026-12-08 SEQ 阶段（参照 Mac getHistoryGapAnchor）：翻页前按本地 seq 是否连续判断要不要向服务器补拉。
/// anchorUid：上滑时为当前最旧一条的 uid，0 表示首屏。返回需要补拉的锚点（首屏为 @0），本地连续返回 nil。
/// 锚点没有 seq（老消息、老版本升级上来的）时返回锚点本身，交给服务器判断；返回空后由调用方记住不再补拉。
- (NSNumber *)historyGapAnchorForConversation:(FootChatConversation *)conversation anchorUid:(long long)anchorUid count:(NSInteger)count;


- (FootChatUnreadCount *)getUnreadCount:(FootChatConversation *)conversation;

- (FootChatUnreadCount *)getUnreadCount:(NSArray<NSNumber *> *)conversationTypes
                              lines:(NSArray<NSNumber *> *)lines;

- (void)clearUnreadStatus:(FootChatConversation *)conversation;

- (void)clearUnreadStatus:(NSArray<NSNumber *> *)conversationTypes
                    lines:(NSArray<NSNumber *> *)lines;

- (void)clearAllUnreadStatus;

- (void)clearMessageUnreadStatus:(long)messageId;

- (void)clearMessageUnreadStatusBefore:(long)messageId conversation:(FootChatConversation *)conversation;

- (BOOL)updateMessage:(long)messageId status:(FootChatMessageStatus)status;

- (void)setMediaMessagePlayed:(long)messageId;

- (BOOL)setMessage:(long)messageId localExtra:(NSString *)extra;

- (void)clearMessages:(NSString *)userId start:(int64_t)start end:(int64_t)end;

- (BOOL)deleteMessage:(long)messageId;

- (BOOL)batchDeleteMessages:(NSArray<NSNumber *> *)messageUids;

- (void)deleteFriendAndRelatedData:(NSString *)friendId;

- (NSMutableDictionary<NSString *, NSNumber *> *)getMessageDelivery:(FootChatConversation *)conversation;

- (void)recall:(FootChatMessage *)msg
       success:(void(^)(void))successBlock
         error:(void(^)(int error_code))errorBlock;

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser;

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser;

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                startTime:(int64_t)startTime
                                  endTime:(int64_t)endTime
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser;

- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword
                                               inConversation:(NSArray<NSNumber *> *)conversationTypes
                                                        lines:(NSArray<NSNumber *> *)lines
                                                     cntTypes:(NSArray<NSNumber *> *)cntTypes
                                                    startTime:(int64_t)startTime
                                                      endTime:(int64_t)endTime
                                                         desc:(BOOL)desc
                                                        limit:(int)limit
                                                       offset:(int)offset
                                             onlyMentionedMsg:(BOOL)onlyMentionedMsg;

- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword
                                               inConversation:(NSArray<NSNumber *> *)conversationTypes
                                                        lines:(NSArray<NSNumber *> *)lines
                                                    startTime:(int64_t)startTime
                                                      endTime:(int64_t)endTime
                                                         desc:(BOOL)desc
                                                        limit:(int)limit
                                                       offset:(int)offset;

- (NSArray<FootChatMessage *> *)searchMentionedMessages:(FootChatConversation *)conversation
                                            keyword:(NSString *)keyword
                                              order:(BOOL)desc
                                              limit:(int)limit
                                             offset:(int)offset;

- (NSArray<FootChatMessage *> *)searchMessage:(NSArray<NSNumber *> *)conversationTypes
                                    lines:(NSArray<NSNumber *> *)lines
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                  keyword:(NSString *)keyword
                                     from:(NSUInteger)fromIndex
                                    count:(NSInteger)count
                                 withUser:(NSString *)withUser;

- (NSArray<FootChatMessage *> *)searchMentionedMessage:(NSArray<NSNumber *> *)conversationTypes
                                             lines:(NSArray<NSNumber *> *)lines
                                           keyword:(NSString *)keyword
                                             order:(BOOL)desc
                                             limit:(int)limit
                                            offset:(int)offset;

- (void)updateMessage:(long)messageId
              content:(FootChatMessageContent *)content;

- (void)updateMessage:(long)messageId
              content:(FootChatMessageContent *)content
            timestamp:(long long)timestamp;

- (void)updateMessage:(long)messageId
           messageUid:(long long)messageUid;

- (int)getMessageCount:(FootChatConversation *)conversation;

//是否是历史消息
- (FootChatMessagePosition)judgeMessagePosition:(FootChatMessage *)message;

//接收到websocket消息后存储在数据库里
- (void)storeOrUpdateMessage:(FootChatMessage *)message;

- (void)storeMessageAndUpdateConversation:(FootChatMessage *)message;

/// 按输入顺序提交接收消息，返回已成功提交前缀中每条消息入库前的位置。
/// 每个事务最多 50 条，约 30ms 后让出数据库队列；失败的事务整体回滚。
- (NSArray<NSNumber *> *)storeReceivedMessages:(NSArray<FootChatMessage *> *)messages;

- (FootChatMessage *)buildMessageFromResultSet:(FMResultSet *)rs;

@end

@class FMDatabase;
/// 2026-12-03 整会话清空消息前调用（同一事务内）：记下清空时间，补拉时不早于它的消息不再写回。target 为 nil 表示所有会话。
FOUNDATION_EXPORT void FootChatRecordConversationCleared(FMDatabase *db, NSInteger type, NSString * _Nullable target);


NS_ASSUME_NONNULL_END
