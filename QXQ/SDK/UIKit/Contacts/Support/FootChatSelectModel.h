//
//  WFCSelectedUserInfo.h
//  WFChatUIKit
//
//  Created by Zack Zhang on 2020/4/5.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import <WFChatClient/FootChatUserInfo.h>
NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSUInteger, SelectedStatusType) {
    Disable_Checked,
    Unchecked,
    Checked,
    Disable_Unchecked
};
@class FootChatOrganization;
@class FootChatEmployee;
@interface FootChatSelectModel : NSObject
@property(nonatomic, strong)FootChatUserInfo *userInfo;
@property(nonatomic, strong)FootChatOrganization *organization;
@property(nonatomic, strong)FootChatEmployee *employee;
@property (nonatomic, assign)SelectedStatusType selectedStatus;
@property(nonatomic, strong)NSMutableArray<NSNumber *> *paths;
@end

NS_ASSUME_NONNULL_END
