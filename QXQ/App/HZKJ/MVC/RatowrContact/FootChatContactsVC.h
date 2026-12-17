//
//  FootChatContactsVC.h
//  WUHOIBDK
//
//  Created by Loooooo on 11/1/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatContactsVC : QABWJEFDOCYMainVC

@property (nonatomic, assign)BOOL selectContact;
@property (nonatomic, assign)BOOL multiSelect;
@property (nonatomic, assign)int maxSelectCount;//当多选时有效，0不限制。
@property (nonatomic, assign)BOOL withoutCheckBox;
@property (nonatomic, assign)BOOL isPushed;
@property (nonatomic, strong)void (^selectResult)(NSArray<NSString *> *contacts);
@property (nonatomic, strong)void (^cancelSelect)(void);
@property (nonatomic, strong)NSArray *disableUsers;
@property (nonatomic, assign)BOOL disableUsersSelected;
@property (nonatomic, strong)NSArray *candidateUsers;
/// 选择联系人时排除已拉黑的好友（拉群、添加群成员用）。以服务端黑名单为准：拉黑的不显示，解除拉黑的恢复显示。
@property (nonatomic, assign)BOOL excludeBlacklisted;
@property (nonatomic, assign)BOOL showCreateChannel;
@property (nonatomic, strong)void (^createChannel)(void);
@property (nonatomic, assign)BOOL showMentionAll;
@property (nonatomic, strong)void (^mentionAll)(void);
@property (nonatomic, strong)NSString *groupId;

@end

NS_ASSUME_NONNULL_END
