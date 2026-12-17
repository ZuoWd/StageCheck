//
//  FootChatDeviceDetailsVC.h
//  WUHOIBDK
//
//  Created by Ruby on 2/1/24.
//

#import "QABWJEFDOCYMainVC.h"

NS_ASSUME_NONNULL_BEGIN

@interface FootChatDeviceDetailsVC : QABWJEFDOCYMainVC

@property (nonatomic, strong) DeviceHistory *model;

@end


@interface FootChatDeviceDetailsTVCell : UITableViewCell

@property (nonatomic, strong) DeviceHistory *model;

@end

NS_ASSUME_NONNULL_END
