//
//  FootChatSeletedUserSearchResultVC.h
//  WFChatUIKit
//
//  Created by Zack Zhang on 2020/4/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "FootChatSelectModel.h"
NS_ASSUME_NONNULL_BEGIN

@interface FootChatSeletedUserSearchResultVC : UIViewController
@property (nonatomic, assign)NSInteger organizationId;
@property (nonatomic, strong)UITableView *tableView;
@property (nonatomic, assign)BOOL needSection;
@property (nonatomic, strong)NSDictionary *sectionDictionary;
@property (nonatomic, strong)NSArray *sectionKeys;
@property (nonatomic, strong)NSMutableArray <FootChatSelectModel *> *dataSource;
@property (nonatomic, strong)NSMutableArray <FootChatSelectModel *> *selectedUsers;
@property (nonatomic, copy) void(^ selectedUserBlock) (FootChatSelectModel *user);

@end

NS_ASSUME_NONNULL_END
