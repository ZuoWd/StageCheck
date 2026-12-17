//
//  WKMessageDB.m
//  WFChatClient
//
//  Created by wtb on 2025/8/30.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatMessageStore.h"
#import "MJExtension.h"
#import "FootChatIMService.h"
#import "FootChatSnowflakeGenerator.h"

@interface FootChatMessageStore ()
- (BOOL)writeMessage:(FootChatMessage *)message encodedContent:(NSString *)contentStr
           database:(FMDatabase *)db inserted:(BOOL *)inserted;
@end

@implementation FootChatMessageStore

+ (instancetype)sharedManager {
    static FootChatMessageStore *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[FootChatMessageStore alloc] init];
    });
    return instance;
}

- (void)setupDB {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        // 消息表
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_message ("
         "messageId INTEGER PRIMARY KEY,"
         "messageUid INTEGER UNIQUE,"
         "conversationType INTEGER,"
         "target TEXT,"
         "line INTEGER,"
         "fromUser TEXT,"
         "toUsers TEXT,"
         "content TEXT,"  // JSON 序列化
         "direction INTEGER,"
         "status INTEGER,"
         "serverTime INTEGER,"
         "localExtra TEXT"
         ");"];
        
        //会话的消息已读/已送达时间映射
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_message_delivery ("
         "conversationType INTEGER,"
         "target TEXT,"
         "line INTEGER,"
         "userId TEXT,"
         "timestamp INTEGER,"
         "PRIMARY KEY(conversationType, target, userId)"
         ");"];
        
        //消息类型 -> Flag
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_message_flag ("
         "content_type INTEGER PRIMARY KEY,"
         "content_flag INTEGER"
         ");"];

        // 高频查询索引（低风险：CREATE IF NOT EXISTS）
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_msg_conv_target_line_time ON t_message(conversationType, target, line, serverTime)"];
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_msg_conv_target_uid ON t_message(conversationType, target, messageUid)"];
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_msg_from_time ON t_message(fromUser, serverTime)"];
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_msg_status_conv_target ON t_message(status, conversationType, target)"];
    }];

    // 2026-12-03 新增 seq（服务端会话内序号，与 PC 端一致）。老库补列，老消息为 NULL，之后服务端重推/补拉时回填。
    // 同日新增墓碑表：kind 1=messageUid，2=本地 messageId（还没发出去就删掉的消息，用来拦回显）。seq 留给以后判断缺口。
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_message_tombstone ("
         "kind INTEGER NOT NULL, id INTEGER NOT NULL, state INTEGER, seq INTEGER, createdAt INTEGER, "
         "PRIMARY KEY(kind, id))"];
        // 清空聊天记录 / 删好友时整会话删消息：记下被删消息里最新的 serverTime，补拉时不早于它的消息不再写回。
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_message_cleared ("
         "conversationType INTEGER NOT NULL, target TEXT NOT NULL, clearedBefore INTEGER NOT NULL, "
         "PRIMARY KEY(conversationType, target))"];
        if (![db columnExists:@"seq" inTableWithName:@"t_message"]) {
            NSLog(@"[DB MIGRATE] Adding seq column to t_message");
            [db executeUpdate:@"ALTER TABLE t_message ADD COLUMN seq INTEGER;"];
        }
    }];

    // 索引放到后台串行数据库队列创建，避免消息量较大时阻塞首屏。
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
            [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_msg_conv_target_seq ON t_message(conversationType, target, seq)"];
            // 服务端最多保留 14 天，30 天前的墓碑不会再被用到。
            [db executeUpdate:@"DELETE FROM t_message_tombstone WHERE createdAt < ?",
             @((long long)([[NSDate date] timeIntervalSince1970] * 1000) - 30LL * 24 * 3600 * 1000)];
            [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_msg_conv_target_time ON t_message(conversationType, target, serverTime)"];
            [db executeUpdate:
             @"CREATE INDEX IF NOT EXISTS idx_msg_conv_target_media_time "
              "ON t_message(conversationType, target, "
              "CAST(json_extract(content, '$.type') AS INTEGER), serverTime, messageId) "
              "WHERE json_valid(content)"];
        }];
    });
}

- (long)insertMessage:(FootChatMessage *)message {
    if (!message) return 0;
    
    if (!message.fromUser) {
        message.fromUser = [FootChatNetworkService sharedInstance].userId;
    }
    
    // 本地生成唯一 messageId
    if (message.messageId <= 0) {
        message.messageId = [[FootChatSnowflakeGenerator sharedGenerator] nextId];
    }
    __block BOOL success;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        // encode 返回的是 FootChatMessagePayload 对象，里面包含 type, searchableContent, mediaUrl, extra 等字段
        FootChatMessagePayload *payload = [message.content encode];
        NSString *contentStr = [payload toJsonStr];
        
        NSString *toUsersStr = [message.toUsers componentsJoinedByString:@","];
        
        success = [db executeUpdate:@"INSERT INTO t_message (messageId, conversationType, target, line, fromUser, toUsers, content, status, serverTime, direction, localExtra) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                   [NSNumber numberWithLongLong:message.messageId],
         @(message.conversation.type),
         message.conversation.target ?: @"",
         @(message.conversation.line),
         message.fromUser ?: @"",
         toUsersStr ?: @"",
         contentStr,
         @(message.status),
         @(message.serverTime),
         @(message.status >= Message_Status_Unread ? 1 : 0),
         message.localExtra ?: @""];

        // 本地发送时立即建/更新会话行，"消息"页马上出现该对话，不再等服务端 WS 回推给自己。
        // 只处理自己发出的消息；不改 unreadCount/readed。回推到达时 writeMessage 按 uid/messageId 匹配为更新，不会重复。
        BOOL fromSelf = [message.fromUser isEqualToString:[FootChatNetworkService sharedInstance].userId];
        if (success && fromSelf && message.conversation.target.length > 0) {
            // 新会话同样要排到最前，时间取 本地时间 与 全表最大 timestamp+1 的较大值（原因见下方 UPDATE）。
            [db executeUpdate:@"INSERT OR IGNORE INTO t_conversation "
             "(conversationType, target, line, lastMessageId, timestamp, unreadCount, readed, isTop, isSilent, isSelect, draft) "
             "VALUES (?, ?, ?, ?, MAX(?, (SELECT IFNULL(MAX(timestamp), 0) + 1 FROM t_conversation)), 0, 0, 0, 0, 0, '')",
             @(message.conversation.type), message.conversation.target, @(message.conversation.line),
             @(message.messageId), @(message.serverTime)];
            if ([db changes] == 0) {
                // 刚发出的消息就是最新动态，必须排到最前（置顶的除外）。
                // 不能只用本地时间：其他会话的 timestamp 是服务端时间，手机时钟比服务器慢时本地时间更小，
                // 原来的 "? >= timestamp" 条件会跳过更新，对话不会移到第一（serverDeltaTime 从未赋值，无法换算）。
                // 取 本地时间 与 全表最大 timestamp+1 中的较大值，保证排在所有非置顶会话之前。
                // 只比全表最大值多 1ms：之后对方回复或服务端回推带来的真实服务端时间一定更大，能正常覆盖。
                [db executeUpdate:@"UPDATE t_conversation SET lastMessageId=?, isHidden=0, "
                    "timestamp=MAX(?, (SELECT IFNULL(MAX(timestamp), 0) + 1 FROM t_conversation)) "
                 "WHERE conversationType=? AND target=?",
                 @(message.messageId), @(message.serverTime),
                 @(message.conversation.type), message.conversation.target];
            }
        }
    }];
    
    return message.messageId;
}

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                           contentTypes:(NSArray<NSNumber *> *)contentTypes
                               fromTime:(NSUInteger)fromTime
                                  count:(NSInteger)count
                               withUser:(NSString *)user {

    if (!conversation) return nil;
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType=? AND target=? AND serverTime>=? "];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:@(conversation.type), conversation.target ?: @"", @(fromTime), nil];
        
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %ld", order, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return result;
}


- (void)getMessagesV2:(FootChatConversation *)conversation
         contentTypes:(NSArray<NSNumber *> *)contentTypes
             fromTime:(NSUInteger)fromTime
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {

    if (!conversation) {
        if (errorBlock) errorBlock(-1);
        return;
    }
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType=? AND target=? AND serverTime>=? "];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:@(conversation.type), conversation.target ?: @"", @(fromTime), nil];
                    
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %ld", order, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    if (successBlock) successBlock(result);
}


- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                          messageStatus:(NSArray<NSNumber *> *)messageStatus
                                   from:(NSUInteger)fromIndex
                                  count:(NSInteger)count
                               withUser:(NSString *)user {

    if (!conversation || messageStatus.count == 0) return nil;
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType=? AND target=? AND status IN ("];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:@(conversation.type), conversation.target ?: @"", nil];
        
        NSMutableArray *placeholders = [NSMutableArray array];
        for (NSNumber *status in messageStatus) {
            [placeholders addObject:@"?"];
            [args addObject:status];
        }
        [sql appendString:[placeholders componentsJoinedByString:@","]];
        [sql appendString:@")"];
        
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            [result addObject:msg];
        }
        [rs close];
    }];
    
    return result;
}


- (void)getMessagesV2:(FootChatConversation *)conversation
        messageStatus:(NSArray<NSNumber *> *)messageStatus
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    if (!conversation || messageStatus.count == 0) {
        if (errorBlock) errorBlock(-1);
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *messages = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType=? AND target=?"];
        NSMutableArray *args = [NSMutableArray array];
        [args addObject:@(conversation.type)];
        [args addObject:conversation.target ?: @""];

        // messageStatus 过滤
        if (messageStatus.count > 0) {
            NSMutableArray *placeholders = [NSMutableArray array];
            for (NSNumber *num in messageStatus) {
                [placeholders addObject:@"?"];
                [args addObject:num];
            }
            [sql appendFormat:@" AND status IN (%@)", [placeholders componentsJoinedByString:@","]];
        }

        // withUser 过滤
        if (user.length > 0) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }

        // 排序和分页
        NSString *order = (count >= 0) ? @"ASC" : @"DESC";
        NSInteger absCount = (count >= 0) ? count : -count;
        [sql appendFormat:@" ORDER BY messageId %@ LIMIT ? OFFSET ?", order];
        [args addObject:@(absCount)];
        [args addObject:@(fromIndex)];

        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
            [messages addObject:msg];
        }
        [rs close];
    }];

    if (successBlock) {
        successBlock(messages);
    }
}


