//
//  FootChatConversationStore.m
//  WFChatClient
//
//  Created by wtb on 2025/8/30.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatConversationStore.h"
#import "WKDB.h"
#import "FootChatMessageStore.h"
#import "FootChatMarkUnreadMessageContent.h"
#import "FootChatIMService.h"

@interface FootChatConversationStore ()
- (void)applySetting:(NSDictionary *)setting
                 type:(FootChatConversationType)type
               target:(NSString *)target
            fullState:(BOOL)fullState
             database:(FMDatabase *)db;
@end

@implementation FootChatConversationStore

+ (instancetype)sharedManager {
    static FootChatConversationStore *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[FootChatConversationStore alloc] init];
    });
    return instance;
}

- (void)setupDB {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        // 会话表
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_conversation ("
         "conversationType INTEGER,"
         "target TEXT,"
         "line INTEGER,"
         "lastMessageId INTEGER,"
         "readed INTEGER,"
         "draft TEXT,"
         "timestamp INTEGER,"
         "unreadCount INTEGER,"
         "isTop INTEGER,"
         "topTime INTEGER DEFAULT 0,"
         "isSilent INTEGER,"
         "isSelect INTEGER,"
         "readTime INTEGER,"
         "deliveryDict TEXT,"
        "readDict TEXT,"
        "isHidden INTEGER DEFAULT 0,"
        "PRIMARY KEY(conversationType, target)"
         ");"];
        
        //会话内每个成员的最后已读时间戳
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_conversation_read ("
         "conversationType INTEGER,"
         "target TEXT,"
         "line INTEGER,"
         "userId TEXT,"
         "timestamp INTEGER,"
         "PRIMARY KEY(conversationType, target, userId)"
         ");"];

        // 会话查询索引
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_conv_top_time ON t_conversation(isTop, timestamp)"];
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_conv_time ON t_conversation(timestamp)"];
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_conv_read_unread ON t_conversation(readed, unreadCount)"];

    }];
    
    [self checkAndMigrateDB];
}

- (void)checkAndMigrateDB {
    [self checkAndMigrateConversationTable];
}

//已读时间更新
- (void)checkAndMigrateConversationTable {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"PRAGMA table_info(t_conversation);"];
        NSMutableSet<NSString *> *columns = [NSMutableSet set];
        while ([rs next]) {
            NSString *col = [rs stringForColumn:@"name"];
            if (col.length > 0) [columns addObject:col];
        }

        [rs close];
        
        if (![columns containsObject:@"readTime"]) {
            NSLog(@"[DB MIGRATE] Adding readTime column to t_conversation");
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN readTime INTEGER DEFAULT 0;"];
        }
        
        if (![columns containsObject:@"deliveryDict"]) {
            NSLog(@"[DB MIGRATE] Adding deliveryDict column to t_conversation");
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN deliveryDict TEXT;"];
        }

        if (![columns containsObject:@"readDict"]) {
            NSLog(@"[DB MIGRATE] Adding readDict column to t_conversation");
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN readDict TEXT;"];
        }

        // 2026-11-11 清空聊天记录时不再删除会话行（删了置顶/免打扰就丢了，服务端同步也只更新已有行），
        // 改为隐藏：会话列表不显示，收到/发出新消息时自动取消隐藏。
        if (![columns containsObject:@"isHidden"]) {
            NSLog(@"[DB MIGRATE] Adding isHidden column to t_conversation");
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN isHidden INTEGER DEFAULT 0;"];
        }

        if (![columns containsObject:@"topTime"]) {
            NSLog(@"[DB MIGRATE] Adding topTime column to t_conversation");
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN topTime INTEGER DEFAULT 0;"];
        }
        [db executeUpdate:@"CREATE INDEX IF NOT EXISTS idx_conv_pinned_time ON t_conversation(isTop, topTime, timestamp)"];

        // 2026-12-08 SEQ 阶段（参照 Mac conversationInfo.unread_count）：服务端未读数。
        // serverUnread NULL = 未知，按本地 readed 计算（与原来一样）；非 NULL 时红点以它为准。
        // serverUnreadSeq：已套用过的最大消息 seq，乱序/重放的旧帧不覆盖；读后不清，防止旧帧把红点带回来。
        if (![columns containsObject:@"serverUnread"]) {
            NSLog(@"[DB MIGRATE] Adding serverUnread column to t_conversation");
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN serverUnread INTEGER;"];
        }
        if (![columns containsObject:@"serverUnreadSeq"]) {
            [db executeUpdate:@"ALTER TABLE t_conversation ADD COLUMN serverUnreadSeq INTEGER;"];
        }
    }];
}

// 2026-12-08 WS 消息带的服务端未读：只在 seq 比已套用的大时写入，会话行不存在时不新建。返回是否有变化。
- (BOOL)applyServerUnread:(NSInteger)unreadCount seq:(long long)seq forConversation:(FootChatConversation *)conversation {
    if (!conversation.target.length || unreadCount < 0 || seq <= 0) return NO;
    __block BOOL changed = NO;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"UPDATE t_conversation SET serverUnread=?, serverUnreadSeq=? "
         "WHERE conversationType=? AND target=? AND (serverUnreadSeq IS NULL OR serverUnreadSeq < ?) "
         "AND serverUnread IS NOT ?",
         @(unreadCount), @(seq), @(conversation.type), conversation.target, @(seq), @(unreadCount)];
        changed = db.changes > 0;
        if (!changed) {
            // 计数相同只推进 seq，不算变化
            [db executeUpdate:@"UPDATE t_conversation SET serverUnreadSeq=? WHERE conversationType=? AND target=? "
             "AND (serverUnreadSeq IS NULL OR serverUnreadSeq < ?)",
             @(seq), @(conversation.type), conversation.target, @(seq)];
        }
    }];
    return changed;
}

