//
//  TextCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatTextCell.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatUIKitUtilities.h"
#import "FootChatAttributedLabel.h"
#import <WFChatUIKit/UIFont+YH.h>
#import "WDCARFaceBoard.h"

#define TEXT_LABEL_TOP_PADDING 3
#define TEXT_LABEL_BUTTOM_PADDING 5

@interface FootChatTextCell () <FootChatAttributedLabelDelegate>

@end

// 群文字消息里的 @某人 要换成名字。原来每次计算气泡高度都对每个 @ 查一次数据库（主线程），
// 收到新消息、滚动、刷新列表时会对所有可见消息重复计算，大群里卡到几十秒（Rustrak QXQ-IOS-1-2）。
// 名字和整条显示文字都缓存在内存里；用户资料、群成员变化时清空缓存。
static NSCache<NSString *, NSString *> *QXQMentionNameCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 2000;
        void (^clear)(NSNotification *) = ^(NSNotification *n) { [cache removeAllObjects]; };
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:kUserInfoUpdated object:nil queue:nil usingBlock:clear];
        [nc addObserverForName:kGroupMemberUpdated object:nil queue:nil usingBlock:clear];
        [nc addObserverForName:kFriendListUpdated object:nil queue:nil usingBlock:clear];
    });
    return cache;
}

static NSCache<NSString *, NSString *> *QXQDisplayTextCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 1000;
        void (^clear)(NSNotification *) = ^(NSNotification *n) { [cache removeAllObjects]; };
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:kUserInfoUpdated object:nil queue:nil usingBlock:clear];
        [nc addObserverForName:kGroupMemberUpdated object:nil queue:nil usingBlock:clear];
        [nc addObserverForName:kFriendListUpdated object:nil queue:nil usingBlock:clear];
    });
    return cache;
}

static NSRegularExpression *QXQMentionTokenRegex(void) {
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ regex = [NSRegularExpression regularExpressionWithPattern:@"@\\{([^\\}]+)\\}" options:0 error:nil]; });
    return regex;
}

// 2026-11-11 原来每次生成显示文字都新建一次正则（编译正则比较耗时），改为只建一次、之后复用。
// NSRegularExpression 创建后不可变，可以在多个线程同时使用。匹配规则与原来完全一样。
static NSRegularExpression *QXQMentionNameRegex(void) {
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ regex = [NSRegularExpression regularExpressionWithPattern:@"@[^\\s@]+\\s" options:0 error:nil]; });
    return regex;
}

@implementation FootChatTextCell

+ (UIFont *)defaultFont {
    NSInteger fontSize = [NSUserDefaults.standardUserDefaults integerForKey:@"kFontSize"];
    return [UIFont fontWithName:@"PingFangSC-Regular" size:fontSize];
//    return [UIFont systemFontOfSize:fontSize];
}

+ (NSString *)mentionNameForSenderInGroup:(NSString *)groupId
                                   target:(NSString *)target
                              preferAlias:(BOOL)preferAlias {
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%@|%d", groupId ?: @"", target ?: @"", preferAlias];
    NSString *cached = [QXQMentionNameCache() objectForKey:cacheKey];
    if (cached) return cached;
    NSString *name = [self qxq_lookupMentionNameInGroup:groupId target:target preferAlias:preferAlias];
    if (name) [QXQMentionNameCache() setObject:name forKey:cacheKey];
    return name;
}

+ (NSString *)qxq_lookupMentionNameInGroup:(NSString *)groupId
                                    target:(NSString *)target
                               preferAlias:(BOOL)preferAlias {
    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:target inGroup:groupId];
    if (preferAlias) {
        if (userInfo.alias.length > 0) {
            return userInfo.alias;
        }
        if (userInfo.groupAlias.length > 0) {
            return userInfo.groupAlias;
        }
    } else {
        if (userInfo.groupAlias.length > 0) {
            return userInfo.groupAlias;
        }
        if (userInfo.displayName.length > 0) {
            return userInfo.displayName;
        }
    }
    if (userInfo.displayName.length > 0) {
        return userInfo.displayName;
    }
    if (userInfo.alias.length > 0) {
        return userInfo.alias;
    }
    if (userInfo.finalName.length > 0) {
        return userInfo.finalName; // 2026-12-05 初次同步时只有 finalName，不显示 UID
    }
    // 2026-12-05 同步阶段本地可能还没这个人的资料。这里不返回 UID，显示「用户」；
    // 资料拉到后会发 kUserInfoUpdated 清空名字缓存，下次布局就会换成真名。
    return @"用户";
}

