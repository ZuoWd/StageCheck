//
//  FootChatCardCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatCompositeCell.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatUIKitUtilities.h"
#import "../../Vendor/YBAttributeTextTapAction/UILabel+YBAttributeTextTapAction.h"
#import <SDWebImage/SDWebImage.h>
#import <CommonCrypto/CommonDigest.h>


#define TITLE_TOP_PADDING 4
#define TITLE_CONTENT_PADDING 6
#define CONTENT_LINE_PADDING 6
#define LINE_HINT_PADDING 6
#define HINT_BUTTOM_PADDING 2

#define LINE_HEIGHT 1
#define HINT_LABEL_HEIGHT 10

#define TITLE_FONT_SIZE 18
#define CONTENT_FONT_SIZE 12
#define HINT_FONT_SIZE 10

@interface FootChatCompositeCell ()
@property (nonatomic, strong)UILabel *targettzboeuNameLabel;
@property (nonatomic, strong)UILabel *contentLabel;
@property (nonatomic, strong)UIView *separateLine;
@property (nonatomic, strong)UILabel *hintLabel;
@end

NSString * const kQXQCompositeContentLoaded = @"kQXQCompositeContentLoaded";

@implementation FootChatCompositeCell

// 合并转发的聊天记录内容放在服务器文件里（remoteUrl）。收到时只有标题，内容要下载后才有：
// 原来只在点开详情时下载，所以聊天页卡片在点开前只显示"xxx的聊天记录"，退回后才出现预览。
// 现在卡片显示时就下载（每个地址只下一次，结果写回本机），详情页也复用这里。

// 本机缓存文件路径：文件名用地址的 MD5，同一份聊天记录（转发多次、多处显示）只存一份
+ (NSString *)qxq_cachePathForRemoteUrl:(NSString *)remoteUrl {
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    NSData *keyData = [remoteUrl dataUsingEncoding:NSUTF8StringEncoding];
    CC_MD5(keyData.bytes, (CC_LONG)keyData.length, digest);
    NSMutableString *name = [NSMutableString string];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [name appendFormat:@"%02x", digest[i]];
    return [[FootChatUtilities getDocumentPathWithComponent:@"/COMPOSITE_MESSAGE"] stringByAppendingPathComponent:name];
}

// 已下载过（本机有缓存文件）时同步解析到 content，不访问网络。返回是否已有内容。
// 计算卡片高度、配置卡片前调用，避免先按"只有标题"的高度显示、再跳一下。
+ (BOOL)qxq_applyCachedFileToContent:(FootChatCompositeMessageContent *)content messageId:(long)messageId {
    if (content.loaded || content.remoteUrl.length == 0) return content.loaded;
    NSString *path = [self qxq_cachePathForRemoteUrl:content.remoteUrl];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return NO;
    // 设置 localPath 会从文件解析出 messages、loaded = YES（FootChatCompositeMessageContent setLocalPath:）
    content.localPath = path;
    BOOL ok = content.loaded || content.messages.count > 0;
    if (!ok) {
        // 文件损坏或不是聊天记录格式：删掉，下次重新下载
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        content.localPath = nil;
        return NO;
    }
    if (messageId > 0) [[FootChatIMService sharedWFCIMService] updateMessage:messageId content:content];
    return YES;
}

