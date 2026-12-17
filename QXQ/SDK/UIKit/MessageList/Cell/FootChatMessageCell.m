//
//  MessageCell.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/9/1.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatMessageCell.h"
#import "FootChatUIKitUtilities.h"
#import <WFChatClient/WFCChatClient.h>
#import <SDWebImage/SDWebImage.h>
#import "ZCCCircleProgressView.h"
#import "FootChatConfigManager.h"
#import "FootChatImage.h"
#import <WFChatClient/FootChatAppCache.h>
#import "../../Category/UIImageView+FootChatAvatar.h"
#import "FootChatTextCell.h"

#define Portrait_Size 40
#define SelectView_Size 20
#define Name_Label_Height  14
#define Name_Label_Padding  6
#define Name_Client_Padding  2
#define Portrait_Padding_Left 16
#define Portrait_Padding_Right 16
#define Portrait_Padding_Buttom 4

#define Client_Arad_Buttom_Padding 8

#define Client_Bubble_Top_Padding  6
#define Client_Bubble_Bottom_Padding  4

#define Bubble_Padding_Arraw 16
#define Bubble_Padding_Another_Side 8

#define MESSAGE_BASE_CELL_QUOTE_SIZE 14
// 2026-11-09 气泡图箭头宽度，引用框对齐气泡主体，不算箭头。
#define Quote_Bubble_Arrow_Width 6


@interface FootChatMessageCell ()
@property (nonatomic, strong)UIActivityIndicatorView *activityIndicatorView;
@property (nonatomic, strong)UIImageView *failureView;
@property (nonatomic, strong)UIImageView *maskView;

@property (nonatomic, strong)ZCCCircleProgressView *receiptView;

@property (nonatomic, strong)UIImageView *selectView;
@end

// 2026-11-06 阶段 2：消息格子里的发送人资料改为先查内存。
// 原来每个格子 setModel: 时在主线程查两次库（getUserInfo:inGroup: = t_user + t_group_member），上下滚动、整表刷新时每行都查。
// key 带当前账号和群 id（群昵称按群区分）；资料、群成员、好友列表变化时整表清空，下次重新查库。
// 本地还没有这个人的资料时不缓存，拉到资料后能显示。
static NSCache<NSString *, FootChatUserInfo *> *QXQCellUserInfoCache(void) {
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

@implementation FootChatMessageCell

// 2026-12-08 类第一次使用时就创建缓存，让「清空缓存」的通知监听排在所有格子的监听之前：
// 资料变化时先清空，格子再刷新时拿到的是新资料（原来缓存在第一个格子 setModel: 时才创建，监听排在它后面）。
+ (void)initialize {
    if (self == FootChatMessageCell.class) (void)QXQCellUserInfoCache();
}

+ (FootChatUserInfo *)qxq_cachedUserInfo:(NSString *)userId inGroup:(NSString *)groupId {
    if (userId.length == 0) return nil;
    NSString *me = [FootChatNetworkService sharedInstance].userId ?: @"";
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@", me, groupId ?: @"", userId];
    FootChatUserInfo *cached = [QXQCellUserInfoCache() objectForKey:key];
    if (cached) return cached;
    FootChatUserInfo *userInfo = groupId.length > 0
        ? [[FootChatUserStore sharedManager] getUserInfo:userId inGroup:groupId]
        : [[FootChatUserStore sharedManager] getUserInfo:userId];
    if (userInfo.userId.length > 0) {
        [QXQCellUserInfoCache() setObject:userInfo forKey:key];
    }
    return userInfo;
}
+ (CGFloat)clientAreaWidth {
  return [FootChatMessageCell bubbleWidth] - Bubble_Padding_Arraw - Bubble_Padding_Another_Side;
}

+ (CGFloat)bubbleWidth {
//    return ([UIScreen mainScreen].bounds.size.width - Portrait_Size - Portrait_Padding_Left - Portrait_Padding_Right) * 0.7; // 0509注释了
    return ([UIScreen mainScreen].bounds.size.width - Portrait_Size * 2.0 - Portrait_Padding_Left * 2.0 - Portrait_Padding_Right);
}

+ (CGSize)sizeForCell:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
  CGFloat height = [super hightForHeaderArea:msgModel];
  CGFloat portraitSize = Portrait_Size;
  CGFloat tzboeuNameLabelHeight = Name_Label_Height + Name_Client_Padding;
  CGFloat clientAreaWidth = [self clientAreaWidth];
  
  CGSize clientArea = [self sizeForClientArea:msgModel withViewWidth:clientAreaWidth];
  CGFloat nameAndClientHeight = clientArea.height;
  if (msgModel.showtzboeuNameLabel) {
    nameAndClientHeight += tzboeuNameLabelHeight;
  }
    
    nameAndClientHeight += Client_Bubble_Top_Padding;
    nameAndClientHeight += Client_Bubble_Bottom_Padding;
    
  if (portraitSize + Portrait_Padding_Buttom > nameAndClientHeight) {
    height += portraitSize + Portrait_Padding_Buttom;
  } else {
    height += nameAndClientHeight;
  }
  height += Client_Arad_Buttom_Padding;   //buttom padding
    
  height += [self sizeForQuoteArea:msgModel withViewWidth:clientAreaWidth].height;
    
  return CGSizeMake(width, height);
}

