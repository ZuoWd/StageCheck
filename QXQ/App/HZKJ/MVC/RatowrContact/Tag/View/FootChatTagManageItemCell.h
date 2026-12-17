//
//  FootChatTagManageItemCell.h
//  WildFireChat
//
//  Created by wtb on 2026/3/30.
//  Copyright © 2026 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class FootChatContactTagModel;

@interface FootChatTagManageItemCell : UITableViewCell
@property (nonatomic, copy) void (^editBlock)(void);
- (void)configureWithTag:(FootChatContactTagModel *)tag selected:(BOOL)selected;
@end

NS_ASSUME_NONNULL_END
