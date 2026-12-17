//
//  ShareMessageView.h
//  TYAlertControllerDemo
//
//  Created by tanyang on 15/10/26.
//  Copyright © 2015年 tanyang. All rights reserved.
//

#import <UIKit/UIKit.h>
#import <WFChatClient/WFCChatClient.h>

@interface FCNUOEYShareMessageView : UIView
@property(nonatomic, strong)FootChatConversation *conversation;
@property(nonatomic, strong)FootChatMessage *message;
@property(nonatomic, strong)NSArray<FootChatMessage *> *messages;
@property(nonatomic, strong)void (^forwardDone)(BOOL success);
/// 由 App 设置时，点"发送"改为调用它转发（新协议 /forwardMessage），不再逐条用 IM 发送。
/// messages 为要转发的消息（单条或多条），完成后必须调用 completion。
@property(nonatomic, copy)void (^forwardHandler)(FootChatConversation *conversation, NSArray<FootChatMessage *> *messages, void (^completion)(BOOL success));
@end
