//
//  ShareMessageView.m
//  TYAlertControllerDemo
//
//  Created by tanyang on 15/10/26.
//  Copyright © 2015年 tanyang. All rights reserved.
//

#import "FCNUOEYShareMessageView.h"
#import "UIView+TYAlertView.h"
#import "UITextView+Placeholder.h"
#import <SDWebImage/SDWebImage.h>
#import "FootChatImage.h"

@interface FCNUOEYShareMessageView ()
@property (weak, nonatomic) IBOutlet UIImageView *portraitImageView;
@property (weak, nonatomic) IBOutlet UILabel *tzboeuNameLabel;
@property (weak, nonatomic) IBOutlet UILabel *digestLabel;
@property (weak, nonatomic) IBOutlet UITextView *messageTextView;
@property (weak, nonatomic) IBOutlet UIView *digestBackgrouView;
@end

@implementation FCNUOEYShareMessageView
- (void)awakeFromNib {
    [super awakeFromNib];
    // xib 中昵称 label 只有 leading/centerY 约束，没有 trailing，长昵称会越出弹框；在代码里补，不改 xib。
    UIView *container = self.tzboeuNameLabel.superview;
    if (container) {
        self.tzboeuNameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.tzboeuNameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                                              forAxis:UILayoutConstraintAxisHorizontal];
        [self.tzboeuNameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor constant:-16].active = YES;
    }
}

- (void)updateUI {
    self.digestBackgrouView.clipsToBounds = YES;
    self.digestBackgrouView.layer.masksToBounds = YES;
    self.digestBackgrouView.layer.cornerRadius = 8.f;
    self.messageTextView.placeholder = WFCString(@"LeaveMessage");
    self.messageTextView.layer.masksToBounds = YES;
    self.messageTextView.layer.cornerRadius = 8.f;
    self.messageTextView.contentInset = UIEdgeInsetsMake(2, 8, 2, 2);
    self.messageTextView.layer.borderWidth = 0.5f;
    self.messageTextView.layer.borderColor = [[UIColor greenColor] CGColor];
}

- (IBAction)sendAction:(id)sender {
    [self hideView];
    FootChatTextMessageContent *textMsg;
    if (self.messageTextView.text.length) {
        textMsg = [[FootChatTextMessageContent alloc] init];
        textMsg.text = self.messageTextView.text;
    }
    
    __strong FootChatConversation *conversation = self.conversation;
    __strong void (^forwardDone)(BOOL success) = self.forwardDone;

    // 新协议：交给 App 用 /forwardMessage 转发；留言文本仍作为一条新消息发送。
    if (self.forwardHandler) {
        NSArray<FootChatMessage *> *toForward = self.message ? @[self.message] : (self.messages ?: @[]);
        self.forwardHandler(conversation, toForward, ^(BOOL success) {
            if (!success || !textMsg) {
                dispatch_async(dispatch_get_main_queue(), ^{ if (forwardDone) forwardDone(success); });
                return;
            }
            [[FootChatIMService sharedWFCIMService] send:conversation content:textMsg success:^(long long messageUid, long long timestamp) {
                dispatch_async(dispatch_get_main_queue(), ^{ if (forwardDone) forwardDone(YES); });
            } error:^(int error_code) {
                dispatch_async(dispatch_get_main_queue(), ^{ if (forwardDone) forwardDone(NO); });
            }];
        });
        return;
    }
    
    if (self.message) {
        [[FootChatIMService sharedWFCIMService] send:conversation content:self.message.content success:^(long long messageUid, long long timestamp) {
            if (textMsg) {
                [[FootChatIMService sharedWFCIMService] send:conversation content:textMsg success:^(long long messageUid, long long timestamp) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (forwardDone) {
                            forwardDone(YES);
                        }
                    });
                } error:^(int error_code) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (forwardDone) {
                            forwardDone(NO);
                        }
                    });
                }];
            } else {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (forwardDone) {
                        forwardDone(YES);
                    }
                });
            }
        } error:^(int error_code) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (forwardDone) {
                    forwardDone(NO);
                }
            });
        }];
    } else {
        for (FootChatMessage *msg in self.messages) {
            [[FootChatIMService sharedWFCIMService] send:conversation content:msg.content success:^(long long messageUid, long long timestamp) {
                
            } error:^(int error_code) {
                
            }];
            [NSThread sleepForTimeInterval:0.1];
        }
        if (textMsg) {
            [[FootChatIMService sharedWFCIMService] send:conversation content:textMsg success:^(long long messageUid, long long timestamp) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (forwardDone) {
                        forwardDone(YES);
                    }
                });
            } error:^(int error_code) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (forwardDone) {
                        forwardDone(NO);
                    }
                });
            }];
        } else {
            if (forwardDone) {
                forwardDone(YES);
            }
        }
    }
}

- (IBAction)cancelAction:(id)sender {
    [self hideView];
}

- (void)setConversation:(FootChatConversation *)conversation {
    [self updateUI];
    _conversation = conversation;
    NSString *name;
    NSString *portrait;
    
    if (conversation.type == Single_Type) {
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:conversation.target];
        if (userInfo) {
            name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
            portrait = userInfo.portrait;
        } else {
            name = @"用户";
        }
        [self.portraitImageView sd_setImageWithURL:[NSURL URLWithString:[portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                           context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    } else if (conversation.type == Group_Type) {
        FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:conversation.target refresh:NO];
        if (groupInfo) {
            name = groupInfo.displayName;
//            if (groupInfo.portrait.length) {
                [self.portraitImageView sd_setImageWithURL:[NSURL URLWithString:[groupInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"groupIcon"] options:SDWebImageScaleDownLargeImages
                                                   context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
//            } else {
//                NSString *path = [FootChatUtilities getGroupGridPortrait:groupInfo.target width:80 generateIfNotExist:YES defaultUserPortrait:^UIImage *(NSString *userId) {
//                    return [FootChatImage imageNamed:@"PersonalChat"];
//                }];
//                
//                if (path) {
//                    [self.portraitImageView sd_setImageWithURL:[NSURL fileURLWithPath:path] placeholderImage:[FootChatImage imageNamed:@"groupIcon"]];
//                }
//            }
        } else {
            name = @"群聊";
            [self.portraitImageView setImage:[FootChatImage imageNamed:@"groupIcon"]];
        }
    } else if (conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:conversation.target refresh:NO];
        if (channelInfo) {
            name = channelInfo.name;
            portrait = channelInfo.portrait;
        } else {
            name = @"频道";
        }
        [self.portraitImageView sd_setImageWithURL:[NSURL URLWithString:[portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"channel_default_portrait"] options:SDWebImageScaleDownLargeImages
                                           context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    } else if (conversation.type == SecretChat_Type) {
        NSString *userId = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:conversation.target].userId;
        FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:userId];
        if (userInfo) {
            name = (userInfo.alias.length > 0 ? userInfo.alias : userInfo.displayName);
            portrait = userInfo.portrait;
        } else {
            name = @"用户"; // 2026-12-05 不显示 UID
        }
        [self.portraitImageView sd_setImageWithURL:[NSURL URLWithString:[portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                           context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    }
    
    self.tzboeuNameLabel.text = name;
}

- (void)setMessage:(FootChatMessage *)message {
    _message = message;
    if (message) {
        self.digestLabel.text = [message.content digest:message];
    }
}
- (void)setMessages:(NSArray<FootChatMessage *> *)messages {
    _messages = messages;
    if (messages.count) {
        self.digestLabel.text = [NSString stringWithFormat:@"[逐条转发]共%d条消息", messages.count];
    }
}
@end
