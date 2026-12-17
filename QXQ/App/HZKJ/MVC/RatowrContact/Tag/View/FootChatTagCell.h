//
//  FootChatTagCell.h
//  WildFireChat
//
//  Created by wtb on 2026/3/29.
//  Copyright © 2026 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>


NS_ASSUME_NONNULL_BEGIN

@class FootChatContactTagModel;

@interface FootChatTagCell : UITableViewCell

- (void)configWithModel:(FootChatContactTagModel *)model;
- (void)configWithTitle:(NSString *)title countText:(NSString *)countText membersText:(NSString *)membersText;

@end

NS_ASSUME_NONNULL_END