// 2026-12-08 可见消息缺 seq/unreadCount：回落本地计算。返回是否有变化。
- (BOOL)resetServerUnreadForConversation:(FootChatConversation *)conversation {
    if (!conversation.target.length) return NO;
    __block BOOL changed = NO;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"UPDATE t_conversation SET serverUnread=NULL WHERE conversationType=? AND target=? AND serverUnread IS NOT NULL",
         @(conversation.type), conversation.target];
        changed = db.changes > 0;
    }];
    return changed;
}

// 2026-12-08 /conversation/list 或 110001 的服务端未读（无消息 seq）。lastSendTime>0 时：
// 本地已读到的消息时间 ≥ 服务端最后消息时间，说明本端已读、服务端是旧值，跳过。只更新已有会话。
- (BOOL)applyServerUnread:(NSInteger)unreadCount lastSendTime:(long long)lastSendTime forConversation:(FootChatConversation *)conversation {
    if (!conversation.target.length || unreadCount < 0) return NO;
    __block BOOL changed = NO;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"UPDATE t_conversation SET serverUnread=? "
         "WHERE conversationType=? AND target=? AND serverUnread IS NOT ? "
         "AND (? <= 0 OR COALESCE((SELECT m.serverTime FROM t_message m WHERE m.conversationType=t_conversation.conversationType "
         "AND m.target=t_conversation.target AND m.messageUid=t_conversation.readed LIMIT 1), 0) < ?)",
         @(unreadCount), @(conversation.type), conversation.target, @(unreadCount), @(lastSendTime), @(lastSendTime)];
        changed = db.changes > 0;
    }];
    return changed;
}


- (FootChatMessage *)insert:(FootChatConversation *)conversation
                 sender:(NSString *)sender
                content:(FootChatMessageContent *)content
                 status:(FootChatMessageStatus)status
                 notify:(BOOL)notify
                toUsers:(NSArray<NSString *> *)toUsers
             serverTime:(long long)serverTime {

    __block FootChatMessage *message = [[FootChatMessage alloc] init];
    message.conversation = conversation;
    message.content = content;
    message.fromUser = sender;
    message.status = status;
    message.serverTime = serverTime > 0 ? serverTime : [[NSDate date] timeIntervalSince1970] * 1000;

    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        FootChatMessagePayload *payload = [content encode];
        NSString *contentStr = [payload toJsonStr];

        NSString *toUsersStr = [toUsers componentsJoinedByString:@","];
        
        [db executeUpdate:@"INSERT INTO t_message (conversationType, target, line, fromUser, toUsers, content, status, serverTime, direction) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
         @(conversation.type),
         conversation.target ?: @"",
         @(conversation.line),
         sender ?: @"",
         toUsersStr ?: @"",
         contentStr,
         @(status),
         @(message.serverTime),
         @(status >= Message_Status_Mentioned ? 1 : 0)];
        
        message.messageId = (long)db.lastInsertRowId;
    }];

    if (notify) {
        [[NSNotificationCenter defaultCenter] postNotificationName:kReceiveMessages object:@[message]];
        [[FootChatNetworkService sharedInstance].receiveMessageDelegate onReceiveMessage:@[message] hasMore:NO];
    }

    return message;
}

// 与 getConversationInfos 的未读口径一致，但不 JOIN 最后一条消息、不解析正文。
- (NSArray<NSDictionary *> *)getBadgeUnreadCounts:(NSArray<NSNumber *> *)conversationTypes {
    if (conversationTypes.count == 0) return @[];
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableArray *placeholders = [NSMutableArray array];
    for (__unused NSNumber *type in conversationTypes) [placeholders addObject:@"?"];
    NSString *sql = [NSString stringWithFormat:
        @"SELECT c.target, CASE WHEN c.serverUnread IS NOT NULL THEN c.serverUnread WHEN c.readed > 0 THEN "
         "(SELECT COUNT(*) FROM t_message m WHERE m.conversationType=c.conversationType "
         "AND m.target=c.target AND m.direction=1 AND m.messageUid>c.readed) "
         "ELSE COALESCE(c.unreadCount, 0) END AS badgeUnread "
         "FROM t_conversation c WHERE c.conversationType IN (%@) "
        "AND COALESCE(c.isSilent, 0)=0 AND COALESCE(c.isHidden, 0)=0 AND c.target <> 'admin'",
         [placeholders componentsJoinedByString:@","]];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:conversationTypes];
        while ([rs next]) {
            [rows addObject:@{@"target": [rs stringForColumn:@"target"] ?: @"",
                              @"unread": @([rs intForColumn:@"badgeUnread"])}];
        }
        [rs close];
    }];
    return rows;
}

