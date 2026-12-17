//
//  FootChatSelectedUserTVCell.h
//  WFChatUIKit
//
//  Created by Zack Zhang on 2020/4/5.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import "FootChatSelectModel.h"
NS_ASSUME_NONNULL_BEGIN

@class FootChatOrganization;
@class FootChatSelectModel;
@protocol FootChatSelectedUserTVCellDelegate <NSObject>
- (void)didTapNextLevel:(FootChatSelectModel *)organization;
@end

@interface FootChatSelectedUserTVCell : UITableViewCell
@property (nonatomic, weak)id<FootChatSelectedUserTVCellDelegate> delegate;
@property (nonatomic, strong)FootChatSelectModel *selectedObject;
@property(nonatomic, strong)UIImageView *checkImageView;
@property(nonatomic, strong)UIImageView *trewqPortraitView;
@property(nonatomic, strong)UILabel *tzboeuNameLabel;
@property(nonatomic, strong)UIButton *nextLevel;

@end

NS_ASSUME_NONNULL_END
