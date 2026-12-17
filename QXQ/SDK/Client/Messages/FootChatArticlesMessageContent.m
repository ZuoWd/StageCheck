//
//  FootChatArticlesMessageContent.m
//  WFChatClient
//
//  Created by heavyrain on 2017/8/16.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatArticlesMessageContent.h"
#import "FootChatIMService.h"
#import "Common.h"
#import "FootChatLinkMessageContent.h"

@implementation FootChatArticle
- (NSDictionary *)toDict {
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    if(self.articleId.length)
        dict[@"id"] = self.articleId;
    if(self.cover.length)
        dict[@"cover"] = self.cover;
    if(self.title.length)
        dict[@"title"] = self.title;
    if(self.digest.length)
        dict[@"digest"] = self.digest;
    if(self.url.length)
        dict[@"url"] = self.url;
    if(self.readReport)
        dict[@"rr"] = @(self.readReport);
    
    return dict;
}
+ (instancetype)fromDict:(NSDictionary *)dict {
    // 2026-11-11 不是字典时返回空文章，不下标取值（避免单条消息格式不对导致闪退）。
    if (![dict isKindOfClass:[NSDictionary class]]) return [[FootChatArticle alloc] init];
    FootChatArticle *article = [[FootChatArticle alloc] init];
    article.articleId = dict[@"id"];
    article.cover = dict[@"cover"];
    article.title = dict[@"title"];
    article.digest = dict[@"digest"];
    article.url = dict[@"url"];
    article.readReport = [dict[@"rr"] boolValue];
    return article;
}
- (FootChatLinkMessageContent *)toLinkMessageContent {
    FootChatLinkMessageContent *link = [[FootChatLinkMessageContent alloc] init];
    link.url = self.url;
    link.title = self.title;
    link.thumbnailUrl = self.cover;
    link.contentDigest = self.digest;
    return link;
}
@end

@implementation FootChatArticlesMessageContent
- (FootChatMessagePayload *)encode {
    FootChatMessagePayload *payload = [super encode];
    payload.searchableContent = self.topArticle.title;
    NSMutableDictionary *dict = [[NSMutableDictionary alloc] init];
    [dict setObject:[self.topArticle toDict] forKey:@"top"];
    if(self.subArticles.count) {
        NSMutableArray *as = [[NSMutableArray alloc] init];
        [self.subArticles enumerateObjectsUsingBlock:^(FootChatArticle * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                    [as addObject:[obj toDict]];
        }];
        [dict setObject:as forKey:@"subArticles"];
    }
    
    payload.binaryContent = [NSJSONSerialization dataWithJSONObject:dict
                                                   options:kNilOptions
                                                     error:nil];
    
    return payload;
}

- (void)decode:(FootChatMessagePayload *)payload {
    [super decode:payload];
    if (!payload.binaryContent) {
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:payload.binaryContent
                                                               options:kNilOptions
                                                                 error:&__error];
    if (!__error && [dictionary isKindOfClass:[NSDictionary class]]) {
        self.topArticle = [FootChatArticle fromDict:dictionary[@"top"]];
        if([dictionary[@"subArticles"] isKindOfClass:NSArray.class]) {
            NSMutableArray *arr = [[NSMutableArray alloc] init];
            [dictionary[@"subArticles"] enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                [arr addObject:[FootChatArticle fromDict:obj]];
            }];
            self.subArticles = arr;
        }
    }
    
}

+ (int)getContentType {
    return MESSAGE_CONTENT_TYPE_ARTICLES;
}

+ (int)getContentFlags {
    return FootChatPersistFlag_PERSIST_AND_COUNT;
}

+ (void)load {
    [[FootChatIMService sharedWFCIMService] registerMessageContent:self];
}

- (NSString *)digest:(FootChatMessage *)message {
    return self.topArticle.title;
}

- (NSArray<FootChatLinkMessageContent *> *)toLinkMessageContent {
    NSMutableArray *links = [[NSMutableArray alloc] init];
    [links addObject:[self.topArticle toLinkMessageContent]];
    [self.subArticles enumerateObjectsUsingBlock:^(FootChatArticle * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        [links addObject:[obj toLinkMessageContent]];
    }];
    
    return links;
}
@end