- (NSArray<FootChatMessage *> *)getMessages:(NSArray<NSNumber *> *)conversationTypes
                                 lines:(NSArray<NSNumber *> *)lines
                          contentTypes:(NSArray<NSNumber *> *)contentTypes
                                  from:(NSUInteger)fromIndex
                                 count:(NSInteger)count
                              withUser:(NSString *)user {
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType IN ("];
        NSMutableArray *args = [NSMutableArray array];
        
        // conversationTypes占位符
        NSMutableArray *typePlaceholders = [NSMutableArray array];
        for (NSNumber *num in conversationTypes) {
            [typePlaceholders addObject:@"?"];
            [args addObject:num];
        }
        [sql appendString:[typePlaceholders componentsJoinedByString:@","]];
        [sql appendString:@")"];
        
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return result;
}


- (void)getMessagesV2:(NSArray<NSNumber *> *)conversationTypes
                lines:(NSArray<NSNumber *> *)lines
         contentTypes:(NSArray<NSNumber *> *)contentTypes
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {
    
    if (conversationTypes.count == 0) {
        if (errorBlock) errorBlock(-1);
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType IN ("];
        NSMutableArray *args = [NSMutableArray array];
        
        // conversationTypes占位符
        NSMutableArray *typePlaceholders = [NSMutableArray array];
        for (NSNumber *num in conversationTypes) {
            [typePlaceholders addObject:@"?"];
            [args addObject:num];
        }
        [sql appendString:[typePlaceholders componentsJoinedByString:@",)"]];
        
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    if (successBlock) successBlock(result);
}


- (NSArray<FootChatMessage *> *)getMessages:(NSArray<NSNumber *> *)conversationTypes
                                 lines:(NSArray<NSNumber *> *)lines
                         messageStatus:(NSArray<NSNumber *> *)messageStatus
                                  from:(NSUInteger)fromIndex
                                 count:(NSInteger)count
                              withUser:(NSString *)user {
    
    if (conversationTypes.count == 0 || lines.count == 0 || messageStatus.count == 0) {
        return nil;
    }
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType IN ("];
        NSMutableArray *args = [NSMutableArray array];
        
        // conversationTypes占位符
        NSMutableArray *typePlaceholders = [NSMutableArray array];
        for (NSNumber *num in conversationTypes) {
            [typePlaceholders addObject:@"?"];
            [args addObject:num];
        }
        [sql appendString:[typePlaceholders componentsJoinedByString:@","]];
        [sql appendString:@" AND status IN ("];
        
        // messageStatus占位符
        NSMutableArray *statusPlaceholders = [NSMutableArray array];
        for (NSNumber *num in messageStatus) {
            [statusPlaceholders addObject:@"?"];
            [args addObject:num];
        }
        [sql appendString:[statusPlaceholders componentsJoinedByString:@","]];
        [sql appendString:@")"];
        
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            [result addObject:msg];
        }
        [rs close];
    }];
    
    return result;
}


- (void)getUserMessagesV2:(NSString *)userId
             conversation:(FootChatConversation *)conversation
             contentTypes:(NSArray<NSNumber *> *)contentTypes
                     from:(NSUInteger)fromIndex
                    count:(NSInteger)count
                  success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                    error:(void(^)(int error_code))errorBlock {
    
    if (!userId.length || !conversation) {
        if (errorBlock) errorBlock(-1);
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE fromUser=? AND conversationType=? AND target=?"];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:userId, @(conversation.type), conversation.target ?: @"", nil];
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    if (successBlock) successBlock(result);
}

- (void)getMessagesV2:(NSArray<NSNumber *> *)conversationTypes
                lines:(NSArray<NSNumber *> *)lines
        messageStatus:(NSArray<NSNumber *> *)messageStatus
                 from:(NSUInteger)fromIndex
                count:(NSInteger)count
             withUser:(NSString *)user
              success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                error:(void(^)(int error_code))errorBlock {

    if (conversationTypes.count == 0 || lines.count == 0 || messageStatus.count == 0) {
        if (errorBlock) errorBlock(-1);
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE conversationType IN ("];
        NSMutableArray *args = [NSMutableArray array];
        
        // conversationTypes占位符
        NSMutableArray *typePlaceholders = [NSMutableArray array];
        for (NSNumber *num in conversationTypes) {
            [typePlaceholders addObject:@"?"];
            [args addObject:num];
        }
        [sql appendString:[typePlaceholders componentsJoinedByString:@","]];
        
        [sql appendString:@") AND status IN ("];
        
        // messageStatus占位符
        NSMutableArray *statusPlaceholders = [NSMutableArray array];
        for (NSNumber *num in messageStatus) {
            [statusPlaceholders addObject:@"?"];
            [args addObject:num];
        }
        [sql appendString:[statusPlaceholders componentsJoinedByString:@","]];
        [sql appendString:@")"];
        
        // user过滤
        if (user.length) {
            [sql appendString:@" AND fromUser=?"];
            [args addObject:user];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            [result addObject:msg];
        }
        [rs close];
    }];
    if (successBlock) successBlock(result);
}


- (NSArray<FootChatMessage *> *)getUserMessages:(NSString *)userId
                               conversation:(FootChatConversation *)conversation
                               contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       from:(NSUInteger)fromIndex
                                      count:(NSInteger)count {
    
    if (!userId.length || !conversation.target.length) return nil;
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE fromUser=? AND conversationType=? AND target=?"];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:userId, @(conversation.type), conversation.target ?: @"", nil];
                
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return result;
}


- (NSArray<FootChatMessage *> *)getUserMessages:(NSString *)userId
                          conversationTypes:(NSArray<NSNumber *> *)conversationTypes
                                      lines:(NSArray<NSNumber *> *)lines
                               contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       from:(NSUInteger)fromIndex
                                      count:(NSInteger)count {
    if (!userId.length || !conversationTypes.count) return nil;
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE fromUser=?"];
        NSMutableArray *args = [NSMutableArray arrayWithObject:userId];
        
        // 会话类型过滤
        if (conversationTypes.count > 0) {
            NSMutableArray *placeholders = [NSMutableArray array];
            for (NSNumber *num in conversationTypes) {
                [placeholders addObject:@"?"];
                [args addObject:num];
            }
            [sql appendFormat:@" AND conversationType IN (%@)", [placeholders componentsJoinedByString:@","]];
        }
        
        // 排序方向
        NSString *order = count >= 0 ? @"ASC" : @"DESC";
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld", order, (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return result;
}


- (void)getUserMessagesV2:(NSString *)userId
          conversationTypes:(NSArray<NSNumber *> *)conversationTypes
                      lines:(NSArray<NSNumber *> *)lines
               contentTypes:(NSArray<NSNumber *> *)contentTypes
                       from:(NSUInteger)fromIndex
                      count:(NSInteger)count
                    success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                      error:(void(^)(int error_code))errorBlock {
    
    if (!userId || conversationTypes.count == 0) {
        if (errorBlock) errorBlock(-1);
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *result = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE fromUser=?"];
        NSMutableArray *args = [NSMutableArray arrayWithObject:userId];
        
        // 会话类型过滤
        if (conversationTypes.count > 0) {
            NSMutableArray *placeholders = [NSMutableArray array];
            for (NSNumber *num in conversationTypes) {
                [placeholders addObject:@"?"];
                [args addObject:num];
            }
            [sql appendFormat:@" AND conversationType IN (%@)", [placeholders componentsJoinedByString:@","]];
        }
        
        // 排序方向
        [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %lu, %ld",
         count >= 0 ? @"ASC" : @"DESC", (unsigned long)fromIndex, labs(count)];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [result addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [result addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    if (successBlock) successBlock(result);
}


- (FootChatMessage *)getMessage:(long)messageId db:(FMDatabase *)db {
    __block FootChatMessage *msg = nil;
    
    FMResultSet *rs = [db executeQuery:@"SELECT * FROM t_message WHERE messageId=?", [NSNumber numberWithLongLong:messageId]];
    if ([rs next]) {
        msg = [self buildMessageFromResultSet:rs];
    }
    [rs close];
    return msg;
}


- (FootChatMessage *)getMessageByUid:(long long)messageUid db:(FMDatabase *)db {
    __block FootChatMessage *msg = nil;
    FMResultSet *rs = [db executeQuery:@"SELECT * FROM t_message WHERE messageUid=?", @(messageUid)];
    if ([rs next]) {
        msg = [self buildMessageFromResultSet:rs];
    }
    [rs close];
    return msg;
}

- (FootChatMessage *)getDBMessage:(long)messageId {
    __block FootChatMessage *msg = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT * FROM t_message WHERE messageId=?", [NSNumber numberWithLongLong:messageId]];
        if ([rs next]) {
            msg = [self buildMessageFromResultSet:rs];
        }
        [rs close];

    }];
    return msg;
}


- (NSNumber *)historyGapAnchorForConversation:(FootChatConversation *)conversation anchorUid:(long long)anchorUid count:(NSInteger)count {
    if (!conversation.target.length || count <= 0) return nil;
    __block NSNumber *result = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        long long from = 0, to = 0;
        if (anchorUid <= 0) {
            // 首屏：本地最大 seq 往前 count 条是否齐全；本地没有带 seq 的消息就无法判断，拉首屏
            FMResultSet *rs = [db executeQuery:@"SELECT MAX(seq) AS maxSeq FROM t_message WHERE conversationType=? AND target=? AND typeof(seq)='integer'",
                               @(conversation.type), conversation.target];
            BOOL hasMax = [rs next] && ![rs columnIsNull:@"maxSeq"];
            long long maxSeq = hasMax ? [rs longLongIntForColumn:@"maxSeq"] : 0;
            [rs close];
            if (!hasMax) { result = @0; return; }
            to = maxSeq;
            from = MAX(1, to - count + 1);
        } else {
            FMResultSet *rs = [db executeQuery:@"SELECT seq FROM t_message WHERE messageUid=? LIMIT 1", @(anchorUid)];
            BOOL hasSeq = [rs next] && ![rs columnIsNull:@"seq"];
            long long anchorSeq = hasSeq ? [rs longLongIntForColumn:@"seq"] : 0;
            [rs close];
            if (!hasSeq) { result = @(anchorUid); return; }
            to = anchorSeq - 1;
            from = MAX(1, anchorSeq - count);
            if (to < from) return; // 已到第一条
        }
        FMResultSet *cnt = [db executeQuery:@"SELECT COUNT(DISTINCT seq) AS n FROM t_message WHERE conversationType=? AND target=? "
                            "AND typeof(seq)='integer' AND seq BETWEEN ? AND ?",
                            @(conversation.type), conversation.target, @(from), @(to)];
        long long n = [cnt next] ? [cnt longLongIntForColumn:@"n"] : 0;
        [cnt close];
        if (n < to - from + 1) result = @(MAX(anchorUid, 0));
    }];
    return result;
}

- (FootChatMessage *)getDBMessageByUid:(long long)messageUid {
    __block FootChatMessage *msg = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT * FROM t_message WHERE messageUid=?", @(messageUid)];
        if ([rs next]) {
            msg = [self buildMessageFromResultSet:rs];
        }
        [rs close];
    }];
    return msg;
}

