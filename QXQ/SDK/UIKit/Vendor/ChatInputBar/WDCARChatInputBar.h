//
//  ChatInputBar.h
//  WFChat UIKit
//
//  Created by WF Chat on 2017/10/28.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <WFChatClient/WFCChatClient.h>

#define CHAT_INPUT_BAR_HEIGHT 48
#define TYPING_INTERVAL 10

@interface WFCUMetionInfo : NSObject
- (instancetype)initWithType:(int)type target:(NSString *)target range:(NSRange)range;
@property (nonatomic, assign)NSRange range;
//提醒类型，1，提醒部分对象（mentinedTarget）。2，提醒全部。其他不提醒
@property (nonatomic, assign)int mentionType;
@property (nonatomic, strong)NSString *target;
@end

//@interface TextInfo : NSObject
//@property (nonatomic, strong)NSString *text;
//@property (nonatomic, strong)NSMutableArray<MetionInfo *> *mentionInfos;
//@end

@protocol WDCARChatInputBarDelegate <NSObject>
@optional
- (void)didTouchSend:(NSString *)stringContent withMentionInfos:(NSMutableArray<WFCUMetionInfo *> *)mentionInfos withQuoteInfo:(FootChatQuoteInfo *)quoteInfo;

- (void)didClickCard; // 1228 新增  点击发送

- (void)recordDidBegin;
- (void)recordDidCancel;
- (void)recordDidEnd:(NSString *)dataUri duration:(long)duration error:(NSError *)error;
- (void)imageDidCapture:(UIImage *)image fullImage:(BOOL)fullImage;
- (void)imageDidCapture:(UIImage *)image fullImage:(BOOL)fullImage extra:(NSString *)extra;
/// 用户勾选“原图”时回传相册中的原始文件数据，避免先解码再压缩。
- (void)originalImageDataDidCapture:(NSData *)imageData
                              image:(UIImage *)image
                      fileExtension:(NSString *)fileExtension
                              extra:(NSString *)extra;
- (void)videoDidCapture:(NSString *) videoPath thumbnail:(UIImage *)image duration:(long)duration;
- (void)videoDidCapture:(NSString *)videoPath thumbnail:(UIImage *)image duration:(long)duration extra:(NSString *)extra;
- (void)sightDidFinishRecord:(NSString*)url thumbnail:(UIImage*)image duration:(NSUInteger)duration;
- (void)locationDidSelect:(CLLocationCoordinate2D)location locationName:(NSString *)locationName mapScreenShot:(UIImage *)mapScreenShot;
- (void)imageDataDidSelect:(NSArray<UIImage *> *)selectedImages isFullImage:(BOOL)fullImage;
- (void)didTapChannelMenu:(FootChatChannelMenu *)channelMenu;
- (void)didSelectFiles:(NSArray *)files;
#if WFCU_SUPPORT_VOIP
- (void)didTouchVideoBtn:(BOOL)isAudioOnly;
#endif
- (void)didSelectSticker:(NSString *)stickerPath;
- (void)willChangeFrame:(CGRect)newFrame withDuration:(CGFloat)duration keyboardShowing:(BOOL)keyboardShowing;

- (UINavigationController *)requireNavi;

- (void)onTyping:(FootChatTypingType)type;
- (void)needSaveDraft;
@optional
- (void)gifDidCapture:(NSData *)gifData;

@optional
/// 2026-11-22 多选图片/视频交给后台队列发送时用：群里私聊对象（privateChatUser），普通会话返回 nil。
- (NSArray<NSString *> *)mediaSendToUsers;
@end

typedef NS_ENUM(NSInteger, ChatInputBarStatus) {
    ChatInputBarDefaultStatus = 0,
    ChatInputBarKeyboardStatus,
    ChatInputBarPluginStatus,
    ChatInputBarEmojiStatus,
    ChatInputBarRecordStatus,
    ChatInputBarPublicStatus,
    ChatInputBarMuteStatus,
#ifdef WFC_PTT
    ChatInputBarPttStatus
#endif
};

@class FootChatConversation;

@interface WDCARChatInputBar : UIView
- (instancetype)initWithSuperView:(UIView *)parentView conversation:(FootChatConversation *)conversation delegate:(id<WDCARChatInputBarDelegate>)delegate;
@property(nonatomic, assign)ChatInputBarStatus inputBarStatus;
// 2026-12-08 ChatInputBarMuteStatus 时显示的文字；为空时显示「禁言中」。群解散后设为「该群已解散」。
@property(nonatomic, copy)NSString *muteText;
- (void)resetInputBarStatue;
@property(nonatomic, strong)NSString *draft;

- (BOOL)appendMention:(NSString *)userId name:(NSString *)userName;
- (BOOL)appendQuote:(FootChatMessage *)message;
- (void)paste:(id)sender;
- (void)willAppear;
- (void)appendText:(NSString *)text;
- (NSString *)getDraftText:(NSString *)draft;
- (void)resetTyping;
@end

@class PHAsset;

/// 2026-11-22 多选图片/视频的后台发送队列（单例，不跟着聊天页释放）。
/// 选完后按选择顺序立即为每一项插入"发送中"的气泡（相册缩略图做封面），然后逐个读取、压缩、上传、发送；
/// 期间不挡页面，离开聊天页、进别的会话都不影响。原来每个视频都弹"处理中..."挡住整个页面、且不能离开。
@interface QXQMediaSendQueue : NSObject
+ (instancetype)sharedQueue;

/// extra 只用于第一项（附言、引用），与原来一致。
- (void)enqueueAssets:(NSArray<PHAsset *> *)assets
         conversation:(FootChatConversation *)conversation
              toUsers:(NSArray<NSString *> *)toUsers
            fullImage:(BOOL)fullImage
                extra:(NSString *)extra;

/// 占位消息处理失败后点重发：重新从相册读取并发送，返回 YES。不是占位消息返回 NO，调用方按原来的重发处理。
- (BOOL)resendPlaceholderMessage:(FootChatMessage *)message;

/// 上次没处理完（App 被杀、闪退）的占位消息标记为发送失败，可点重发。聊天页加载消息前调用。
- (void)markStalePlaceholdersFailed;
@end
