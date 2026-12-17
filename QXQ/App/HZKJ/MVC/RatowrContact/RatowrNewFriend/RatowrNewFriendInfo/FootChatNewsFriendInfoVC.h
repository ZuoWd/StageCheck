//
//  FootChatNewsFriendInfoVC.h
//  QXQ
//
//  Created by Loooooo on 10/22/23.
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

typedef void(^AddFriendSuccessBlock)(void);

@interface FootChatNewsFriendInfoVC : QABWJEFDOCYMainVC

@property (nonatomic, strong) FootChatFriendRequest *request;

@property (nonatomic, copy) AddFriendSuccessBlock successBlock;

@end

NS_ASSUME_NONNULL_END
