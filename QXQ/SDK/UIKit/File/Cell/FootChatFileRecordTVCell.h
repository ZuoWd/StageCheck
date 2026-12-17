//
//  FileRecordTableViewCell.h
//  WFChatUIKit
//
//  Created by dali on 2020/10/29.
//  Copyright © 2020 Wildfirechat. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class FootChatFileRecord;
@interface FootChatFileRecordTVCell : UITableViewCell
@property(nonatomic, strong)FootChatFileRecord *fileRecord;

+ (CGFloat)sizeOfRecord:(FootChatFileRecord *)record withCellWidth:(CGFloat)width;
@end

NS_ASSUME_NONNULL_END