+ (CGSize)sizeForClientArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
  return CGSizeZero;
}

+ (FootChatQuoteInfo *)quoteInfoForModel:(FootChatMessageModel *)msgModel {
    FootChatMessageContent *content = msgModel.message.content;
    if ([content isKindOfClass:[FootChatTextMessageContent class]]) {
        FootChatQuoteInfo *quoteInfo = ((FootChatTextMessageContent *)content).quoteInfo;
        if (quoteInfo.messageUid != 0) {
            return quoteInfo;
        }
    }

    NSString *extra = content.extra;
    if (extra.length == 0) {
        extra = msgModel.message.localExtra;
    }
    if (extra.length == 0) {
        return nil;
    }

    NSData *data = [extra dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *extraDictionary = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![extraDictionary isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    id ref = extraDictionary[@"ref"] ?: extraDictionary[@"quoteInfo"] ?: extraDictionary[@"quote"];
    if (![ref isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    FootChatQuoteInfo *quoteInfo = [[FootChatQuoteInfo alloc] init];
    [quoteInfo decode:ref];
    return quoteInfo.messageUid != 0 ? quoteInfo : nil;
}

+ (CGSize)sizeForQuoteArea:(FootChatMessageModel *)msgModel withViewWidth:(CGFloat)width {
    FootChatQuoteInfo *quoteInfo = [self quoteInfoForModel:msgModel];
    if (quoteInfo) {
        // 2026-11-09 引用框最大宽度 = 气泡最大宽度，实际宽度随文字收缩；文字左右各留 8 内边距。
        CGFloat maxWidth = [FootChatMessageCell bubbleWidth] - Quote_Bubble_Arrow_Width;
        CGFloat quoteWidth = maxWidth - 16;
        NSString *groupId = msgModel.message.conversation.type == Group_Type ? msgModel.message.conversation.target : nil;
        NSString *digest = [FootChatTextCell resolveMentionTokens:quoteInfo.messageDigest inGroup:groupId];
        NSString *quoteTxt = [NSString stringWithFormat:@"%@:%@", quoteInfo.userDisplayName ?: @"", digest];
        CGSize size = [FootChatUIKitUtilities getTextDrawingSize:quoteTxt font:[UIFont systemFontOfSize:MESSAGE_BASE_CELL_QUOTE_SIZE] constrainedSize:CGSizeMake(quoteWidth, 44)];
        size.height = ceil(size.height) + 12;
        size.width = MIN(ceil(size.width) + 16, maxWidth);
        return size;
    }
    return CGSizeZero;
}

- (void)updateStatus {
    if (self.model.message.direction == MessageDirection_Send) {
        if (self.model.message.status == Message_Status_Sending) {
            CGRect frame = self.tzboeuBubbleView.frame;
            frame.origin.x -= 24;
            frame.origin.y = frame.origin.y + frame.size.height - 24;
            frame.size.width = 20;
            frame.size.height = 20;
            self.activityIndicatorView.hidden = NO;
            self.activityIndicatorView.frame = frame;
            [self.activityIndicatorView startAnimating];
        } else {
            [_activityIndicatorView stopAnimating];
            _activityIndicatorView.hidden = YES;
            [self updateReceiptView];
        }

        if (self.model.message.status == Message_Status_Send_Failure) {
            CGRect frame = self.tzboeuBubbleView.frame;
            frame.origin.x -= 24;
            frame.origin.y = frame.origin.y + frame.size.height - 24;
            frame.size.width = 20;
            frame.size.height = 20;
            self.failureView.frame = frame;
            self.failureView.hidden = NO;
        } else {
            _failureView.hidden = YES;
        }
    } else {
        [_activityIndicatorView stopAnimating];
        _activityIndicatorView.hidden = YES;
        _failureView.hidden = YES;
    }
}

-(void)onStatusChanged:(NSNotification *)notification {
    if(self.model.message.messageId == [notification.object longLongValue]) {
        FootChatMessageStatus newStatus = (FootChatMessageStatus)[[notification.userInfo objectForKey:@"status"] integerValue];
        self.model.message.status = newStatus;
        [self updateStatus];
    }
}
  
- (void)onUserInfoUpdated:(NSNotification *)notification {
    if (self.model.message.conversation.type == Channel_Type && self.model.message.direction == MessageDirection_Receive) {
        return;
    }
    
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    for (FootChatUserInfo *userInfo in userInfoList) {
        if([userInfo.userId isEqualToString:self.model.message.fromUser]) {
            // 检查复用：确保通知是针对当前显示的cell
            if (![[self.trewqPortraitView avatarIdentifier] isEqualToString:userInfo.userId]) {
                return;
            }
            
            if (self.model.message.conversation.type == Group_Type) {
                // 2026-12-08 直接查库：清空内存缓存的监听可能排在本格子之后，走缓存会拿到换头像前的旧资料。
                FootChatUserInfo *reloadUserInfo = [[FootChatUserStore sharedManager] getUserInfo:userInfo.userId inGroup:self.model.message.conversation.target];
                if (reloadUserInfo.userId.length == 0) reloadUserInfo = userInfo;
                [self updateUserInfo:reloadUserInfo];
            } else {
                [self updateUserInfo:userInfo];
            }
            break;
        }
    }
}

- (void)updateChannelInfo:(FootChatChannelInfo *)channelInfo {
    // 检查复用
    if (![[self.trewqPortraitView avatarIdentifier] isEqualToString:channelInfo.channelId]) {
        return;
    }
    
    if(self.model.message.conversation.type == Channel_Type && self.model.message.direction == MessageDirection_Receive && [self.model.message.conversation.target isEqualToString:channelInfo.channelId]) {
        if (channelInfo.portrait && channelInfo.portrait.length > 0) {
            [self.trewqPortraitView sd_setAvatarWithURLString:channelInfo.portrait
                                                 placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                                      userId:channelInfo.channelId
                                                cornerRadius:0];
        } else {
            if ([[self.trewqPortraitView avatarIdentifier] isEqualToString:channelInfo.channelId]) {
                self.trewqPortraitView.image = [FootChatImage imageNamed:@"PersonalChat"];
            }
        }

        if(self.model.showtzboeuNameLabel) {
            self.tzboeuNameLabel.text = channelInfo.name;
        }
    }
}

- (void)updateUserInfo:(FootChatUserInfo *)userInfo {
    // 检查复用：确保当前cell显示的是正确的用户
    if (![[self.trewqPortraitView avatarIdentifier] isEqualToString:userInfo.userId]) {
        return;
    }
    
    // 头像缓存检查
    if ([_cachedAvatarURL isEqualToString:userInfo.portrait] &&
        [_cachedUserId isEqualToString:userInfo.userId]) {
        // 头像信息未变化，但如果当前图为空，仍需触发一次加载/占位
        if (self.trewqPortraitView.image == nil) {
            if (userInfo.portrait && userInfo.portrait.length > 0) {
                [self.trewqPortraitView sd_setAvatarWithURLString:userInfo.portrait
                                                     placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                                          userId:userInfo.userId
                                                    cornerRadius:0];
            } else {
                if ([[self.trewqPortraitView avatarIdentifier] isEqualToString:userInfo.userId]) {
                    self.trewqPortraitView.image = [FootChatImage imageNamed:@"PersonalChat"];
                }
            }
        }
    } else {
        _cachedAvatarURL = userInfo.portrait;
        _cachedUserId = userInfo.userId;
        
        if (userInfo.portrait && userInfo.portrait.length > 0) {
            [self.trewqPortraitView sd_setAvatarWithURLString:userInfo.portrait
                                                 placeholder:[FootChatImage imageNamed:@"PersonalChat"]
                                                      userId:userInfo.userId
                                                cornerRadius:0];
        } else {
            // 设置默认头像时也要检查复用
            if ([[self.trewqPortraitView avatarIdentifier] isEqualToString:userInfo.userId]) {
                self.trewqPortraitView.image = [FootChatImage imageNamed:@"PersonalChat"];
            }
        }
    }

    // 设置用户名（也要检查复用）
    if ([[self.trewqPortraitView avatarIdentifier] isEqualToString:userInfo.userId]) {
        [self setupUserName:userInfo];
    }
}

// 新增方法：设置用户名
- (void)setupUserName:(FootChatUserInfo *)userInfo {
    if(self.model.showtzboeuNameLabel) {
        NSString *nameStr = nil;
        //群聊优先显示群昵称
        if (self.model.message.conversation.type == Group_Type) {
            if (userInfo.groupAlias.length) {
                nameStr = userInfo.groupAlias;
            } else if (userInfo.alias.length) {
               nameStr = userInfo.alias;
            } else if(userInfo.displayName.length > 0) {
                nameStr = userInfo.displayName;
            } else if (userInfo.finalName.length) {
                nameStr = userInfo.finalName;
            } else {
                nameStr = [NSString stringWithFormat:@"%@", @"用户"];
            }
        } else {
            if (userInfo.alias.length) {
                nameStr = userInfo.alias;
            } else if(userInfo.groupAlias.length) {
                nameStr = userInfo.groupAlias;
            } else if(userInfo.displayName.length > 0) {
                nameStr = userInfo.displayName;
            } else {
                nameStr = [NSString stringWithFormat:@"%@", @"用户"];
            }
        }
        self.tzboeuNameLabel.text = nameStr;
    }
}

- (void)setModel:(FootChatMessageModel *)model {
    // 移除旧的通知监听
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kSendingMessageStatusUpdated object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kUserInfoUpdated object:nil];
    
    // 添加新的通知监听
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStatusChanged:) name:kSendingMessageStatusUpdated object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
  
    [super setModel:model];
    
  CGFloat selectViewOffset = model.selecting ? SelectView_Size + Portrait_Padding_Right : 0;
  if (model.message.direction == MessageDirection_Send) {
    CGFloat top = [FootChatMessageCellBase hightForHeaderArea:model];
    CGRect frame = self.frame;
    self.trewqPortraitView.frame = CGRectMake(frame.size.width - Portrait_Size - Portrait_Padding_Right - selectViewOffset, top, Portrait_Size, Portrait_Size);
    if (model.showtzboeuNameLabel) {
      self.tzboeuNameLabel.frame = CGRectMake(frame.size.width - Portrait_Size - Portrait_Padding_Right - Name_Label_Padding - 200 - selectViewOffset, top, 200, Name_Label_Height);
      self.tzboeuNameLabel.hidden = NO;
      self.tzboeuNameLabel.textAlignment = NSTextAlignmentRight;
    } else {
      self.tzboeuNameLabel.hidden = YES;
    }

      
      CGSize size = [self.class sizeForClientArea:model withViewWidth:[FootChatMessageCell clientAreaWidth]];
      if ([model.message.content isKindOfClass:NSClassFromString(@"FootChatAnnouncementMessageContent")]) { //
          self.tzboeuBubbleView.image = [UIImage imageNamed:@"sent_msg_background_blue"];
      }else {
          self.tzboeuBubbleView.image = [UIImage imageNamed:@"sent_msg_background0"];
          if ([NSUserDefaults.standardUserDefaults boolForKey:@"AppearanceStatus"] == NO) { // NO  纯净模式
              self.tzboeuBubbleView.image = [UIImage imageNamed:@"sent_msg_background0"];
          }else { // 0815新增
              NSInteger bubbleColorIndex = [NSUserDefaults.standardUserDefaults integerForKey:@"AppearanceBubbleColor"];
              self.tzboeuBubbleView.image = [UIImage imageNamed:[NSString stringWithFormat:@"sent_msg_background%ld",bubbleColorIndex]];
          }
      }
      
      self.tzboeuBubbleView.frame = CGRectMake(frame.size.width - Portrait_Size - Portrait_Padding_Right - Name_Label_Padding - size.width - Bubble_Padding_Arraw - Bubble_Padding_Another_Side - selectViewOffset, top + Name_Client_Padding, size.width + Bubble_Padding_Arraw + Bubble_Padding_Another_Side, size.height + Client_Bubble_Top_Padding + Client_Bubble_Bottom_Padding);
    self.tzboeuContentArea.frame = CGRectMake(Bubble_Padding_Another_Side, Client_Bubble_Top_Padding, size.width, size.height);
      
      UIImage *image = self.tzboeuBubbleView.image;
      self.tzboeuBubbleView.image = [self.tzboeuBubbleView.image
                                         resizableImageWithCapInsets:UIEdgeInsetsMake(image.size.height * 0.95, image.size.width * 0.2,image.size.height * 0.1, image.size.width * 0.05)];
      
      [self updateReceiptView];
  } else {
    CGFloat top = [FootChatMessageCellBase hightForHeaderArea:model];
    self.trewqPortraitView.frame = CGRectMake(Portrait_Padding_Left, top, Portrait_Size, Portrait_Size);
    if (model.showtzboeuNameLabel) {
      self.tzboeuNameLabel.frame = CGRectMake(Portrait_Padding_Left + Portrait_Size + Name_Label_Padding, top, 200, Name_Label_Height);
      self.tzboeuNameLabel.hidden = NO;
      self.tzboeuNameLabel.textAlignment = NSTextAlignmentLeft;
      top +=  Name_Label_Height + Name_Client_Padding;
    } else {
      self.tzboeuNameLabel.hidden = YES;
    }
      
      
      
      NSString *bubbleImageName = @"received_msg_background";
      if (@available(iOS 13.0, *)) {
          if(UITraitCollection.currentTraitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
              bubbleImageName = @"chat_from_bg_normal_dark";
          }
      }
      
    CGSize size = [self.class sizeForClientArea:model withViewWidth:[FootChatMessageCell clientAreaWidth]];
//      self.tzboeuBubbleView.image = [FootChatImage imageNamed:bubbleImageName];
      self.tzboeuBubbleView.image = [UIImage imageNamed:bubbleImageName];
      self.tzboeuBubbleView.frame = CGRectMake(Portrait_Padding_Left + Portrait_Size + Name_Label_Padding, top, size.width + Bubble_Padding_Arraw + Bubble_Padding_Another_Side, size.height + Client_Bubble_Top_Padding + Client_Bubble_Bottom_Padding);
    self.tzboeuContentArea.frame = CGRectMake(Bubble_Padding_Arraw, Client_Bubble_Top_Padding, size.width, size.height);
//      self.tzboeuBubbleView.backgroundColor = RGBCOLOR(255.0, 242.0, 219.0);
      
      UIImage *image = self.tzboeuBubbleView.image;
      CGFloat leftProtection = image.size.width * 0.8;
      CGFloat rightProtection = image.size.width * 0.2;

      if (self.tzboeuBubbleView.frame.size.width < image.size.width) {
          leftProtection = 17;
          rightProtection = 12;
      }
      self.tzboeuBubbleView.image = [self.tzboeuBubbleView.image
                                         resizableImageWithCapInsets:UIEdgeInsetsMake(image.size.height * 0.8, leftProtection,
                                                                                      image.size.height * 0.2, rightProtection)];
      
      self.receiptView.hidden = YES;
      self.tzboeuUnreadButton.hidden = YES;
  }
    
    if (model.selecting) {
        self.selectView.hidden = NO;
        if (model.selected) {
            self.selectView.image = [FootChatImage imageNamed:@"multi_selected"];
        } else {
            self.selectView.image = [FootChatImage imageNamed:@"multi_unselected"];
        }
        CGFloat top = [FootChatMessageCellBase hightForHeaderArea:model];
        CGRect frame = self.selectView.frame;
        frame.origin.y = top;
        self.selectView.frame = frame;
    } else {
        self.selectView.hidden = YES;
    }
    
    
    // 优化头像加载逻辑
    NSString *groupId = nil;
    if (self.model.message.conversation.type == Group_Type) {
        groupId = self.model.message.conversation.target;
    }
    FootChatUserInfo *userInfo = [FootChatMessageCell qxq_cachedUserInfo:model.message.fromUser inGroup:groupId];
    
    if(userInfo.userId.length == 0) {
        userInfo = [[FootChatUserInfo alloc] init];
        userInfo.userId = model.message.fromUser;
    }
    
    // 设置头像标识，防止复用问题
    NSString *userId = model.message.fromUser;
    [self.trewqPortraitView setAvatarIdentifier:userId];
    
    if (self.model.message.conversation.type == Channel_Type && self.model.message.direction == MessageDirection_Receive) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.model.message.conversation.target refresh:NO];
        [self updateChannelInfo:channelInfo];
    } else {
        [self updateUserInfo:userInfo];
    }
    
  
    [self setMaskImage:self.tzboeuBubbleView.image];
    [self updateStatus];
    
    if (model.highlighted) {
        UIColor *bkColor = self.backgroundColor;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self.backgroundColor = [UIColor grayColor];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                self.backgroundColor = bkColor;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    self.backgroundColor = [UIColor grayColor];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        self.backgroundColor = bkColor;
                    });
                });
            });
        });
        model.highlighted = NO;
    }
    
    self.tzboeuQuoteContainer.hidden = YES;
    FootChatQuoteInfo *quoteInfo = [self.class quoteInfoForModel:model];
    if (quoteInfo) {
        if (!self.tzboeuQuoteLabel) {
            self.tzboeuQuoteLabel = [[UILabel alloc] initWithFrame:CGRectZero];
            self.tzboeuQuoteLabel.font = [UIFont systemFontOfSize:MESSAGE_BASE_CELL_QUOTE_SIZE];
            self.tzboeuQuoteLabel.numberOfLines = 0;
            self.tzboeuQuoteLabel.layer.cornerRadius = 3.f;
            self.tzboeuQuoteLabel.layer.masksToBounds = YES;
            self.tzboeuQuoteLabel.userInteractionEnabled = YES;
            self.tzboeuQuoteLabel.textColor = [UIColor grayColor];
            [self.tzboeuQuoteLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(ontzboeuQuoteLabelTaped:)]];
            
            self.tzboeuQuoteContainer = [[UIView alloc] initWithFrame:CGRectZero];
            self.tzboeuQuoteContainer.backgroundColor = [UIColor colorWithRed:0.85 green:0.85 blue:0.85 alpha:1.f];
            self.tzboeuQuoteContainer.layer.cornerRadius = 3.f;
            self.tzboeuQuoteContainer.layer.masksToBounds = YES;
            [self.tzboeuQuoteContainer addSubview:self.tzboeuQuoteLabel];
            [self.contentView addSubview:self.tzboeuQuoteContainer];
        }
        CGSize size = [self.class sizeForQuoteArea:model withViewWidth:[FootChatMessageCell clientAreaWidth]];

        // 2026-11-09 引用框与气泡对齐：发送方右边缘贴气泡右边缘，接收方左边缘贴气泡左边缘。
        CGRect bubbleFrame = self.tzboeuBubbleView.frame;
        CGFloat quoteTop = CGRectGetMaxY(bubbleFrame) + 4;
        CGRect frame;
        if (model.message.direction == MessageDirection_Send) {
            frame = CGRectMake(CGRectGetMaxX(bubbleFrame) - Quote_Bubble_Arrow_Width - size.width, quoteTop, size.width, size.height-4);
        } else {
            frame = CGRectMake(CGRectGetMinX(bubbleFrame) + Quote_Bubble_Arrow_Width, quoteTop, size.width, size.height-4);
        }
        self.tzboeuQuoteContainer.frame = frame;
        frame = self.tzboeuQuoteContainer.bounds;
        frame.size.height -= 8;
        frame.size.width -= 16;
        frame.origin.x += 8;
        frame.origin.y += 4;
        self.tzboeuQuoteLabel.frame = frame;

        self.tzboeuQuoteContainer.hidden = NO;
        // 引用摘要来自原消息 text，群聊里带 @{userId} 占位符，需要换成昵称。
        NSString *groupId = model.message.conversation.type == Group_Type ? model.message.conversation.target : nil;
        NSString *digest = [FootChatTextCell resolveMentionTokens:quoteInfo.messageDigest inGroup:groupId];
        self.tzboeuQuoteLabel.text = [NSString stringWithFormat:@"%@:%@", quoteInfo.userDisplayName ?: @"", digest];
    }
}