//获取所有会话列表
- (NSArray<FootChatConversationInfo *> *)getConversationInfos:(NSArray<NSNumber *> *)conversationTypes
                                                    lines:(NSArray<NSNumber *> *)lines {
    __block NSMutableArray<FootChatConversationInfo *> *ret = [NSMutableArray array];
    NSMutableArray<NSString *> *encodedContents = [NSMutableArray array];
    CFAbsoluteTime readBegan = CFAbsoluteTimeGetCurrent();

    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        @autoreleasepool {
            // 构造 IN 占位符
            NSMutableArray *placeholdersTypes = [NSMutableArray array];
            NSMutableArray *args = [NSMutableArray array];
            for (NSNumber *num in conversationTypes) {
                [placeholdersTypes addObject:@"?"];
                [args addObject:num];
            }

            // ✅ JOIN 查询一次性取出会话和最后一条消息
            NSString *sql = [NSString stringWithFormat:
                @"SELECT c.conversationType, c.target, c.line, c.lastMessageId, "
                 "c.draft, c.timestamp, c.unreadCount, c.isTop, c.topTime, c.isSilent, c.isSelect, c.readed, c.serverUnread, "
                 "m.messageId AS m_id, m.messageUid AS m_uid, m.fromUser AS m_fromUser, "
                 "m.content AS m_content, m.serverTime AS m_serverTime, m.direction AS m_direction, "
                 "m.status AS m_status "
                 "FROM t_conversation c "
                 "LEFT JOIN t_message m ON c.lastMessageId = m.messageId "
                "WHERE c.conversationType IN (%@) "
                // 2026-11-11 清空聊天记录后隐藏的会话（只保留置顶/免打扰设置）不显示
                "AND COALESCE(c.isHidden, 0)=0 "
                 // 与微信一致：置顶在最前（按置顶时间），其余按最新消息时间；免打扰会话来消息照样排到前面，只是不提醒。
                 "ORDER BY c.isTop DESC, CASE WHEN c.isTop = 1 THEN c.topTime ELSE c.timestamp END DESC",
                 [placeholdersTypes componentsJoinedByString:@","]];

            FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
            while ([rs next]) {
                @autoreleasepool {
                    FootChatConversationInfo *info = [[FootChatConversationInfo alloc] init];
                    info.conversation = [[FootChatConversation alloc] init];
                    info.conversation.type = [rs intForColumn:@"conversationType"];
                    info.conversation.target = [rs stringForColumn:@"target"];
                    info.conversation.line = [rs intForColumn:@"line"];

                    if ([info.conversation.target isEqualToString:@"admin"]) continue;

                    info.draft = [rs stringForColumn:@"draft"];
                    info.timestamp = [rs longForColumn:@"timestamp"];
                    info.isTop = [rs intForColumn:@"isTop"];
                    info.topTime = [rs longLongIntForColumn:@"topTime"];
                    info.isSilent = [rs boolForColumn:@"isSilent"];
                    info.isSelect = [rs boolForColumn:@"isSelect"];

                    int cachedUnread = [rs intForColumn:@"unreadCount"];
                    long long lastReadUid = [rs longLongIntForColumn:@"readed"];
                    int realUnread = cachedUnread;

                    // 2026-12-08 有服务端未读（SEQ）时以它为准，否则按本地 readed 计算
                    BOOL hasServerUnread = ![rs columnIsNull:@"serverUnread"];
                    if (hasServerUnread) realUnread = [rs intForColumn:@"serverUnread"];
                    // ✅ 只在 lastReadUid > 0 时计算真实未读
                    if (!hasServerUnread && lastReadUid > 0) {
                        FMResultSet *unreadRs = [db executeQuery:
                            @"SELECT COUNT(*) AS cnt FROM t_message "
                             "WHERE conversationType=? AND target=? AND direction=1 AND messageUid>?",
                            @(info.conversation.type), info.conversation.target, @(lastReadUid)];
                        if ([unreadRs next]) {
                            realUnread = [unreadRs intForColumn:@"cnt"];
                        }
                        [unreadRs close];
                    }

                    info.unreadCount = [FootChatUnreadCount countOf:realUnread mention:0 mentionAll:0];

                    // ✅ 直接构建 lastMessage
                    NSString *contentStr = @"";
                    long msgId = [rs longForColumn:@"m_id"];
                    if (msgId > 0) {
                        FootChatMessage *msg = [[FootChatMessage alloc] init];
                        msg.messageId = msgId;
                        msg.messageUid = [rs longLongIntForColumn:@"m_uid"];
                        msg.fromUser = [rs stringForColumn:@"m_fromUser"];
                        msg.conversation = info.conversation;
                        msg.serverTime = [rs longLongIntForColumn:@"m_serverTime"];
                        msg.status = [rs intForColumn:@"m_status"];
                        msg.direction = [rs intForColumn:@"m_direction"];

                        contentStr = [rs stringForColumn:@"m_content"] ?: @"";
                        info.lastMessage = msg;
                    }

                    [ret addObject:info];
                    [encodedContents addObject:contentStr];
                }
            }
            [rs close];
        }
    }];

    // 字段和真实未读在同一次 DB 查询中复制；游标关闭、释放队列后才解析内容。
    // 不缓存消息模型，避免撤回/编辑后复用旧内容，也不改变原有排序或未读语义。
    CFAbsoluteTime decodeBegan = CFAbsoluteTimeGetCurrent();
    [ret enumerateObjectsUsingBlock:^(FootChatConversationInfo *info, NSUInteger index, BOOL *stop) {
        @autoreleasepool {
            NSString *contentStr = encodedContents[index];
            if (contentStr.length == 0 || !info.lastMessage) return;
            NSError *error = nil;
            NSDictionary *jsonDict = [NSJSONSerialization JSONObjectWithData:[contentStr dataUsingEncoding:NSUTF8StringEncoding]
                                                                   options:0 error:&error];
            if (error || ![jsonDict isKindOfClass:NSDictionary.class]) return;
            FootChatMessagePayload *payload;
            if (jsonDict[@"mediaType"] || jsonDict[@"remoteUrl"] || jsonDict[@"localPath"]) {
                payload = [FootChatMediaMessagePayload mj_objectWithKeyValues:jsonDict];
            } else {
                payload = [FootChatMessagePayload mj_objectWithKeyValues:jsonDict];
            }
            payload.contentType = [jsonDict[@"type"] intValue];
            NSString *binaryBase64 = jsonDict[@"binaryContent"];
            if ([binaryBase64 isKindOfClass:NSString.class] && binaryBase64.length > 0) {
                payload.binaryContent = [[NSData alloc] initWithBase64EncodedString:binaryBase64 options:0];
            }
            info.lastMessage.content = [[FootChatIMService sharedWFCIMService] messageContentFromPayload:payload];
        }
    }];
#if DEBUG
    NSLog(@"[Conversation snapshot] rows=%lu readMs=%.1f decodeMs=%.1f", (unsigned long)ret.count,
          (decodeBegan - readBegan) * 1000, (CFAbsoluteTimeGetCurrent() - decodeBegan) * 1000);
#endif
    return ret;
}


