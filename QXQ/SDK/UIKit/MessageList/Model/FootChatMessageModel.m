//
//  MessageModel.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageModel.h"

@implementation FootChatMessageModel
+ (instancetype)modelOf:(FootChatMessage *)message showName:(BOOL)showName showTime:(BOOL)showTime {
  FootChatMessageModel *model = [[FootChatMessageModel alloc] init];
  model.message = message;
  model.showtzboeuNameLabel = showName;
  model.showTimeLabel = showTime;
  return model;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.deliveryRate = -1;
        self.readRate = -1;
    }
    return self;
}

- (void)qxq_invalidateCachedSize {
    self.qxq_cachedSizeKey = nil;
}
@end