+ (void)loadContentOfMessage:(FootChatMessage *)message completion:(void (^)(BOOL success))completion {
    FootChatCompositeMessageContent *content = [message.content isKindOfClass:FootChatCompositeMessageContent.class]
        ? (FootChatCompositeMessageContent *)message.content : nil;
    if (!content || content.loaded || content.remoteUrl.length == 0) {
        if (completion) completion(content != nil && content.loaded);
        return;
    }
    long messageId = message.messageId;
    if ([self qxq_applyCachedFileToContent:content messageId:messageId]) {
        if (completion) completion(YES);
        return;
    }
    static NSMutableDictionary<NSString *, NSMutableArray *> *waiters;
    static NSMutableSet<NSString *> *notifiedKeys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ waiters = [NSMutableDictionary dictionary]; notifiedKeys = [NSMutableSet set]; });
    NSString *key = content.remoteUrl;
    // 三目运算两边类型要一致：[completion copy] 是 id，空 block 是 void (^)(BOOL)，直接写会报 Incompatible operand types
    void (^done)(BOOL) = completion ? (void (^)(BOOL))[completion copy] : ^(BOOL ok){};
    if (waiters[key]) { [waiters[key] addObject:done]; return; }
    waiters[key] = [NSMutableArray arrayWithObject:done];

    NSString *path = [self qxq_cachePathForRemoteUrl:key];
    NSURL *url = [NSURL URLWithString:key] ?:
        [NSURL URLWithString:[key stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
    void (^finish)(BOOL) = ^(BOOL ok) {
        NSArray *list = waiters[key] ?: @[];
        [waiters removeObjectForKey:key];
        for (void (^cb)(BOOL) in list) cb(ok);
        // 通知聊天页刷新这条卡片（重新算高度）。同一地址本次运行只通知一次，避免刷新 → 再加载 → 再通知的循环。
        if (ok && messageId > 0 && ![notifiedKeys containsObject:key]) {
            [notifiedKeys addObject:key];
            [[NSNotificationCenter defaultCenter] postNotificationName:kQXQCompositeContentLoaded object:@(messageId)];
        }
    };
    if (!url) { finish(NO); return; }
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 200;
        BOOL ok = data.length > 0 && !error && status >= 200 && status < 300;
        if (ok) ok = [data writeToFile:path atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL applied = ok && [self qxq_applyCachedFileToContent:content messageId:messageId];
            finish(applied);
        });
    }] resume];
}

+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    FootChatCompositeMessageContent *content = (FootChatCompositeMessageContent *)msgModel.message.content;
    // 本机已有缓存文件时先解析，高度按完整预览计算（不访问网络）
    [self qxq_applyCachedFileToContent:content messageId:msgModel.message.messageId];
    
    CGSize titleSize = [FootChatUIKitUtilities getTextDrawingSize:content.title font:[UIFont systemFontOfSize:TITLE_FONT_SIZE] constrainedSize:CGSizeMake(width, TITLE_FONT_SIZE * 3)];
    
    CGSize contentSize = [FootChatUIKitUtilities getTextDrawingSize:[FootChatCompositeCell digestContent:content inConversation:msgModel.message.conversation] font:[UIFont systemFontOfSize:CONTENT_FONT_SIZE] constrainedSize:CGSizeMake(width, 8000)];
    
    CGSize size = CGSizeMake(width, 0);
    
    
    size.height += TITLE_TOP_PADDING;
    size.height += titleSize.height;
    size.height += TITLE_CONTENT_PADDING;
    size.height += contentSize.height;
    size.height += CONTENT_LINE_PADDING;
    size.height += LINE_HEIGHT;
    size.height += LINE_HINT_PADDING;
    size.height += HINT_LABEL_HEIGHT;
    size.height += HINT_BUTTOM_PADDING;
    
    return size;
}

+ (NSString *)digestContent:(FootChatCompositeMessageContent *)content inConversation:(FootChatConversation *)conversation {
    NSString *result = @"";
    for (int i = 0; i < content.messages.count; i++) {
        FootChatMessage *msg = content.messages[i];
        NSString *digest = [msg.content digest:msg];
        if (digest.length > 36) {
            digest = [digest substringToIndex:33];
            digest = [digest stringByAppendingString:@"..."];
        }
        FootChatUserInfo *userInfo;
        if (conversation.type == Group_Type) {
            userInfo = [FootChatMessageCell qxq_cachedUserInfo:msg.fromUser inGroup:conversation.target];
        } else {
            userInfo = [FootChatMessageCell qxq_cachedUserInfo:msg.fromUser inGroup:nil];
        }
        result = [result stringByAppendingFormat:@"%@:%@", userInfo.displayName, digest];
        
        BOOL lastItem = (i == content.messages.count - 1);
        
        if (!lastItem) {
            result = [result stringByAppendingString:@"\n"];
        }
        
        if (i == 2) {
            if (!lastItem) {
                result = [result stringByAppendingString:@"..."];
            }
            break;
        }
    }
    
    return result;
}