//置顶
- (void)setConversation:(FootChatConversation *)conversation top:(BOOL)isTop {
    if (!conversation) return;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:
         @"INSERT INTO t_conversation (conversationType, target, draft, lastMessageId, timestamp, unreadCount, isTop, topTime, isSilent, isSelect) "
          "VALUES (?, ?, '', 0, 0, 0, ?, 0, 0, 0) "
            "ON CONFLICT(conversationType, target) DO UPDATE SET isTop=excluded.isTop, topTime=CASE WHEN excluded.isTop=0 THEN 0 ELSE t_conversation.topTime END, "
            // 2026-11-11 用户置顶：已隐藏的会话重新显示（与置顶空会话原有表现一致）
            "isHidden=CASE WHEN excluded.isTop=1 THEN 0 ELSE t_conversation.isHidden END;",
          @(conversation.type),
          conversation.target ?: @"",
          @(isTop ? 1 : 0)];
    }];
    
    // 通知刷新 UI
    [[NSNotificationCenter defaultCenter] postNotificationName:@"kConversationTopUpdated"
                                                        object:conversation];
}

//消息免打扰
- (void)setConversation:(FootChatConversation *)conversation silent:(BOOL)isSilent {
    if (!conversation) return;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:
         @"INSERT INTO t_conversation (conversationType, target, draft, lastMessageId, timestamp, unreadCount, isTop, topTime, isSilent, isSelect) "
          "VALUES (?, ?, '', 0, 0, 0, 0, 0, ?, 0) "
          "ON CONFLICT(conversationType, target) DO UPDATE SET isSilent=excluded.isSilent;",
          @(conversation.type),
          conversation.target ?: @"",
          @(isSilent ? 1 : 0)];
    }];
    
    // 通知刷新 UI
    [[NSNotificationCenter defaultCenter] postNotificationName:@"kConversationSilentUpdated"
                                                        object:conversation];
}

- (void)replaceConversationSettingsWithFriends:(NSArray<NSDictionary *> *)friends
                                        groups:(NSArray<NSDictionary *> *)groups {
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        [db executeUpdate:@"UPDATE t_conversation SET isTop=0, topTime=0, isSilent=0 WHERE conversationType IN (?, ?);",
         @(Single_Type), @(Group_Type)];

        for (NSDictionary *item in friends ?: @[]) {
            NSString *target = [item[@"userId"] isKindOfClass:NSString.class] ? item[@"userId"] : nil;
            if (target.length == 0) continue;
            [self applySetting:item type:Single_Type target:target fullState:YES database:db];
        }
        for (NSDictionary *item in groups ?: @[]) {
            NSString *target = [item[@"gid"] isKindOfClass:NSString.class] ? item[@"gid"] : nil;
            if (target.length == 0) continue;
            [self applySetting:item type:Group_Type target:target fullState:YES database:db];
        }
    }];
    [[NSNotificationCenter defaultCenter] postNotificationName:kSettingUpdated object:nil];
}

- (void)applyConversationSettingForType:(FootChatConversationType)type
                                 target:(NSString *)target
                                setting:(NSDictionary *)setting
                              fullState:(BOOL)fullState {
    if (target.length == 0 || ![setting isKindOfClass:NSDictionary.class]) return;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [self applySetting:setting type:type target:target fullState:fullState database:db];
    }];
    [[NSNotificationCenter defaultCenter] postNotificationName:kSettingUpdated object:nil];
}

- (void)applySetting:(NSDictionary *)setting
                 type:(FootChatConversationType)type
               target:(NSString *)target
            fullState:(BOOL)fullState
             database:(FMDatabase *)db {
    id topObject = setting[@"top"];
    id topTimeObject = setting[@"topTime"];
    id silentObject = setting[@"disableSound"];
    BOOL hasTop = [topObject respondsToSelector:@selector(intValue)];
    BOOL hasTopTime = [topTimeObject respondsToSelector:@selector(longLongValue)];
    BOOL hasSilent = [silentObject respondsToSelector:@selector(intValue)];

    NSMutableArray<NSString *> *assignments = [NSMutableArray array];
    NSMutableArray *arguments = [NSMutableArray array];
    if (fullState || hasTop) {
        NSInteger top = hasTop ? [topObject intValue] : 0;
        [assignments addObject:@"isTop=?"];
        [arguments addObject:@(top == 1)];
        if (top != 1 || fullState || hasTopTime) {
            [assignments addObject:@"topTime=?"];
            [arguments addObject:@(top == 1 && hasTopTime ? [topTimeObject longLongValue] : 0)];
        }
    } else if (hasTopTime) {
        [assignments addObject:@"topTime=?"];
        [arguments addObject:@([topTimeObject longLongValue])];
    }
    if (fullState || hasSilent) {
        [assignments addObject:@"isSilent=?"];
        [arguments addObject:@(hasSilent && [silentObject intValue] == 1)];
    }
    if (assignments.count == 0) return;

    // 2026-11-11 本地没有这个会话行时（例如以前清空聊天记录把会话行删了），原来 UPDATE 不生效，置顶/免打扰就丢了，
    // 之后来新消息新建的会话行也是不置顶、不免打扰。现在服务端说是置顶或免打扰时，先建一个隐藏的会话行保存设置
    // （列表不显示，来消息时自动显示）。
    BOOL needsRow = (hasTop && [topObject intValue] == 1) || (hasSilent && [silentObject intValue] == 1);
    if (needsRow) {
        [db executeUpdate:@"INSERT OR IGNORE INTO t_conversation "
            "(conversationType, target, line, lastMessageId, timestamp, unreadCount, readed, isTop, topTime, isSilent, isSelect, draft, isHidden) "
            "VALUES (?, ?, 0, 0, 0, 0, 0, 0, 0, 0, 0, '', 1)",
            @(type), target];
    }

    [arguments addObject:@(type)];
    [arguments addObject:target];
    NSString *sql = [NSString stringWithFormat:@"UPDATE t_conversation SET %@ WHERE conversationType=? AND target=?;",
                     [assignments componentsJoinedByString:@", "]];
    [db executeUpdate:sql withArgumentsInArray:arguments];
}



- (FootChatConversationInfo *)getConversationInfo:(FootChatConversation *)conversation {
    __block FootChatConversationInfo *info = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT * FROM t_conversation WHERE conversationType=? AND target=?",
                           @(conversation.type), conversation.target];
        if ([rs next]) {
            info = [self buildConversationInfoFromResultSet:rs db:db];
        }
        [rs close];
    }];
    return info;
}