// 新增方法：智能头像加载
- (void)loadAvatarIntelligentlyForModel:(FootChatMessageModel *)model {
    NSString *groupId = nil;
    if (model.message.conversation.type == Group_Type) {
        groupId = model.message.conversation.target;
    }
    FootChatUserInfo *userInfo = [FootChatMessageCell qxq_cachedUserInfo:model.message.fromUser inGroup:groupId];
    
    if(userInfo.userId.length == 0) {
        userInfo = [[FootChatUserInfo alloc] init];
        userInfo.userId = model.message.fromUser;
    }
    
    // 检查复用：确保当前cell显示的是正确的用户
    if (![[self.trewqPortraitView avatarIdentifier] isEqualToString:userInfo.userId]) {
        return;
    }
    
    // 头像缓存检查
    if ([_cachedAvatarURL isEqualToString:userInfo.portrait] &&
        [_cachedUserId isEqualToString:userInfo.userId] &&
        self.trewqPortraitView.image != nil) {
        // 头像信息未变化且有图片，跳过加载
        return;
    }
    
    _cachedAvatarURL = userInfo.portrait;
    _cachedUserId = userInfo.userId;
    
    // 设置默认占位图（仅在当前没有图片时）
    if (!self.trewqPortraitView.image) {
        self.trewqPortraitView.image = [FootChatImage imageNamed:@"PersonalChat"];
    }
    
    if (userInfo.portrait && userInfo.portrait.length > 0) {
        [self.trewqPortraitView sd_setAvatarWithURLString:userInfo.portrait
                                             placeholder:self.trewqPortraitView.image  // 使用当前图片作为占位
                                                  userId:userInfo.userId
                                            cornerRadius:0];
    }
    
    // 设置用户名
    [self setupUserName:userInfo];
}


