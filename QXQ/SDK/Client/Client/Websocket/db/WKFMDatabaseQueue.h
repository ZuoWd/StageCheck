//
//  WKFMDatabaseQueue.h
//  WuKongIMSDK
//
//  Created by tt on 2021/8/26.
//

#import "FMDB.h"

NS_ASSUME_NONNULL_BEGIN

@interface WKFMDatabaseQueue : NSObject


+(WKFMDatabaseQueue*) databaseQueue:(FMDatabaseQueue*)queue;

/// 2026-11-06 读写分离：写仍走 queue（单连接、串行）；纯读取可走 readPool（多个只读连接，WAL 下与写并发）。
/// readPath 为 nil 时不建只读连接，inReadDatabase: 退回 inDatabase:。
/// keyData 每个只读连接打开时都会设置（与写连接相同）。
+(WKFMDatabaseQueue*) databaseQueue:(FMDatabaseQueue*)queue readPath:(nullable NSString*)readPath keyData:(nullable NSData*)keyData;


- (void)inDatabase:(void (NS_NOESCAPE^)(FMDatabase * _Nonnull db))block;

/// 只读访问：block 内只能 SELECT（连接设置了 query_only，写语句会失败）。
/// 不保证与写入在同一事务；"先读后写必须原子"的地方继续用 inDatabase: / inTransaction:。
/// 不要在 inDatabase: / inTransaction: 的 block 里调用（直接用那个 db）。
- (void)inReadDatabase:(void (NS_NOESCAPE^)(FMDatabase * _Nonnull db))block;

- (void)inTransaction:(__attribute__((noescape)) void (^)(FMDatabase *db, BOOL *rollback))block;

-(void) close;

@end

NS_ASSUME_NONNULL_END