- (FootChatUnreadCount *)getUnreadCount:(FootChatConversation *)conversation {
    if (!conversation) return [FootChatUnreadCount countOf:0 mention:0 mentionAll:0];
    
    __block NSInteger unread = 0;
    __block NSInteger unreadMention = 0;
    __block NSInteger unreadMentionAll = 0;
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        // 1. 获取当前会话 readed
        long long readed = 0;
        NSInteger serverUnread = -1; // 2026-12-08 SEQ：服务端未读，-1 表示没有
        FMResultSet *convRs = [db executeQuery:
            @"SELECT readed, serverUnread FROM t_conversation WHERE conversationType=? AND target=?",
            @(conversation.type), conversation.target ?: @""];
        if ([convRs next]) {
            readed = [convRs longLongIntForColumn:@"readed"];
            if (![convRs columnIsNull:@"serverUnread"]) serverUnread = [convRs intForColumn:@"serverUnread"];
        }
        [convRs close];
        
        // 2. 查询消息表 messageUid > readed 的消息
        FMResultSet *msgRs = [db executeQuery:
            @"SELECT json_extract(content, '$.mentionedType') AS mentionedType "
             "FROM t_message WHERE conversationType=? AND target=? AND messageUid>?",
            @(conversation.type), conversation.target ?: @"", @(readed)];
        
        while ([msgRs next]) {
            unread++;
            NSInteger mentionedType = [msgRs intForColumn:@"mentionedType"];
            if (mentionedType == 1) unreadMention++;        // @我
            else if (mentionedType == 2) unreadMentionAll++; // @所有人
        }
        [msgRs close];
        if (serverUnread >= 0) unread = serverUnread; // @ 计数仍按本地消息
    }];
    
    return [FootChatUnreadCount countOf:unread
                             mention:unreadMention
                          mentionAll:unreadMentionAll];
}

- (FootChatUnreadCount *)getUnreadCount:(NSArray<NSNumber *> *)conversationTypes
                               lines:(NSArray<NSNumber *> *)lines {
    if (conversationTypes.count == 0 || lines.count == 0) {
        return [FootChatUnreadCount countOf:0 mention:0 mentionAll:0];
    }

    __block NSInteger unread = 0;
    __block NSInteger unreadMention = 0;
    __block NSInteger unreadMentionAll = 0;

    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        // 遍历会话类型 + line
        NSMutableArray *typePlaceholders = [NSMutableArray array];
        NSMutableArray *args = [NSMutableArray array];
        for (NSNumber *type in conversationTypes) {
            [typePlaceholders addObject:@"?"];
            [args addObject:type];
        }

        NSMutableArray *linePlaceholders = [NSMutableArray array];
        for (NSNumber *line in lines) {
            [linePlaceholders addObject:@"?"];
            [args addObject:line];
        }

        // 1. 获取所有相关会话及 readed
        NSString *convSql = [NSString stringWithFormat:
                             @"SELECT conversationType, target, line, readed FROM t_conversation "
                             "WHERE conversationType IN (%@) AND line IN (%@)",
                             [typePlaceholders componentsJoinedByString:@","],
                             [linePlaceholders componentsJoinedByString:@","]];
        FMResultSet *convRs = [db executeQuery:convSql withArgumentsInArray:args];
        while ([convRs next]) {
            int type = [convRs intForColumn:@"conversationType"];
            NSString *target = [convRs stringForColumn:@"target"];
            int line = [convRs intForColumn:@"line"];
            long long readed = [convRs longLongIntForColumn:@"readed"];

            // 2. 查询消息表中 messageUid > readed 的消息
            FMResultSet *msgRs = [db executeQuery:
                @"SELECT json_extract(content, '$.mentionedType') AS mentionedType "
                 "FROM t_message "
                 "WHERE conversationType=? AND target=? AND line=? AND messageUid>?",
                @(type), target, @(line), @(readed)];
            while ([msgRs next]) {
                unread++;
                NSInteger mentionedType = [msgRs intForColumn:@"mentionedType"];
                if (mentionedType == 1) unreadMention++;       // @我
                else if (mentionedType == 2) unreadMentionAll++; // @所有人
            }
            [msgRs close];
        }
        [convRs close];
    }];

    return [FootChatUnreadCount countOf:unread
                             mention:unreadMention
                          mentionAll:unreadMentionAll];
}



- (void)clearUnreadStatus:(FootChatConversation *)conversation {
    if (!conversation) return;
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        // 1. 获取当前会话最后一条消息的 messageUid
        long long lastUid = 0;
        FMResultSet *rs = [db executeQuery:@"SELECT MAX(messageUid) as maxUid FROM t_message WHERE conversationType=? AND target=?",
                           @(conversation.type), conversation.target];
        if ([rs next]) {
            lastUid = [rs longLongIntForColumn:@"maxUid"];
        }
        [rs close];

        // 2. 更新会话表的 unreadCount 和 readed
        [db executeUpdate:@"UPDATE t_conversation SET unreadCount=0, readed=?, serverUnread=NULL WHERE conversationType=? AND target=?",
         @(lastUid), @(conversation.type), conversation.target];
    }];    
}

//- (void)clearUnreadStatus:(NSArray<NSNumber *> *)conversationTypes
//                    lines:(NSArray<NSNumber *> *)lines {
//    if (conversationTypes.count == 0 || lines.count == 0) return;
//    
//    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
//        NSMutableString *sql = [NSMutableString stringWithString:@"UPDATE t_message SET status=? WHERE conversationType IN ("];
//        NSMutableArray *args = [NSMutableArray arrayWithObject:@(Message_Status_Readed)];
//        
//        // 拼接 conversationTypes
//        NSMutableArray *typePlaceholders = [NSMutableArray array];
//        for (NSNumber *type in conversationTypes) {
//            [typePlaceholders addObject:@"?"];
//            [args addObject:type];
//        }
//        [sql appendString:[typePlaceholders componentsJoinedByString:@","]];
//        
//        [sql appendString:@")"];
//        
//        [db executeUpdate:sql withArgumentsInArray:args];
//    }];
//    
//    // 可选：发送通知刷新 UI
//    [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
//}

- (void)clearUnreadStatus:(NSArray<NSNumber *> *)conversationTypes
                    lines:(NSArray<NSNumber *> *)lines {
    if (conversationTypes.count == 0 || lines.count == 0) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        for (NSNumber *type in conversationTypes) {
            for (NSNumber *line in lines) {
                // 找出所有符合条件的会话
                FMResultSet *rs = [db executeQuery:
                    @"SELECT target FROM t_conversation WHERE conversationType=? AND line=?",
                    type, line];
                
                while ([rs next]) {
                    NSString *target = [rs stringForColumn:@"target"];
                    
                    // 获取该会话最后一条消息的 messageUid
                    long long lastUid = 0;
                    FMResultSet *msgRs = [db executeQuery:
                        @"SELECT MAX(messageUid) as maxUid FROM t_message "
                         "WHERE conversationType=? AND target=? AND line=?",
                        type, target, line];
                    if ([msgRs next]) {
                        lastUid = [msgRs longLongIntForColumn:@"maxUid"];
                    }
                    [msgRs close];
                    
                    // 更新会话表 unreadCount 和 readed
                    [db executeUpdate:
                        @"UPDATE t_conversation SET unreadCount=0, readed=?, serverUnread=NULL "
                         "WHERE conversationType=? AND target=? AND line=?",
                        @(lastUid), type, target, line];
                }
                [rs close];
            }
        }
    }];
    
    // 发送通知刷新 UI
    [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
}



//- (void)clearAllUnreadStatus {
//    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
//        [db executeUpdate:@"UPDATE t_message SET status=?", @(Message_Status_Readed)];
//    }];
//    
//    // 可选：发送通知刷新 UI
//    [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:nil];
//}

- (void)clearAllUnreadStatus {
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        // 遍历所有会话
        FMResultSet *rs = [db executeQuery:@"SELECT conversationType, target FROM t_conversation"];
        
        while ([rs next]) {
            int type = [rs intForColumn:@"conversationType"];
            NSString *target = [rs stringForColumn:@"target"];
            
            // 找出该会话的最新 messageUid
            long long lastUid = 0;
            FMResultSet *msgRs = [db executeQuery:
                @"SELECT MAX(messageUid) as maxUid FROM t_message "
                 "WHERE conversationType=? AND target=?",
                @(type), target];
            if ([msgRs next]) {
                lastUid = [msgRs longLongIntForColumn:@"maxUid"];
            }
            [msgRs close];
            
            // 更新会话表 unreadCount 和 readed
            [db executeUpdate:
                @"UPDATE t_conversation SET unreadCount=0, readed=?, serverUnread=NULL "
                 "WHERE conversationType=? AND target=?",
                @(lastUid), @(type), target];
        }
        [rs close];
    }];
    
    // 发送通知刷新 UI
    [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:nil];
}



