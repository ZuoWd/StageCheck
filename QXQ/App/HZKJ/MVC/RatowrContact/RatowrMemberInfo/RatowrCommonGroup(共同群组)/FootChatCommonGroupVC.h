//
//  FootChatCommonGroupVC.h
//  WUHOIBDK
//
//  Created by Ruby on 2/2/24.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FootChatCommonGroupVC : UITableViewController

@property (nonatomic, strong)NSArray<NSString *> *groupIds;
@property (nonatomic, strong) NSString *userId;

@end

NS_ASSUME_NONNULL_END
