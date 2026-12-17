//
//  FootChatGroupStore.m
//  WFChatClient
//
//  Created by wtb on 2025/9/4.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatGroupStore.h"

@interface FootChatGroupStore ()
// deleteAllGroup 清表前的 群ID→头像 快照，只在 dbQueue 内读写
@property (nonatomic, strong, nullable) NSDictionary<NSString *, NSString *> *portraitSnapshot;
@end

@implementation FootChatGroupStore

+ (instancetype)sharedManager {
    static FootChatGroupStore *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[FootChatGroupStore alloc] init];
    });
    return instance;
}

- (void)setupDB {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_group_member_sync (cacheKey TEXT PRIMARY KEY, groupId TEXT, hash TEXT, timestamp TEXT)"];
        // 2026-12-08 已解散的群（每个账号自己的库）。普通成员：之后补拉、重推的该群消息不再写入，会话不再出现；
        // 群主：保留会话和聊天记录可查看，但不能再发消息。
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_group_dismissed (groupId TEXT PRIMARY KEY, dismissedAt INTEGER)"];
        // 群信息表
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_group_info ("
         "target TEXT PRIMARY KEY,"
         "type INTEGER,"
         "name TEXT,"
         "portrait TEXT,"
         "memberCount INTEGER,"
         "owner TEXT,"
         "extra TEXT,"
         "remark TEXT,"
         "mute INTEGER,"
         "joinType INTEGER,"
         "privateChat INTEGER,"
         "searchable INTEGER,"
         "historyMessage INTEGER,"
         "maxMemberCount INTEGER,"
         "superGroup INTEGER,"
         "updateDt INTEGER"
         ");"];
        
        //群成员
        [db executeUpdate:@"CREATE TABLE IF NOT EXISTS t_group_member ("
         "groupId TEXT,"
         "memberId TEXT,"
         "type INTEGER,"
         "alias TEXT,"
         "mute TEXT,"
         "finalName TEXT,"
         "createTime INTEGER,"
         "extra TEXT,"
         "PRIMARY KEY(groupId, memberId)"
         ");"];
    }];
    
    [self checkAndMigrateDB];
}

- (void)checkAndMigrateDB {
    [self checkAndMigrateGroupMemberTable];
}

//当数据库里表字段发生改变时调用
- (void)checkAndMigrateGroupMemberTable {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"PRAGMA table_info(t_group_member);"];
        BOOL hasFinalName = NO;
        while ([rs next]) {
            NSString *col = [rs stringForColumn:@"name"];
            if ([col isEqualToString:@"finalName"]) {
                hasFinalName = YES;
                break;
            }
        }
        [rs close];
        
        if (!hasFinalName) {
            NSLog(@"[DB MIGRATE] Adding finalName column to t_group_member");
            [db executeUpdate:@"ALTER TABLE t_group_member ADD COLUMN finalName TEXT;"];
        }
    }];
}


#pragma mark - 群头像保留策略

static NSMutableSet<NSString *> *QXQPortraitAllowedGroups(void) {
    static NSMutableSet *set;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ set = [NSMutableSet set]; });
    return set;
}

static NSString *QXQPortraitAcceptKey(NSString *groupId) {
    return [NSString stringWithFormat:@"qxq_group_portrait_accept_time_%@", groupId];
}

- (void)allowGroupPortraitUpdate:(NSString *)groupId {
    if (groupId.length == 0) return;
    @synchronized (QXQPortraitAllowedGroups()) { [QXQPortraitAllowedGroups() addObject:groupId]; }
}