//- (void)clearMessageUnreadStatus:(long)messageId {
//    if (messageId <= 0) return;
//    
//    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
//        [db executeUpdate:@"UPDATE t_message SET status=? WHERE messageId=?",
//         @(Message_Status_Readed), [NSNumber numberWithLongLong:messageId]];
//    }];
//    
//    // 可选：发送通知刷新 UI
//    [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:[NSNumber numberWithLongLong:messageId]];
//}

- (void)clearMessageUnreadStatus:(long)messageId {
    if (messageId <= 0) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        // 1. 获取消息对应的会话信息
        FMResultSet *rs = [db executeQuery:
            @"SELECT conversationType, target, line, messageUid FROM t_message WHERE messageId=?",
            @(messageId)];
        if (![rs next]) {
            [rs close];
            return;
        }
        int type = [rs intForColumn:@"conversationType"];
        NSString *target = [rs stringForColumn:@"target"];
        int line = [rs intForColumn:@"line"];
        long long messageUid = [rs longLongIntForColumn:@"messageUid"];
        [rs close];
        
        if (messageUid <= 0) return; // 没有 messageUid 则无法更新会话表
        
        // 2. 获取当前会话 readed
        long long lastReadUid = 0;
        FMResultSet *convRs = [db executeQuery:
            @"SELECT readed FROM t_conversation WHERE conversationType=? AND target=? AND line=?",
            @(type), target, @(line)];
        if ([convRs next]) {
            lastReadUid = [convRs longLongIntForColumn:@"readed"];
        }
        [convRs close];
        
        // 3. 如果消息 UID 大于当前 readed，则更新 readed
        if (messageUid > lastReadUid) {
            // 重新计算会话未读数
            FMResultSet *unreadRs = [db executeQuery:
                @"SELECT COUNT(*) as cnt FROM t_message "
                 "WHERE conversationType=? AND target=? AND line=? AND messageUid > ?",
                 @(type), target, @(line), @(messageUid)];
            int unreadCount = 0;
            if ([unreadRs next]) {
                unreadCount = [unreadRs intForColumn:@"cnt"];
            }
            [unreadRs close];
            
            [db executeUpdate:
                @"UPDATE t_conversation SET readed=?, unreadCount=?, serverUnread=NULL "
                 "WHERE conversationType=? AND target=? AND line=?",
                @(messageUid), @(unreadCount),
                @(type), target, @(line)];
        }
    }];
    
    // 4. 发送通知刷新 UI
    [[NSNotificationCenter defaultCenter] postNotificationName:@"kUnreadCountRefresh" object:@(messageId)];
}



- (void)clearMessageUnreadStatusBefore:(long)messageId conversation:(FootChatConversation *)conversation {
    if (messageId <= 0 || !conversation) return;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"UPDATE t_message SET status=? WHERE conversationType=? AND target=? AND messageId<=? AND direction=?",
         @(Message_Status_Readed),
         @(conversation.type),
         conversation.target ?: @"",
         [NSNumber numberWithLongLong:messageId],
         @(MessageDirection_Receive)];
    }];
    
    // 可选：发送通知刷新 UI
    [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:conversation];
}

- (BOOL)updateMessage:(long)messageId status:(FootChatMessageStatus)status {
    __block BOOL updated = NO;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        updated = [db executeUpdate:@"UPDATE t_message SET status=? WHERE messageId=?",
                   @(status), [NSNumber numberWithLongLong:messageId]];
    }];
    
    if (updated) {
        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:[NSNumber numberWithLongLong:messageId]];
    }
    
    return updated;
}

- (void)clearMessages:(NSString *)userId start:(int64_t)start end:(int64_t)end {
    if (!userId.length) return;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"DELETE FROM t_message WHERE fromUser = ? AND messageUid BETWEEN ? AND ?",
         userId,
         @(start),
         @(end)];
    }];
}

// 2026-12-03 在同一事务里、删除之前调用：取这个会话（target 为 nil 时取全部会话）里最新消息的 serverTime 记下来。
void FootChatRecordConversationCleared(FMDatabase *db, NSInteger type, NSString *target) {
    NSString *sql = target
        ? @"INSERT INTO t_message_cleared (conversationType, target, clearedBefore) "
           "SELECT conversationType, target, MAX(serverTime) FROM t_message WHERE conversationType=? AND target=? "
           "AND serverTime > 0 GROUP BY conversationType, target "
           "ON CONFLICT(conversationType, target) DO UPDATE SET clearedBefore=MAX(clearedBefore, excluded.clearedBefore)"
        : @"INSERT INTO t_message_cleared (conversationType, target, clearedBefore) "
           "SELECT conversationType, target, MAX(serverTime) FROM t_message WHERE serverTime > 0 AND target IS NOT NULL "
           "GROUP BY conversationType, target "
           "ON CONFLICT(conversationType, target) DO UPDATE SET clearedBefore=MAX(clearedBefore, excluded.clearedBefore)";
    if (target) [db executeUpdate:sql, @(type), target];
    else [db executeUpdate:sql];
}

static long long FootChatNowMs(void) {
    return (long long)([[NSDate date] timeIntervalSince1970] * 1000);
}

// 已有墓碑时只升级 state（本地删除后又收到撤回/服务端删除），seq 取原消息的。
static void FootChatWriteTombstone(FMDatabase *db, NSInteger kind, long long ident, NSInteger state, id seq) {
    if (ident <= 0) return;
    [db executeUpdate:@"INSERT INTO t_message_tombstone (kind, id, state, seq, createdAt) VALUES (?, ?, ?, ?, ?) "
     "ON CONFLICT(kind, id) DO UPDATE SET state=MAX(state, excluded.state), seq=COALESCE(excluded.seq, seq)",
     @(kind), @(ident), @(state), seq ?: NSNull.null, @(FootChatNowMs())];
}

// 本地删除：有 uid 记 uid；还没发出去（没有 uid）记本地 messageId，回显到达时拦下。
- (BOOL)deleteMessage:(long)messageId {
    __block BOOL success = NO;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        FMResultSet *rs = [db executeQuery:@"SELECT messageUid, seq FROM t_message WHERE messageId = ?", [NSNumber numberWithLongLong:messageId]];
        if ([rs next]) {
            long long uid = [rs longLongIntForColumn:@"messageUid"];
            id seq = [rs columnIsNull:@"seq"] ? nil : @([rs longLongIntForColumn:@"seq"]);
            if (uid > 0) FootChatWriteTombstone(db, 1, uid, FootChatTombstoneLocalDelete, seq);
            else FootChatWriteTombstone(db, 2, messageId, FootChatTombstoneLocalDelete, nil);
        }
        [rs close];
        success = [db executeUpdate:@"DELETE FROM t_message WHERE messageId = ?", [NSNumber numberWithLongLong:messageId]];
    }];
    
    return success;
}

- (BOOL)deleteMessageByUid:(long)messageUid {
    return [self deleteMessageByUid:messageUid tombstone:FootChatTombstoneServerDelete];
}

// 撤回/服务端删除通知：原消息不在本地（还没到）也留墓碑。
- (BOOL)deleteMessageByUid:(long long)messageUid tombstone:(FootChatTombstoneState)state {
    __block BOOL success = NO;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        id seq = nil;
        FMResultSet *rs = [db executeQuery:@"SELECT seq FROM t_message WHERE messageUid = ?", @(messageUid)];
        if ([rs next] && ![rs columnIsNull:@"seq"]) seq = @([rs longLongIntForColumn:@"seq"]);
        [rs close];
        FootChatWriteTombstone(db, 1, messageUid, state, seq);
        success = [db executeUpdate:@"DELETE FROM t_message WHERE messageUid = ?", [NSNumber numberWithLongLong:messageUid]];
    }];
    
    return success;
}

- (NSArray<FootChatMessage *> *)filterTombstonedMessages:(NSArray<FootChatMessage *> *)messages {
    if (messages.count == 0) return messages;
    NSMutableArray *uids = [NSMutableArray array];
    NSMutableArray *refs = [NSMutableArray array];
    for (FootChatMessage *m in messages) {
        if (m.messageUid > 0) [uids addObject:@(m.messageUid)];
        if (m.direction == MessageDirection_Send && m.messageId > 0) [refs addObject:@(m.messageId)];
    }
    NSMutableSet<NSNumber *> *deadUids = [NSMutableSet set];
    NSMutableSet<NSNumber *> *deadRefs = [NSMutableSet set];
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        // 每批最多 50 条（storeReceivedMessages 的批大小），不会超过 SQLite 参数上限。
        for (NSArray *pair in @[@[@1, uids, deadUids], @[@2, refs, deadRefs]]) {
            NSArray *ids = pair[1];
            if (ids.count == 0) continue;
            NSMutableArray *marks = [NSMutableArray arrayWithCapacity:ids.count];
            for (NSUInteger i = 0; i < ids.count; i++) [marks addObject:@"?"];
            NSString *sql = [NSString stringWithFormat:@"SELECT id FROM t_message_tombstone WHERE kind=%@ AND id IN (%@)",
                             pair[0], [marks componentsJoinedByString:@","]];
            FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:ids];
            while ([rs next]) [(NSMutableSet *)pair[2] addObject:@([rs longLongIntForColumn:@"id"])];
            [rs close];
        }
        // 清空过的会话：serverTime 不晚于清空时最新那条的，当作已删除。
        NSMutableDictionary<NSArray *, NSNumber *> *cleared = [NSMutableDictionary dictionary];
        for (FootChatMessage *m in messages) {
            NSArray *key = @[@(m.conversation.type), m.conversation.target ?: @""];
            if (cleared[key]) continue;
            FMResultSet *rs = [db executeQuery:@"SELECT clearedBefore FROM t_message_cleared WHERE conversationType=? AND target=?", key[0], key[1]];
            cleared[key] = [rs next] ? @([rs longLongIntForColumn:@"clearedBefore"]) : @(0);
            [rs close];
        }
        for (FootChatMessage *m in messages) {
            long long before = cleared[@[@(m.conversation.type), m.conversation.target ?: @""]].longLongValue;
            if (before > 0 && m.serverTime > 0 && m.serverTime <= before && m.messageUid > 0) [deadUids addObject:@(m.messageUid)];
        }
        // 没发出去就删掉的消息，回显带回来的 uid 也记下，之后补拉同一条时按 uid 拦。
        for (FootChatMessage *m in messages) {
            if (m.direction == MessageDirection_Send && [deadRefs containsObject:@(m.messageId)] && m.messageUid > 0) {
                FootChatWriteTombstone(db, 1, m.messageUid, FootChatTombstoneLocalDelete, m.seq);
            }
        }
    }];
    if (deadUids.count == 0 && deadRefs.count == 0) return messages;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:messages.count];
    for (FootChatMessage *m in messages) {
        BOOL dead = [deadUids containsObject:@(m.messageUid)] ||
                    (m.direction == MessageDirection_Send && [deadRefs containsObject:@(m.messageId)]);
        if (!dead) [kept addObject:m];
    }
    NSLog(@"[DB] 拦下已删除/撤回的消息 %lu 条", (unsigned long)(messages.count - kept.count));
    return kept;
}