- (void)updateReceiptView {
    // 是否支持已送达报告和已阅读报告
//    NSLog(@"isReceiptEnabled======%d",[[FootChatIMService sharedWFCIMService] isReceiptEnabled]);
    FootChatMessageModel *model = self.model;

    // 群聊已经不再提供已读/未读状态，所有群消息都不显示回执标识。
    // 在公共 Cell 层处理，可同时覆盖文本、图片、视频等消息类型，
    // 并避免 Cell 复用时残留上一条单聊消息的标识。
    if (model.message.conversation.type == Group_Type) {
        self.receiptView.hidden = YES;
        self.tzboeuUnreadButton.hidden = YES;
        return;
    }

    if (model.message.direction == MessageDirection_Send) {
        if([model.message.content.class getContentFlags] == FootChatPersistFlag_PERSIST_AND_COUNT && (model.message.status == Message_Status_Sent || model.message.status == Message_Status_Readed) && [[FootChatIMService sharedWFCIMService] isReceiptEnabled] && [[FootChatIMService sharedWFCIMService] isUserEnableReceipt] && ![model.message.content isKindOfClass:[FootChatCallStartMessageContent class]]) {
            if (model.message.conversation.type == Single_Type) {
                NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];

                if (model.message.serverTime <= [[model.readDict objectForKey:userId] longLongValue]) {
                    [self.receiptView setProgress:1 subProgress:1];
                    self.tzboeuUnreadButton.selected = YES;
                } else if (model.message.serverTime <= [[model.deliveryDict objectForKey:userId] longLongValue]) {
                    [self.receiptView setProgress:0 subProgress:1];
                    self.tzboeuUnreadButton.selected = NO;
                } else {
                    [self.receiptView setProgress:0 subProgress:0];
                    self.tzboeuUnreadButton.selected = NO;
                }
                if([model.message.conversation.target isEqualToString:[FootChatConfigManager globalManager].fileTransferId]) {
                    self.receiptView.hidden = YES;
                    self.tzboeuUnreadButton.hidden = YES;
                } else {
                    self.receiptView.hidden = NO;
                    self.tzboeuUnreadButton.hidden = NO;
                }
            } else if(model.message.conversation.type == SecretChat_Type) {
                FootChatSecretChatInfo *secretChatInfo = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:model.message.conversation.target];
                if(secretChatInfo.targetId.length) {
                    if (model.message.serverTime <= [[model.readDict objectForKey:secretChatInfo.userId] longLongValue]) {
                        [self.receiptView setProgress:1 subProgress:1];
                        self.tzboeuUnreadButton.selected = YES;
                    } else if (model.message.serverTime <= [[model.deliveryDict objectForKey:secretChatInfo.userId] longLongValue]) {
                        [self.receiptView setProgress:0 subProgress:1];
                        self.tzboeuUnreadButton.selected = NO;
                    } else {
                        [self.receiptView setProgress:0 subProgress:0];
                        self.tzboeuUnreadButton.selected = NO;
                    }
                    self.receiptView.hidden = NO;
                    self.tzboeuUnreadButton.hidden = NO;
                } else {
                    self.receiptView.hidden = YES;
                    self.tzboeuUnreadButton.hidden = YES;
                }
            } else {
                self.receiptView.hidden = YES;
                self.tzboeuUnreadButton.hidden = YES;
            }
        } else {
            self.receiptView.hidden = YES;
            self.tzboeuUnreadButton.hidden = YES;
        }
        
        if (self.tzboeuUnreadButton.hidden == NO) { // 1124新增 tzboeuUnreadButton 1124新增
//            self.tzboeuUnreadButton.frame = CGRectMake(self.tzboeuBubbleView.frame.origin.x-31.0, (self.frame.size.height - 20)/2.0, 31, 20);
            self.tzboeuUnreadButton.frame = CGRectMake(self.tzboeuBubbleView.frame.origin.x-31.0, CGRectGetMidY(self.tzboeuBubbleView.frame)-10.0, 31, 20);
        }

        self.receiptView.hidden = YES; // 强制隐藏