- (void)setModel:(FootChatMessageModel *)model {
    [super setModel:model];
    
    FootChatCompositeMessageContent *content = (FootChatCompositeMessageContent *)model.message.content;
    // 内容还没下载：先显示标题，后台下载，完成后聊天页收到 kQXQCompositeContentLoaded 刷新这一条
    if (!content.loaded && content.remoteUrl.length && content.messages.count == 0) {
        [FootChatCompositeCell loadContentOfMessage:model.message completion:nil];
    }
    
    self.targettzboeuNameLabel.text = content.title;
    self.contentLabel.text = [self.class digestContent:content inConversation:model.message.conversation];
    
    CGFloat width = self.tzboeuContentArea.frame.size.width;
    CGSize titleSize = [FootChatUIKitUtilities getTextDrawingSize:content.title font:[UIFont systemFontOfSize:TITLE_FONT_SIZE] constrainedSize:CGSizeMake(width, TITLE_FONT_SIZE * 3)];
    
    CGSize contentSize = [FootChatUIKitUtilities getTextDrawingSize:self.contentLabel.text font:[UIFont systemFontOfSize:CONTENT_FONT_SIZE] constrainedSize:CGSizeMake(width, 8000)];
    
    int offset = TITLE_TOP_PADDING;
    self.targettzboeuNameLabel.frame = CGRectMake(0, offset, width, titleSize.height);
    offset += titleSize.height;
    offset += TITLE_CONTENT_PADDING;
    self.contentLabel.frame = CGRectMake(0, offset, width, contentSize.height);
    offset += contentSize.height;
    offset += CONTENT_LINE_PADDING;
    self.separateLine.frame = CGRectMake(0, offset, width, LINE_HEIGHT);
    offset += LINE_HEIGHT;
    offset += LINE_HINT_PADDING;
    self.hintLabel.frame = CGRectMake(0, offset, width, HINT_LABEL_HEIGHT);
}

- (UILabel *)targettzboeuNameLabel {
    if (!_targettzboeuNameLabel) {
        _targettzboeuNameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _targettzboeuNameLabel.font = [UIFont systemFontOfSize:TITLE_FONT_SIZE];
        _targettzboeuNameLabel.textColor = [UIColor blackColor];
        _targettzboeuNameLabel.numberOfLines = 0;
        [self.tzboeuContentArea addSubview:_targettzboeuNameLabel];
    }
    return _targettzboeuNameLabel;
}

- (UILabel *)contentLabel {
    if (!_contentLabel) {
        _contentLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _contentLabel.font = [UIFont systemFontOfSize:CONTENT_FONT_SIZE];
        _contentLabel.textColor = [UIColor grayColor];
        _contentLabel.numberOfLines = 0;
        [self.tzboeuContentArea addSubview:_contentLabel];
    }
    return _contentLabel;
}

- (UIView *)separateLine {
    if (!_separateLine) {
        _separateLine = [[UIView alloc] initWithFrame:CGRectZero];
        _separateLine.backgroundColor = [UIColor grayColor];
        [self.tzboeuContentArea addSubview:_separateLine];
    }
    return _separateLine;
}

- (UILabel *)hintLabel {
    if (!_hintLabel) {
        _hintLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _hintLabel.font = [UIFont systemFontOfSize:HINT_FONT_SIZE];
        BOOL isChinese = [FootChatIMService.main isChinese];
        _hintLabel.text = (isChinese?@"聊天记录":@"Chat history");
        _hintLabel.textColor = [UIColor grayColor];
        [self.tzboeuContentArea addSubview:_hintLabel];
    }
    return _hintLabel;
}
@end