- (BOOL)batchDeleteMessages:(NSArray<NSNumber *> *)messageUids {
    if (!messageUids.count) return NO;
    
    NSMutableString *placeholders = [NSMutableString string];
    for (NSInteger i = 0; i < messageUids.count; i++) {
        [placeholders appendString:(i == 0 ? @"?" : @", ?")];
    }
    
    NSString *sql = [NSString stringWithFormat:@"DELETE FROM t_message WHERE messageUid IN (%@)", placeholders];
    
    __block BOOL success = NO;
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        // 2026-12-03 多选删除同样留墓碑，避免补拉时删掉的消息又回来。
        for (NSNumber *uid in messageUids) FootChatWriteTombstone(db, 1, uid.longLongValue, FootChatTombstoneLocalDelete, nil);
        success = [db executeUpdate:sql withArgumentsInArray:messageUids];
    }];
    
    return success;
}

- (void)deleteFriendAndRelatedData:(NSString *)friendId {
    if (friendId.length == 0) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        // 1. 删除好友关系
        BOOL success = [db executeUpdate:@"DELETE FROM t_friend WHERE userId=?", friendId];
        if (!success) {
            NSLog(@"❌ 删除好友失败: %@", db.lastErrorMessage);
            *rollback = YES;
            return;
        }
        
        // 2. 删除单聊会话
        success = [db executeUpdate:@"DELETE FROM t_conversation WHERE conversationType=? AND target=?",
                   @(Single_Type), friendId];
        if (!success) {
            NSLog(@"❌ 删除单聊会话失败: %@", db.lastErrorMessage);
            *rollback = YES;
            return;
        }
        
        // 3. 删除与该好友的单聊消息（先记清空时间，补拉时不再写回）
        FootChatRecordConversationCleared(db, Single_Type, friendId);
        success = [db executeUpdate:@"DELETE FROM t_message WHERE conversationType=? AND target=?",
                   @(Single_Type), friendId];
        if (!success) {
            NSLog(@"❌ 删除单聊消息失败: %@", db.lastErrorMessage);
            *rollback = YES;
            return;
        }
    }];
}


- (void)setMediaMessagePlayed:(long)messageId {
    FootChatMessage *message = [self getDBMessage:messageId];
    if (!message) return;
    
    __block BOOL updated;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        updated = [db executeUpdate:@"UPDATE t_message SET status=? WHERE messageId=?",
                        @(Message_Status_Played), [NSNumber numberWithLongLong:messageId]];
    }];
    if (updated) {
        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:@(messageId)];
    }
}


- (BOOL)setMessage:(long)messageId localExtra:(NSString *)extra {
    __block BOOL updated = NO;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        updated = [db executeUpdate:@"UPDATE t_message SET localExtra=? WHERE messageId=?",
                   extra ?: @"", [NSNumber numberWithLongLong:messageId]];
    }];
    
    if (updated) {
        [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:@(messageId)];
    }
    
    return updated;
}



- (NSMutableDictionary<NSString *, NSNumber *> *)getMessageDelivery:(FootChatConversation *)conversation {
    if (!conversation) return nil;
    
    __block NSMutableDictionary<NSString *, NSNumber *> *ret = [NSMutableDictionary dictionary];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:
                           @"SELECT userId, timestamp FROM t_message_delivery WHERE conversationType=? AND target=?",
                           @(conversation.type), conversation.target];
        while ([rs next]) {
            NSString *userId = [rs stringForColumn:@"userId"];
            long long ts = [rs longLongIntForColumn:@"timestamp"];
            ret[userId] = @(ts);
        }
        [rs close];
    }];
    
    return ret;
}

- (void)recall:(FootChatMessage *)msg
       success:(void(^)(void))successBlock
         error:(void(^)(int error_code))errorBlock {

    if (!msg) {
        if (errorBlock) errorBlock(-1);
        return;
    }

    // 异步更新本地数据库
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        BOOL ok = [self updateMessage:msg.messageId status:Message_Status_Readed];
        
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                if (successBlock) successBlock();
            } else {
                if (errorBlock) errorBlock(-2);
            }
        });
    });
}

// 关键字搜索只匹配 payload 里的 searchableContent（文本内容、文件名等可搜索文字）。
// content 列存的是整条消息的 JSON（含 "type":1、字段名、数字等），原来直接对 content 做 LIKE，
// 搜 "1"、"a" 这类单个字符几乎命中全部消息。图片、语音等没有可搜索文字的消息不会再被关键字搜到。
- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser {
    if (keyword.length == 0 || limit == 0) return nil;
    
    NSMutableString *sql = [NSMutableString stringWithFormat:
        @"SELECT * FROM t_message WHERE conversationType = ? AND target = ? AND json_extract(content, '$.searchableContent') LIKE ?"];
    
    NSMutableArray *args = [NSMutableArray arrayWithObjects:
                            @(conversation.type),
                            conversation.target ?: @"",
                            [NSString stringWithFormat:@"%%%@%%", keyword], nil];
    
    if (withUser.length) {
        [sql appendString:@" AND fromUser = ?"];
        [args addObject:withUser];
    }
    
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", desc ? @"DESC" : @"ASC"];
    [args addObjectsFromArray:@[@(limit), @(offset)]];
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            [results addObject:msg];
        }
        [rs close];
    }];
    
    return results;
}

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser {
    if (keyword.length == 0) return nil;
    
    NSMutableString *sql = [NSMutableString stringWithFormat:
        @"SELECT * FROM t_message WHERE conversationType = ? AND target = ?"];
    NSMutableArray *args = [NSMutableArray arrayWithObjects:
                            @(conversation.type),
                            conversation.target ?: @"", nil];
    
    if (keyword.length) {
        [sql appendString:@" AND json_extract(content, '$.searchableContent') LIKE ?"];
        [args addObject:[NSString stringWithFormat:@"%%%@%%", keyword]];
    }
    
    if (withUser.length) {
        [sql appendString:@" AND fromUser = ?"];
        [args addObject:withUser];
    }
    
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", desc ? @"DESC" : @"ASC"];
    [args addObjectsFromArray:@[@(limit), @(offset)]];
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [results addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [results addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return results;
}

- (NSArray<FootChatMessage *> *)searchMessage:(FootChatConversation *)conversation
                                  keyword:(NSString *)keyword
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                startTime:(int64_t)startTime
                                  endTime:(int64_t)endTime
                                    order:(BOOL)desc
                                    limit:(int)limit
                                   offset:(int)offset
                                 withUser:(NSString *)withUser {
    if (keyword.length == 0 && startTime == 0 && endTime == 0) return nil;
    
    NSMutableString *sql = [NSMutableString stringWithFormat:
        @"SELECT * FROM t_message WHERE conversationType = ? AND target = ?"];
    NSMutableArray *args = [NSMutableArray arrayWithObjects:
                            @(conversation.type),
                            conversation.target ?: @"", nil];
    
    if (keyword.length) {
        [sql appendString:@" AND json_extract(content, '$.searchableContent') LIKE ?"];
        [args addObject:[NSString stringWithFormat:@"%%%@%%", keyword]];
    }
    
    if (startTime > 0) {
        [sql appendString:@" AND serverTime >= ?"];
        [args addObject:@(startTime)];
    }
    
    if (endTime > 0) {
        [sql appendString:@" AND serverTime <= ?"];
        [args addObject:@(endTime)];
    }
    
    if (withUser.length) {
        [sql appendString:@" AND fromUser = ?"];
        [args addObject:withUser];
    }
    
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", desc ? @"DESC" : @"ASC"];
    [args addObjectsFromArray:@[@(limit), @(offset)]];
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [results addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [results addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return results;
}

- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword
                                               inConversation:(NSArray<NSNumber *> *)conversationTypes
                                                        lines:(NSArray<NSNumber *> *)lines
                                                    startTime:(int64_t)startTime
                                                      endTime:(int64_t)endTime
                                                         desc:(BOOL)desc
                                                        limit:(int)limit
                                                       offset:(int)offset {
    if (keyword.length == 0) {
        return nil;
    }

    __block NSMutableArray *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableArray *args = [NSMutableArray array];
        
        NSMutableString *sql = [NSMutableString stringWithString:
            @"SELECT conversationType, target, line, "
             "COUNT(*) as matchedCount, "
             "MAX(serverTime) as lastTime, "
             "(SELECT messageId FROM t_message m2 "
                "WHERE m2.conversationType = m1.conversationType "
                  "AND m2.target = m1.target "
                  "AND json_extract(m2.content, '$.searchableContent') LIKE ? "
                "ORDER BY m2.serverTime DESC LIMIT 1) as lastMsgId "
             "FROM t_message m1 "
             "WHERE json_extract(content, '$.searchableContent') LIKE ? "];
        
        NSString *likeKey = [NSString stringWithFormat:@"%%%@%%", keyword];
        [args addObject:likeKey]; // for subquery
        [args addObject:likeKey]; // for outer where

        // conversationTypes 条件
        if (conversationTypes.count > 0) {
            NSMutableArray *typePlaceholders = [NSMutableArray array];
            for (NSNumber *num in conversationTypes) {
                [typePlaceholders addObject:@"?"];
                [args addObject:num];
            }
            [sql appendFormat:@" AND conversationType IN (%@)",
                [typePlaceholders componentsJoinedByString:@","]];
        }

        // lines 条件
        if (lines.count > 0) {
            NSMutableArray *linePlaceholders = [NSMutableArray array];
            for (NSNumber *num in lines) {
                [linePlaceholders addObject:@"?"];
                [args addObject:num];
            }
            [sql appendFormat:@" AND line IN (%@)",
                [linePlaceholders componentsJoinedByString:@","]];
        }

        if (startTime > 0) {
            [sql appendString:@" AND serverTime >= ?"];
            [args addObject:@(startTime)];
        }
        if (endTime > 0) {
            [sql appendString:@" AND serverTime <= ?"];
            [args addObject:@(endTime)];
        }

        [sql appendString:@" GROUP BY conversationType, target, line"];
        [sql appendFormat:@" ORDER BY lastTime %@", desc ? @"DESC" : @"ASC"];
        [sql appendFormat:@" LIMIT %d OFFSET %d", limit, offset];

        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatConversationSearchInfo *info = [[FootChatConversationSearchInfo alloc] init];
            info.conversation = [[FootChatConversation alloc] init];
            info.conversation.type = (FootChatConversationType)[rs intForColumn:@"conversationType"];
            info.conversation.target = [rs stringForColumn:@"target"];
            info.conversation.line = [rs intForColumn:@"line"];
            info.marchedCount = [rs intForColumn:@"matchedCount"];
            info.keyword = keyword;
            info.timestamp = [rs longLongIntForColumn:@"lastTime"]; // ✅ 用别名 lastTime

            long lastMsgId = [rs longForColumn:@"lastMsgId"];
            if (lastMsgId > 0) {
                // 单独查这条消息
                FMResultSet *msgRs = [db executeQuery:@"SELECT * FROM t_message WHERE messageId=? LIMIT 1",
                                      @(lastMsgId)];
                if ([msgRs next]) {
                    info.marchedMessage = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:msgRs];
                }
                [msgRs close];
            }

            [results addObject:info];
        }
        [rs close];
    }];

    return results;
}