//        if (self.receiptView.hidden == NO) {
//            self.receiptView.frame = CGRectMake(self.tzboeuBubbleView.frame.origin.x - 20, self.frame.size.height - 24 , 14, 14);
//        }
    }
}

- (void)ontzboeuQuoteLabelTaped:(id)sender {
    if ([self.delegate respondsToSelector:@selector(didTaptzboeuQuoteLabel:withModel:)]) {
        [self.delegate didTaptzboeuQuoteLabel:self withModel:self.model];
    }
}
// 点击已读未读的圈圈
- (void)onTapReceiptView:(id)sender {
    if ([self.delegate respondsToSelector:@selector(didTapReceiptView:withModel:)] && self.model.message.conversation.type == Group_Type) {
        [self.delegate didTapReceiptView:self withModel:self.model];
    }
}
- (void)setMaskImage:(UIImage *)maskImage{
    if (_maskView == nil) {
        _maskView = [[UIImageView alloc] initWithImage:maskImage];
        
        _maskView.frame = self.tzboeuBubbleView.bounds;
        self.tzboeuBubbleView.layer.mask = _maskView.layer;
        self.tzboeuBubbleView.layer.masksToBounds = YES;
    } else {
        _maskView.image = maskImage;
        _maskView.frame = self.tzboeuBubbleView.bounds;
    }
}

