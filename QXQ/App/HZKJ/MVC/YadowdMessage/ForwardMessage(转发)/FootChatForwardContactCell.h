//
//  FootChatForwardContactCell.h
//  WildFireChat
//
//  Created by wtb on 2025/4/23.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FootChatForwardContactCell : UITableViewCell
@property (nonatomic, strong)FootChatGroupInfo *groupInfo;
// 当前用户在该群被禁言：灰色显示 + 群名后红色禁言图标，不可选。
@property (nonatomic, assign)BOOL mutedDisabled;
- (void)isselectImg:(BOOL)sel;

- (void)setUseInfo:(FootChatUserInfo *)userInfo;
@end

NS_ASSUME_NONNULL_END