// 在 dbQueue 内调用。决定这次写入实际采用的群头像，并把 groupInfo.portrait 改成该值。
// 规则（参考微信）：群成员换头像导致服务端重新生成群头像时，不立即替换，避免每次进群都看到头像变化。
// 1. 本地没有群头像 → 采用新地址。
// 2. 新地址为空 → 保留本地（服务端偶发返回空不清掉已有头像）。
// 3. 群主/管理员改了群头像（allowGroupPortraitUpdate:）→ 采用新地址。
// 4. 距上次采用新地址超过 7 天 → 采用新地址。
// 5. 其他情况 → 保留本地。
- (void)qxq_resolvePortraitForGroupInfo:(FootChatGroupInfo *)groupInfo database:(FMDatabase *)db {
    NSString *groupId = groupInfo.target;
    if (groupId.length == 0) return;
    NSString *incoming = groupInfo.portrait ?: @"";
    NSString *local = nil;
    FMResultSet *rs = [db executeQuery:@"SELECT portrait FROM t_group_info WHERE target=?", groupId];
    if ([rs next]) local = [rs stringForColumn:@"portrait"];
    [rs close];
    if (local.length == 0) local = self.portraitSnapshot[groupId]; // 刚被 deleteAllGroup 清掉的群
    if ([incoming isEqualToString:local ?: @""]) return;

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    BOOL allowed;
    @synchronized (QXQPortraitAllowedGroups()) {
        allowed = [QXQPortraitAllowedGroups() containsObject:groupId];
        if (allowed) [QXQPortraitAllowedGroups() removeObject:groupId];
    }
    double acceptedAt = [defaults doubleForKey:QXQPortraitAcceptKey(groupId)];
    BOOL expired = acceptedAt <= 0 || now - acceptedAt > 7 * 24 * 3600;

    if (local.length == 0 || (incoming.length > 0 && (allowed || expired))) {
        if (incoming.length > 0) [defaults setDouble:now forKey:QXQPortraitAcceptKey(groupId)];
        return; // 采用新地址
    }
    groupInfo.portrait = local; // 保留本地群头像
}

//插入/更新群聊信息
- (void)insertOrUpdateGroupInfo:(FootChatGroupInfo *)groupInfo {
    if (!groupInfo || !groupInfo.target) return;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [self qxq_resolvePortraitForGroupInfo:groupInfo database:db];
        NSString *sql = @"REPLACE INTO t_group_info "
                         "(target, type, name, portrait, memberCount, owner, extra, remark, mute, joinType, privateChat, searchable, historyMessage, maxMemberCount, superGroup, updateDt) "
                         "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)";
        [db executeUpdate:sql,
             groupInfo.target,
             @(groupInfo.type),
             groupInfo.name ?: @"",
             groupInfo.portrait ?: @"",
             @(groupInfo.memberCount),
             groupInfo.owner ?: @"",
             groupInfo.extra ?: @"",
             groupInfo.remark ?: @"",
             @(groupInfo.mute),
             @(groupInfo.joinType),
             @(groupInfo.privateChat),
             @(groupInfo.searchable),
             @(groupInfo.historyMessage),
             @(groupInfo.maxMemberCount),
             @(groupInfo.superGroup),
             @(groupInfo.updateDt)];
    }];
}

- (void)insertOrUpdateGroupInfos:(NSArray<FootChatGroupInfo *> *)groupInfos {
    if (!groupInfos || groupInfos.count == 0) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        for (FootChatGroupInfo *groupInfo in groupInfos) {
            [self qxq_resolvePortraitForGroupInfo:groupInfo database:db];
            NSString *sql = @"INSERT OR REPLACE INTO t_group_info "
            "(target, type, name, portrait, memberCount, owner, extra, remark, mute, joinType, privateChat, searchable, historyMessage, maxMemberCount, superGroup, updateDt) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)";
            
            BOOL ret = [db executeUpdate:sql,
                        groupInfo.target ?: @"",
                        @(groupInfo.type),
                        groupInfo.name ?: @"",
                        groupInfo.portrait ?: @"",
                        @(groupInfo.memberCount),
                        groupInfo.owner ?: @"",
                        groupInfo.extra ?: @"",
                        groupInfo.remark ?: @"",
                        @(groupInfo.mute),
                        @(groupInfo.joinType),
                        @(groupInfo.privateChat),
                        @(groupInfo.searchable),
                        @(groupInfo.historyMessage),
                        @(groupInfo.maxMemberCount),
                        @(groupInfo.superGroup),
                        @(groupInfo.updateDt)];
            
            if (!ret) {
                NSLog(@"❌ Failed to insertOrUpdate groupInfo: %@", groupInfo.target);
            }
        }
        self.portraitSnapshot = nil; // 全量写入完成，快照不再需要
    }];
}

//删除所有群
- (void)deleteAllGroup {
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        // 拉全量群列表前会先清表再写入。先记下各群当前头像，写入时按保留策略对比，否则清表后都会被当成"本地没有"直接替换。
        NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];
        FMResultSet *rs = [db executeQuery:@"SELECT target, portrait FROM t_group_info"];
        while ([rs next]) {
            NSString *target = [rs stringForColumn:@"target"];
            NSString *portrait = [rs stringForColumn:@"portrait"];
            if (target.length && portrait.length) snapshot[target] = portrait;
        }
        [rs close];
        self.portraitSnapshot = snapshot;
        [db executeUpdate:@"DELETE FROM t_group_info"];
    }];
}

