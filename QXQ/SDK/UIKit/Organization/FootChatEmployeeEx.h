//
//  FootChatEmployeeEx.h
//  WFChatUIKit
//
//  Created by Rain on 2022/12/29.
//  Copyright © 2022 Wildfire Chat. All rights reserved.
//

#import <Foundation/Foundation.h>

@class FootChatEmployee;
@class FootChatOrgRelationship;
NS_ASSUME_NONNULL_BEGIN

@interface FootChatEmployeeEx : NSObject
@property(nonatomic, strong)NSString *employeeId;
@property(nonatomic, strong)FootChatEmployee *employee;
@property(nonatomic, strong)NSArray<FootChatOrgRelationship *> *relationships;
@end

NS_ASSUME_NONNULL_END