- (NSArray<FootChatConversationSearchInfo *> *)searchConversation:(NSString *)keyword
                                               inConversation:(NSArray<NSNumber *> *)conversationTypes
                                                        lines:(NSArray<NSNumber *> *)lines
                                                     cntTypes:(NSArray<NSNumber *> *)cntTypes
                                                    startTime:(int64_t)startTime
                                                      endTime:(int64_t)endTime
                                                         desc:(BOOL)desc
                                                        limit:(int)limit
                                                       offset:(int)offset
                                             onlyMentionedMsg:(BOOL)onlyMentionedMsg {
    if (keyword.length == 0) return nil;
    
    NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE json_extract(content, '$.searchableContent') LIKE ?"];
    NSMutableArray *args = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%%%@%%", keyword]];

    // 会话类型过滤
    if (conversationTypes.count) {
        NSMutableString *placeholders = [NSMutableString string];
        for (NSInteger i = 0; i < conversationTypes.count; i++) {
            [placeholders appendString:(i == 0 ? @"?" : @", ?")];
        }
        [sql appendFormat:@" AND conversationType IN (%@)", placeholders];
        [args addObjectsFromArray:conversationTypes];
    }

    // 消息类型过滤
    if (cntTypes.count) {
        NSMutableString *cntPlaceholders = [NSMutableString string];
        for (NSInteger i = 0; i < cntTypes.count; i++) {
            [cntPlaceholders appendString:(i == 0 ? @"?" : @", ?")];
        }
        [sql appendFormat:@" AND contentType IN (%@)", cntPlaceholders];
        [args addObjectsFromArray:cntTypes];
    }

    // 时间范围
    if (startTime > 0) {
        [sql appendString:@" AND serverTime >= ?"];
        [args addObject:@(startTime)];
    }
    if (endTime > 0) {
        [sql appendString:@" AND serverTime <= ?"];
        [args addObject:@(endTime)];
    }

    // 只搜索被 @ 的消息
    if (onlyMentionedMsg) {
        [sql appendString:@" AND mentionedType > 0"];
    }

    // 排序 & 分页
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", desc ? @"DESC" : @"ASC"];
    [args addObjectsFromArray:@[@(limit), @(offset)]];
    
    __block NSMutableArray<FootChatConversationSearchInfo *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        NSMutableDictionary<NSString *, FootChatConversationSearchInfo *> *convMap = [NSMutableDictionary dictionary];
        
        while ([rs next]) {
            NSString *target = [rs stringForColumn:@"target"];
            int convType = [rs intForColumn:@"conversationType"];
            int line = [rs intForColumn:@"line"];
            NSString *convKey = [NSString stringWithFormat:@"%d_%@", convType, target];

            FootChatConversationSearchInfo *info = convMap[convKey];
            if (!info) {
                info = [[FootChatConversationSearchInfo alloc] init];
                info.conversation = [[FootChatConversation alloc] init];
                info.conversation.type = convType;
                info.conversation.target = target;
                info.marchedCount = 0;
                info.keyword = keyword;
                convMap[convKey] = info;
                [results addObject:info];
            }

            info.marchedCount += 1;
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            info.marchedMessage = msg;
        }
        [rs close];
    }];
    
    return results;
}


- (NSArray<FootChatMessage *> *)searchMentionedMessages:(FootChatConversation *)conversation
                                            keyword:(NSString *)keyword
                                              order:(BOOL)desc
                                              limit:(int)limit
                                             offset:(int)offset {
    if (!conversation || limit <= 0) return nil;
    
    NSMutableString *sql = [NSMutableString stringWithFormat:
        @"SELECT * FROM t_message WHERE conversationType = ? AND target = ? AND direction = 1"];
    NSMutableArray *args = [NSMutableArray arrayWithObjects:
                            @(conversation.type),
                            conversation.target ?: @"", nil];
    
    // 被 @ 消息关键字过滤
    if (keyword.length) {
        [sql appendString:@" AND json_extract(content, '$.searchableContent') LIKE ?"];
        [args addObject:[NSString stringWithFormat:@"%%%@%%", keyword]];
    }
    
    // 排序 + 分页
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", desc ? @"DESC" : @"ASC"];
    [args addObjectsFromArray:@[@(limit), @(offset)]];
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            if (msg) {
                [results addObject:msg];
            }
        }
        [rs close];
    }];
    
    return results;
}

- (NSArray<FootChatMessage *> *)searchMessage:(NSArray<NSNumber *> *)conversationTypes
                                    lines:(NSArray<NSNumber *> *)lines
                             contentTypes:(NSArray<NSNumber *> *)contentTypes
                                  keyword:(NSString *)keyword
                                     from:(NSUInteger)fromIndex
                                    count:(NSInteger)count
                                 withUser:(NSString *)withUser {
    
    if (keyword.length == 0 || conversationTypes.count == 0) {
        return nil;
    }
    
    NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE 1=1"];
    NSMutableArray *args = [NSMutableArray array];

    // 会话类型过滤
    if (conversationTypes.count) {
        NSMutableString *placeholders = [NSMutableString string];
        for (NSInteger i = 0; i < conversationTypes.count; i++) {
            [placeholders appendString:(i == 0 ? @"?" : @", ?")];
        }
        [sql appendFormat:@" AND conversationType IN (%@)", placeholders];
        [args addObjectsFromArray:conversationTypes];
    }

    // 关键字过滤
    if (keyword.length) {
        [sql appendString:@" AND json_extract(content, '$.searchableContent') LIKE ?"];
        [args addObject:[NSString stringWithFormat:@"%%%@%%", keyword]];
    }

    // 用户过滤
    if (withUser.length) {
        [sql appendString:@" AND fromUser = ?"];
        [args addObject:withUser];
    }

    // 排序与分页
    BOOL direction = count >= 0;
    if (count < 0) count = -count;
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", direction ? @"ASC" : @"DESC"];
    [args addObjectsFromArray:@[@(count), @(fromIndex)]];
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            // contentTypes 过滤
            if (msg) {
                if (!contentTypes || contentTypes.count == 0) {
                    [results addObject:msg];
                } else {
                    if ([contentTypes containsObject:[NSNumber numberWithInt:[[msg.content class] getContentType]]]) {
                        [results addObject:msg];
                    }
                }
            }
        }
        [rs close];
    }];
    
    return results;
}

- (NSArray<FootChatMessage *> *)searchMentionedMessage:(NSArray<NSNumber *> *)conversationTypes
                                             lines:(NSArray<NSNumber *> *)lines
                                           keyword:(NSString *)keyword
                                             order:(BOOL)desc
                                             limit:(int)limit
                                            offset:(int)offset {
    
    if (conversationTypes.count == 0) return nil;
    
    NSMutableString *sql = [NSMutableString stringWithString:@"SELECT * FROM t_message WHERE mentionedType > 0"];
    NSMutableArray *args = [NSMutableArray array];
    
    // 会话类型过滤
    if (conversationTypes.count) {
        NSMutableString *placeholders = [NSMutableString string];
        for (NSInteger i = 0; i < conversationTypes.count; i++) {
            [placeholders appendString:(i == 0 ? @"?" : @", ?")];
        }
        [sql appendFormat:@" AND conversationType IN (%@)", placeholders];
        [args addObjectsFromArray:conversationTypes];
    }
        
    // 关键字过滤
    if (keyword.length) {
        [sql appendString:@" AND json_extract(content, '$.searchableContent') LIKE ?"];
        [args addObject:[NSString stringWithFormat:@"%%%@%%", keyword]];
    }
    
    // 排序 & 分页
    [sql appendFormat:@" ORDER BY serverTime %@ LIMIT ? OFFSET ?", desc ? @"DESC" : @"ASC"];
    [args addObjectsFromArray:@[@(limit), @(offset)]];
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [self buildMessageFromResultSet:rs];
            [results addObject:msg];
        }
        [rs close];
    }];
    
    return results;
}

