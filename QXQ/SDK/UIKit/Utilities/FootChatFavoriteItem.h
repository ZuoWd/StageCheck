//
//  FootChatFavoriteItem.h
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/11/1.
//  Copyright © 2020 Wildfirechat. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class FootChatConversation;
@class FootChatMessageContent;
@class FootChatMessage;


@interface FootChatFavoriteItem : NSObject
@property(nonatomic, assign)int favId;
@property(nonatomic, assign)int64_t messageUid;
@property(nonatomic, assign)int favType;
@property(nonatomic, assign)int64_t timestamp;
@property(nonatomic, strong)FootChatConversation *conversation;
@property(nonatomic, strong)NSString *origin;
@property(nonatomic, strong)NSString *sender;
@property(nonatomic, strong)NSString *title;
@property(nonatomic, strong)NSString *url;
@property(nonatomic, strong)NSString *thumbUrl;
@property(nonatomic, strong)NSString *data;

+ (FootChatFavoriteItem *)itemFromMessage:(FootChatMessage *)message;
- (FootChatMessage *)toMessage;
@end

NS_ASSUME_NONNULL_END