- (ZCCCircleProgressView *)receiptView {
    if (!_receiptView) {
        _receiptView = [[ZCCCircleProgressView alloc] initWithFrame:CGRectMake(0, 0, 14, 14)];
        _receiptView.hidden = YES;
        _receiptView.userInteractionEnabled = YES;
        [_receiptView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapReceiptView:)]];
        [self.contentView addSubview:_receiptView];
    }
    return _receiptView;
}

- (UIImageView *)trewqPortraitView {
  if (!_trewqPortraitView) {
      _trewqPortraitView = [[UIImageView alloc] init];
      _trewqPortraitView.clipsToBounds = YES;
      _trewqPortraitView.layer.cornerRadius = 20.0;
      [_trewqPortraitView setImage:[FootChatImage imageNamed:@"PersonalChat"]];
    
      [_trewqPortraitView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTapPortrait:)]];
      [_trewqPortraitView addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(didLongPressPortrait:)]];
      
      _trewqPortraitView.userInteractionEnabled=YES;
    
      [self.contentView addSubview:_trewqPortraitView];
    }return _trewqPortraitView;
}
- (UIButton *)tzboeuUnreadButton {
    if (!_tzboeuUnreadButton) {
        _tzboeuUnreadButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _tzboeuUnreadButton.backgroundColor = UIColor.clearColor;
//        _tzboeuUnreadButton.userInteractionEnabled = NO;
        _tzboeuUnreadButton.hidden = YES;
        [_tzboeuUnreadButton setImage:[FootChatImage imageNamed:@"eubnxowUnread"] forState:UIControlStateNormal];
        [_tzboeuUnreadButton setImage:[FootChatImage imageNamed:@"eubnxowRead"] forState:UIControlStateSelected];
        [_tzboeuUnreadButton addTarget:self action:@selector(onTapReceiptView:) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_tzboeuUnreadButton];
    }return _tzboeuUnreadButton;
}

