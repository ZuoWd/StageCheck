//
//  FootChatTextMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatRecallMessageContent.h"
#import "FootChatIMService.h"
#import "FootChatNetworkService.h"
#import "Common.h"


// 撤回提示"xxx撤回了一条消息"里的名字缓存（userId → 显示名）。
// 原来每次算撤回提示高度都在主线程查一次数据库（getUserInfo:），聊天页刷新时每条撤回提示各查一次；
// 后台正在批量写入消息时，主线程排队等数据库，卡 3~19 秒（Rustrak QXQ-IOS-1-2，500.0.0(7) 上 3 次）。
// 改为：先查内存缓存，没有再查数据库并记下。资料、好友列表变化或切换账号时清空，下次重新查库。
// 只影响撤回提示里显示的名字，不改消息数据。
static NSCache<NSString *, NSString *> *QXQRecallNameCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 1000;
        void (^clear)(NSNotification *) = ^(NSNotification *note) { [cache removeAllObjects]; };
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:kUserInfoUpdated object:nil queue:nil usingBlock:clear];
        [nc addObserverForName:kFriendListUpdated object:nil queue:nil usingBlock:clear];
    });
    return cache;
}

@implementation FootChatRecallMessageContent

// 撤回人显示名：备注名 > 昵称 > userId（与原来的判断顺序一致）。缓存 key 带当前账号，切换账号不会用到旧账号的备注名。
- (NSString *)qxq_operatorDisplayName {
    NSString *me = [FootChatNetworkService sharedInstance].userId ?: @"";
    NSString *key = [NSString stringWithFormat:@"%@|%@", me, self.operatorId ?: @""];
    NSString *cached = [QXQRecallNameCache() objectForKey:key];
    if (cached) return cached;
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:self.operatorId];
    NSString *name = nil;
    if (userInfo.alias.length) name = userInfo.alias;
    else if (userInfo.displayName != nil) name = userInfo.displayName;
    // 本地还没有这个人的资料时不缓存，资料拉到后下次能显示名字
    if (!name) return self.operatorId ?: @"";
    [QXQRecallNameCache() setObject:name forKey:key];
    return name;
}
- (FootChatMessagePayload *)encode {
    //注意：在proto层收到撤回命令或主动撤回成功会直接更新被撤回的消息，如果修改encode&decode，需要同步修改
    FootChatMessagePayload *payload = [super encode];
    payload.content = self.operatorId;
    payload.binaryContent = [[[NSNumber numberWithLongLong:self.messageUid] stringValue] dataUsingEncoding:NSUTF8StringEncoding];
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    //注意：在proto层收到撤回命令或主动撤回成功会直接更新被撤回的消息，如果修改encode&decode，需要同步修改
    self.operatorId = payload.content;
    self.messageUid = [[[NSString alloc] initWithData:payload.binaryContent encoding:NSUTF8StringEncoding] longLongValue];
    if (self.extra.length) {
        NSError *__error = nil;
        NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:[payload.extra dataUsingEncoding:NSUTF8StringEncoding]
                                                                   options:kNilOptions
                                                                     error:&__error];
        if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
            self.originalSender = dictionary[@"s"];
            self.originalContentType = [dictionary[@"t"] intValue];
            self.originalSearchableContent = dictionary[@"sc"];
            self.originalContent = dictionary[@"c"];
            self.originalExtra = dictionary[@"e"];
            self.originalMessageTimestamp = [dictionary[@"ts"] longLongValue];
        }
    }
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_RECALL;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST;
}


+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)formatNotification:(FootChatMessage *)message {
    return [self digest:message];
}


- (NSString *)digest:(FootChatMessage *)message {
    BOOL isChinese = [FootChatIMService.main isChinese];
    if ([self.operatorId isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
//        return FootChatString(@"YouRecallAMessage");
        return (isChinese ? @"你撤回了一条消息" : @"You recall a message.");
    } else {
        NSString *name = [self qxq_operatorDisplayName];
        if (isChinese) {
            return [NSString stringWithFormat:@"%@撤回了一条消息", name];
        }else {
            return [NSString stringWithFormat:@"%@ recall a message.", name];
        }
    }
}
@end