+ (NSString *)displayTextForModel:(FootChatMessageModel *)msgModel {
    return [self displayTextForMessage:msgModel.message];
}

+ (NSString *)displayTextForMessage:(FootChatMessage *)message {
    if (![message.content isKindOfClass:[FootChatTextMessageContent class]]) {
        return @"";
    }
    FootChatTextMessageContent *txtContent = (FootChatTextMessageContent *)message.content;
    NSString *originalText = txtContent.text ?: @"";
    if (message.conversation.type != Group_Type) {
        return originalText;
    }
    // 没有 @ 的群消息不用处理，直接返回（大多数消息）
    if ([originalText rangeOfString:@"@"].location == NSNotFound) {
        return originalText;
    }
    BOOL preferAlias = message.direction == MessageDirection_Send;
    // 同样的文字可能 @ 的是不同的人（旧格式靠 mentionedTargets 区分），一并放进缓存 key
    NSString *targets = [txtContent.mentionedTargets componentsJoinedByString:@","] ?: @"";
    NSString *displayKey = [NSString stringWithFormat:@"%@|%d|%d|%@|%@", message.conversation.target ?: @"", preferAlias,
                            (int)txtContent.mentionedType, targets, originalText];
    NSString *cachedDisplay = [QXQDisplayTextCache() objectForKey:displayKey];
    if (cachedDisplay) return cachedDisplay;
    NSString *result = [self qxq_buildDisplayText:message original:originalText preferAlias:preferAlias];
    if (result) [QXQDisplayTextCache() setObject:result forKey:displayKey];
    return result ?: originalText;
}

+ (NSString *)qxq_buildDisplayText:(FootChatMessage *)message original:(NSString *)originalText preferAlias:(BOOL)preferAlias {
    FootChatTextMessageContent *txtContent = (FootChatTextMessageContent *)message.content;
    NSMutableString *displayText = [originalText mutableCopy];

    NSError *tokenError = nil;
    NSRegularExpression *tokenRegex = QXQMentionTokenRegex();
    if (tokenRegex && !tokenError) {
        NSArray<NSTextCheckingResult *> *tokenMatches = [tokenRegex matchesInString:originalText options:0 range:NSMakeRange(0, originalText.length)];
        if (tokenMatches.count > 0) {
            NSInteger delta = 0;
            for (NSTextCheckingResult *match in tokenMatches) {
                if (match.numberOfRanges < 2) {
                    continue;
                }
                NSRange userIdRange = [match rangeAtIndex:1];
                if (userIdRange.location == NSNotFound || NSMaxRange(userIdRange) > originalText.length) {
                    continue;
                }
                NSString *target = [originalText substringWithRange:userIdRange];
                NSString *localName = [self mentionNameForSenderInGroup:message.conversation.target
                                                                 target:target
                                                            preferAlias:preferAlias];
                NSString *replacement = [NSString stringWithFormat:@"@%@ ", localName];

                NSInteger location = (NSInteger)match.range.location + delta;
                if (location < 0 || location > displayText.length) {
                    continue;
                }
                NSInteger maxLength = (NSInteger)displayText.length - location;
                NSInteger safeLength = MIN((NSInteger)match.range.length, maxLength);
                if (safeLength < 0) {
                    safeLength = 0;
                }
                NSRange safeRange = NSMakeRange((NSUInteger)location, (NSUInteger)safeLength);
                [displayText replaceCharactersInRange:safeRange withString:replacement];
                delta += (NSInteger)replacement.length - safeLength;
            }
            return displayText;
        }
    }

    if (txtContent.mentionedType != 1 || txtContent.mentionedTargets.count == 0) {
        return originalText;
    }

    NSRegularExpression *regex = QXQMentionNameRegex();
    if (!regex) {
        return originalText;
    }
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:originalText options:0 range:NSMakeRange(0, originalText.length)];
    if (matches.count == 0) {
        return originalText;
    }

    NSUInteger replaceCount = MIN(matches.count, txtContent.mentionedTargets.count);
    NSInteger delta = 0;
    for (NSUInteger i = 0; i < replaceCount; i++) {
        NSTextCheckingResult *match = matches[i];
        NSString *target = txtContent.mentionedTargets[i];
        NSString *localName = [self mentionNameForSenderInGroup:message.conversation.target
                                                         target:target
                                                    preferAlias:preferAlias];
        NSString *replacement = [NSString stringWithFormat:@"@%@ ", localName];

        NSInteger location = (NSInteger)match.range.location + delta;
        if (location < 0 || location > displayText.length) {
            continue;
        }
        NSInteger maxLength = (NSInteger)displayText.length - location;
        NSInteger safeLength = MIN((NSInteger)match.range.length, maxLength);
        if (safeLength < 0) {
            safeLength = 0;
        }
        NSRange safeRange = NSMakeRange((NSUInteger)location, (NSUInteger)safeLength);
        [displayText replaceCharactersInRange:safeRange withString:replacement];
        delta += (NSInteger)replacement.length - safeLength;
    }

    return displayText;
}

