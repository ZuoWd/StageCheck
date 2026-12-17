//
//  FootChatOrganizationPath.h
//  WFChatUIKit
//
//  Created by Rain on 2022/12/29.
//  Copyright © 2022 Wildfire Chat. All rights reserved.
//

#import <Foundation/Foundation.h>
@class FootChatOrganization;
@class FootChatEmployee;

NS_ASSUME_NONNULL_BEGIN

@interface FootChatOrganizationEx : NSObject
@property (nonatomic, assign)NSInteger organizationId;
@property(nonatomic, strong)FootChatOrganization *organization;
@property(nonatomic, strong)NSArray<FootChatOrganization *> *subOrganizations;
@property(nonatomic, strong)NSArray<FootChatEmployee *> *employees;
@end

NS_ASSUME_NONNULL_END
