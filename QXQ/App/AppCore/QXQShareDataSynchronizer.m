//
//  QXQShareDataSynchronizer.m
//  QXQ
//

#import "QXQShareDataSynchronizer.h"

#import "AppService.h"
#import "SharedConversation.h"
#import "SharePredefine.h"
#import "WFCConfig.h"
#import <UIKit/UIKit.h>

@implementation QXQShareDataSynchronizer {
    dispatch_queue_t _syncQueue;
    BOOL _running;   // 正在后台同步
    BOOL _pending;   // 同步期间又被调用：结束后再同步一次（只补一次）
}

// 给系统分享扩展准备数据（会话列表、头像、登录凭证）。原来在主线程同步执行：读整张会话表并把每个会话的
// 最后一条消息解析成对象，会话多时主线程卡 3 秒以上（Rustrak QXQ-IOS-1-1，500.0.0(7) 上 2 次）。
// 触发时机：首次连上服务器 15 秒后、App 进入后台时。
// 改为在私有串行队列里执行：只读数据库、写 App Group，不碰聊天页和消息列表。
// 进入后台时申请后台执行时间，保证写完；切换账号后的旧任务不写入。
- (void)synchronizeForShareExtension {
    @synchronized (self) {
        if (!_syncQueue) _syncQueue = dispatch_queue_create("qxq.share.sync", DISPATCH_QUEUE_SERIAL);
        if (_running) { _pending = YES; return; }
        _running = YES;
    }
    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = [app beginBackgroundTaskWithName:@"qxq.share.sync" expirationHandler:^{
        if (task != UIBackgroundTaskInvalid) { [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }
    }];
    NSString *userId = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    dispatch_async(_syncQueue, ^{
        @autoreleasepool {
            [self qxq_synchronizeForUser:userId];
        }
        BOOL again;
        @synchronized (self) {
            again = self->_pending;
            self->_pending = NO;
            self->_running = NO;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (task != UIBackgroundTaskInvalid) { [app endBackgroundTask:task]; task = UIBackgroundTaskInvalid; }
            if (again) [self synchronizeForShareExtension];
        });
    });
}

- (BOOL)qxq_isCurrentUser:(NSString *)userId {
    NSString *now = [[NSUserDefaults standardUserDefaults] stringForKey:@"savedUserId"] ?: @"";
    return [now isEqualToString:userId];
}