- (void)updateMessage:(long)messageId
              content:(FootChatMessageContent *)content {
    if (!content || messageId <= 0) {
        return;
    }
    
    FootChatMessagePayload *payload = [content encode];
    NSString *contentStr = [payload toJsonStr];

    if (!contentStr) return;
    __block BOOL updated;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        
        updated = [db executeUpdate:@"UPDATE t_message SET content = ? WHERE messageId = ?", contentStr, [NSNumber numberWithLongLong:messageId]];
    }];
    if (updated) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:@(messageId)];
        });
    }
}

- (void)updateMessage:(long)messageId
              content:(FootChatMessageContent *)content
            timestamp:(long long)timestamp {
    if (!content || messageId <= 0) {
        return;
    }
    
    FootChatMessagePayload *payload = [content encode];
    NSString *contentStr = [payload toJsonStr];
    if (!contentStr) return;
    
    __block BOOL updated;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        updated = [db executeUpdate:@"UPDATE t_message SET content = ?, serverTime = ? WHERE messageId = ?",
                        contentStr,
                        @(timestamp),
                   [NSNumber numberWithLongLong:messageId]];
    }];
    if (updated) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:kMessageUpdated object:@(messageId)];
        });
    }
}

- (void)updateMessage:(long)messageId
           messageUid:(long long)messageUid {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:
         @"UPDATE t_message SET messageUid=?, status=? WHERE messageId=?",
         @(messageUid),
         @(Message_Status_Sent),
         [NSNumber numberWithLongLong:messageId]];
    }];
}

- (long long)nextLocalMessageId:(FMDatabase *)db {
    __block long long nextId = 1;
    FMResultSet *rs = [db executeQuery:@"SELECT MAX(messageId) as maxId FROM t_message"];
    if ([rs next]) {
        nextId = [rs longForColumn:@"maxId"] + 1;
    }
    [rs close];
    return nextId;
}


- (FootChatMessagePosition)judgeMessagePosition:(FootChatMessage *)message {
    __block FootChatMessagePosition position = FootChatMessagePositionFirst;
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        // 分别从索引两端取一条，避免 MIN/MAX 同时聚合遍历整个会话。
        FMResultSet *rs = [db executeQuery:
            @"SELECT "
             "(SELECT serverTime FROM t_message WHERE conversationType=? AND target=? AND serverTime IS NOT NULL ORDER BY serverTime ASC LIMIT 1) AS minTime, "
             "(SELECT serverTime FROM t_message WHERE conversationType=? AND target=? AND serverTime IS NOT NULL ORDER BY serverTime DESC LIMIT 1) AS maxTime",
            @(message.conversation.type), message.conversation.target,
            @(message.conversation.type), message.conversation.target];
        
        if ([rs next]) {
            long long minTime = [rs longLongIntForColumn:@"minTime"];
            long long maxTime = [rs longLongIntForColumn:@"maxTime"];
            
            if (minTime == 0 && maxTime == 0) {
                position = FootChatMessagePositionFirst;
            } else if (message.serverTime > maxTime) {
                position = FootChatMessagePositionNew;
            } else if (message.serverTime < minTime) {
                position = FootChatMessagePositionHistory;
            } else {
                position = FootChatMessagePositionMiddle;
            }
        }
        [rs close];
    }];
    
    return position;
}

//存储消息
- (int)getMessageCount:(FootChatConversation *)conversation {
    __block int count = 0;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:
                           @"SELECT COUNT(*) as cnt FROM t_message WHERE conversation_type = ? AND target = ?",
                           @(conversation.type),
                           conversation.target ?: @""];
        if ([rs next]) {
            count = [rs intForColumn:@"cnt"];
        }
        [rs close];
    }];
    return count;
}

- (void)storeMessageAndUpdateConversation:(FootChatMessage *)message {
    NSString *contentStr = [[message.content encode] toJsonStr] ?: @"";
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        BOOL inserted = NO;
        *rollback = ![self writeMessage:message encodedContent:contentStr database:db inserted:&inserted];
    }];
}

// QXQ：把本机已存那条消息里"只存在于本机、服务端不会下发"的字段，补到即将覆盖进去的新内容上。
// 目前只处理媒体消息的本地文件路径（localMediaPath）和封面缩略图（binaryContent）。
// 新内容里已经有值的字段一律不动，只补新内容为空、本机有值的；不是媒体消息、取不到旧内容时原样返回 nil。
- (NSString *)qxq_contentPreservingLocalFields:(NSString *)newContentStr
                                    forMessage:(FootChatMessage *)message
                                      database:(FMDatabase *)db {
    if (newContentStr.length == 0) return nil;
    // 本文件没有引入媒体消息的头文件，按类名判断，避免新增 import 影响其他编译单元
    if (![message.content isKindOfClass:NSClassFromString(@"FootChatMediaMessageContent")]) return nil;

    NSString *oldContentStr = nil;
    FMResultSet *rs = [db executeQuery:@"SELECT content FROM t_message WHERE messageUid=?", @(message.messageUid)];
    if ([rs next]) oldContentStr = [rs stringForColumn:@"content"];
    [rs close];
    if (oldContentStr.length == 0) return nil;

    NSMutableDictionary *newDict = [[NSJSONSerialization JSONObjectWithData:[newContentStr dataUsingEncoding:NSUTF8StringEncoding]
                                                                   options:NSJSONReadingMutableContainers error:nil] mutableCopy];
    NSDictionary *oldDict = [NSJSONSerialization JSONObjectWithData:[oldContentStr dataUsingEncoding:NSUTF8StringEncoding]
                                                            options:0 error:nil];
    if (![newDict isKindOfClass:[NSMutableDictionary class]] || ![oldDict isKindOfClass:[NSDictionary class]]) return nil;

    BOOL changed = NO;
    for (NSString *key in @[@"localMediaPath", @"binaryContent", @"localContent"]) {
        NSString *newValue = [newDict[key] isKindOfClass:[NSString class]] ? newDict[key] : nil;
        NSString *oldValue = [oldDict[key] isKindOfClass:[NSString class]] ? oldDict[key] : nil;
        if (newValue.length == 0 && oldValue.length > 0) {
            newDict[key] = oldValue;
            changed = YES;
        }
    }
    if (!changed) return nil;

    NSData *merged = [NSJSONSerialization dataWithJSONObject:newDict options:0 error:nil];
    return merged ? [[NSString alloc] initWithData:merged encoding:NSUTF8StringEncoding] : nil;
}

- (BOOL)writeMessage:(FootChatMessage *)message encodedContent:(NSString *)contentStr
           database:(FMDatabase *)db inserted:(BOOL *)inserted {
        NSString *target = message.conversation.target ?: @"";
        NSString *fromUser = message.fromUser ?: @"";
        NSString *toUsers = message.toUsers.count > 0 ? [message.toUsers componentsJoinedByString:@","] : @"";
        NSString *localExtra = message.localExtra ?: @"";
        BOOL updated = NO;
        *inserted = NO;

        // 1) 先尝试按 messageUid 更新（接收消息主路径）
        if (message.messageUid > 0) {
            // QXQ：服务端推回同一条消息（典型：自己转发出去的媒体消息）时，content 是服务端那份，
            // 不带只存在本机的字段：本地文件路径、封面缩略图。原来整列覆盖后这些就没了，
            // 聊天列表三个封面来源（缩略图 / 网络封面地址 / 本地文件截帧）全空，只剩气泡底色（绿块），
            // 点开还要重新下载。这里在覆盖前把本机那份里"服务端没给"的字段补回到新内容上。
            contentStr = [self qxq_contentPreservingLocalFields:contentStr
                                                    forMessage:message
                                                      database:db] ?: contentStr;
            // seq：服务端给了就用新的，没给保留本地已有值（不能用 NULL 把已入库的 seq 冲掉）。
            if (![db executeUpdate:@"UPDATE t_message SET content=?, serverTime=?, status=?, seq=COALESCE(?, seq) WHERE messageUid=?",
             contentStr, @(message.serverTime), @(message.status), message.seq ?: NSNull.null, @(message.messageUid)]) return NO;
            updated = ([db changes] > 0);

            // 保持 message.messageId 可用（用于外部通知）
            // ref 是服务端的关联字段，转发时可能复用原消息 ID；通知必须使用已落库的本地 ID。
            if (updated) {
                FMResultSet *uidRs = [db executeQuery:@"SELECT messageId FROM t_message WHERE messageUid=?", @(message.messageUid)];
                if ([uidRs next]) {
                    message.messageId = [uidRs longLongIntForColumn:@"messageId"];
                }
                [uidRs close];
            }
        }

        // 2) ref 只允许关联同一会话、同一发送者的待确认消息，不能覆盖另一条已确认消息。
        if (!updated && message.direction == MessageDirection_Send && message.messageId > 0) {
            if (![db executeUpdate:@"UPDATE t_message SET serverTime=?, status=?, messageUid=?, toUsers=?, seq=COALESCE(?, seq) "
                 "WHERE messageId=? AND direction=? AND conversationType=? AND target=? AND line=? AND fromUser=? "
                 "AND (messageUid IS NULL OR messageUid<=0 OR messageUid=?)",
             @(message.serverTime), @(message.status), @(message.messageUid), toUsers, message.seq ?: NSNull.null,
             @(message.messageId), @(MessageDirection_Send), @(message.conversation.type), target,
             @(message.conversation.line), fromUser, @(message.messageUid)]) return NO;
            updated = ([db changes] > 0);
        }

        // 3) 两种更新都未命中时，插入新消息
        if (!updated) {
            // 没有关联到本地待发送记录的服务端消息（包括转发），必须分配独立本地 ID。
            if (message.messageId <= 0 || message.messageUid > 0) {
                message.messageId = [[FootChatSnowflakeGenerator sharedGenerator] nextId];
            }
            if (![db executeUpdate:@"INSERT INTO t_message "
             "(messageId, messageUid, conversationType, target, line, fromUser, toUsers, content, direction, status, serverTime, localExtra, seq) "
             "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
             @(message.messageId), @(message.messageUid),
             @(message.conversation.type), target, @(message.conversation.line),
             fromUser, toUsers, contentStr,
             @(message.direction), @(message.status), @(message.serverTime), localExtra, message.seq ?: NSNull.null]) return NO;
            *inserted = YES;
        }

        // 4) 会话处理：先插入（若不存在），存在则一次 UPDATE 完成 lastMessage/timestamp/unread
        BOOL isSelf = (message.direction == MessageDirection_Send);
        int initialUnread = isSelf ? 0 : 1;
        long long initialReaded = isSelf ? message.messageUid : 0;

        if (![db executeUpdate:@"INSERT OR IGNORE INTO t_conversation "
         "(conversationType, target, line, lastMessageId, timestamp, unreadCount, readed, isTop, isSilent, isSelect, draft) "
         "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
         @(message.conversation.type), target, @(message.conversation.line),
         @(message.messageId), @(message.serverTime),
         @(initialUnread), @(initialReaded),
         @(0), @(0), @(0), @""]) return NO;

        BOOL insertedConversation = ([db changes] > 0);
        if (!insertedConversation) {
            // 2026-11-11 isHidden=0：清空聊天记录后隐藏的会话，来新消息时重新显示（置顶/免打扰保留）
            if (![db executeUpdate:@"UPDATE t_conversation SET "
                "isHidden = 0, "
                "lastMessageId = CASE WHEN ? >= timestamp THEN ? ELSE lastMessageId END, "
             "timestamp = CASE WHEN ? >= timestamp THEN ? ELSE timestamp END, "
             "unreadCount = CASE WHEN ? = ? AND ? > readed THEN unreadCount + 1 ELSE unreadCount END "
             "WHERE conversationType=? AND target=?",
             @(message.serverTime), @(message.messageId),
             @(message.serverTime), @(message.serverTime),
             @(message.direction), @(MessageDirection_Receive), @(message.messageUid),
             @(message.conversation.type), target]) return NO;
        }
        // 自己发的消息（包括 PC 等其他端发出、同步过来的）：说明本人已经看过这条之前的消息，
        // 已读位置推进到这条，未读数按之后对方的消息重算。原来 PC 上聊过的会话在 iOS 仍显示未读。
        if (isSelf && message.messageUid > 0) {
            if (![db executeUpdate:@"UPDATE t_conversation SET "
                 "readed = ?, "
                 "unreadCount = (SELECT COUNT(*) FROM t_message WHERE conversationType=? AND target=? AND direction=? AND messageUid>?) "
                 "WHERE conversationType=? AND target=? AND COALESCE(readed, 0) < ?",
                 @(message.messageUid),
                 @(message.conversation.type), target, @(MessageDirection_Receive), @(message.messageUid),
                 @(message.conversation.type), target, @(message.messageUid)]) return NO;
        }
    return YES;
}

