//
//  ConversationTableViewCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/8/29.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "FootChatBubbleTipView.h"
#import <WFChatClient/WFCChatClient.h>


@interface FootChatUIKitConversationTVCell : UITableViewCell
@property (strong, nonatomic) UIImageView *wsedcPotraitView;
@property (strong, nonatomic) UILabel *wsedcTargetLabel;
@property (strong, nonatomic) UILabel *wsedcDigestLabel;
@property (strong, nonatomic) UILabel *offcialView;
@property (strong, nonatomic) UIImageView *wsedcStatusView;
@property (strong, nonatomic) UILabel *wsedcTimeLabel;
@property (strong, nonatomic) UIImageView *wsedcSilentImgView;
@property (strong, nonatomic) UIImageView *secretChatView;
@property (nonatomic, strong)FootChatBubbleTipView *tzboeuBubbleView;
@property (nonatomic, strong)FootChatConversationInfo *info;
@property (nonatomic, strong)FootChatConversationSearchInfo *searchInfo;
@property (nonatomic, assign, getter=isBig)BOOL big;

@end