- (void)qxq_synchronizeForUser:(NSString *)userId {
    if (userId.length == 0 || ![self qxq_isCurrentUser:userId]) return;
    NSUserDefaults *sharedDefaults = [[NSUserDefaults alloc] initWithSuiteName:WFC_SHARE_APP_GROUP_ID];

    NSString *authToken = [[AppService sharedAppService] getAppServiceAuthToken];
    if (authToken.length) {
        [sharedDefaults setObject:authToken forKey:WFC_SHARE_APPSERVICE_AUTH_TOKEN];
    } else {
        NSData *cookiesData = [[AppService sharedAppService] getAppServiceCookies];
        if (cookiesData.length) {
            NSArray<NSHTTPCookie *> *cookies = [NSKeyedUnarchiver unarchiveObjectWithData:cookiesData];
            for (NSHTTPCookie *cookie in cookies) {
                [[NSHTTPCookieStorage sharedCookieStorageForGroupContainerIdentifier:WFC_SHARE_APP_GROUP_ID] setCookie:cookie];
            }
        } else {
            NSHTTPCookieStorage *cookieStorage = [NSHTTPCookieStorage sharedCookieStorageForGroupContainerIdentifier:WFC_SHARE_APP_GROUP_ID];
            NSArray<NSHTTPCookie *> *cookies = [cookieStorage cookiesForURL:[NSURL URLWithString:APP_SERVER_ADDRESS]];
            for (NSHTTPCookie *cookie in cookies) {
                [cookieStorage deleteCookie:cookie];
            }
        }
    }

    NSArray<FootChatConversationInfo *> *conversationInfos = [[FootChatIMService sharedWFCIMService]
        getConversationInfos:@[@(Single_Type), @(Group_Type), @(Channel_Type)]
                       lines:@[@(0)]];
    NSMutableArray<SharedConversation *> *sharedConversations = [[NSMutableArray alloc] init];
    NSMutableArray<NSString *> *groupsNeedingComposedPortraits = [[NSMutableArray alloc] init];

    for (NSInteger index = 0; index < MIN(conversationInfos.count, 200); index++) {
        FootChatConversationInfo *info = conversationInfos[index];
        SharedConversation *sharedConversation = [SharedConversation from:(int)info.conversation.type
                                                                   target:info.conversation.target
                                                                     line:info.conversation.line];
        if (info.conversation.type == Single_Type) {
            FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:info.conversation.target];
            if (!userInfo) {
                continue;
            }
            sharedConversation.title = userInfo.alias.length ? userInfo.alias : userInfo.displayName;
            sharedConversation.portraitUrl = userInfo.portrait;
        } else if (info.conversation.type == Group_Type) {
            FootChatGroupInfo *groupInfo = [[FootChatGroupStore sharedManager] getGroupInfoFromDB:info.conversation.target];
            if (!groupInfo) {
                continue;
            }
            sharedConversation.title = groupInfo.displayName;
            sharedConversation.portraitUrl = groupInfo.portrait;
            if (!groupInfo.portrait.length) {
                [groupsNeedingComposedPortraits addObject:info.conversation.target];
            }
        } else if (info.conversation.type == Channel_Type) {
            FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:info.conversation.target refresh:NO];
            if (!channelInfo) {
                continue;
            }
            sharedConversation.title = channelInfo.name;
            sharedConversation.portraitUrl = channelInfo.portrait;
        }
        [sharedConversations addObject:sharedConversation];
    }

    // 读库期间切换了账号：不把旧账号的会话写给分享扩展
    if (![self qxq_isCurrentUser:userId]) return;
    [sharedDefaults setObject:[NSKeyedArchiver archivedDataWithRootObject:sharedConversations]
                       forKey:WFC_SHARE_BACKUPED_CONVERSATION_LIST];

    NSURL *groupURL = [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:WFC_SHARE_APP_GROUP_ID];
    NSURL *portraitURL = [groupURL URLByAppendingPathComponent:WFC_SHARE_BACKUPED_GROUP_GRID_PORTRAIT_PATH];
    BOOL isDirectory = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:portraitURL.path isDirectory:&isDirectory]) {
        NSError *error = nil;
        if (![[NSFileManager defaultManager] createDirectoryAtPath:portraitURL.path
                                        withIntermediateDirectories:YES
                                                         attributes:nil
                                                              error:&error]) {
            NSLog(@"Error, cannot create group portrait folder for share extension");
            return;
        }
    } else if (!isDirectory) {
        NSLog(@"Error, cannot create group portrait folder for share extension");
        return;
    }

    NSInteger synchronizedPortraitCount = 0;
    for (NSString *groupId in groupsNeedingComposedPortraits) {
        NSString *file = [FootChatUtilities getGroupGridPortrait:groupId
                                                           width:80
                                              generateIfNotExist:NO
                                             defaultUserPortrait:^UIImage *(NSString *userId) {
            return nil;
        }];
        if (!file.length) {
            continue;
        }

        NSURL *fileURL = [portraitURL URLByAppendingPathComponent:groupId];
        BOOL needsSynchronization = NO;
        if ([[NSFileManager defaultManager] fileExistsAtPath:fileURL.path]) {
            NSDictionary *extensionAttributes = [[NSFileManager defaultManager] attributesOfItemAtPath:fileURL.path error:nil];
            NSDate *extensionDate = extensionAttributes[NSFileCreationDate];
            NSDictionary *containerAttributes = [[NSFileManager defaultManager] attributesOfItemAtPath:file error:nil];
            NSDate *containerDate = containerAttributes[NSFileCreationDate];
            needsSynchronization = extensionDate.timeIntervalSince1970 < containerDate.timeIntervalSince1970;
        } else {
            needsSynchronization = YES;
        }

        if (needsSynchronization) {
            synchronizedPortraitCount++;
            NSData *data = [NSData dataWithContentsOfFile:file];
            [data writeToURL:fileURL atomically:YES];
            if (synchronizedPortraitCount > 30) {
                break;
            }
        }
    }
}

@end