- (NSArray<FootChatMessage *> *)getMessages:(FootChatConversation *)conversation
                           contentTypes:(NSArray<NSNumber *> *)contentTypes
                                   from:(NSUInteger)fromIndex
                                   count:(NSInteger)count
                                withUser:(NSString *)user {
    if (!conversation) return @[];
         
     __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
     
     [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
         NSMutableString *sql = [NSMutableString stringWithString:
             @"SELECT * FROM t_message WHERE conversationType=? AND target=? "];
         NSMutableArray *args = [NSMutableArray arrayWithObjects:@(conversation.type), conversation.target, nil];
         
         // 指定用户过滤
         if (user.length > 0) {
             [sql appendString:@" AND fromUser=? "];
             [args addObject:user];
         }
         
         // 分页游标：根据 serverTime
         if (fromIndex > 0) {
             [sql appendString:@" AND serverTime < ? "];
             [args addObject:@(fromIndex)];
         }
         
         // 正序/倒序
         BOOL forward = (count >= 0);
         NSInteger limit = labs(count);
         [sql appendFormat:@" ORDER BY serverTime %@ LIMIT %ld", forward ? @"ASC" : @"DESC", (long)limit];
         
         FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
         while ([rs next]) {
             FootChatMessage *msg = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
             if (msg) {
                 // contentTypes 过滤
                 if (!contentTypes || contentTypes.count == 0) {
                     [results addObject:msg];
                 } else {
                     if ([contentTypes containsObject:@([[msg.content class] getContentType])]) {
                         [results addObject:msg];
                     }
                 }
             }
         }
         [rs close];
     }];
    return results;
}

// 2026-11-11 搜索结果定位用。原 getMessages:from:count: 把 from 当 serverTime，调用方却传 messageId，结果恒为空。
- (NSArray<FootChatMessage *> *)qxq_getMessages:(FootChatConversation *)conversation
         cursorTime:(long long)cursorTime
    cursorMessageId:(long long)cursorMessageId
       older:(BOOL)older
      includeCursor:(BOOL)includeCursor
       limit:(NSUInteger)limit
    withUser:(NSString *)user {
    if (!conversation || limit == 0) return @[];

    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:
            @"SELECT * FROM t_message WHERE conversationType=? AND target=? "];
 NSMutableArray *args = [NSMutableArray arrayWithObjects:@(conversation.type), conversation.target ?: @"", nil];
        if (user.length > 0) {
            [sql appendString:@"AND fromUser=? "];
     [args addObject:user];
 }
        NSString *idOp = older ? (includeCursor ? @"<=" : @"<") : (includeCursor ? @">=" : @">");
 [sql appendFormat:@"AND (serverTime %@ ? OR (serverTime = ? AND messageId %@ ?)) ", older ? @"<" : @">", idOp];
 [args addObjectsFromArray:@[@(cursorTime), @(cursorTime), @(cursorMessageId)]];
        [sql appendFormat:@"ORDER BY serverTime %@, messageId %@ LIMIT ?", older ? @"DESC" : @"ASC", older ? @"DESC" : @"ASC"];
        [args addObject:@(limit)];

 FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
 while ([rs next]) {
     FootChatMessage *message = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
     if (message) [results addObject:message];
        }
 [rs close];
    }];
    if (older && results.count > 1) {
 return [[results reverseObjectEnumerator] allObjects];
    }
    return results;
}

- (NSArray<FootChatMessage *> *)getMediaMessages:(FootChatConversation *)conversation
                                     contentTypes:(NSArray<NSNumber *> *)contentTypes
                                       cursorTime:(long long)cursorTime
                                  cursorMessageId:(long long)cursorMessageId
                                            older:(BOOL)older
                                            limit:(NSUInteger)limit
                                         withUser:(NSString *)user {
    if (!conversation || contentTypes.count == 0 || limit == 0) {
        return @[];
    }

    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *typePlaceholders = [NSMutableString string];
        for (NSUInteger i = 0; i < contentTypes.count; i++) {
            [typePlaceholders appendString:(i == 0 ? @"?" : @",?")];
        }

        NSMutableString *sql = [NSMutableString stringWithFormat:
            @"SELECT * FROM t_message WHERE conversationType=? AND target=? "
             "AND json_valid(content) "
             "AND CAST(json_extract(content, '$.type') AS INTEGER) IN (%@) ",
             typePlaceholders];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:
                                @(conversation.type), conversation.target ?: @"", nil];
        [args addObjectsFromArray:contentTypes];

        if (user.length > 0) {
            [sql appendString:@"AND fromUser=? "];
            [args addObject:user];
        }

        if (cursorTime > 0) {
            if (older) {
                [sql appendString:@"AND (serverTime < ? OR (serverTime = ? AND messageId < ?)) "];
            } else {
                [sql appendString:@"AND (serverTime > ? OR (serverTime = ? AND messageId > ?)) "];
            }
            [args addObjectsFromArray:@[@(cursorTime), @(cursorTime), @(cursorMessageId)]];
        }

        [sql appendFormat:@"ORDER BY serverTime %@, messageId %@ LIMIT ?",
         older ? @"DESC" : @"ASC", older ? @"DESC" : @"ASC"];
        [args addObject:@(limit)];

        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *message = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
            if (message) {
                [results addObject:message];
            }
        }
        [rs close];
    }];

    // 向前查询使用倒序 LIMIT，返回给 UI 前恢复为时间正序。
    if (older && results.count > 1) {
        return [[results reverseObjectEnumerator] allObjects];
    }
    return results;
}

