//
//  FootChatForwardContactVC.h
//  WildFireChat
//
//  Created by wtb on 2025/4/23.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatForwardContactVC : QABWJEFDOCYMainVC
@property (nonatomic, strong) FootChatMessage *message;
//可以转发一条或者转发多条
@property (nonatomic, strong) NSArray<FootChatMessage *> *messages;

@property (nonatomic, strong)NSString *groupId;

/// 只从这些好友里选（如：转发-选择标签-点某个标签进入该标签成员）。为空时显示全部好友。
@property (nonatomic, strong, nullable) NSArray<NSString *> *candidateUsers;
/// 页面标题，为空时显示"选择朋友"
@property (nonatomic, copy, nullable) NSString *candidateTitle;

/// 本次运行期间这批消息已成功转发过的好友（内存记录）。选择朋友 / 选择标签共用。
+ (nullable NSMutableSet<NSString *> *)forwardedUserIdsForMessage:(nullable FootChatMessage *)message
                                                         messages:(nullable NSArray<FootChatMessage *> *)messages
                                                           create:(BOOL)createIfNeeded;

@end

NS_ASSUME_NONNULL_END
