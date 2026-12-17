//
//  FriendRequestTableViewCell.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/10/23.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import <WFChatClient/WFCChatClient.h>


@protocol FootChatFriendRequestTVCellDelegate <NSObject>
- (void)onAcceptBtn:(NSString *)targetUserId;
@end


@interface FootChatFriendRequestTVCell : UITableViewCell
@property (nonatomic, strong)FootChatFriendRequest *friendRequest;
@property (nonatomic, weak)id<FootChatFriendRequestTVCellDelegate> delegate;
@end