//删除群里所有成员
- (void)deleteGroupMembers:(NSString *)groupId {
    if (groupId.length == 0) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        if (![db executeUpdate:@"DELETE FROM t_group_member WHERE groupId=?", groupId] ||
            ![db executeUpdate:@"DELETE FROM t_group_member_sync WHERE groupId=?", groupId]) *rollback = YES;
    }];
}


//从数据库获取群聊信息
- (FootChatGroupInfo *)getGroupInfoFromDB:(NSString *)groupId {
    if (!groupId) return nil;
    
    __block FootChatGroupInfo *info = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSString *sql = @"SELECT * FROM t_group_info WHERE target=?";
        FMResultSet *rs = [db executeQuery:sql, groupId];
        if ([rs next]) {
            FootChatGroupInfo *group = [self buildGroupInfoFromResultSet:rs];
            info = group;
        }
        [rs close];
    }];
    return info;
}

- (NSArray<FootChatGroupInfo *> *)getGroupInfos:(NSArray<NSString *> *)groupIds {
    if (!groupIds || groupIds.count == 0) return @[];
    
    __block NSMutableArray<FootChatGroupInfo *> *result = [NSMutableArray array];
    
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSMutableString *sql = [NSMutableString stringWithString:
            @"SELECT * FROM t_group_info WHERE target IN ("];
        
        NSMutableArray *placeholders = [NSMutableArray array];
        for (NSInteger i = 0; i < groupIds.count; i++) {
            [placeholders addObject:@"?"];
        }
        [sql appendFormat:@"%@)", [placeholders componentsJoinedByString:@","]];
        
        FMResultSet *rs = [db executeQuery:sql withArgumentsInArray:groupIds];
        while ([rs next]) {
            FootChatGroupInfo *groupInfo = [self buildGroupInfoFromResultSet:rs];
            [result addObject:groupInfo];
        }
        [rs close];
    }];
    
    return result;
}

//删除群组
- (void)markGroupDismissed:(NSString *)groupId {
    if (groupId.length == 0) return;
    long long now = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        [db executeUpdate:@"INSERT OR REPLACE INTO t_group_dismissed (groupId, dismissedAt) VALUES (?, ?)", groupId, @(now)];
    }];
}

- (BOOL)isGroupDismissed:(NSString *)groupId {
    if (groupId.length == 0) return NO;
    __block BOOL dismissed = NO;
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT 1 FROM t_group_dismissed WHERE groupId=? LIMIT 1", groupId];
        dismissed = [rs next];
        [rs close];
    }];
    return dismissed;
}

- (BOOL)deleteGroupFromDB:(NSString *)groupId {
    __block BOOL success = NO;
    
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        success = [db executeUpdate:@"DELETE FROM t_group_info WHERE target = ?", groupId];
    }];
    
    return success;
}


//插入/更新群成员
- (void)insertOrUpdateGroupMembers:(NSArray<FootChatGroupMember *> *)members groupId:(NSString *)groupId {
    if (!groupId || members.count == 0) return;
    
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        if (![db executeUpdate:@"DELETE FROM t_group_member_sync WHERE groupId=?", groupId]) { *rollback = YES; return; }
        if (![self writeGroupMembers:members groupId:groupId database:db]) *rollback = YES;
    }];
}

