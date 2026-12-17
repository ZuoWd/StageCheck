//
//  FootChatUserMessageListVC.h
//  WFChatUIKit
//
//  Created by dali on 2020/8/19.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class FootChatConversation;
@interface FootChatUserMessageListVC : UIViewController
@property(nonatomic, strong)NSString *userId;
@property(nonatomic, strong)FootChatConversation *conversation;
@end

NS_ASSUME_NONNULL_END
