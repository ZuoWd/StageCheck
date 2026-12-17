//
//  FootChatArticlesMessageContent.h
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageContent.h"

@class FootChatLinkMessageContent;
@interface FootChatArticle : NSObject
@property (nonatomic, strong)NSString *articleId;
@property (nonatomic, strong)NSString *cover;
@property (nonatomic, strong)NSString *title;
@property (nonatomic, strong)NSString *digest;
@property (nonatomic, strong)NSString *url;
@property (nonatomic, assign)BOOL readReport;
@end

/**
 富通知消息
 */
@interface FootChatArticlesMessageContent : FootChatMessageContent
@property (nonatomic, strong)FootChatArticle *topArticle;
@property (nonatomic, strong)NSArray<FootChatArticle *> *subArticles;

- (NSArray<FootChatLinkMessageContent *> *)toLinkMessageContent;
@end