- (BOOL)writeGroupMembers:(NSArray<FootChatGroupMember *> *)members groupId:(NSString *)groupId database:(FMDatabase *)db {
        for (FootChatGroupMember *member in members) {
            if (member.type == Member_Type_Deleted) {
                if (![db executeUpdate:@"DELETE FROM t_group_member WHERE groupId=? AND memberId=?", groupId, member.memberId]) return NO;
                continue;
            }
            NSString *sql = @"REPLACE INTO t_group_member "
                             "(groupId, memberId, type, alias, createTime, mute, extra, finalName) "
                             "VALUES (?, ?, ?, ?, ?, ?, ?, ?)";
            if (![db executeUpdate:sql,
                 groupId,
                 member.memberId ?: @"",
                 @(member.type),
                 member.alias ?: @"",
                 @(member.createTime),
                 member.mute ?: @"0",
                 member.extra ?: @"",
             member.finalName ? : @""]) return NO;
            
            if (member.userInfo) {
                FootChatUserInfo *user = member.userInfo;
                // 更新/插入用户基础信息
                if (![db executeUpdate:@"REPLACE INTO t_user "
                 "(userId, name, displayName, gender, portrait, area, mobile, email, address, company, social, extra, updateDt, type, alias, groupAlias, deleted, finalName) "
                 "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?,?,?, ?)"
                 withArgumentsInArray:@[user.userId ?: member.memberId, user.name ?: NSNull.null, user.displayName ?: NSNull.null,
                 @(user.gender), user.portrait ?: NSNull.null, user.area ?: NSNull.null,
                 user.mobile ?: NSNull.null, user.email ?: NSNull.null, user.address ?: NSNull.null,
                 user.company ?: NSNull.null, user.social ?: NSNull.null, user.extra ?: NSNull.null,
                 @(user.updateDt), @(user.type), user.alias ?: NSNull.null, user.groupAlias ?: NSNull.null,
                 @(user.deleted), user.finalName ?: NSNull.null]]) return NO;
            }
        }
    return YES;
}

- (NSDictionary *)groupMemberSyncState:(NSString *)cacheKey {
    __block NSDictionary *state;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT hash, timestamp FROM t_group_member_sync WHERE cacheKey=?", cacheKey];
        if ([rs next]) state = @{ @"hash": [rs stringForColumn:@"hash"] ?: @"", @"timestamp": [rs stringForColumn:@"timestamp"] ?: @"" };
        [rs close];
    }];
    return state;
}

- (BOOL)applyGroupMemberSync:(NSArray<FootChatGroupMember *> *)members groupId:(NSString *)groupId cacheKey:(NSString *)cacheKey hasResult:(BOOL)hasResult incremental:(BOOL)incremental hash:(NSString *)hash timestamp:(NSString *)timestamp {
    __block BOOL saved = NO;
    [[WKDB sharedDB].dbQueue inTransaction:^(FMDatabase *db, BOOL *rollback) {
        // 没有全量基线时不能接受增量或“未变化”。本地清理与网络回包可能交错。
        if (!hasResult || incremental) {
            FMResultSet *rs = [db executeQuery:@"SELECT 1 FROM t_group_member_sync WHERE cacheKey=?", cacheKey];
            BOOL hasBaseline = [rs next];
            [rs close];
            if (!hasBaseline) { *rollback = YES; return; }
        }
        if (hasResult) {
            if (!incremental && ![db executeUpdate:@"DELETE FROM t_group_member WHERE groupId=?", groupId]) { *rollback = YES; return; }
            // 成员表只有一份；切换服务器后的全量覆盖必须同时移除其他作用域的旧令牌。
            if (!incremental && ![db executeUpdate:@"DELETE FROM t_group_member_sync WHERE groupId=?", groupId]) { *rollback = YES; return; }
            if (![self writeGroupMembers:members groupId:groupId database:db]) { *rollback = YES; return; }
        }
        if (hash.length > 0) {
            saved = [db executeUpdate:@"REPLACE INTO t_group_member_sync (cacheKey, groupId, hash, timestamp) VALUES (?, ?, ?, ?)", cacheKey, groupId, hash, timestamp ?: @""];
        } else {
            // 旧服务器/哈希计算失败：可使用全量数据，下次仍从全量开始。
            saved = [db executeUpdate:@"DELETE FROM t_group_member_sync WHERE cacheKey=?", cacheKey];
        }
        if (!saved) *rollback = YES;
    }];
    return saved;
}

//获取群成员
- (NSArray<FootChatGroupMember *> *)getGroupMembers:(NSString *)groupId {
    if (!groupId) return @[];
    
    __block NSMutableArray<FootChatGroupMember *> *members = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        NSString *sql = @"SELECT * FROM t_group_member WHERE groupId=?";
        FMResultSet *rs = [db executeQuery:sql, groupId];
        while ([rs next]) {
            FootChatGroupMember *m = [self buildGroupMemberFromResultSet:rs];
            [members addObject:m];
        }
        [rs close];
    }];
    return members;
}

