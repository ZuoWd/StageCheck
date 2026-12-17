//
//  FootChatCompositeMessageVC.h
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
@class FootChatMessage;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCompositeMessageVC : UIViewController
@property (nonatomic, strong)FootChatMessage *message;
/// 点聊天记录里的视频时调用。由聊天页设置，使用与聊天页相同的视频播放器（全屏播放、保存、转发）。
/// 未设置时用原来的图片浏览器播放。嵌套的聊天记录会继续传下去。
@property (nonatomic, copy, nullable)void (^playVideoHandler)(FootChatMessage *message);
/// 本页重新出现（例如播放器关闭后）时调用，聊天页用来结束播放器的状态观察。
@property (nonatomic, copy, nullable)void (^didAppearHandler)(void);
@end

NS_ASSUME_NONNULL_END
