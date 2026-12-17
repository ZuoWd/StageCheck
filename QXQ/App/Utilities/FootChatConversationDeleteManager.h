//
//  FootChatConversationDeleteManager.h
//  WildFireChat
//
//  Created by wtb on 2025/7/2.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FootChatConversationDeleteManager : NSObject
+ (FootChatConversationDeleteManager *)shared;

- (void)saveScheduleWithTarget:(NSString *)target type:(NSString *)type;
- (BOOL)shouldDeleteScheduleWithTarget:(NSString *)target;
- (NSString *)getTypeForTarget:(NSString *)target;
- (void)deleteScheduleWithTarget:(NSString *)target;

/// 群聊固定保留最近 7 天消息；方法内部保证每天最多执行一次。
- (void)cleanupExpiredGroupMessagesIfNeeded;
@end

NS_ASSUME_NONNULL_END