- (void)getMessagesV2:(FootChatConversation *)conversation
          contentTypes:(NSArray<NSNumber *> *)contentTypes
                  from:(NSUInteger)fromIndex
                 count:(NSInteger)count
              withUser:(NSString *)user
               success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                 error:(void(^)(int error_code))errorBlock {
    
    if (!conversation) {
        if (errorBlock) {
            dispatch_async(dispatch_get_main_queue(), ^{
                errorBlock(-1); // 参数错误
            });
        }
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:
                                @"SELECT * FROM t_message WHERE conversationType=? AND target=? "];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:
                                @(conversation.type), conversation.target, nil];
                        
        // withUser 过滤
        if (user.length > 0) {
            [sql appendString:@"AND fromUser=? "];
            [args addObject:user];
        }
        
        // fromIndex 游标分页
        if (fromIndex > 0) {
            [sql appendString:@"AND messageId < ? "];
            [args addObject:@(fromIndex)];
        }
        
        // 方向和 limit
        BOOL forward = (count >= 0);
        NSInteger limit = labs(count);
        [sql appendFormat:@"ORDER BY messageId %@ LIMIT %ld", forward ? @"ASC" : @"DESC", (long)limit];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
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
    
    if (successBlock) {
        successBlock(results);
    }
}

- (void)getMentionedMessages:(FootChatConversation *)conversation
                        from:(NSUInteger)fromIndex
                       count:(NSInteger)count
                     success:(void(^)(NSArray<FootChatMessage *> *messages))successBlock
                       error:(void(^)(int error_code))errorBlock {
    if (!conversation) {
        if (errorBlock) {
            dispatch_async(dispatch_get_main_queue(), ^{
                errorBlock(-1); // 参数错误
            });
        }
        return;
    }
    
    __block NSMutableArray<FootChatMessage *> *results = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:
            @"SELECT * FROM t_message WHERE conversationType=? AND target=? "];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:
            @(conversation.type), conversation.target, nil];
        
        // mention 过滤（payload.mentionedType > 0 或 mentionedTargets 非空）
        [sql appendString:@"AND (json_extract(content, '$.mentionedType') > 0 "];
        [sql appendString:@"OR json_array_length(json_extract(content, '$.mentionedTargets')) > 0) "];
        
        // fromIndex 游标
        if (fromIndex > 0) {
            [sql appendString:@"AND messageId < ? "];
            [args addObject:@(fromIndex)];
        }
        
        // 排序和分页
        BOOL forward = (count >= 0);
        NSInteger limit = labs(count);
        [sql appendFormat:@"ORDER BY messageId %@ LIMIT %ld",
         forward ? @"ASC" : @"DESC", (long)limit];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:args];
        while ([rs next]) {
            FootChatMessage *msg = [[FootChatMessageStore sharedManager] buildMessageFromResultSet:rs];
            if (msg) {
                [results addObject:msg];
            }
        }
        [rs close];
    }];
    if (successBlock) {
        successBlock(results);
    }
}


- (void)removeConversation:(FootChatConversation *)conversation clearMessage:(BOOL)clearMessage {
    if (!conversation) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        @try {
            if (clearMessage) {
                // 删除该会话的所有消息（2026-12-03 先记清空时间，补拉时不再写回）
                FootChatRecordConversationCleared(db, conversation.type, conversation.target);
                [db executeUpdate:@"DELETE FROM t_message WHERE conversationType=? AND target=?",
                 @(conversation.type), conversation.target];
            }
            
            // 删除会话行
            [db executeUpdate:@"DELETE FROM t_conversation WHERE conversationType=? AND target=?",
             @(conversation.type), conversation.target];
        }
        @catch (NSException *exception) {
            *rollback = YES;
        }
    }];
}


- (void)clearMessages:(FootChatConversation *)conversation {
    if (!conversation) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        FootChatRecordConversationCleared(db, conversation.type, conversation.target); // 2026-12-03 补拉时不再写回
        [db executeUpdate:@"DELETE FROM t_message WHERE conversationType=? AND target=?",
         @(conversation.type),
         conversation.target];
    }];
}


- (void)clearMessages:(FootChatConversation *)conversation before:(int64_t)before {
    if (!conversation) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        NSMutableString *sql = [NSMutableString stringWithString:
            @"DELETE FROM t_message WHERE conversationType=?"];
        NSMutableArray *args = [NSMutableArray arrayWithObjects:
                                @(conversation.type), nil];
        
        if (conversation.target.length > 0) {
            [sql appendString:@" AND target=?"];
            [args addObject:conversation.target];
        }

        [sql appendString:@" AND serverTime < ?"];
        [args addObject:@(before)];

        if (![db executeUpdate:sql withArgumentsInArray:args]) {
            *rollback = YES;
            return;
        }

        if (conversation.target.length == 0) {
            return;
        }

        long long lastMessageId = 0;
        long long lastServerTime = 0;
        FMResultSet *lastRs = [db executeQuery:
            @"SELECT messageId, serverTime FROM t_message "
             "WHERE conversationType=? AND target=? "
             "ORDER BY serverTime DESC, messageId DESC LIMIT 1",
             @(conversation.type), conversation.target];
        if ([lastRs next]) {
            lastMessageId = [lastRs longLongIntForColumn:@"messageId"];
            lastServerTime = [lastRs longLongIntForColumn:@"serverTime"];
        }
        [lastRs close];

        long long readed = 0;
        FMResultSet *conversationRs = [db executeQuery:
            @"SELECT readed FROM t_conversation WHERE conversationType=? AND target=?",
             @(conversation.type), conversation.target];
        if ([conversationRs next]) {
            readed = [conversationRs longLongIntForColumn:@"readed"];
        }
        [conversationRs close];

        NSInteger unreadCount = 0;
        FMResultSet *unreadRs = [db executeQuery:
            @"SELECT COUNT(*) AS cnt FROM t_message "
             "WHERE conversationType=? AND target=? AND messageUid>?",
             @(conversation.type), conversation.target, @(readed)];
        if ([unreadRs next]) {
            unreadCount = [unreadRs intForColumn:@"cnt"];
        }
        [unreadRs close];

        [db executeUpdate:
            @"UPDATE t_conversation SET lastMessageId=?, timestamp=?, unreadCount=? "
             "WHERE conversationType=? AND target=?",
             @(lastMessageId), @(lastServerTime), @(unreadCount),
             @(conversation.type), conversation.target];
    }];
}