- (void)didTapPortrait:(id)sender {
  [self.delegate didTapMessagePortrait:self withModel:self.model];
}

- (void)didLongPressPortrait:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state == UIGestureRecognizerStateBegan) {
        [self.delegate didLongPressMessagePortrait:self withModel:self.model];
    }
}

- (UILabel *)tzboeuNameLabel {
  if (!_tzboeuNameLabel) {
    _tzboeuNameLabel = [[UILabel alloc] init];
    _tzboeuNameLabel.font = [UIFont systemFontOfSize:Name_Label_Height-2];
    _tzboeuNameLabel.textColor = [UIColor grayColor];
    [self.contentView addSubview:_tzboeuNameLabel];
  }
  return _tzboeuNameLabel;
}

- (UIView *)tzboeuContentArea {
  if (!_tzboeuContentArea) {
    _tzboeuContentArea = [[UIView alloc] init];
    [self.tzboeuBubbleView addSubview:_tzboeuContentArea];
  }
  return _tzboeuContentArea;
}
- (UIImageView *)tzboeuBubbleView {
    if (!_tzboeuBubbleView) {
        _tzboeuBubbleView = [[UIImageView alloc] init];
        [self.contentView addSubview:_tzboeuBubbleView];
        [_tzboeuBubbleView addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPressed:)]];
        
        UITapGestureRecognizer *doubleTapGesture = [[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(onDoubleTaped:)];
        doubleTapGesture.numberOfTapsRequired = 2;
        doubleTapGesture.numberOfTouchesRequired = 1;
        [_tzboeuBubbleView addGestureRecognizer:doubleTapGesture];
        
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTaped:)];
        [_tzboeuBubbleView addGestureRecognizer:tap];
        [tap requireGestureRecognizerToFail:doubleTapGesture];
        tap.cancelsTouchesInView = NO;
        [_tzboeuBubbleView setUserInteractionEnabled:YES];
    }
    return _tzboeuBubbleView;
}
//- (void)onDoubleTaped:(UITapGestureRecognizer *)tap {
//
//}
- (UIActivityIndicatorView *)activityIndicatorView {
    if (!_activityIndicatorView) {
        _activityIndicatorView = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        [self.contentView addSubview:_activityIndicatorView];
    }
    return _activityIndicatorView;
}
- (UIImageView *)failureView {
    if (!_failureView) {
        _failureView = [[UIImageView alloc] init];
        _failureView.image = [FootChatImage imageNamed:@"failure"];
        [_failureView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onResend:)]];
        [_failureView setUserInteractionEnabled:YES];
        [self.contentView addSubview:_failureView];
    }
    return _failureView;
}

