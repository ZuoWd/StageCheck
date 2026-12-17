//
//  FootChatSingleSetupVC.h
//  WUHOIBDK
//
//  Created by Ruby on 12/12/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatSingleSetupVC : QABWJEFDOCYMainVC

@property (nonatomic, strong) FootChatConversation *conversation;

// 非群聊的阅后即焚相关属性
@property (nonatomic, assign) long long autoDelete;
@property (nonatomic, assign) NSInteger waitTime;

@end

NS_ASSUME_NONNULL_END