- (void)clearAllMessages:(BOOL)removeConversation {
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        @try {
            // 清空消息表（2026-12-03 先给每个会话记清空时间，补拉时不再写回）
            FootChatRecordConversationCleared(db, 0, nil);
            [db executeUpdate:@"DELETE FROM t_message"];
            
            if (removeConversation) {
                // 2026-11-11 原来 DELETE FROM t_conversation，置顶、免打扰一起被删，之后来消息新建的会话行都是默认值。
                // 现在保留会话行和置顶/免打扰设置，只清空消息相关字段；非置顶会话隐藏（列表不显示，来消息自动显示），
                // 置顶会话继续显示在顶部（与置顶空会话原有表现一致）。
                [db executeUpdate:@"UPDATE t_conversation SET lastMessageId=0, timestamp=0, unreadCount=0, draft='', "
                    "isHidden=CASE WHEN COALESCE(isTop, 0)=1 THEN 0 ELSE 1 END"];
            } else {
                // 只清空 lastMessage 和未读计数，但保留会话行（草稿、置顶、免打扰）
                // 2026-11-11 原来写的是不存在的列 lastMessage，SQL 执行失败
                [db executeUpdate:@"UPDATE t_conversation SET lastMessageId=0, timestamp=0, unreadCount=0"];
            }
        }
        @catch (NSException *exception) {
            *rollback = YES;
        }
    }];
    // 2026-11-11 通知会话列表重新读取（原来不通知，要切换页面才刷新）
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kSettingUpdated object:nil];
    });
}


- (void)setConversation:(FootChatConversation *)conversation
              timestamp:(long long)timestamp {
    if (!conversation) return;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"UPDATE t_conversation SET timestamp=? WHERE conversationType=? AND target=?",
         @(timestamp), @(conversation.type), conversation.target];
    }];
}

- (long)getFirstUnreadMessageId:(FootChatConversation *)conversation {
    __block long messageId = 0;
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT messageId FROM t_message WHERE conversationType = ? AND target = ? AND status = ? ORDER BY serverTime ASC LIMIT 1",
                           @(conversation.type),
                           conversation.target ?: @"",
                           @(Message_Status_Unread)];
        
        if ([rs next]) {
            messageId = [rs longForColumn:@"messageId"];
        }
        [rs close];
    }];
    
    return messageId;
}

//保存草稿
- (void)setConversation:(FootChatConversation *)conversation draft:(NSString *)draft {
    if (!conversation) return;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
//        [db executeUpdate:
//         @"INSERT INTO t_conversation (conversationType, target, draft, lastMessageId, timestamp, unreadCount, isTop, isSilent, isSelect) "
//          "VALUES (?, ?, ?, ?, strftime('%s','now')*1000, 0, 0, 0, 0) "
//          "ON CONFLICT(conversationType, target) DO UPDATE SET draft=excluded.draft, timestamp=strftime('%s','now')*1000;",
//          @(conversation.type), conversation.target, draft ?: @""];
        
        [db executeUpdate:
         @"INSERT INTO t_conversation (conversationType, target, draft, lastMessageId, timestamp, unreadCount, isTop, isSilent, isSelect) "
          "VALUES (?, ?, ?, 0, strftime('%s','now')*1000, 0, 0, 0, 0) "
            "ON CONFLICT(conversationType, target) DO UPDATE SET draft=excluded.draft, timestamp=strftime('%s','now')*1000, "
            // 2026-11-11 隐藏的会话里写了草稿：重新显示
            "isHidden=CASE WHEN excluded.draft<>'' THEN 0 ELSE t_conversation.isHidden END;"
        withArgumentsInArray:@[@(conversation.type), conversation.target ?: @"", draft ?: @""]];

    }];
}


//获取草稿
- (NSString *)getDraft:(FootChatConversation *)conversation {
    __block NSString *draft = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT draft FROM t_conversation WHERE conversationType=? AND target=?",
                           @(conversation.type), conversation.target];
        if ([rs next]) {
            draft = [rs stringForColumn:@"draft"];
        }
        [rs close];
    }];
    return draft;
}

- (BOOL)markAsUnRead:(FootChatConversation *)conversation syncToOtherClient:(BOOL)sync {
    if (!conversation) return NO;
    
    __block long long messageUid = 0;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        // 获取最后一条已接收消息
        FMResultSet *rs = [db executeQuery:
            @"SELECT messageUid FROM t_message WHERE conversationType=? AND target=? AND direction=? AND status!=? ORDER BY serverTime DESC LIMIT 1",
            @(conversation.type), conversation.target,
                           @(MessageDirection_Receive), @(Message_Status_Unread)];
        
        if ([rs next]) {
            messageUid = [rs longLongIntForColumn:@"messageUid"];
            [db executeUpdate:@"UPDATE t_message SET status=? WHERE messageUid=?",
             @(Message_Status_Unread), @(messageUid)];
        }
        [rs close];
    }];
    
    // 同步到其他客户端
    if (sync && messageUid > 0) {
        [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
            FootChatMessage *msg = [[FootChatMessageStore sharedManager] getMessageByUid:messageUid db:db];
            if (msg) {
                FootChatMarkUnreadMessageContent *syncMsg = [[FootChatMarkUnreadMessageContent alloc] init];
                syncMsg.messageUid = messageUid;
                syncMsg.timestamp = msg.serverTime;
                
                [[FootChatIMService sharedWFCIMService] send:conversation
                                                  content:syncMsg
                                                  toUsers:@[[FootChatNetworkService sharedInstance].userId]
                                            expireDuration:86400
                                                    success:nil
                                                      error:nil];
            }
        }];
    }
    
    return messageUid > 0;
}

- (void)clearUnreadForConversation:(FootChatConversation *)conversation lastMessageUid:(long long)lastUid {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:
         @"UPDATE t_conversation SET unreadCount=0, readed=?, serverUnread=NULL "
          "WHERE conversationType=? AND target=?",
         @(lastUid),
         @(conversation.type), conversation.target];
    }];
}