//获取单个群成员
- (FootChatGroupMember *)getGroupMember:(NSString *)groupId
                           memberId:(NSString *)memberId {
    if (!groupId || !memberId) {
        return nil;
    }
    
    __block FootChatGroupMember *member = nil;
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:
            @"SELECT * FROM t_group_member WHERE groupId=? AND memberId=?",
            groupId, memberId];
        
        if ([rs next]) {
            member = [self buildGroupMemberFromResultSet:rs];
        }
        [rs close];
    }];
    return member;
}


//获取群成员ids
- (NSArray<NSString *> *)getGroupMemberUserIds:(NSString *)groupId {
    if (groupId.length == 0) return @[];
    
    __block NSMutableArray<NSString *> *memberIds = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:
            @"SELECT memberId FROM t_group_member WHERE groupId=? ORDER BY createTime ASC",
            groupId];
        while ([rs next]) {
            NSString *memberId = [rs stringForColumn:@"memberId"];
            if (memberId.length > 0) {
                [memberIds addObject:memberId];
            }
        }
        [rs close];
    }];
    return memberIds;
}


- (FootChatGroupMember *)buildGroupMemberFromResultSet:(FMResultSet *)rs {
    FootChatGroupMember *member = [[FootChatGroupMember alloc] init];
    member.groupId = [rs stringForColumn:@"groupId"];
    member.memberId = [rs stringForColumn:@"memberId"];
    member.type = [rs intForColumn:@"type"];
    member.alias = [rs stringForColumn:@"alias"];
    member.createTime = [rs longLongIntForColumn:@"createTime"];
    member.extra = [rs stringForColumn:@"extra"];
    member.mute = [rs stringForColumn:@"mute"];
    member.finalName = [rs stringForColumn:@"finalName"];
    return member;
}

- (NSArray<FootChatGroupInfo *> *)searchGroupInfosWithKeyword:(NSString *)keyword limit:(int)limit {
    if (keyword.length == 0) return @[];
    // LIKE 的 % 和 _ 是通配符，用户输入里出现时按普通字符匹配。
    NSString *escaped = [[[keyword stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"]
                          stringByReplacingOccurrencesOfString:@"%" withString:@"\\%"]
                         stringByReplacingOccurrencesOfString:@"_" withString:@"\\_"];
    NSString *pattern = [NSString stringWithFormat:@"%%%@%%", escaped];
    __block NSMutableArray<FootChatGroupInfo *> *result = [NSMutableArray array];
    [[WKDB sharedDB].dbQueue inReadDatabase:^(FMDatabase *db) {
        FMResultSet *rs = [db executeQuery:@"SELECT * FROM t_group_info WHERE name LIKE ? ESCAPE '\\' OR remark LIKE ? ESCAPE '\\' LIMIT ?",
                           pattern, pattern, @(limit > 0 ? limit : 50)];
        while ([rs next]) {
            FootChatGroupInfo *info = [self buildGroupInfoFromResultSet:rs];
            if (info.target.length) [result addObject:info];
        }
        [rs close];
    }];
    return result;
}

- (FootChatGroupInfo *)buildGroupInfoFromResultSet:(FMResultSet *)rs {
    FootChatGroupInfo *groupInfo = [[FootChatGroupInfo alloc] init];
    groupInfo.target         = [rs stringForColumn:@"target"];
    groupInfo.type           = [rs intForColumn:@"type"];
    groupInfo.name           = [rs stringForColumn:@"name"];
    groupInfo.portrait       = [rs stringForColumn:@"portrait"];
    groupInfo.memberCount    = [rs intForColumn:@"memberCount"];
    groupInfo.owner          = [rs stringForColumn:@"owner"];
    groupInfo.extra          = [rs stringForColumn:@"extra"];
    groupInfo.remark         = [rs stringForColumn:@"remark"];
    groupInfo.mute           = [rs intForColumn:@"mute"];
    groupInfo.joinType       = [rs intForColumn:@"joinType"];
    groupInfo.privateChat    = [rs intForColumn:@"privateChat"];
    groupInfo.searchable     = [rs intForColumn:@"searchable"];
    groupInfo.historyMessage = [rs intForColumn:@"historyMessage"];
    groupInfo.maxMemberCount = [rs intForColumn:@"maxMemberCount"];
    groupInfo.superGroup     = [rs intForColumn:@"superGroup"];
    groupInfo.updateDt       = [rs longLongIntForColumn:@"updateDt"];

    return groupInfo;
}


@end