- (NSArray<NSNumber *> *)storeReceivedMessages:(NSArray<FootChatMessage *> *)messages {
    if (messages.count == 0) return @[];
    // 序列化不占用数据库队列，UI 的读查询不必等待 JSON 编码。
    NSMutableArray<NSString *> *contents = [NSMutableArray arrayWithCapacity:messages.count];
    for (FootChatMessage *message in messages) {
        [contents addObject:[[message.content encode] toJsonStr] ?: @""];
    }
    WKFMDatabaseQueue *queue = [WKDB sharedDB].dbQueue;
    NSMutableArray<NSNumber *> *committedPositions = [NSMutableArray arrayWithCapacity:messages.count];
    __block NSUInteger index = 0;
    while (index < messages.count) {
        NSUInteger start = index;
        NSMutableArray<NSNumber *> *positions = [NSMutableArray array];
        __block BOOL failed = NO;
        [queue inTransaction:^(FMDatabase *db, BOOL *rollback) {
            // 缓存只活在当前事务内，其他读写插入后不会继续使用过期范围。
            NSMutableDictionary<NSArray *, NSArray<NSNumber *> *> *ranges = [NSMutableDictionary dictionary];
            CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
            while (index < messages.count && index - start < 50) {
                FootChatMessage *message = messages[index];
                NSArray *key = @[@(message.conversation.type), message.conversation.target ?: @""];
                NSArray<NSNumber *> *range = ranges[key];
                if (!range) {
                    FMResultSet *rs = [db executeQuery:
                        @"SELECT "
                         "(SELECT serverTime FROM t_message WHERE conversationType=? AND target=? AND serverTime IS NOT NULL ORDER BY serverTime ASC LIMIT 1) AS minTime, "
                         "(SELECT serverTime FROM t_message WHERE conversationType=? AND target=? AND serverTime IS NOT NULL ORDER BY serverTime DESC LIMIT 1) AS maxTime",
                         key[0], key[1], key[0], key[1]];
                    if (!rs || ![rs next]) {
                        [rs close];
                        failed = YES; *rollback = YES; return;
                    }
                    range = @[@([rs longLongIntForColumn:@"minTime"]), @([rs longLongIntForColumn:@"maxTime"]), @(![rs columnIsNull:@"minTime"])];
                    [rs close];
                }
                long long minTime = range[0].longLongValue, maxTime = range[1].longLongValue;
                FootChatMessagePosition position = FootChatMessagePositionMiddle;
                if (minTime == 0 && maxTime == 0) position = FootChatMessagePositionFirst;
                else if (message.serverTime > maxTime) position = FootChatMessagePositionNew;
                else if (message.serverTime < minTime) position = FootChatMessagePositionHistory;
                BOOL inserted = NO;
                if (![self writeMessage:message encodedContent:contents[index] database:db inserted:&inserted]) {
                    NSLog(@"[WS store] transaction rolled back: %@", db.lastErrorMessage);
                    failed = YES; *rollback = YES; return;
                }
                if (inserted) {
                    BOOL hadRows = range[2].boolValue;
                    ranges[key] = @[@(hadRows ? MIN(minTime, message.serverTime) : message.serverTime),
                                    @(hadRows ? MAX(maxTime, message.serverTime) : message.serverTime), @YES];
                } else {
                    // 旧消息更新时间可能移动原先的最小/最大值，下一条必须重新取范围。
                    [ranges removeObjectForKey:key];
                }
                // 已存在的消息（重复下发、只更新了字段）不是"新收到"，按 History 返回，调用方不会通知界面。
                // 这样返回 Middle 一定表示"新插入、时间落在已有消息中间"，调用方可据此决定是否通知。
                if (position == FootChatMessagePositionMiddle && !inserted) position = FootChatMessagePositionHistory;
                [positions addObject:@(position)];
                index++;
                if (CFAbsoluteTimeGetCurrent() - began >= 0.03) break;
            }
        }];
        if (failed) break; // 只返回成功提交的前缀，调用方可逐条重试未提交部分。
        [committedPositions addObjectsFromArray:positions];
        if (index == start) break;
    }
    return committedPositions;
}


//构造 FootChatMessage
- (FootChatMessage *)buildMessageFromResultSet:(FMResultSet *)rs {
    FootChatMessage *msg = [[FootChatMessage alloc] init];
    msg.messageId = [rs longForColumn:@"messageId"];
    msg.messageUid = [rs longLongIntForColumn:@"messageUid"];
    msg.fromUser = [rs stringForColumn:@"fromUser"];
    msg.serverTime = [rs longLongIntForColumn:@"serverTime"];
    // 只在查询结果里带 seq 列时读（有的查询只选部分列），NULL 保持 nil。
    if (rs.columnNameToIndexMap[@"seq"] && ![rs columnIsNull:@"seq"]) {
        msg.seq = @([rs longLongIntForColumn:@"seq"]);
    }
    msg.direction = [rs intForColumn:@"direction"];
    msg.status = [rs intForColumn:@"status"];
    msg.localExtra = [rs stringForColumn:@"localExtra"];

    FootChatConversation *conv = [[FootChatConversation alloc] init];
    conv.type = [rs intForColumn:@"conversationType"];
    conv.target = [rs stringForColumn:@"target"];
    conv.line = [rs intForColumn:@"line"];
    msg.conversation = conv;

//    NSString *toUsersStr = [rs stringForColumn:@"toUsers"];
//    if (toUsersStr.length > 0) {
//        msg.toUsers = [toUsersStr componentsSeparatedByString:@","];
//    }

    NSString *payloadJson = [rs stringForColumn:@"content"];
    if (payloadJson.length > 0) {
        NSError *error = nil;
        NSDictionary *jsonDict = [NSJSONSerialization JSONObjectWithData:[payloadJson dataUsingEncoding:NSUTF8StringEncoding]
                                                                 options:0
                                                                   error:&error];
        if (!error && [jsonDict isKindOfClass:[NSDictionary class]]) {
            FootChatMessagePayload *payload = nil;
            
            // 简单判断是否是媒体类 payload
            if (jsonDict[@"mediaType"] || jsonDict[@"remoteUrl"] || jsonDict[@"localPath"]) {
                payload = [FootChatMediaMessagePayload mj_objectWithKeyValues:jsonDict];
            } else {
                payload = [FootChatMessagePayload mj_objectWithKeyValues:jsonDict];
            }
            payload.contentType = [jsonDict[@"type"] intValue];
            
            // 关键：把 binaryContent 从 Base64 string 转回 NSData
            NSString *binaryBase64 = jsonDict[@"binaryContent"];
            if ([binaryBase64 isKindOfClass:[NSString class]] && binaryBase64.length > 0) {
               payload.binaryContent = [[NSData alloc] initWithBase64EncodedString:binaryBase64 options:0];
            }
            
            msg.content = [[FootChatIMService sharedWFCIMService] messageContentFromPayload:payload];
        }
    }

    return msg;
}

@end