+ (NSString *)resolveMentionTokens:(NSString *)text inGroup:(NSString *)groupId {
    if (text.length == 0 || groupId.length == 0 || [text rangeOfString:@"@{"].location == NSNotFound) {
        return text ?: @"";
    }
    NSRegularExpression *tokenRegex = QXQMentionTokenRegex(); // 2026-11-11 复用，不再每次新建
    NSMutableString *result = [text mutableCopy];
    // 倒序替换，前面的 range 不受影响。
    NSArray<NSTextCheckingResult *> *matches = [tokenRegex matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    for (NSTextCheckingResult *match in matches.reverseObjectEnumerator) {
        NSString *target = [text substringWithRange:[match rangeAtIndex:1]];
        NSString *name = [self mentionNameForSenderInGroup:groupId target:target preferAlias:NO];
        [result replaceCharactersInRange:match.range withString:[NSString stringWithFormat:@"@%@", name]];
    }
    return result;
}

+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    NSString *displayText = [self displayTextForModel:msgModel];
    CGSize size = [WDCARFaceBoard sizeForEmotionText:displayText font:[FootChatTextCell defaultFont] constrainedSize:CGSizeMake(width, 8000)];
    size.height += TEXT_LABEL_TOP_PADDING + TEXT_LABEL_BUTTOM_PADDING;
    if (size.width < 40) {
        size.width += 4;
        if (size.width > 40) {
            size.width = 40;
        } else if (size.width < 24) {
            size.width = 24;
        }
    }
  return size;
}

- (void)setModel:(FootChatMessageModel *)model {
  [super setModel:model];
    
    CGRect frame = self.tzboeuContentArea.bounds;
  self.yzdoajTextLabel.frame = CGRectMake(0, TEXT_LABEL_TOP_PADDING, frame.size.width, frame.size.height - TEXT_LABEL_TOP_PADDING - TEXT_LABEL_BUTTOM_PADDING);
    self.yzdoajTextLabel.textAlignment = NSTextAlignmentLeft;
    [self.yzdoajTextLabel setText:[[self class] displayTextForModel:model]];
}

- (FootChatAttributedLabel *)yzdoajTextLabel {
    if (!_yzdoajTextLabel) {
        _yzdoajTextLabel = [[FootChatAttributedLabel alloc] init];
        _yzdoajTextLabel.attributedLabelDelegate = self;
        _yzdoajTextLabel.numberOfLines = 0;
        _yzdoajTextLabel.font = [FootChatTextCell defaultFont];
        _yzdoajTextLabel.userInteractionEnabled = YES;
        [self.tzboeuContentArea addSubview:_yzdoajTextLabel];
    }
    return _yzdoajTextLabel;
}

#pragma mark - FootChatAttributedLabelDelegate
- (void)didSelectUrl:(NSString *)urlString {
    [self.delegate didSelectUrl:self withModel:self.model withUrl:urlString];
}
- (void)didSelectPhoneNumber:(NSString *)phoneNumberString {
    [self.delegate didSelectPhoneNumber:self withModel:self.model withPhoneNumber:phoneNumberString];
}
@end
