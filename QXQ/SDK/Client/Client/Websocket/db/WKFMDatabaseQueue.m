//
//  WKFMDatabaseQueue.m
//  WuKongIMSDK
//
//  Created by tt on 2021/8/26.
//

#import "WKFMDatabaseQueue.h"
#if FMDB_SQLITE_STANDALONE
#import <sqlite3/sqlite3.h>
#else
#import <sqlite3.h>
#endif
//#import "WKSDK.h"
@interface WKFMDatabaseQueue ()

@property(nonatomic,strong) FMDatabaseQueue *queue;

// 2026-11-06 读写分离：只读连接池（WAL 下读不必排在写队列后面）
@property(atomic,strong, nullable) FMDatabasePool *readPool;
@property(nonatomic,copy, nullable) NSData *keyData;
@property(atomic,assign) BOOL closed;

@end

@implementation WKFMDatabaseQueue


+(WKFMDatabaseQueue*) databaseQueue:(FMDatabaseQueue*)queue {
    WKFMDatabaseQueue *fMDatabaseQueue = [WKFMDatabaseQueue new];
    fMDatabaseQueue.queue = queue;
    return fMDatabaseQueue;
}

+(WKFMDatabaseQueue*) databaseQueue:(FMDatabaseQueue*)queue readPath:(NSString*)readPath keyData:(NSData*)keyData {
    WKFMDatabaseQueue *q = [self databaseQueue:queue];
    if (readPath.length > 0) {
        q.keyData = keyData;
        // 不带 CREATE：库已由写连接建好；用 READWRITE 打开（WAL 的 -shm 需要可写），再用 query_only 禁止写。
        // FULLMUTEX：同一连接一次只被池借出给一个线程，但保留 SQLite 内部锁更稳妥。
        FMDatabasePool *pool = [FMDatabasePool databasePoolWithPath:readPath
                                                              flags:SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX];
        // 池的 delegate 是 assign，WKFMDatabaseQueue 持有池，生命周期覆盖池
        pool.delegate = q;
        q.readPool = pool;
    }
    return q;
}

#pragma mark - FMDatabasePool delegate（每个新只读连接只调用一次）

- (void)databasePool:(FMDatabasePool *)pool didAddDatabase:(FMDatabase *)database {
    if (self.keyData) {
        [database setKeyWithData:self.keyData];
    }
    // WAL 下读者极少遇到 SQLITE_BUSY（如写连接正在 checkpoint 截断），短暂重试即可
    database.maxBusyRetryTimeInterval = 2;
    [database executeUpdate:@"PRAGMA query_only=1;"];
    [database executeUpdate:@"PRAGMA temp_store=MEMORY;"];
    [database executeUpdate:@"PRAGMA cache_size=-4000;"];
}


- (void)inDatabase:(void (NS_NOESCAPE^)(FMDatabase * _Nonnull db))block {
    
//    if([WKSDK shared].options.traceDBLog) {
//        NSArray *syms = [NSThread  callStackSymbols];
//        if ([syms count] > 1) {
//            NSLog(@"<%@ %p> %@ - caller: %@ ", [self class], self, NSStringFromSelector(_cmd),[syms objectAtIndex:1]);
//            if([syms count]>2) {
//                NSLog(@"%@ - caller: %@ ", NSStringFromSelector(_cmd),[syms objectAtIndex:2]);
//            }
//        } else {
//             NSLog(@"<%@ %p> %@", [self class], self, NSStringFromSelector(_cmd));
//        }
//    }
   
    [self.queue inDatabase:^(FMDatabase *db){
        block(db);
    }];
}

- (void)inReadDatabase:(void (NS_NOESCAPE^)(FMDatabase * _Nonnull db))block {
    FMDatabasePool *pool = self.readPool;
    if (!pool || self.closed) {
        [self inDatabase:block];
        return;
    }
    // 不用 [pool inDatabase:]：连接打不开时它会把 nil 交给 block，查询静默返回空。
    // 这里借不到可用连接就退回写队列，结果与改动前一致。
    __block BOOL handled = NO;
    [pool inDatabase:^(FMDatabase *db) {
        if (!db || !db.isOpen) {
            return;
        }
        handled = YES;
        block(db);
        if ([db hasOpenResultSets]) {
            // 与 FMDatabaseQueue 一致：block 内忘记 close 的结果集，归还连接前关掉，避免长期占住读快照
            [db closeOpenResultSets];
        }
    }];
    if (!handled) {
        [self inDatabase:block];
    }
}

- (void)inTransaction:(__attribute__((noescape)) void (^)(FMDatabase *db, BOOL *rollback))block {

//    if([WKSDK shared].options.traceDBLog) {
//        NSArray *syms = [NSThread  callStackSymbols];
//        if ([syms count] > 1) {
//            NSLog(@"<%@ %p> %@ - caller: %@ ", [self class], self, NSStringFromSelector(_cmd),[syms objectAtIndex:1]);
//        } else {
//             NSLog(@"<%@ %p> %@", [self class], self, NSStringFromSelector(_cmd));
//        }
//    }
   
    [self.queue inTransaction:^(FMDatabase * _Nonnull db, BOOL * _Nonnull rollback) {
        block(db,rollback);
    }];
}


-(void) close {
    self.closed = YES;
    // 释放池内空闲连接（FMDatabase dealloc 时关闭）；正在被其他线程使用的连接用完后随旧池一起释放
    [self.readPool releaseAllDatabases];
    [self.queue close];
}


@end