//- (NSMutableDictionary<NSString *, NSNumber *> *)getConversationRead:(FootChatConversation *)conversation {
//    if (!conversation) return nil;
//    
//    __block NSMutableDictionary<NSString *, NSNumber *> *ret = [NSMutableDictionary dictionary];
//    
//    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
//        FMResultSet *rs = [db executeQuery:
//                           @"SELECT userId, timestamp FROM t_conversation_read WHERE conversationType=? AND target=?",
//                           @(conversation.type), conversation.target];
//        while ([rs next]) {
//            NSString *userId = [rs stringForColumn:@"userId"];
//            long long ts = [rs longLongIntForColumn:@"timestamp"];
//            ret[userId] = @(ts);
//        }
//        [rs close];
//    }];
//    
//    return ret;
//}

//获取群聊/单聊的已读状态
- (NSMutableDictionary<NSString *, NSNumber *> *)getConversationRead:(FootChatConversation *)conversation {
    if (!conversation) return nil;
    
    __block NSMutableDictionary *result = [NSMutableDictionary dictionary];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT readDict FROM t_conversation WHERE conversationType=? AND target=?",
                           @(conversation.type), conversation.target];
        if ([rs next]) {
            NSString *jsonString = [rs stringForColumn:@"readDict"];
            if (jsonString.length > 0) {
                NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
                NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([dict isKindOfClass:[NSDictionary class]]) {
                    [result addEntriesFromDictionary:dict];
                }
            }
        }
        [rs close];
    }];
    return result;
}

- (void)saveReadDict:(NSDictionary *)dict forConversation:(FootChatConversation *)conversation {
    NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"UPDATE t_conversation SET readDict=? WHERE conversationType=? AND target=?",
         json, @(conversation.type), conversation.target];
    }];
}

- (void)syncReadTime:(long long)readTime forConversation:(FootChatConversation *)conversation {
    if (!conversation || readTime <= 0) {
        return;
    }
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        long long boundaryUid = 0;
        FMResultSet *boundaryRs = [db executeQuery:
                                   @"SELECT MAX(messageUid) AS boundaryUid "
                                    "FROM t_message "
                                    "WHERE conversationType=? AND target=? AND line=? AND direction=1 AND serverTime<=?",
                                   @(conversation.type),
                                   conversation.target ?: @"",
                                   @(conversation.line),
                                   @(readTime)];
        if ([boundaryRs next]) {
            boundaryUid = [boundaryRs longLongIntForColumn:@"boundaryUid"];
        }
        [boundaryRs close];
        
        if (boundaryUid <= 0) {
            return;
        }
        
        int unreadCount = 0;
        FMResultSet *unreadRs = [db executeQuery:
                                 @"SELECT COUNT(*) AS cnt "
                                  "FROM t_message "
                                  "WHERE conversationType=? AND target=? AND line=? AND direction=1 AND messageUid>?",
                                 @(conversation.type),
                                 conversation.target ?: @"",
                                 @(conversation.line),
                                 @(boundaryUid)];
        if ([unreadRs next]) {
            unreadCount = [unreadRs intForColumn:@"cnt"];
        }
        [unreadRs close];
        
        [db executeUpdate:
         @"UPDATE t_conversation SET readed=?, unreadCount=?, serverUnread=NULL WHERE conversationType=? AND target=?",
         @(boundaryUid),
         @(unreadCount),
         @(conversation.type),
         conversation.target ?: @""];
    }];
}


//获取群聊送达状态（delivery）
- (NSMutableDictionary<NSString *, NSNumber *> *)getMessageDelivery:(FootChatConversation *)conversation {
    if (!conversation) return [NSMutableDictionary dictionary];
    
    __block NSMutableDictionary *result = [NSMutableDictionary dictionary];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT deliveryDict FROM t_conversation WHERE conversationType=? AND target=?",
                           @(conversation.type), conversation.target];
        if ([rs next]) {
            NSString *jsonString = [rs stringForColumn:@"deliveryDict"];
            if (jsonString.length > 0) {
                NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
                NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([dict isKindOfClass:[NSDictionary class]]) {
                    [result addEntriesFromDictionary:dict];
                }
            }
        }
        [rs close];
    }];
    return result;
}



//从数据库里获取完整的FootChatConversationInfo
- (FootChatConversationInfo *)buildConversationInfoFromResultSet:(FMResultSet *)rs db:(FMDatabase *)db {
    FootChatConversationInfo *info = [[FootChatConversationInfo alloc] init];
    
    // 会话标识
    FootChatConversation *conv = [[FootChatConversation alloc] init];
    conv.type = [rs intForColumn:@"conversationType"];
    conv.target = [rs stringForColumn:@"target"];
    conv.line = [rs intForColumn:@"line"];
    info.conversation = conv;
    
    // 最后一条消息
    long lastMsgId = [rs longForColumn:@"lastMessageId"];
    if (lastMsgId > 0) {
        info.lastMessage = [[FootChatMessageStore sharedManager] getMessage:lastMsgId db:db]; // 你需要实现这个方法
    }
    
    // 草稿
    NSString *draft = [rs stringForColumn:@"draft"];
    info.draft = draft;
    
    // 时间戳逻辑
    if (draft.length > 0 && info.lastMessage && info.lastMessage.serverTime > 0) {
        info.timestamp = info.lastMessage.serverTime;
    } else {
        info.timestamp = [rs longLongIntForColumn:@"timestamp"];
    }
    
    // 未读数
    FootChatUnreadCount *uc = [[FootChatUnreadCount alloc] init];
    uc.unread = [rs intForColumn:@"unreadCount"];   // 简化，野火还会分 @我/@all
    info.unreadCount = uc;
    
    // 置顶 / 免打扰
    info.isTop = [rs intForColumn:@"isTop"];
    info.topTime = [rs longLongIntForColumn:@"topTime"];
    info.isSilent = [rs boolForColumn:@"isSilent"];
    info.isSelect = [rs boolForColumn:@"isSelect"];
    
    return info;
}

@end