- (UIImageView *)selectView {
    if(!_selectView) {
        CGFloat top = [FootChatMessageCellBase hightForHeaderArea:self.model];
        CGRect frame = self.frame;
        frame = CGRectMake(frame.size.width - SelectView_Size - Portrait_Padding_Right, top, SelectView_Size, SelectView_Size);
        
        _selectView = [[UIImageView alloc] initWithFrame:frame];
        _selectView.image = [FootChatImage imageNamed:@"multi_unselected"];
        UIGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onSelect:)];
        [_selectView addGestureRecognizer:tap];
        _selectView.userInteractionEnabled = YES;
        [self.contentView addSubview:_selectView];
    }
    return _selectView;
}

- (void)onSelect:(id)sender {
    self.model.selected = !self.model.selected;
    if (self.model.selected) {
        self.selectView.image = [FootChatImage imageNamed:@"multi_selected"];
    } else {
        self.selectView.image = [FootChatImage imageNamed:@"multi_unselected"];
    }
    // 通知聊天页多选数量变化，用于刷新底部"转发/删除"按钮可用状态。
    [[NSNotificationCenter defaultCenter] postNotificationName:@"FootChatMessageSelectionChanged" object:self.model];
}

- (void)onResend:(id)sender {
    [self.delegate didTapResendBtn:self.model];
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    
    // 重要：先设置新的标识，再取消加载
    [self.trewqPortraitView setAvatarIdentifier:@"preparing_for_reuse"];
    
    // 取消当前图片加载
    [self.trewqPortraitView sd_cancelCurrentImageLoad];
    
    // 重置文本内容
    self.tzboeuNameLabel.text = nil;
    
    // 移除通知监听
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kUserInfoUpdated object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kSendingMessageStatusUpdated object:nil];
    
    // 重置其他UI状态
    self.activityIndicatorView.hidden = YES;
    self.failureView.hidden = YES;
    self.selectView.hidden = YES;
    
    // 注意：不立即清空头像图片，避免闪烁
    // 让新的setModel方法来决定是否清空
}

@end
