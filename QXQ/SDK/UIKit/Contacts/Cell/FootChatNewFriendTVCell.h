//
//  NewFriendTableViewCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/10/28.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "FootChatBubbleTipView.h"

@interface FootChatNewFriendTVCell : UITableViewCell
@property (nonatomic, strong)UIImageView *trewqPortraitView;
@property (nonatomic, strong)UILabel *tzboeuNameLabel;
//@property (nonatomic, strong)FootChatBubbleTipView *tzboeuBubbleView;
@property (nonatomic, strong) UILabel *tzboeuRedLabel;
- (void)refresh;
/// 最近一次收到的未处理好友申请数及时间（任何地方拉到 /friend/request/list 后通过 kNewFriendRequest 发出）
+ (int)latestNewFriendCount;
+ (NSTimeInterval)latestNewFriendCountTime;

@property (nonatomic, strong) UIView *lineView; // 1204 新增
@property (nonatomic, assign) BOOL isHiddenLine;
@end
