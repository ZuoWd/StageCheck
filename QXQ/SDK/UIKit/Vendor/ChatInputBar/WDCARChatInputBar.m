//
//  ChatInputBar.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/10/28.
//  Copyright © 2024 WildFireChat. All rights reserved.
//
#import <AVFoundation/AVFoundation.h>
#import <CoreText/CoreText.h>
#import "WDCARChatInputBar.h"

#import "WDCARFaceBoard.h"
#import "WDCARVoiceRecordView.h"
#import "WDCARPluginBoardView.h"
#import "FootChatUIKitUtilities.h"
#import "WDCARLocationViewController.h"
#import "WDCARLocationPoint.h"
#import "UIView+Toast.h"
#import <WFChatClient/WFCChatClient.h>
// #import "FootChatContactListVC.h"  // removed
#import "FootChatSeletedUserVC.h"
#import "MBProgressHUD.h"
#import <WFChatUIKit/UIColor+YH.h>
#import "WDCARPublicMenuButton.h"
#import <Photos/Photos.h>
#import "FCNUOEYShareMessageView.h"
#import "TYAlertController.h"
#import "UIView+TYAlertView.h"
#import <ZLPhotoBrowser/ZLPhotoBrowser-Swift.h>
#import "FootChatConfigManager.h"
#ifdef WFC_PTT
#import <PttClient/WFPttClient.h>
#import "FootChatPttViewController.h"
#endif
#import "FootChatImage.h"

#import "WDCARTextView.h"
#import "SVProgressHUD.h"

// 2026-11-11 发送视频的大小上限（按压缩 / 导出后的实际文件大小判断）。
static const unsigned long long QXQMaxVideoUploadBytes = 200ULL * 1024 * 1024;

static unsigned long long QXQFileSizeAtPath(NSString *path) {
    if (path.length == 0) return 0;
    NSString *p = [path hasPrefix:@"file://"] ? [NSURL URLWithString:path].path : path;
    return [[[NSFileManager defaultManager] attributesOfItemAtPath:p error:nil] fileSize];
}

//#import <WildFireChat/FootChatContactVC.h>

#define CHAT_INPUT_BAR_PADDING 8
#define CHAT_INPUT_BAR_ICON_SIZE (CHAT_INPUT_BAR_HEIGHT - CHAT_INPUT_BAR_PADDING - CHAT_INPUT_BAR_PADDING)

#define CHAT_INPUT_QUOTE_PADDING 5


#import "FCNUOEYShareCardsPopView.h"

@implementation WFCUMetionInfo
- (instancetype)initWithType:(int)type target:(NSString *)target range:(NSRange)range {
    self = [super init];
    if (self) {
        self.mentionType = type;
        self.target = target;
        self.range = range;
    }
    return self;
}
-(void)setRange:(NSRange)range {
    _range = range;
}
@end

typedef void (^WDCARMediaCaptionSendBlock)(NSArray<PHAsset *> *assets, BOOL isFullImage, NSString *caption);

@interface WDCARMediaCaptionViewController : UIViewController <UITextFieldDelegate>
@property (nonatomic, copy) NSArray<PHAsset *> *assets;
@property (nonatomic, assign) BOOL fullImage;
@property (nonatomic, assign) BOOL chinese;
@property (nonatomic, copy) WDCARMediaCaptionSendBlock sendBlock;
@property (nonatomic, strong) UIImageView *previewImageView;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UILabel *selectionLabel;
@property (nonatomic, strong) UIButton *cancelButton;
@property (nonatomic, strong) UIView *composerView;
@property (nonatomic, strong) UITextField *captionField;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, assign) CGFloat keyboardOverlap;
- (instancetype)initWithAssets:(NSArray<PHAsset *> *)assets
                     fullImage:(BOOL)fullImage
                       chinese:(BOOL)chinese
                     sendBlock:(WDCARMediaCaptionSendBlock)sendBlock;
@end

@implementation WDCARMediaCaptionViewController

- (instancetype)initWithAssets:(NSArray<PHAsset *> *)assets
                     fullImage:(BOOL)fullImage
                       chinese:(BOOL)chinese
                     sendBlock:(WDCARMediaCaptionSendBlock)sendBlock {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _assets = [assets copy];
        _fullImage = fullImage;
        _chinese = chinese;
        _sendBlock = [sendBlock copy];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    self.previewImageView = [[UIImageView alloc] init];
    self.previewImageView.backgroundColor = UIColor.blackColor;
    self.previewImageView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewImageView.clipsToBounds = YES;
    self.previewImageView.accessibilityIdentifier = @"mediaCaptionPreview";
    [self.view addSubview:self.previewImageView];

    self.topBar = [[UIView alloc] init];
    self.topBar.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    [self.view addSubview:self.topBar];

    self.cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.cancelButton setTitle:(self.chinese ? @"取消" : @"Cancel") forState:UIControlStateNormal];
    [self.cancelButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.cancelButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    self.cancelButton.accessibilityIdentifier = @"mediaCaptionCancel";
    [self.cancelButton addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.cancelButton];

    self.selectionLabel = [[UILabel alloc] init];
    self.selectionLabel.textAlignment = NSTextAlignmentCenter;
    self.selectionLabel.textColor = UIColor.whiteColor;
    self.selectionLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    if (self.assets.count > 1) {
        self.selectionLabel.text = self.chinese
            ? [NSString stringWithFormat:@"已选择 %lu 项", (unsigned long)self.assets.count]
            : [NSString stringWithFormat:@"%lu selected", (unsigned long)self.assets.count];
    } else {
        PHAsset *asset = self.assets.firstObject;
        self.selectionLabel.text = asset.mediaType == PHAssetMediaTypeVideo
            ? (self.chinese ? @"视频预览" : @"Video preview")
            : (self.chinese ? @"图片预览" : @"Photo preview");
    }
    [self.topBar addSubview:self.selectionLabel];

    self.composerView = [[UIView alloc] init];
    self.composerView.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.96];
    [self.view addSubview:self.composerView];

    UIView *fieldBackground = [[UIView alloc] init];
    fieldBackground.tag = 9107;
    fieldBackground.backgroundColor = [UIColor colorWithWhite:0.13 alpha:1];
    fieldBackground.layer.cornerRadius = 20;
    fieldBackground.layer.masksToBounds = YES;
    [self.composerView addSubview:fieldBackground];

    self.captionField = [[UITextField alloc] init];
    self.captionField.delegate = self;
    self.captionField.textColor = UIColor.whiteColor;
    self.captionField.tintColor = UIColor.whiteColor;
    self.captionField.font = [UIFont systemFontOfSize:16];
    self.captionField.returnKeyType = UIReturnKeySend;
    self.captionField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.captionField.placeholder = self.chinese ? @"添加备注…" : @"Add a caption…";
    self.captionField.accessibilityIdentifier = @"mediaCaptionField";
    if (@available(iOS 13.0, *)) {
        self.captionField.attributedPlaceholder = [[NSAttributedString alloc]
            initWithString:self.captionField.placeholder
                attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.62 alpha:1]}];
    }
    [fieldBackground addSubview:self.captionField];

    self.sendButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.sendButton.backgroundColor = [UIColor colorWithRed:0.12 green:0.55 blue:0.95 alpha:1];
    self.sendButton.layer.cornerRadius = 22;
    self.sendButton.layer.masksToBounds = YES;
    [self.sendButton setTitle:@"✓" forState:UIControlStateNormal];
    [self.sendButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.sendButton.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    self.sendButton.accessibilityIdentifier = @"mediaCaptionSend";
    [self.sendButton addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.composerView addSubview:self.sendButton];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillChangeFrame:)
                                                 name:UIKeyboardWillChangeFrameNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];

    [self loadPreview];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    CGFloat height = CGRectGetHeight(self.view.bounds);
    CGFloat safeTop = 0;
    CGFloat safeBottom = 0;
    if (@available(iOS 11.0, *)) {
        safeTop = self.view.safeAreaInsets.top;
        safeBottom = self.keyboardOverlap > 0 ? 0 : self.view.safeAreaInsets.bottom;
    }

    CGFloat topBarHeight = safeTop + 50;
    self.topBar.frame = CGRectMake(0, 0, width, topBarHeight);
    self.cancelButton.frame = CGRectMake(12, safeTop, 72, 50);
    self.selectionLabel.frame = CGRectMake(84, safeTop, MAX(0, width - 168), 50);

    CGFloat composerHeight = 60 + safeBottom;
    CGFloat composerY = height - self.keyboardOverlap - composerHeight;
    self.composerView.frame = CGRectMake(0, composerY, width, composerHeight);
    UIView *fieldBackground = [self.composerView viewWithTag:9107];
    fieldBackground.frame = CGRectMake(12, 8, MAX(80, width - 80), 44);
    self.captionField.frame = CGRectInset(fieldBackground.bounds, 14, 0);
    self.sendButton.frame = CGRectMake(width - 56, 8, 44, 44);

    self.previewImageView.frame = CGRectMake(0,
                                             CGRectGetMaxY(self.topBar.frame),
                                             width,
                                             MAX(0, composerY - CGRectGetMaxY(self.topBar.frame)));
}

- (void)loadPreview {
    PHAsset *asset = self.assets.firstObject;
    if (!asset) {
        return;
    }

    PHImageRequestOptions *options = [[PHImageRequestOptions alloc] init];
    options.networkAccessAllowed = YES;
    options.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
    options.resizeMode = PHImageRequestOptionsResizeModeFast;

    CGFloat scale = UIScreen.mainScreen.scale;
    CGSize targetSize = CGSizeMake(MAX(1, UIScreen.mainScreen.bounds.size.width * scale),
                                   MAX(1, UIScreen.mainScreen.bounds.size.height * scale));
    __weak typeof(self) weakSelf = self;
    [[PHImageManager defaultManager] requestImageForAsset:asset
                                               targetSize:targetSize
                                              contentMode:PHImageContentModeAspectFit
                                                  options:options
                                            resultHandler:^(UIImage * _Nullable result, NSDictionary * _Nullable info) {
        if (result && ![info[PHImageResultIsDegradedKey] boolValue]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.previewImageView.image = result;
            });
        }
    }];
}

- (void)keyboardWillChangeFrame:(NSNotification *)notification {
    CGRect keyboardFrame = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    keyboardFrame = [self.view convertRect:keyboardFrame fromView:nil];
    self.keyboardOverlap = MAX(0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY(keyboardFrame));
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationOptions options =
        (UIViewAnimationOptions)([notification.userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue] << 16);
    [UIView animateWithDuration:duration delay:0 options:options animations:^{
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    } completion:nil];
}

- (void)keyboardWillHide:(NSNotification *)notification {
    self.keyboardOverlap = 0;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    }];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self sendTapped];
    return NO;
}

- (void)cancelTapped {
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)sendTapped {
    NSString *caption = [self.captionField.text stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (caption.length > 0 && self.assets.count != 1) {
        NSString *message = self.chinese
            ? @"添加备注时只能选择一张图片或一个视频"
            : @"Only one photo or video can be selected when adding a caption.";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:(self.chinese ? @"提示" : @"Notice")
                                                                       message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:(self.chinese ? @"知道了" : @"OK")
                                                  style:UIAlertActionStyleDefault
                                                handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    NSArray<PHAsset *> *assets = [self.assets copy];
    BOOL fullImage = self.fullImage;
    WDCARMediaCaptionSendBlock sendBlock = self.sendBlock;
    self.sendButton.enabled = NO;
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:^{
        if (sendBlock) {
            sendBlock(assets, fullImage, caption ?: @"");
        }
    }];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end

//@implementation TextInfo
//
//@end
@interface WDCARChatInputBar () <UITextViewDelegate, WDCARFaceBoardDelegate, UINavigationControllerDelegate, UIImagePickerControllerDelegate, AVAudioRecorderDelegate, AVAudioPlayerDelegate, WDCARPluginBoardViewDelegate, LocationViewControllerDelegate, UIActionSheetDelegate, UIDocumentPickerDelegate, WDCARPublicMenuButtonDelegate, WDCARTextViewDelegate>
{
    BOOL _isChinese;
    BOOL _isLineFeed; // 0510 新增 是否换行标志
}
@property (nonatomic, assign)BOOL textInput;
@property (nonatomic, assign)BOOL voiceInput;
@property (nonatomic, assign)BOOL emojInput;
@property (nonatomic, assign)BOOL pluginInput;

@property (nonatomic, strong)UIButton *publicSwitchBtn;
@property (nonatomic, strong)UIButton *voiceSwitchBtn;
#ifdef WFC_PTT
@property (nonatomic, strong)UIButton *pttSwitchBtn;
#endif
@property (nonatomic, strong)UIButton *emojSwitchBtn;
@property (nonatomic, strong)UIButton *pluginSwitchBtn;

@property (nonatomic, assign) NSInteger cursorPosition;
@property (nonatomic, strong)WDCARTextView *textInputView;
@property (nonatomic, strong)UIView *inputCoverView;
@property (nonatomic, strong)UILabel *muteLabel;

@property (nonatomic, strong)UIButton *voiceInputBtn;

@property (nonatomic, strong)UIView *inputContainer;
@property (nonatomic, strong)UIView *publicContainer;

@property (nonatomic, strong)UIView *emojInputView;
@property (nonatomic, strong)UIView *pluginInputView;

@property (nonatomic, strong)UIView *tzboeuQuoteContainerView;
@property (nonatomic, strong)UILabel *tzboeuQuoteLabel;
@property (nonatomic, strong)UIButton *quoteDeleteBtn;

@property(nonatomic, weak)id<WDCARChatInputBarDelegate> delegate;

@property (nonatomic, strong)WDCARVoiceRecordView *recordView;

@property(nonatomic) AVAudioRecorder *recorder;
@property(nonatomic) NSTimer *recordingTimer;
@property(nonatomic) NSTimer *updateMeterTimer;
@property(nonatomic, assign) int seconds;
@property(nonatomic) BOOL recordCanceled;
// 2026-11-21 录音改为后台准备：每次开始录音的编号（松手 / 再次按下时作废旧的），以及是否正在准备中
@property(nonatomic, assign) NSUInteger qxqRecordToken;
@property(nonatomic, assign) BOOL qxqRecordPreparing;

@property(nonatomic, weak)UIView *parentView;

@property (nonatomic, strong)NSMutableArray<WFCUMetionInfo *> *mentionInfos;
@property (nonatomic, strong)FootChatConversation *conversation;

@property (nonatomic, assign)double lastTypingTime;

@property (nonatomic, strong)UIColor *textInputViewTintColor;

@property (nonatomic, assign)CGRect backupFrame;

@property (nonatomic, strong)FootChatQuoteInfo *quoteInfo;

@property(nonatomic, strong)NSTimer *saveDraftTimer;

@property(nonatomic, strong)NSMutableArray<WDCARPublicMenuButton *> *menuButtons;

@property (nonatomic, assign) CGFloat keyboardHeight;     // 键盘原始高度（从通知中获取）
@property (nonatomic, assign) CGFloat extraOffset;        // 你自定义的偏移（默认0）
@property (nonatomic, assign) BOOL isRaised;              // 状态标记

- (void)recursiveHandle:(NSMutableArray<PHAsset *> *)photos
            isFullImage:(BOOL)isFullImage
                  extra:(NSString *)extra;
- (void)handleVideo:(NSURL *)url
             photos:(NSMutableArray<PHAsset *> *)photos
        isFullImage:(BOOL)isFullImage
              extra:(NSString *)extra;

@end

@implementation WDCARChatInputBar
- (instancetype)initWithSuperView:(UIView *)parentView conversation:(FootChatConversation *)conversation delegate:(id<WDCARChatInputBarDelegate>)delegate {
    self = [super initWithFrame:CGRectMake(0, parentView.bounds.size.height - CHAT_INPUT_BAR_HEIGHT, parentView.bounds.size.width, CHAT_INPUT_BAR_HEIGHT)];
    if (self) {
        [parentView addSubview:self];
        _isChinese = [FootChatIMService.main isChinese];
        self.delegate = delegate;
        self.parentView = parentView;
        self.mentionInfos = [[NSMutableArray alloc] init];
        self.conversation = conversation;
        self.lastTypingTime = 0;
        self.backupFrame = CGRectZero;
        [self initSubViews];
        self.cursorPosition = 0;
        _isLineFeed = NO;
    }
    return self;
}

- (void)initSubViews {
    _isChinese = [FootChatIMService.main isChinese];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillHide:)
                                                 name:UIKeyboardWillHideNotification
                                               object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardDidHide:) name:UIKeyboardDidHideNotification object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onAppResume)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    
    self.backgroundColor = [UIColor colorWithHexString:@"#F6F6F6"];
    
    
    NSArray<FootChatChannelMenu *> *menus = nil;
    if (self.conversation.type == Channel_Type) {
        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
        menus = channelInfo.menus;
    }
    
    CGRect parentRect = self.bounds;
    
    
    if (menus.count) {
        self.publicSwitchBtn = [[UIButton alloc] initWithFrame:CGRectMake(CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_ICON_SIZE, CHAT_INPUT_BAR_ICON_SIZE)];
        [self.publicSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_keyboard"] forState:UIControlStateNormal];
        [self.publicSwitchBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
        [self.publicSwitchBtn addTarget:self action:@selector(onSwitchBtn:) forControlEvents:UIControlEventTouchDown];
        [self addSubview:self.publicSwitchBtn];
        
        UIView *split = [[UIView alloc] initWithFrame:CGRectMake(CHAT_INPUT_BAR_PADDING + CHAT_INPUT_BAR_ICON_SIZE + CHAT_INPUT_BAR_PADDING/2, parentRect.size.height/2 - CHAT_INPUT_BAR_ICON_SIZE/2, 1, CHAT_INPUT_BAR_ICON_SIZE)];
        split.backgroundColor = [UIColor colorWithRed:0.9 green:0.9 blue:0.9 alpha:1];
        [self addSubview:split];
        
        self.publicContainer = [[UIView alloc] initWithFrame:CGRectMake(CHAT_INPUT_BAR_PADDING + CHAT_INPUT_BAR_ICON_SIZE + CHAT_INPUT_BAR_PADDING/2+1, 0, parentRect.size.width - (CHAT_INPUT_BAR_PADDING + CHAT_INPUT_BAR_ICON_SIZE + CHAT_INPUT_BAR_PADDING/2+1), parentRect.size.height)];
        self.inputContainer = [[UIView alloc] initWithFrame:CGRectMake(CHAT_INPUT_BAR_PADDING + CHAT_INPUT_BAR_ICON_SIZE + CHAT_INPUT_BAR_PADDING/2+1, 0, parentRect.size.width - (CHAT_INPUT_BAR_PADDING + CHAT_INPUT_BAR_ICON_SIZE + CHAT_INPUT_BAR_PADDING/2+1), parentRect.size.height)];
        [self addSubview:self.publicContainer];
        [self addSubview:self.inputContainer];
        
        self.inputContainer.hidden = YES;
        [self setupInputContainer:YES];
        [self setupPublicContainer:menus];
    } else {
        self.inputContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, parentRect.size.width, parentRect.size.height)];
        [self addSubview:self.inputContainer];
        [self setupInputContainer:NO];
    }
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
    UIView *view = [super hitTest:point withEvent:event];
    if (view == nil) {
        for (WDCARPublicMenuButton *menuButton in self.menuButtons) {
            CGPoint tempPoint = [menuButton convertPoint:point fromView:self];

            view = [menuButton hitTest:tempPoint withEvent:event];
            if (view ) {
                return view;
            }
        }
    }
    return view;
}

- (void)onAppResume {
    if((self.inputBarStatus == ChatInputBarKeyboardStatus || self.inputBarStatus == ChatInputBarEmojiStatus || self.inputBarStatus == ChatInputBarPluginStatus) && ![self.textInputView isFirstResponder]) {
        [self.textInputView becomeFirstResponder];
    }
}

- (void)setupPublicContainer:(NSArray<FootChatChannelMenu *> *)menus {
    CGRect parentRect = self.publicContainer.bounds;
    CGFloat butWidth = (parentRect.size.width - (menus.count - 1) * 1)/menus.count;
    self.menuButtons = [[NSMutableArray alloc] init];
    for (int i = 0; i < menus.count; ++i) {
        WDCARPublicMenuButton *menuButton = [[WDCARPublicMenuButton alloc] initWithFrame:CGRectMake(butWidth * i + (i > 0 ? (i-1):0), 0, butWidth, parentRect.size.height)];
        [menuButton setChannelMenu:[menus objectAtIndex:i] isSubMenu:NO];
        menuButton.delegate = self;
        [self.menuButtons addObject:menuButton];
        
        [self.publicContainer addSubview:menuButton];
        if (i > 0) {
            UIView *split = [[UIView alloc] initWithFrame:CGRectMake(i * butWidth, parentRect.size.height/2 - CHAT_INPUT_BAR_ICON_SIZE/2, 1, CHAT_INPUT_BAR_ICON_SIZE)];
            split.backgroundColor = [UIColor colorWithRed:0.9 green:0.9 blue:0.9 alpha:1];
            [self.publicContainer addSubview:split];
        }
    }
    _inputBarStatus = ChatInputBarPublicStatus;
}

- (void)setupInputContainer:(BOOL)hasPublic {
    CGRect parentRect = self.inputContainer.bounds;
    CGFloat tzboeuVoiceBtnPaddingLeft = hasPublic ? CHAT_INPUT_BAR_PADDING/2 : CHAT_INPUT_BAR_PADDING;
    
    CGFloat voiceAndPttOffset;
    self.voiceSwitchBtn = [[UIButton alloc] initWithFrame:CGRectMake(tzboeuVoiceBtnPaddingLeft, CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_ICON_SIZE, CHAT_INPUT_BAR_ICON_SIZE)];
    [self.voiceSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_voice1"] forState:UIControlStateNormal];
    [self.voiceSwitchBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [self.voiceSwitchBtn addTarget:self action:@selector(onSwitchBtn:) forControlEvents:UIControlEventTouchDown];
    [self.inputContainer addSubview:self.voiceSwitchBtn];
    voiceAndPttOffset = tzboeuVoiceBtnPaddingLeft + CHAT_INPUT_BAR_ICON_SIZE;
    
#ifdef WFC_PTT
    if([self isPttEnabled]) {
    self.pttSwitchBtn = [[UIButton alloc] initWithFrame:CGRectMake(voiceAndPttOffset + CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_ICON_SIZE, CHAT_INPUT_BAR_ICON_SIZE)];
    [self.pttSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_ptt"] forState:UIControlStateNormal];
    [self.pttSwitchBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [self.pttSwitchBtn addTarget:self action:@selector(onSwitchBtn:) forControlEvents:UIControlEventTouchDown];
    [self.inputContainer addSubview:self.pttSwitchBtn];
        voiceAndPttOffset += CHAT_INPUT_BAR_ICON_SIZE;
    }
#endif
    
    self.pluginSwitchBtn = [[UIButton alloc] initWithFrame:CGRectMake(parentRect.size.width - CHAT_INPUT_BAR_HEIGHT + CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_ICON_SIZE, CHAT_INPUT_BAR_ICON_SIZE)];
    [self.pluginSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_plugin1"] forState:UIControlStateNormal];
    [self.pluginSwitchBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [self.pluginSwitchBtn addTarget:self action:@selector(onSwitchBtn:) forControlEvents:UIControlEventTouchDown];
    [self.inputContainer addSubview:self.pluginSwitchBtn];
    
    self.emojSwitchBtn = [[UIButton alloc] initWithFrame:CGRectMake(parentRect.size.width - CHAT_INPUT_BAR_HEIGHT - CHAT_INPUT_BAR_ICON_SIZE, CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_ICON_SIZE, CHAT_INPUT_BAR_ICON_SIZE)];
    [self.emojSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_emoj1"] forState:UIControlStateNormal];
    [self.emojSwitchBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [self.emojSwitchBtn addTarget:self action:@selector(onSwitchBtn:) forControlEvents:UIControlEventTouchDown];
    [self.inputContainer addSubview:self.emojSwitchBtn];

    self.textInputView = [[WDCARTextView alloc] initWithFrame:CGRectMake(voiceAndPttOffset + CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_PADDING, self.inputContainer.bounds.size.width - voiceAndPttOffset - CHAT_INPUT_BAR_PADDING - CHAT_INPUT_BAR_HEIGHT - CHAT_INPUT_BAR_HEIGHT + CHAT_INPUT_BAR_PADDING, CHAT_INPUT_BAR_ICON_SIZE)];
    
    self.textInputView.wdcarDelegate = self;
    self.textInputView.delegate = self;
    self.textInputView.layoutManager.allowsNonContiguousLayout = NO;
    [self.textInputView setExclusiveTouch:YES];
    [self.textInputView setTextColor:[UIColor blackColor]];
    [self.textInputView setFont:[UIFont systemFontOfSize:16]];
    [self.textInputView setReturnKeyType:UIReturnKeySend];
    self.textInputView.backgroundColor = [UIColor whiteColor];
    self.textInputView.enablesReturnKeyAutomatically = YES;
    self.textInputView.userInteractionEnabled = YES;
    [self.inputContainer addSubview:self.textInputView];
    
    self.inputCoverView = [[UIView alloc] initWithFrame:self.textInputView.bounds];
    self.inputCoverView.backgroundColor = [UIColor clearColor];
    [self.textInputView addSubview:self.inputCoverView];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTapInputView:)];
        tap.numberOfTapsRequired = 1;
        [self.inputCoverView addGestureRecognizer:tap];
    
    
    self.muteLabel = [[UILabel alloc] initWithFrame:self.textInputView.bounds];
    self.muteLabel.textColor = [UIColor blackColor];
    self.muteLabel.textAlignment = NSTextAlignmentCenter;
    self.muteLabel.font = [UIFont systemFontOfSize:15];
    [self.textInputView addSubview:self.muteLabel];
    self.muteLabel.hidden = YES;
    
    
    self.voiceInputBtn = [[UIButton alloc] initWithFrame:self.textInputView.frame];
    [self.voiceInputBtn setTitle:(_isChinese?@"按下 说话":@"Hold to talk") forState:UIControlStateNormal];
    [self.voiceInputBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    self.voiceInputBtn.layer.cornerRadius = 4;
    self.voiceInputBtn.layer.masksToBounds = YES;
    self.voiceInputBtn.layer.borderWidth = 0.5f;
    self.voiceInputBtn.layer.borderColor = HEXCOLOR(0xdbdbdd).CGColor;
    // 2026-11-21 按住说话时还能点页面上其他按钮（返回、加号、消息等）。设为独占触摸：手指按在这个按钮上期间，
    // 同一窗口里其他视图都收不到新的触摸，松手后恢复。上滑取消是同一次触摸，不受影响。
    self.voiceInputBtn.exclusiveTouch = YES;
    [self.inputContainer addSubview:self.voiceInputBtn];
    
    self.layer.borderWidth = 0.5f;
    self.layer.borderColor = HEXCOLOR(0xdbdbdd).CGColor;
    
    self.inputBarStatus = ChatInputBarDefaultStatus;
    
    
    [self.voiceInputBtn addTarget:self action:@selector(onTouchDown:) forControlEvents:UIControlEventTouchDown];
    [self.voiceInputBtn addTarget:self action:@selector(onTouchDragExit:) forControlEvents:UIControlEventTouchDragExit];
    [self.voiceInputBtn addTarget:self action:@selector(onTouchDragEnter:) forControlEvents:UIControlEventTouchDragEnter];
    [self.voiceInputBtn addTarget:self action:@selector(onTouchUpInside:) forControlEvents:UIControlEventTouchUpInside];
    [self.voiceInputBtn addTarget:self action:@selector(onTouchUpOutside:) forControlEvents:UIControlEventTouchUpOutside];
    [self.voiceInputBtn addTarget:self action:@selector(onTouchUpOutside:) forControlEvents:UIControlEventTouchCancel];

    self.voiceInputBtn.hidden = YES;
    self.textInputView.returnKeyType = UIReturnKeySend;
    self.textInputView.delegate = self;
}
- (void)onTapInputView:(id)sender {
    NSLog(@"on tap input view");
    self.inputBarStatus = ChatInputBarKeyboardStatus;
}

- (void)onTouchDown:(id)sender {
    if ([self canRecord]) {
        _recordView = [[WDCARVoiceRecordView alloc] initWithFrame:CGRectMake(self.parentView.bounds.size.width/2 - 70, self.parentView.bounds.size.height/2 - 70, 140, 140)];
        _recordView.center = self.parentView.center;
        [self.parentView addSubview:_recordView];
        [self.parentView bringSubviewToFront:_recordView];
#ifdef WFC_PTT
        _recordView.isPtt = self.inputBarStatus == ChatInputBarPttStatus;
#endif
        [self recordStart];
    }
}

- (void)willAppear {
    if (self.backupFrame.size.height) {
        [self.delegate willChangeFrame:self.backupFrame withDuration:0.5 keyboardShowing:NO];
    }
}

#ifdef WFC_PTT
- (void)playPttRing:(NSString *)ring {
    if([[UIApplication sharedApplication].delegate respondsToSelector:@selector(playPttRing:)]) {
        [[UIApplication sharedApplication].delegate performSelector:@selector(playPttRing:) withObject:ring];
    }
}
#endif
- (void)recordStart {
#ifdef WFC_PTT
    if(self.inputBarStatus == ChatInputBarPttStatus) {
        if([[[WFPttClient sharedClient] getTalkingConversation] isEqual:self.conversation]) {
            return;
        }
    } else
#endif
    if (self.recorder.recording) {
        return;
    }
    
    __weak typeof(self)ws = self;
    [[AVAudioSession sharedInstance] requestRecordPermission:^(BOOL granted) {
        if (granted) {
            __block BOOL isViewExist = YES;
            if([NSThread isMainThread]) {
                if (!ws.recordView.superview) {
                    isViewExist = NO;
                }
            } else {
                dispatch_sync(dispatch_get_main_queue(), ^{
                    if (!ws.recordView.superview) {
                        isViewExist = NO;
                    }
                });
            }
            if(!isViewExist) {
                return;
            }
#ifdef WFC_PTT
            if(self.inputBarStatus == ChatInputBarPttStatus) {
                __weak typeof(self)ws = self;
                [[WFPttClient sharedClient] requestTalk:self.conversation startTalking:^(void) {
                    NSLog(@"talking now...");
                    [ws playPttRing:@"ptt_begin"];
                } onAmplitude:^(int averageAmp){
                    float level = 10*log10(averageAmp)/48.f;
                    [ws.recordView setVoiceImage:level];
                } requestFailure:^(int errorCode) {
                    NSLog(@"request talking failure");
                    [ws.recordView removeFromSuperview];
                    [ws recordEnd];
                } talkingEnd:^(PttEndReason reason) {
                    NSLog(@"talking ended");
                    [ws playPttRing:@"ptt_end"];
                    [ws.recordView removeFromSuperview];
                    [ws recordEnd];
                }];
            }
            else
#endif
            {
                // 2026-11-21 Rustrak 31.0 卡顿：已授权时这个回调在主线程同步执行，原来在这里激活音频会话、创建并启动录音器，
                // 连蓝牙耳机或有其他音频在播时要等系统音频服务 1~5 秒，主线程卡住。改为后台准备，开始录音后回主线程启动计时。
                if ([NSThread isMainThread]) {
                    [ws qxq_beginRecordOnMain];
                } else {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [ws qxq_beginRecordOnMain];
                    });
                }
            }
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[[UIAlertView alloc] initWithTitle:@"警告" message:@"无法录音,请到设置-隐私-麦克风,允许程序访问" delegate:nil cancelButtonTitle:@"确定" otherButtonTitles:nil, nil] show];
            });
        }
    }];
}

// 2026-11-21 在主线程调用：后台激活音频会话、创建并启动录音器，成功后回主线程接管（设置 recorder、启动计时）。
// - 串行队列：前一次准备没结束时，下一次排在后面，不会两个录音器同时写同一个文件。
// - 准备期间松手 / 离开页面 / 又按了一次，编号对不上，丢弃这次录音并关闭音频会话，不发送。
- (void)qxq_beginRecordOnMain {
    if (!self.recordView.superview) {
        return;
    }
    NSUInteger token = ++self.qxqRecordToken;
    self.qxqRecordPreparing = YES;

    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.qxq.audio.record", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    __weak typeof(self) ws = self;
    // 准备失败时清掉"准备中"标记（仅当没有更新的一次开始）
    void (^finishPreparing)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ws.qxqRecordToken == token) {
                ws.qxqRecordPreparing = NO;
            }
        });
    };
    dispatch_async(queue, ^{
        // 排队期间已经松手或又按了一次：不必激活音频会话
        __block BOOL stillWanted = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            stillWanted = ws && ws.qxqRecordToken == token && ws.recordView.superview != nil;
        });
        if (!stillWanted) {
            finishPreparing();
            return;
        }

        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryRecord error:nil];
        BOOL r = [session setActive:YES error:nil];
        if (!r) {
            NSLog(@"activate audio session fail");
            finishPreparing();
            return;
        }
        NSLog(@"start record...");

        NSArray *pathComponents = [NSArray arrayWithObjects:
                                   [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) lastObject],
                                   @"voice.wav",
                                   nil];
        NSURL *outputFileURL = [NSURL fileURLWithPathComponents:pathComponents];

        // Define the recorder setting
        NSMutableDictionary *recordSetting = [[NSMutableDictionary alloc] init];
        [recordSetting setValue:[NSNumber numberWithInt:kAudioFormatLinearPCM] forKey:AVFormatIDKey];
        [recordSetting setValue:[NSNumber numberWithFloat:8000] forKey:AVSampleRateKey];
        [recordSetting setValue:[NSNumber numberWithInt:2] forKey:AVNumberOfChannelsKey];

        AVAudioRecorder *recorder = [[AVAudioRecorder alloc] initWithURL:outputFileURL settings:recordSetting error:NULL];
        recorder.meteringEnabled = YES;
        if (![recorder prepareToRecord]) {
            NSLog(@"prepare record fail");
            finishPreparing();
            return;
        }
        if (![recorder record]) {
            NSLog(@"start record fail");
            finishPreparing();
            return;
        }

        __block BOOL adopted = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            __strong typeof(ws) strongSelf = ws;
            if (!strongSelf || strongSelf.qxqRecordToken != token || !strongSelf.recordView.superview) {
                return;
            }
            adopted = YES;
            strongSelf.qxqRecordPreparing = NO;
            strongSelf.recorder = recorder;
            recorder.delegate = strongSelf;
            strongSelf.recordCanceled = NO;
            strongSelf.seconds = 0;
            strongSelf.recordingTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:strongSelf selector:@selector(timerFired:) userInfo:nil repeats:YES];
            strongSelf.updateMeterTimer = [NSTimer scheduledTimerWithTimeInterval:0.05
                                                                     target:strongSelf
                                                                   selector:@selector(updateMeter:)
                                                                   userInfo:nil
                                                                    repeats:YES];
        });
        if (!adopted) {
            // 没有设置 delegate，stop 不会触发发送
            [recorder stop];
            [recorder deleteRecording];
            [session setActive:NO error:nil];
            finishPreparing();
        }
    });
}

- (void)recordCancel {
    NSLog(@"touch cancel");
#ifdef WFC_PTT
    if(self.inputBarStatus == ChatInputBarPttStatus && [[[WFPttClient sharedClient] getTalkingConversation] isEqual:self.conversation]) {
        self.recordCanceled = YES;
        [self stopRecord];
    } else
#endif
    if (self.recorder.recording) {
        NSLog(@"cancel record...");
        self.recordCanceled = YES;
        [self stopRecord];
    } else if (self.qxqRecordPreparing) {
        // 2026-11-21 录音还在后台准备就取消：作废这次准备（后台准备好后会自行丢弃）
        self.qxqRecordToken++;
        self.qxqRecordPreparing = NO;
    }
}

- (void)onTouchDragExit:(id)sender {
    [self.recordView recordButtonDragOutside];
}

- (void)onTouchDragEnter:(id)sender {
    [self.recordView recordButtonDragInside];
}

- (void)onTouchUpInside:(id)sender {
    [self.recordView removeFromSuperview];
    [self recordEnd];
}

- (void)onTouchUpOutside:(id)sender {
    [self.recordView removeFromSuperview];
    [self recordCancel];
}

- (BOOL)canRecord {
    __block BOOL bCanRecord = YES;
    
    if ([[AVAudioSession sharedInstance]
         respondsToSelector:@selector(requestRecordPermission:)]) {
        [[AVAudioSession sharedInstance] requestRecordPermission:^(BOOL granted) {
            bCanRecord = granted;
            dispatch_async(dispatch_get_main_queue(), ^{
                bCanRecord = granted;
                if (granted) {
                    bCanRecord = YES;
                } else {
                    
                }
            });
        }];
    }
    
    return bCanRecord;
}

- (void)timerFired:(NSTimer*)timer {
    self.seconds = self.seconds + 1;
    int minute = self.seconds/60;
    int s = self.seconds%60;
    NSString *str = [NSString stringWithFormat:@"%02d:%02d", minute, s];
    NSLog(@"timer:%@", str);
    int countdown = 60 - self.seconds;
    if (countdown <= 10) {
        [self.recordView setCountdown:countdown];
    }
    if (countdown <= 0) {
        [self.recordView removeFromSuperview];
        [self recordEnd];
    } else {
        [self notifyTyping:1];
    }
}

- (void)updateMeter:(NSTimer*)timer {
    double voiceMeter = 0;
    if ([self.recorder isRecording]) {
        [self.recorder updateMeters];
        //获取音量的平均值  [recorder averagePowerForChannel:0];
        //音量的最大值  [recorder peakPowerForChannel:0];
        double lowPassResults = pow(10, (0.05 * [self.recorder peakPowerForChannel:0]));
        voiceMeter = lowPassResults;
    }
    [self.recordView setVoiceImage:voiceMeter];
}

-(void)recordEnd {
#ifdef WFC_PTT
    if(self.inputBarStatus == ChatInputBarPttStatus && [[[WFPttClient sharedClient] getTalkingConversation] isEqual:self.conversation]) {
        self.recordCanceled = YES;
        [self stopRecord];
    } else
#endif
    if (self.recorder.recording) {
        NSLog(@"stop record...");
        self.recordCanceled = NO;
        [self stopRecord];
    } else if (self.qxqRecordPreparing) {
        // 2026-11-21 录音还在后台准备就松手：作废这次准备。原来同步开始录音，这种快速点按会提示"录音时间太短了"，保持一致。
        self.qxqRecordToken++;
        self.qxqRecordPreparing = NO;
        [[[UIAlertView alloc] initWithTitle:(_isChinese?@"警告":@"Warn") message:(_isChinese?@"录音时间太短了":@"The recording time is too short") delegate:nil cancelButtonTitle:(_isChinese?@"确定":@"OK") otherButtonTitles:nil, nil] show];
    }
}

-(void)stopRecord {
#ifdef WFC_PTT
    if(self.inputBarStatus == ChatInputBarPttStatus) {
        [[WFPttClient sharedClient] releaseTalking:self.conversation];
    } else {
#endif
    [self.recorder stop];
    [self.recordingTimer invalidate];
    self.recordingTimer = nil;
    [self.updateMeterTimer invalidate];
    self.updateMeterTimer = nil;
    
    AVAudioSession *audioSession = [AVAudioSession sharedInstance];
    BOOL r = [audioSession setActive:NO error:nil];
    if (!r) {
        NSLog(@"deactivate audio session fail");
    }
#ifdef WFC_PTT
    }
#endif
}

- (void)resetInputBarStatue {
    if (self.inputBarStatus != ChatInputBarRecordStatus && self.inputBarStatus != ChatInputBarMuteStatus
#ifdef WFC_PTT
        && self.inputBarStatus != ChatInputBarPttStatus
#endif
        && self.inputBarStatus != ChatInputBarPublicStatus
        ) {
        self.inputBarStatus = ChatInputBarDefaultStatus;
    }
    for (WDCARPublicMenuButton *menuButton in self.menuButtons) {
        menuButton.expended = NO;
    }
}

- (void)onSwitchBtn:(id)sender {
#ifdef WFC_PTT
    if(sender == self.pttSwitchBtn) {
        if (self.inputBarStatus == ChatInputBarPttStatus) {
            self.inputBarStatus = ChatInputBarKeyboardStatus;
        } else {
            self.inputBarStatus = ChatInputBarPttStatus;
        }
    } else
#endif
    if (sender == self.voiceSwitchBtn) {
        if (self.inputBarStatus == ChatInputBarRecordStatus) {
            self.inputBarStatus = ChatInputBarKeyboardStatus;
        } else {
            self.inputBarStatus = ChatInputBarRecordStatus;
        }
    } else if(sender == self.emojSwitchBtn) {
        if (self.emojInput && self.inputBarStatus != ChatInputBarDefaultStatus) {
            self.inputBarStatus = ChatInputBarKeyboardStatus;
        } else {
            self.inputBarStatus = ChatInputBarEmojiStatus;
        }
    } else if (sender == self.pluginSwitchBtn) {
        if (self.pluginInput && self.inputBarStatus != ChatInputBarDefaultStatus) {
            self.inputBarStatus = ChatInputBarKeyboardStatus;
        } else {
            self.inputBarStatus = ChatInputBarPluginStatus;
        }
    } else if (sender == self.publicSwitchBtn) {
        if (self.inputBarStatus == ChatInputBarPublicStatus) {
            self.inputBarStatus = ChatInputBarDefaultStatus;
        } else {
            self.inputBarStatus = ChatInputBarPublicStatus;
        }
    }
}

- (void)setInputBarStatus:(ChatInputBarStatus)inputBarStatus {
    if (inputBarStatus == _inputBarStatus) {
        return;
    }
    if (_inputBarStatus == ChatInputBarMuteStatus) {
        [self.textInputView setUserInteractionEnabled:YES];
        [self.voiceInputBtn setEnabled:YES];
        [self.voiceSwitchBtn setEnabled:YES];
        [self.emojSwitchBtn setEnabled:YES];
        [self.pluginSwitchBtn setEnabled:YES];
    }
    
    _inputBarStatus = inputBarStatus;
    if (inputBarStatus != ChatInputBarPublicStatus && self.publicContainer) {
        self.inputContainer.hidden = NO;
        self.publicContainer.hidden = YES;
        [self.publicSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_menu"] forState:UIControlStateNormal];
    }
    self.muteLabel.hidden = YES;
    switch (inputBarStatus) {
        case ChatInputBarKeyboardStatus:
            self.voiceInput = NO;
            self.emojInput = NO;
            self.pluginInput = NO;
            self.textInput = YES;
            break;
        case ChatInputBarPluginStatus:
            self.voiceInput = NO;
            self.emojInput = NO;
            self.pluginInput = YES;
            self.textInput = NO;
            break;
        case ChatInputBarEmojiStatus:
            self.voiceInput = NO;
            self.emojInput = YES;
            self.pluginInput = NO;
            self.textInput = NO;
            break;
#ifdef WFC_PTT
        case ChatInputBarPttStatus:
            self.voiceInput = YES;
            self.emojInput = NO;
            self.pluginInput = NO;
            self.textInput = NO;
            break;
#endif
        case ChatInputBarRecordStatus:
            self.voiceInput = YES;
            self.emojInput = NO;
            self.pluginInput = NO;
            self.textInput = NO;
            break;
        case ChatInputBarPublicStatus:
            self.inputContainer.hidden = YES;
            self.publicContainer.hidden = NO;
            [self.publicSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_keyboard"] forState:UIControlStateNormal];
            [self.textInputView resignFirstResponder];
            break;
        case ChatInputBarDefaultStatus:
            self.voiceInput = NO;
            self.emojInput = NO;
            self.pluginInput = NO;
            self.textInput = YES;
            [self.textInputView resignFirstResponder];
            break;
        case ChatInputBarMuteStatus:
            self.voiceInput = NO;
            self.emojInput = NO;
            self.pluginInput = NO;
            self.textInput = NO;
            [self.textInputView setUserInteractionEnabled:NO];
            [self.textInputView resignFirstResponder];
            [self.voiceInputBtn setEnabled:NO];
            [self.voiceSwitchBtn setEnabled:NO];
            self.muteLabel.hidden = NO;
            self.muteLabel.text = self.muteText.length ? self.muteText : (_isChinese?@"禁言中":@"Muted");

#ifdef WFC_PTT
            [self.pttSwitchBtn setEnabled:NO];
#endif
            [self.emojSwitchBtn setEnabled:NO];
            [self.pluginSwitchBtn setEnabled:NO];
            break;
        default:
            break;
    }
    if (inputBarStatus != ChatInputBarKeyboardStatus) {
        if (self.textInputView.tintColor != [UIColor clearColor]) {
            self.textInputViewTintColor = self.textInputView.tintColor;
        }
        self.textInputView.tintColor = [UIColor clearColor];
        self.inputCoverView.hidden = NO;
    } else {
        self.textInputView.tintColor = self.textInputViewTintColor;
        self.inputCoverView.hidden = YES;
    }
}

- (void)setVoiceInput:(BOOL)voiceInput {
//    if (voiceInput) {
//        [SVProgressHUD setDefaultMaskType:SVProgressHUDMaskTypeNone];
//        [SVProgressHUD showInfoWithStatus:@"该功能即将上线！敬请期待！"];
//        return;
//    }
    _voiceInput = voiceInput;
    if (voiceInput) {
        [self.textInputView setHidden:YES];
        [self.voiceInputBtn setHidden:NO];
        if (self.textInputView.isFirstResponder) {
            [self.textInputView resignFirstResponder];
        }

#ifdef WFC_PTT
        if(self.inputBarStatus == ChatInputBarPttStatus) {
            [self.pttSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_keyboard"] forState:UIControlStateNormal];
            [self.voiceSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_voice1"] forState:UIControlStateNormal];
        } else {
            [self.pttSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_ptt"] forState:UIControlStateNormal];
#endif
            [self.voiceSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_keyboard"] forState:UIControlStateNormal];
            
#ifdef WFC_PTT
        }
        if(self.inputBarStatus == ChatInputBarPttStatus) {
            [self.voiceInputBtn setTitle:(_isChinese?@"按下 对讲":@"Push to talk")" forState:UIControlStateNormal];
        } else {
            [self.voiceInputBtn setTitle:(_isChinese?@"按下 说话":@"Hold to talk") forState:UIControlStateNormal];
        }
#endif
        CGFloat diff = 0;
        if (self.textInputView.frame.size.height != CHAT_INPUT_BAR_ICON_SIZE) {
            diff = self.textInputView.frame.size.height - CHAT_INPUT_BAR_ICON_SIZE;
        }
        if (self.tzboeuQuoteContainerView && !self.tzboeuQuoteContainerView.hidden) {
            self.tzboeuQuoteContainerView.hidden = YES;
            diff += self.tzboeuQuoteContainerView.frame.size.height + CHAT_INPUT_QUOTE_PADDING;
        }
        [self extendUp:-diff];
    } else {
        [self.textInputView setHidden:NO];
        self.tzboeuQuoteContainerView.hidden = NO;
        [self.voiceInputBtn setHidden:YES];
        [self.voiceSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_voice1"] forState:UIControlStateNormal];
#ifdef WFC_PTT
        [self.pttSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_ptt"] forState:UIControlStateNormal];
#endif
    }
}
#ifdef WFC_PTT
- (BOOL)isPttEnabled {
    return ![[FootChatIMService sharedWFCIMService] isConversationSilent:self.conversation] && [WFPttClient sharedClient].enablePtt;
}
#endif
- (void)setEmojInput:(BOOL)emojInput {
    _emojInput = emojInput;
    if (emojInput) {
        [self.textInputView setHidden:NO];
        self.tzboeuQuoteContainerView.hidden = NO;
        [self.voiceInputBtn setHidden:YES];
        self.textInputView.inputView = self.emojInputView;
        if (!self.textInputView.isFirstResponder) {
            [self.textInputView becomeFirstResponder];
        }
        [self.textInputView reloadInputViews];
        [self.emojSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_keyboard"] forState:UIControlStateNormal];
        if (self.textInputView.frame.size.height+self.tzboeuQuoteContainerView.frame.size.height > self.frame.size.height) {
            [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(self.textInputView.text.length, 0) replacementText:@""];
        }
    } else {
        [self.emojSwitchBtn setImage:[FootChatImage imageNamed:@"chat_input_bar_emoj1"] forState:UIControlStateNormal];
    }
}

- (void)setPluginInput:(BOOL)pluginInput {
    _pluginInput = pluginInput;
    if (pluginInput) {
        [self.textInputView setHidden:NO];
        self.tzboeuQuoteContainerView.hidden = NO;
        [self.voiceInputBtn setHidden:YES];
        self.textInputView.inputView = self.pluginInputView;
        if (!self.textInputView.isFirstResponder) {
            [self.textInputView becomeFirstResponder];
        }
        [self.textInputView reloadInputViews];
        self.tzboeuQuoteContainerView.hidden = NO;
        if (self.textInputView.frame.size.height+self.tzboeuQuoteContainerView.frame.size.height > self.frame.size.height) {
            [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(self.textInputView.text.length, 0) replacementText:@""];
        }
    }
}

- (void)setTextInput:(BOOL)textInput {
    _textInput = textInput;
    if (textInput) {
        [self.textInputView setHidden:NO];
        self.tzboeuQuoteContainerView.hidden = NO;
        [self.voiceInputBtn setHidden:YES];
        self.textInputView.inputView = nil;
        
        // 避免不必要的 reloadInputViews 调用
        if (self.textInputView.inputView == nil && _inputBarStatus == ChatInputBarKeyboardStatus) {
            [self.textInputView reloadInputViews];
        }
        
        // 避免 becomeFirstResponder 多次调用导致 UI 卡顿
        if (!self.textInputView.isFirstResponder) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.textInputView becomeFirstResponder];
            });
        }
        
        // 避免不必要的 textView:shouldChangeTextInRange: 调用
        CGFloat totalHeight = self.textInputView.frame.size.height + self.tzboeuQuoteContainerView.frame.size.height;
        if (totalHeight > self.frame.size.height && self.textInputView.text.length > 0) {
            [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(self.textInputView.text.length, 0) replacementText:@""];
        }

        
//        if (!self.textInputView.isFirstResponder && _inputBarStatus == ChatInputBarKeyboardStatus) {
//            [self.textInputView becomeFirstResponder];
//        }
//        if (_inputBarStatus == ChatInputBarKeyboardStatus) {
//            [self.textInputView reloadInputViews];
//        }
//        if (self.textInputView.frame.size.height+self.tzboeuQuoteContainerView.frame.size.height > self.frame.size.height) {
//            [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(self.textInputView.text.length, 0) replacementText:@""];
//        }
    }
    
}

- (void)resetTyping {
    self.lastTypingTime = 0;
}

- (void)notifyTyping:(FootChatTypingType)type {
    double now = [[NSDate date] timeIntervalSince1970];
    if (self.lastTypingTime + TYPING_INTERVAL < now) {
        if ([self.delegate respondsToSelector:@selector(onTyping:)]) {
            [self.delegate onTyping:type];
        }
        self.lastTypingTime = now;
    }
}
- (void)setDraft:(NSString *)draft {
    if (![FootChatIMService.sharedWFCIMService isEnableSyncDraft]) {
        self.textInputView.text = @"";
        return;
    }
    if (!draft || draft.length == 0) {
        self.mentionInfos = [[NSMutableArray alloc] init];
        self.quoteInfo = nil;
        [self updateQuoteView:NO showKeyboard:NO];
        self.textInputView.attributedText = [[NSAttributedString alloc] initWithString:@"" attributes:@{NSFontAttributeName : self.textInputView.font ?: [UIFont systemFontOfSize:16]}];
        return;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:[draft dataUsingEncoding:NSUTF8StringEncoding]
                                                               options:kNilOptions
                                                                 error:&__error];

    // 2026-11-11 草稿是用户输入的文字，内容恰好是 JSON 数组（如 [1]）时解析成功但不是字典，下标取值会崩，每次显示都崩。
    if (![dictionary isKindOfClass:[NSDictionary class]]) dictionary = nil;
    BOOL textDraft = YES;
    NSString *text = draft;
    NSMutableArray<WFCUMetionInfo *> *mentionInfos = [[NSMutableArray alloc] init];
    FootChatQuoteInfo *quoteInfo = nil;

    if (!__error) {
        if ([dictionary[@"mentions"] isKindOfClass:[NSArray class]]) {
            textDraft = NO;
            NSArray *mentions = dictionary[@"mentions"];
            [mentions enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                NSDictionary *dic = (NSDictionary *)obj;
                if (![dic isKindOfClass:[NSDictionary class]]) return; // 2026-11-11 元素格式不对时跳过这一项
                WFCUMetionInfo *mentionInfo = [[WFCUMetionInfo alloc] init];
                if(dic[@"uid"] || dic[@"isMentionAll"]) {
                    mentionInfo.target = dic[@"uid"];
                    mentionInfo.mentionType = [dic[@"isMentionAll"] boolValue] ? 2 : 1;
                    mentionInfo.range = NSMakeRange([dic[@"start"] integerValue], [dic[@"end"] integerValue]-[dic[@"start"] integerValue]);
                } else {
                    mentionInfo.target = dic[@"target"];
                    mentionInfo.mentionType = [dic[@"type"] intValue];
                    mentionInfo.range = NSMakeRange([dic[@"loc"] integerValue], [dic[@"len"] integerValue]);
                }
                [mentionInfos addObject:mentionInfo];
            }];
        }

        if ([dictionary[@"quote"] isKindOfClass:[NSDictionary class]] || [dictionary[@"quoteInfo"] isKindOfClass:[NSDictionary class]]) {
            textDraft = NO;
            quoteInfo = [[FootChatQuoteInfo alloc] init];
            if([dictionary[@"quoteInfo"] isKindOfClass:[NSDictionary class]])
                [quoteInfo decode:dictionary[@"quoteInfo"]];
            else if([dictionary[@"quote"] isKindOfClass:[NSDictionary class]])
                [quoteInfo decode:dictionary[@"quote"]];
        }

        if([dictionary[@"content"] isKindOfClass:[NSString class]]) {
            //兼容android与web端
            text = dictionary[@"content"];
        } else if([dictionary[@"text"] isKindOfClass:[NSString class]]) {
            text = dictionary[@"text"];
        }
    }

    //防止弹出@选项
    if ([text isEqualToString:@"@"]) {
        text = @"@ ";
    }

    self.mentionInfos = mentionInfos;
    if (quoteInfo) {
        self.quoteInfo = quoteInfo;
        [self updateQuoteView:NO showKeyboard:NO];
    }

    [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(0, 0) replacementText:text];
    NSMutableAttributedString *draftAttributedText = [[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName : self.textInputView.font ?: [UIFont systemFontOfSize:16]}];
    [WDCARFaceBoard replaceInlineStickerTokensInAttributedString:draftAttributedText font:self.textInputView.font ?: [UIFont systemFontOfSize:16]];
    self.textInputView.attributedText = draftAttributedText;
}

- (NSString *)draft {
    NSString *plainText = [WDCARFaceBoard plainTextFromAttributedEmotionString:self.textInputView.attributedText];
    if (self.mentionInfos.count || self.quoteInfo) {
        NSMutableDictionary *dataDict = [NSMutableDictionary dictionary];
        [dataDict setObject:plainText ?: @"" forKey:@"content"];
        if (self.mentionInfos.count) {
            NSMutableArray *mentions = [[NSMutableArray alloc] init];
            [self.mentionInfos enumerateObjectsUsingBlock:^(WFCUMetionInfo * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                NSMutableDictionary *dic = [[NSMutableDictionary alloc] init];
                [dic setObject:obj.target forKey:@"uid"];
                [dic setObject:obj.mentionType==2?@(YES):@(NO) forKey:@"isMentionAll"];
                [dic setObject:@(obj.range.location) forKey:@"start"];
                [dic setObject:@(obj.range.location+obj.range.length) forKey:@"end"];
                [mentions addObject:dic];
            }];
            [dataDict setObject:mentions forKey:@"mentions"];
        }
        if (self.quoteInfo) {
            NSDictionary *quoteDict = [self.quoteInfo encode];
            [dataDict setObject:quoteDict forKey:@"quoteInfo"];
        }
        
        NSData *data = [NSJSONSerialization dataWithJSONObject:dataDict
                                                                options:kNilOptions
                                                                  error:nil];
        return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    } else {
        return plainText;
    }
}

- (void)appendText:(NSString *)text {
    [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(self.textInputView.text.length, 0) replacementText:text];
    NSMutableAttributedString *appendAttributedText = [[NSMutableAttributedString alloc] initWithAttributedString:self.textInputView.attributedText ?: [[NSAttributedString alloc] initWithString:@""]];
    NSMutableAttributedString *insertText = [[NSMutableAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName : self.textInputView.font ?: [UIFont systemFontOfSize:16]}];
    [WDCARFaceBoard replaceInlineStickerTokensInAttributedString:insertText font:self.textInputView.font ?: [UIFont systemFontOfSize:16]];
    [appendAttributedText appendAttributedString:insertText];
    self.textInputView.attributedText = appendAttributedText;
}

- (NSString *)getDraftText:(NSString *)draft {
    if(!draft) {
        return nil;
    }
    NSError *__error = nil;
    NSDictionary *dictionary = [NSJSONSerialization JSONObjectWithData:[draft dataUsingEncoding:NSUTF8StringEncoding]
                                                               options:kNilOptions
                                                                 error:&__error];
    
    // 2026-11-11 草稿是用户输入的文字，内容恰好是 JSON 数组（如 [1]）时解析成功但不是字典，下标取值会崩，每次显示都崩。
    if (![dictionary isKindOfClass:[NSDictionary class]]) dictionary = nil;
    NSString *text = draft;
    if (!__error) {
        if([dictionary[@"content"] isKindOfClass:[NSString class]]) {
            //兼容android与web端
            text = dictionary[@"content"];
        } else if ([dictionary[@"text"] isKindOfClass:[NSString class]]) {
            text = dictionary[@"text"];
        }
    }
    return text;
}

- (UIView *)emojInputView {
    if (!_emojInputView) {
        _emojInputView = [[WDCARFaceBoard alloc] init];
        ((WDCARFaceBoard*)_emojInputView).delegate = self;
    }
    return _emojInputView;
}

- (UIView *)pluginInputView {
    if (!_pluginInputView) {
#if WFCU_SUPPORT_VOIP
        BOOL hasVoip = self.conversation.type == Single_Type || self.conversation.type == SecretChat_Type || (self.conversation.type == Group_Type && [Chat86AVEngineKit sharedEngineKit].supportMultiCall);
#else
        BOOL hasVoip = NO;
#endif
#ifdef WFC_PTT
        BOOL hasPtt = [WFPttClient sharedClient].enablePtt && (self.conversation.type == Single_Type || self.conversation.type == Group_Type);
#else
        BOOL hasPtt = NO;
#endif
        _pluginInputView = [[WDCARPluginBoardView alloc] initWithDelegate:self withVoip:hasVoip withPtt:hasPtt];
    }
    return _pluginInputView;
}

- (void)keyboardWillShow:(NSNotification *)notification {
    if (![self.textInputView isFirstResponder]) {
        return;
    }
    NSDictionary *userInfo = [notification userInfo];
    NSValue *value = [userInfo objectForKey:UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardRect = [value CGRectValue];
    int height = keyboardRect.size.height - [FootChatUIKitUtilities wf_safeDistanceBottom];
    self.keyboardHeight = keyboardRect.size.height - [FootChatUIKitUtilities wf_safeDistanceBottom];

    CGFloat duration = [[userInfo objectForKey:UIKeyboardAnimationDurationUserInfoKey] floatValue];
    [self updateInputPanelPositionWithDuration:duration];

    CGRect frame = CGRectMake(0, self.superview.bounds.size.height - self.bounds.size.height - height, self.superview.bounds.size.width, self.bounds.size.height);
    [self.delegate willChangeFrame:frame withDuration:duration keyboardShowing:YES];
    self.backupFrame = frame;
    [UIView animateWithDuration:duration animations:^{
        self.frame = frame;
        self.inputContainer.frame = CGRectMake(0, 0, frame.size.width, frame.size.height);
    }];
}

- (void)keyboardWillHide:(NSNotification *)notification {
    NSDictionary *userInfo = [notification userInfo];
    
    CGFloat duration = [[userInfo objectForKey:UIKeyboardAnimationDurationUserInfoKey] floatValue];
    CGRect frame = CGRectMake(0, self.superview.bounds.size.height - self.bounds.size.height, self.superview.bounds.size.width, self.bounds.size.height);
    [self.delegate willChangeFrame:frame withDuration:duration keyboardShowing:NO];
    self.backupFrame = frame;
    [UIView animateWithDuration:duration animations:^{
        self.frame = frame;
        self.inputContainer.frame = CGRectMake(0, 0, frame.size.width, frame.size.height);
    }];
    
    if(self.inputBarStatus == ChatInputBarKeyboardStatus || self.inputBarStatus == ChatInputBarPluginStatus || self.inputBarStatus == ChatInputBarEmojiStatus) {
        _inputBarStatus = ChatInputBarDefaultStatus;
    }
}

-(void)keyboardDidHide:(NSNotification *)notification{
    if ((self.emojInput || self.pluginInput || self.textInput) && self.inputBarStatus != ChatInputBarDefaultStatus && self.inputBarStatus != ChatInputBarPublicStatus) {
        [self.textInputView becomeFirstResponder];
    }
}

- (BOOL)appendMention:(NSString *)userId name:(NSString *)userName {
    if (self.conversation.type == Group_Type) {
        NSString *mentionText = [NSString stringWithFormat:@"@%@ ", userName];
        BOOL needDelay = NO;
        if(self.inputBarStatus == ChatInputBarDefaultStatus || self.inputBarStatus == ChatInputBarPluginStatus ||
#ifdef WFC_PTT
           self.inputBarStatus == ChatInputBarPttStatus ||
#endif
           self.inputBarStatus == ChatInputBarRecordStatus) {
            self.inputBarStatus = ChatInputBarKeyboardStatus;
            needDelay = YES;
        }
        if (needDelay) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self didMentionType:1 user:userId range:NSMakeRange(self.textInputView.selectedRange.location, mentionText.length) text:mentionText];
            });
        } else {
            [self didMentionType:1 user:userId range:NSMakeRange(self.textInputView.selectedRange.location, mentionText.length) text:mentionText];
        }
        
        return YES;
    } else {
        return NO;
    }
}
- (void)clearQuoteInfo {
    self.quoteInfo = nil;
}
- (void)onQuoteDelBtn:(id)sender {
    if (self.quoteInfo.messageUid) {
        [self clearQuoteInfo];
        [self updateQuoteView:YES showKeyboard:YES];
    }
}

- (void)updateQuoteView:(BOOL)updateFrame showKeyboard:(BOOL)showKeyboard {
    if (self.inputBarStatus == ChatInputBarMuteStatus) {
        return;
    }
    
    if (showKeyboard && (self.inputBarStatus == ChatInputBarDefaultStatus || self.inputBarStatus == ChatInputBarRecordStatus
#ifdef WFC_PTT
        || self.inputBarStatus == ChatInputBarPttStatus
#endif
                         )) {
        self.inputBarStatus = ChatInputBarKeyboardStatus;
    }
    
    if (self.quoteInfo.messageUid) {
        NSString *textContent = [NSString stringWithFormat:@"%@:%@", self.quoteInfo.userDisplayName, self.quoteInfo.messageDigest];
        
        CGFloat deleteBtnWidth = 10;
        CGRect textViewFrame = self.textInputView.frame;
        CGSize size = [FootChatUIKitUtilities getTextDrawingSize:textContent font:[UIFont systemFontOfSize:12] constrainedSize:CGSizeMake(textViewFrame.size.width-CHAT_INPUT_QUOTE_PADDING-CHAT_INPUT_QUOTE_PADDING-deleteBtnWidth-CHAT_INPUT_QUOTE_PADDING, 30)];
        size.height += 4;
        
        self.tzboeuQuoteLabel = [[UILabel alloc] initWithFrame:CGRectMake(CHAT_INPUT_QUOTE_PADDING, 0, textViewFrame.size.width-CHAT_INPUT_QUOTE_PADDING-CHAT_INPUT_QUOTE_PADDING-deleteBtnWidth, size.height)];
        self.tzboeuQuoteLabel.font = [UIFont systemFontOfSize:12];
        self.tzboeuQuoteLabel.textColor = [UIColor grayColor];
        self.tzboeuQuoteLabel.text = textContent;
        self.tzboeuQuoteLabel.numberOfLines = 0;
        self.quoteDeleteBtn = [[UIButton alloc] initWithFrame:CGRectMake(textViewFrame.size.width-deleteBtnWidth-CHAT_INPUT_QUOTE_PADDING, (size.height-deleteBtnWidth)/2, deleteBtnWidth, deleteBtnWidth)];
        [self.quoteDeleteBtn setTitle:@"x" forState:UIControlStateNormal];
        [self.quoteDeleteBtn addTarget:self action:@selector(onQuoteDelBtn:) forControlEvents:UIControlEventTouchUpInside];
        
        self.tzboeuQuoteContainerView = [[UIView alloc] initWithFrame:CGRectMake(textViewFrame.origin.x, textViewFrame.origin.y+textViewFrame.size.height+CHAT_INPUT_QUOTE_PADDING, textViewFrame.size.width, size.height)];
        self.tzboeuQuoteContainerView.backgroundColor = [UIColor colorWithRed:0.85 green:0.85 blue:0.85 alpha:1.f];
        
        [self.tzboeuQuoteContainerView addSubview:self.tzboeuQuoteLabel];
        [self.tzboeuQuoteContainerView addSubview:self.quoteDeleteBtn];
        [self addSubview:self.tzboeuQuoteContainerView];
        if (updateFrame) {
            [self extendUp:(size.height + CHAT_INPUT_QUOTE_PADDING)];
        }
    } else {
        CGFloat quoteHeight = self.tzboeuQuoteContainerView.frame.size.height;
        [self.tzboeuQuoteLabel removeFromSuperview];
        self.tzboeuQuoteLabel = nil;
        [self.quoteDeleteBtn removeFromSuperview];
        self.quoteDeleteBtn = nil;
        [self.tzboeuQuoteContainerView removeFromSuperview];
        self.tzboeuQuoteContainerView = nil;
        if (updateFrame) {
            [self extendUp: -quoteHeight - CHAT_INPUT_QUOTE_PADDING];
        }
    }
}

- (BOOL)appendQuote:(FootChatMessage *)message {
    if (self.quoteInfo) {
        [self clearQuoteInfo];
        [self updateQuoteView:YES showKeyboard:YES];
    }
    self.quoteInfo = [[FootChatQuoteInfo alloc] initWithMessage:message];
    [self updateQuoteView:YES showKeyboard:YES];
    return self.quoteInfo != nil;
}

- (void)extendUp:(CGFloat)diff {
    CGRect baseFrame = self.frame;
    CGRect voiceFrame = self.voiceSwitchBtn.frame;
    CGRect emojFrame = self.emojSwitchBtn.frame;
    CGRect extendFrame = self.pluginSwitchBtn.frame;
#ifdef WFC_PTT
    CGRect pttFrame = self.pttSwitchBtn.frame;
#endif
    
    baseFrame.size.height += diff;
    baseFrame.origin.y -= diff;
    
    voiceFrame.origin.y += diff;
    emojFrame.origin.y += diff;
    extendFrame.origin.y += diff;
#ifdef WFC_PTT
    pttFrame.origin.y += diff;
#endif
    
    [UIView animateWithDuration:0.5 animations:^{
        self.frame = baseFrame;
        self.inputContainer.frame = CGRectMake(0, 0, baseFrame.size.width, baseFrame.size.height);
        self.voiceSwitchBtn.frame = voiceFrame;
        self.emojSwitchBtn.frame = emojFrame;
        self.pluginSwitchBtn.frame = extendFrame;
#ifdef WFC_PTT
        self.pttSwitchBtn.frame = pttFrame;
#endif
    }];
    [self.delegate willChangeFrame:baseFrame withDuration:0.5 keyboardShowing:YES];
}

- (void)paste:(id)sender {
    [self.textInputView paste:sender];
}

#pragma mark - AVAudioRecorderDelegate
- (void)audioRecorderDidFinishRecording:(AVAudioRecorder *)recorder successfully:(BOOL)flag {
    NSLog(@"record finish:%d", flag);
    if (!flag) {
        return;
    }
    if (self.recordCanceled) {
        return;
    }
    if (self.seconds < 1) {
        NSLog(@"record time too short");
        [[[UIAlertView alloc] initWithTitle:(_isChinese?@"警告":@"Warn") message:(_isChinese?@"录音时间太短了":@"The recording time is too short") delegate:nil cancelButtonTitle:(_isChinese?@"确定":@"OK") otherButtonTitles:nil, nil] show];
        
        return;
    }
    [self.delegate recordDidEnd:[recorder.url path] duration:self.seconds error:nil];
    [[NSFileManager defaultManager] removeItemAtURL:recorder.url error:nil];
}

#pragma mark - FaceBoardDelegate
- (void)didTouchEmoj:(NSString *)emojString {
    UIFont *font = [UIFont fontWithName:@"Heiti SC-Bold" size:16] ?: [UIFont systemFontOfSize:16];
    NSMutableAttributedString *attStr = [[NSMutableAttributedString alloc] initWithString:emojString attributes:@{NSFontAttributeName : font}];
    [attStr addAttribute:(__bridge NSString*)kCTFontAttributeName value:(id)CFBridgingRelease(CTFontCreateWithName((CFStringRef)font.fontName,
                                                                                                                   16,
                                                                                                                   NULL)) range:NSMakeRange(0, attStr.length)];
    [WDCARFaceBoard replaceInlineStickerTokensInAttributedString:attStr font:font];
    
    NSInteger cursorPosition;
    if (self.textInputView.selectedTextRange) {
        cursorPosition = self.textInputView.selectedRange.location ;
    } else {
        cursorPosition = 0;
    }
    //获取光标位置
    if(cursorPosition> self.textInputView.textStorage.length)
        cursorPosition = self.textInputView.textStorage.length;
    [self.textInputView.textStorage insertAttributedString:attStr  atIndex:cursorPosition];
    
    NSRange range;
    range.location = cursorPosition + attStr.length;
    range.length = 0;
    
    self.textInputView.selectedRange = range;
}

- (void)didTouchBackEmoj {
    [self.textInputView deleteBackward];
}

- (void)didTouchSendEmoj {
    [self sendAndCleanTextView];
}

- (void)sendAndCleanTextView {
    NSString *plainText = [WDCARFaceBoard plainTextFromAttributedEmotionString:self.textInputView.attributedText];
    if (![FootChatTextMessageContent isTextWithinSendLimit:plainText]) {
        [self.parentView makeToast:(_isChinese ? @"文本消息最多500个字符" : @"Text messages can contain up to 500 characters.") duration:2 position:CSToastPositionCenter];
        return;
    }
    if(self.saveDraftTimer) {
        [self.saveDraftTimer invalidate];
        self.saveDraftTimer = nil;
    }
    
    [self.delegate didTouchSend:plainText withMentionInfos:self.mentionInfos withQuoteInfo:self.quoteInfo];
    self.textInputView.text = nil;
    [self clearQuoteInfo];
    [self updateQuoteView:NO showKeyboard:YES];
    [self.mentionInfos removeAllObjects];
    [self changeTextViewHeight:32 needUpdateText:NO updateRange:NSMakeRange(0, 0)];
}


- (void)didSelectedSticker:(NSString *)stickerPath {
    if ([self.delegate respondsToSelector:@selector(didSelectSticker:)]) {
        [self.delegate didSelectSticker:stickerPath];
    }
}

- (void)isUpView:(BOOL)up {
    self.isRaised = up;
    self.extraOffset = self.isRaised ? 200 : 0;
    
//    [self updateInputPanelPositionWithDuration:0.25];
    
}

- (void)updateInputPanelPositionWithDuration:(CGFloat)duration {
    CGFloat totalOffset = self.keyboardHeight + self.extraOffset;
    CGRect frame = CGRectMake(0,
                              self.superview.bounds.size.height - self.bounds.size.height - totalOffset,
                              self.superview.bounds.size.width,
                              self.bounds.size.height);
    [UIView animateWithDuration:duration animations:^{
        self.frame = frame;
        self.inputContainer.frame = CGRectMake(0, 0, frame.size.width, frame.size.height);
    }];
}


#pragma mark - UITextViewDelegate
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    if (_isLineFeed) { // 这个因果条件 0510 新增   用于筛选主动换行的问题
        
    }else {
        if ([text isEqualToString:@"\n"]) { //判断输入的字是否是回车，即按下return
            [self sendAndCleanTextView];
            return NO;
        }
    }
    _isLineFeed = NO;
    
    BOOL needUpdateText = NO;
    if(self.conversation.type == Group_Type) {
        if ([text isEqualToString:@"@"]) {
            // @ 选择@的联系人
            NSMutableArray *disabledUser = [[NSMutableArray alloc] init];
            [disabledUser addObject:[FootChatNetworkService sharedInstance].userId];
            NSMutableArray *candidateUser = [[NSMutableArray alloc] init];
            NSArray<FootChatGroupMember *> *members = [[FootChatGroupStore sharedManager] getGroupMembers:self.conversation.target];
            for (FootChatGroupMember *member in members) {
                if ([member.memberId isEqualToString:[FootChatNetworkService sharedInstance].userId]) {
                    continue;
                }
                [candidateUser addObject:member.memberId];
            }

            __weak typeof(self)ws = self;
            FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:self.conversation.target refresh:NO];
            FootChatGroupMember *member = [[FootChatGroupStore sharedManager] getGroupMember:self.conversation.target memberId:[FootChatNetworkService sharedInstance].userId];

            void (^selectResult)(NSArray<NSString *> *) = ^(NSArray<NSString *> *contacts) {
                if (contacts.count == 1) {
                    FootChatUserInfo *userInfo = [[FootChatUserStore sharedManager] getUserInfo:[contacts objectAtIndex:0] inGroup:self.conversation.target];
                    NSString *name = userInfo.displayName;
                    // Local screen uses remark first; fallback stays groupAlias > displayName.
                    if (userInfo.alias.length) {
                        name = userInfo.alias;
                    } else if (userInfo.groupAlias.length) {
                        name = userInfo.groupAlias;
                    } else if (userInfo.displayName.length == 0 && userInfo.userId.length) {
                        name = userInfo.userId;
                    }
                    
                    NSString *text = [NSString stringWithFormat:@"@%@ ", name];
                    [ws didMentionType:1 user:[contacts objectAtIndex:0] range:NSMakeRange(range.location, text.length) text:text];
                } else {
                    [ws didCancelMentionAtRange:range];
                }
            };

            void (^cancelSelect)(void) = ^{
                [ws didCancelMentionAtRange:range];
            };

            Class contactListClass = NSClassFromString(@"FRSDAContactListVC");
            if (!contactListClass) {
                contactListClass = NSClassFromString(@"FootChatContactsVC");
            }

            UIViewController *pvc = nil;
            if (contactListClass) {
                pvc = [[contactListClass alloc] init];
                [pvc setValue:@(YES) forKey:@"selectContact"];
                [pvc setValue:@(NO) forKey:@"multiSelect"];
                [pvc setValue:disabledUser forKey:@"disableUsers"];
                [pvc setValue:candidateUser forKey:@"candidateUsers"];
                [pvc setValue:@(YES) forKey:@"withoutCheckBox"];
                [pvc setValue:self.conversation.target forKey:@"groupId"];
                [pvc setValue:[selectResult copy] forKey:@"selectResult"];
                [pvc setValue:[cancelSelect copy] forKey:@"cancelSelect"];
                [pvc setValue:@(YES) forKey:@"disableUsersSelected"];

                if ([groupInfo.owner isEqualToString:[FootChatNetworkService sharedInstance].userId] || member.type == Member_Type_Manager) {
                    void (^mentionAll)(void) = ^{
                        NSString *text = (self->_isChinese?@"@所有人":@"@All");
                        [ws didMentionType:2 user:@"" range:NSMakeRange(range.location, text.length) text:text];
                    };
                    [pvc setValue:@(YES) forKey:@"showMentionAll"];
                    [pvc setValue:[mentionAll copy] forKey:@"mentionAll"];
                }
            } else {
                FootChatSeletedUserVC *selectedUserVC = [[FootChatSeletedUserVC alloc] init];
                selectedUserVC.disableUserIds = disabledUser;
                selectedUserVC.candidateUsers = candidateUser;
                selectedUserVC.groupId = self.conversation.target;
                selectedUserVC.selectResult = selectResult;
                pvc = selectedUserVC;
            }

            UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
            [[self.delegate requireNavi] presentViewController:navi animated:YES completion:nil];
            return NO;
        }
        
        if (text.length == 0) {
            WFCUMetionInfo *deletedMention;
            for (WFCUMetionInfo *mentionInfo in self.mentionInfos) {
                if ((mentionInfo.range.location >= range.location && mentionInfo.range.location < range.location + range.length) ||
                    (range.location >= mentionInfo.range.location && range.location < mentionInfo.range.location + mentionInfo.range.length)) {
                    deletedMention = mentionInfo;
                }
            }
            
            if (deletedMention) {
                range = deletedMention.range;
                [self.mentionInfos removeObject:deletedMention];
                needUpdateText = YES;
            }
        } else {
            if(self.textInputView.text.length) {
                for (WFCUMetionInfo *mentionInfo in self.mentionInfos) {
                    if (range.location <= mentionInfo.range.location) {
                        mentionInfo.range = NSMakeRange(mentionInfo.range.location - range.length + text.length, mentionInfo.range.length);
                    }
                }
            }
        }
        
    }
    
  NSString *oldStr = textView.text ?: @"";
  // 系统传入的 range 偶尔会超出当前文字长度（上面插入 / 删除 @ 后文字已变、输入法组字中等），
  // 直接替换会闪退（Rustrak QXQ-IOS-1-11，这一行）。越界时按文字末尾处理，只用来计算高度。
  NSRange safeRange = range;
  if (safeRange.location > oldStr.length) safeRange = NSMakeRange(oldStr.length, 0);
  if (NSMaxRange(safeRange) > oldStr.length) safeRange.length = oldStr.length - safeRange.location;
  NSString *newStr = [oldStr stringByReplacingCharactersInRange:safeRange withString:text ?: @""];
  CGFloat textAreaWidth = textView.frame.size.width - 2 * textView.textContainer.lineFragmentPadding;
  CGSize size = [FootChatUIKitUtilities getTextDrawingSize:newStr font:[UIFont systemFontOfSize:16] constrainedSize:CGSizeMake(textAreaWidth, 1000)];
  
    [self changeTextViewHeight:size.height needUpdateText:needUpdateText updateRange:safeRange];
  
    return YES;
}
- (void)changeTextViewHeight:(CGFloat)height needUpdateText:(BOOL)needUpdateText updateRange:(NSRange)range {
    CGRect tvFrame = self.textInputView.frame;
    CGRect baseFrame = self.frame;
    CGRect voiceFrame = self.voiceSwitchBtn.frame;
    CGRect emojFrame = self.emojSwitchBtn.frame;
    CGRect extendFrame = self.pluginSwitchBtn.frame;
#ifdef WFC_PTT
    CGRect pttFrame = self.pttSwitchBtn.frame;
#endif
    
    CGFloat diff = 0;
    CGFloat quoteHeight = 0;
    if (self.tzboeuQuoteContainerView) {
        quoteHeight = self.tzboeuQuoteContainerView.frame.size.height + CHAT_INPUT_QUOTE_PADDING;
    }
    if (height <= 32.f) {
        tvFrame.size.height = 32.f;
        diff = (48.f - baseFrame.size.height + quoteHeight);
        baseFrame.size.height = 48.f;
    } else if (height > 32.f && height < 50.f) {
        tvFrame.size.height = 50.f;
        diff = (66.f - baseFrame.size.height + quoteHeight);
        baseFrame.size.height = 66.f;
    } else {
        tvFrame.size.height = 65.f;
        diff = (81.f - baseFrame.size.height + quoteHeight);
        baseFrame.size.height = 81.f;
    }
    if (self.tzboeuQuoteContainerView) {
        baseFrame.size.height += quoteHeight;
        CGRect quoteFrame = self.tzboeuQuoteContainerView.frame;
        quoteFrame.origin.y = tvFrame.origin.y + tvFrame.size.height + CHAT_INPUT_QUOTE_PADDING;
        self.tzboeuQuoteContainerView.frame = quoteFrame;
    }
    
    baseFrame.origin.y -= diff;
    voiceFrame.origin.y += diff;
    emojFrame.origin.y += diff;
    extendFrame.origin.y += diff;
#ifdef WFC_PTT
    pttFrame.origin.y += diff;
#endif
    
    float duration = 0.5f;
    [self.delegate willChangeFrame:baseFrame withDuration:duration keyboardShowing:YES];
    self.backupFrame = baseFrame;
    __weak typeof(self)ws = self;
    [UIView animateWithDuration:duration animations:^{
        ws.textInputView.frame = tvFrame;
        ws.inputCoverView.frame = ws.textInputView.bounds;
        self.frame = baseFrame;
        self.inputContainer.frame = CGRectMake(0, 0, baseFrame.size.width, baseFrame.size.height);
        self.voiceSwitchBtn.frame = voiceFrame;
        self.emojSwitchBtn.frame = emojFrame;
        self.pluginSwitchBtn.frame = extendFrame;
#ifdef WFC_PTT
        self.pttSwitchBtn.frame = pttFrame;
#endif
        if(needUpdateText) {
            // 动画结束时文字可能已再次变化，越界就不替换（避免同类闪退）
            NSUInteger len = ws.textInputView.textStorage.length;
            if (range.location <= len && NSMaxRange(range) <= len) {
                [ws.textInputView.textStorage replaceCharactersInRange:range withString:@" "];
            }
        }
    }];
}

- (void)textViewDidLineFeed:(WDCARTextView *)textView {
    if (self.textInputView == textView) {
        _isLineFeed = YES;
        NSInteger cursorPosition;
        if (self.textInputView.selectedTextRange) {
            cursorPosition = self.textInputView.selectedRange.location ;
        } else {
            cursorPosition = 0;
        }
        //获取光标位置
        if (cursorPosition > self.textInputView.textStorage.length) {
            cursorPosition = self.textInputView.textStorage.length;
        }
//        NSAttributedString *str = [[NSAttributedString alloc] initWithString:@"\n"];
//        [self.textInputView.textStorage insertAttributedString:str atIndex:cursorPosition];
        NSMutableString *str = [NSMutableString stringWithString:self.textInputView.text];
        [str insertString:@"\n" atIndex:cursorPosition];
        self.textInputView.text = str;
        
        NSRange range;
//        range.location = self.textInputView.selectedRange.location + str.length;
        range.location = cursorPosition + 1;
        range.length = 0;

        self.textInputView.selectedRange = range;
        
        [self textView:self.textInputView shouldChangeTextInRange:range replacementText:@"\n"];
//        [self changeTextViewHeight:_textInputView.frame.size.height + 6.0 needUpdateText:YES updateRange:range];
        return;
    }
}
- (void)textViewDidChangeSelection:(UITextView *)textView {
//    NSLog(@"Jian=====7=%ld===%ld",textView.selectedRange.length, textView.selectedRange.location);
    _cursorPosition = textView.selectedRange.location;
    if (self.textInputView == textView && self.conversation.type == Group_Type) {
        NSRange range = textView.selectedRange;
        for (WFCUMetionInfo *mention in self.mentionInfos) {
            if (range.location > mention.range.location && range.location < mention.range.location + mention.range.length) {
                if (range.length == 0) {
                    if(range.location == mention.range.location + mention.range.length - 1) {
                        range.location = mention.range.location;
                    } else {
                        range = NSMakeRange(mention.range.location + mention.range.length, 0);
                    }
                } else {
                    long length = range.length - (mention.range.location + mention.range.length) + range.location;
                    if (length < 0) {
                        length = 0;
                    }
                    range = NSMakeRange(mention.range.location + mention.range.length, length);
                }
                
                textView.selectedRange = range;
                break;
            }
        }
    }
}

- (void)textViewDidChange:(UITextView *)textView {
    if (textView.text.length > 0) {
        [self notifyTyping:0];
    }
    
    if(self.saveDraftTimer) {
        [self.saveDraftTimer invalidate];
        self.saveDraftTimer = nil;
    }
    if ([FootChatIMService.sharedWFCIMService isEnableSyncDraft]) {
        if([self.delegate respondsToSelector:@selector(needSaveDraft)]) {
            __weak typeof(self)ws = self;
            if (@available(iOS 10.0, *)) {
                self.saveDraftTimer = [NSTimer scheduledTimerWithTimeInterval:3 repeats:NO block:^(NSTimer * _Nonnull timer) {
                    [ws.delegate needSaveDraft];
                }];
            } else {
                // Fallback on earlier versions
            }
        }
    }
}

- (BOOL)textViewShouldBeginEditing:(UITextView *)textView {
    if (self.inputBarStatus == ChatInputBarDefaultStatus) {
        self.inputBarStatus = ChatInputBarKeyboardStatus;
    }
    return YES;
}

- (BOOL)textViewShouldEndEditing:(UITextView *)textView {
    return YES;
}

- (BOOL)isGroupManager {
    if (self.conversation.type != Group_Type) {
        return NO;
    }
    __block BOOL isManager = NO;
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSArray<FootChatGroupMember *> *groupMembers = [[FootChatGroupStore sharedManager] getGroupMembers:_conversation.target];
    [groupMembers enumerateObjectsUsingBlock:^(FootChatGroupMember * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if ([obj.memberId isEqualToString:userId]) {
            if (obj.type == Member_Type_Owner || obj.type == Member_Type_Manager) {
                isManager = YES;
            }
            *stop = YES;
        }
    }];
    return isManager;
}

- (NSString *)mediaExtraForCaption:(NSString *)caption {
    NSMutableDictionary *extra = [[NSMutableDictionary alloc] init];
    if (caption.length > 0) {
        extra[@"extMsg"] = caption;
    }

    if (self.quoteInfo.messageUid != 0) {
        NSMutableDictionary *ref = [[NSMutableDictionary alloc] init];
        ref[@"messageUid"] = [NSString stringWithFormat:@"%lld", self.quoteInfo.messageUid];
        if (self.quoteInfo.userId.length > 0) {
            ref[@"userId"] = self.quoteInfo.userId;
        }
        if (self.quoteInfo.userDisplayName.length > 0) {
            ref[@"userDisplayName"] = self.quoteInfo.userDisplayName;
        }
        if (self.quoteInfo.messageDigest.length > 0) {
            ref[@"messageDigest"] = self.quoteInfo.messageDigest;
        }
        extra[@"ref"] = ref;
    }

    if (extra.count == 0) {
        return nil;
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:extra
                                                   options:0
                                                     error:nil];
    if (!data) {
        return nil;
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

- (void)clearQuoteAfterMediaSendIfNeeded {
    if (self.quoteInfo.messageUid == 0) {
        return;
    }
    [self clearQuoteInfo];
    [self updateQuoteView:YES showKeyboard:NO];
}

- (void)presentCaptionComposerWithAssets:(NSArray<PHAsset *> *)assets
                             isFullImage:(BOOL)isFullImage
                                 attempt:(NSUInteger)attempt {
    if (assets.count == 0) {
        return;
    }

    UINavigationController *navigationController = [self.delegate requireNavi];
    UIViewController *presented = navigationController.presentedViewController;
    NSString *presentedClassName = presented ? NSStringFromClass(presented.class) : @"";
    BOOL photoPickerIsClosing = presented &&
        ([presentedClassName containsString:@"ZL"] || presented.isBeingDismissed);
    if (photoPickerIsClosing && attempt < 12) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf presentCaptionComposerWithAssets:assets isFullImage:isFullImage attempt:attempt + 1];
        });
        return;
    }

    UIViewController *host = navigationController;
    while (host.presentedViewController && !host.presentedViewController.isBeingDismissed) {
        host = host.presentedViewController;
    }

    __weak typeof(self) weakSelf = self;
    WDCARMediaCaptionViewController *composer =
        [[WDCARMediaCaptionViewController alloc] initWithAssets:assets
                                                     fullImage:isFullImage
                                                       chinese:_isChinese
                                                     sendBlock:^(NSArray<PHAsset *> *selectedAssets,
                                                                 BOOL fullImage,
                                                                 NSString *caption) {
        NSString *extra = [weakSelf mediaExtraForCaption:caption];
        // 2026-11-22 交给后台队列：立即出现"发送中"气泡，逐个压缩发送，不再弹"处理中..."挡住页面，离开页面也不影响。
        // 原来的 recursiveHandle:isFullImage:extra: 保留未删，不再从这里调用。
        id<WDCARChatInputBarDelegate> delegate = weakSelf.delegate;
        NSArray<NSString *> *toUsers = [delegate respondsToSelector:@selector(mediaSendToUsers)] ? [delegate mediaSendToUsers] : nil;
        [[QXQMediaSendQueue sharedQueue] enqueueAssets:selectedAssets
                                          conversation:weakSelf.conversation
                                               toUsers:toUsers
                                             fullImage:fullImage
                                                 extra:extra];
        [weakSelf clearQuoteAfterMediaSendIfNeeded];
    }];
    [host presentViewController:composer animated:YES completion:nil];
}

#pragma mark - PluginBoardViewDelegate
- (void)onItemClicked:(NSUInteger)itemTag {
    if (itemTag == 4) { // 视频
        if (_conversation.type == Group_Type) { // 群聊的视频只允许群主和管理员发起
            if (![self isGroupManager]) {
                [self.parentView makeToast:(_isChinese ? @"你无权限发起通话" : @"You don't have permission to initiate a call.") duration:1.0 position:CSToastPositionCenter];
                return;
            }
        }
    }
    UINavigationController *navi = [self.delegate requireNavi];
  
    __weak typeof(self)weakself = self;
    self.inputBarStatus = ChatInputBarDefaultStatus;
    if (itemTag == 1) {
        [ZLPhotoConfiguration default].allowSelectImage = YES;
        [ZLPhotoConfiguration default].allowSelectVideo = YES;
        [ZLPhotoConfiguration default].maxSelectCount = 9;
        [ZLPhotoConfiguration default].maxVideoSelectCount = 9;
        [ZLPhotoConfiguration default].allowMixSelect = YES;
        [ZLPhotoConfiguration default].allowTakePhotoInLibrary = YES;
//        [ZLPhotoConfiguration default].alwaysRequestOriginal = YES;
        [ZLPhotoConfiguration default].allowSelectOriginal = YES;
        //视频最大时长，默认是5分钟，可以更改为更大
        [ZLPhotoConfiguration default].maxSelectVideoDuration = 300;
        [ZLPhotoConfiguration default].maxEditVideoTime = 300;
//        [ZLPhotoConfiguration default].cameraConfiguration.sessionPreset = CaptureSessionPresetVga640x480;
        [ZLPhotoConfiguration default].cameraConfiguration.sessionPreset = CaptureSessionPresetHd1280x720; // 0229更新
        [ZLPhotoConfiguration default].cameraConfiguration.videoExportType = VideoExportTypeMp4;
        // 相册、图片  视频视频上传
        ZLPhotoPreviewSheet *ps = [[ZLPhotoPreviewSheet alloc] initWithSelectedAssets:@[]];
        ps.selectImageBlock = ^(NSArray<ZLResultModel *> *models, BOOL isOriginal) {
            NSMutableArray *photos = [[NSMutableArray alloc] init];
            [models enumerateObjectsUsingBlock:^(ZLResultModel * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
                [photos addObject:obj.asset];
            }];
            // 先进入媒体预览和备注编辑，确认后再上传图片/视频。
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakself presentCaptionComposerWithAssets:photos isFullImage:isOriginal attempt:0];
            });
        };
        [ps showPhotoLibraryWithSender:[self.delegate requireNavi]];
    } else if(itemTag == 2) {
#if TARGET_IPHONE_SIMULATOR
        [self makeToast:(_isChinese?@"模拟器不支持相机":@"The emulator does not support cameras") duration:1 position:CSToastPositionCenter];
        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.delegate = self;
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        [navi presentViewController:picker animated:YES completion:nil];
#else
        [self checkAndAlertCameraAccessRight];
        
        [ZLPhotoConfiguration default].allowEditVideo = YES;
        ZLCustomCamera *cc = [[ZLCustomCamera alloc] init];
        cc.takeDoneBlock = ^(UIImage * _Nullable image, NSURL * _Nullable url) {
            NSLog(@"select the image");
            NSString *mediaExtra = [weakself mediaExtraForCaption:nil];
            if (image) {
                if (mediaExtra.length > 0 &&
                    [weakself.delegate respondsToSelector:@selector(imageDidCapture:fullImage:extra:)]) {
                    [weakself.delegate imageDidCapture:image fullImage:NO extra:mediaExtra];
                } else {
                    [weakself.delegate imageDidCapture:image fullImage:NO];
                }
            } else {
                // 2026-11-11 拍摄视频超过 200MB 不发送。
                if (QXQFileSizeAtPath(url.path) > QXQMaxVideoUploadBytes) {
                    [weakself makeToast:([FootChatIMService.main isChinese] ? @"视频超过 200MB，无法发送" : @"Video exceeds 200MB and cannot be sent") duration:2 position:CSToastPositionCenter];
                    [weakself clearQuoteAfterMediaSendIfNeeded];
                    return;
                }
                NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:weakself.conversation mediaType:Media_Type_VIDEO];
                NSString *desFileName = [cacheDir stringByAppendingPathComponent:[url lastPathComponent]];
                // 2026-11-11 原来先整份读进内存再写回，大视频在主线程卡顿、内存冲高；改为文件拷贝（同一磁盘为 APFS 克隆，几乎瞬间完成）。
                [[NSFileManager defaultManager] removeItemAtPath:desFileName error:nil];
                [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:desFileName error:nil];
                
                UIImage *thumb = [weakself getVideoThumbnailWithUrl:url second:1];
                
                AVURLAsset * asset = [AVURLAsset assetWithURL:url];
                CMTime   time = [asset duration];
                int seconds = ceil(time.value/time.timescale);
                
                if (mediaExtra.length > 0 &&
                    [weakself.delegate respondsToSelector:@selector(videoDidCapture:thumbnail:duration:extra:)]) {
                    [weakself.delegate videoDidCapture:desFileName
                                             thumbnail:thumb
                                              duration:seconds
                                                 extra:mediaExtra];
                } else {
                    [weakself.delegate videoDidCapture:desFileName thumbnail:thumb duration:seconds];
                }
            }
            [weakself clearQuoteAfterMediaSendIfNeeded];
        };
        [[self.delegate requireNavi] showDetailViewController:cc sender:nil];
        [self notifyTyping:2];
#endif
    } else if(itemTag == 3){
        WDCARLocationViewController *vc = [[WDCARLocationViewController alloc] initWithDelegate:self];
        
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        [navi presentViewController:nav animated:YES completion:nil];
        [self notifyTyping:3];
        return;
    } else if(itemTag == 4) {
#if WFCU_SUPPORT_VOIP
        UIActionSheet *actionSheet =
        [[UIActionSheet alloc] initWithTitle:nil
                                    delegate:self
                           cancelButtonTitle:(_isChinese?@"取消":@"Cancel")
                      destructiveButtonTitle:(_isChinese?@"视频":@"Video")
                           otherButtonTitles:(_isChinese?@"音频":@"Audio"), nil];
        [actionSheet showInView:self.parentView];
#endif
    } else if(itemTag == 5) {
        NSArray*documentTypes =@[
                @"public.content",
                @"public.data",
                @"com.microsoft.powerpoint.ppt",
                @"com.microsoft.word.doc",
                @"com.microsoft.excel.xls",
                @"com.microsoft.powerpoint.pptx",
                @"com.microsoft.word.docx",
                @"com.microsoft.excel.xlsx",
                @"public.avi",
                @"public.3gpp",
                @"public.mpeg-4",
                @"com.compuserve.gif",
                @"public.jpeg",
                @"public.png",
                @"public.plain-text",
                @"com.adobe.pdf"
                ];

        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:documentTypes inMode:UIDocumentPickerModeOpen];
        picker.delegate = self;
        
        if (@available(iOS 11.0, *)) {
            picker.allowsMultipleSelection = YES;
        }
        
        picker.modalPresentationStyle = UIModalPresentationFullScreen;
        [navi presentViewController:picker animated:YES completion:nil];
        
        [self notifyTyping:4];
        
    } else if(itemTag == 6) {
        
        if (_delegate) {
            [_delegate didClickCard];
        }
        return;
        
/* dead code after return - FootChatContactListVC removed
        FootChatSeletedUserVC *pvc2 = [[FootChatSeletedUserVC alloc] init];
        pvc.selectContact = YES;
        pvc.multiSelect = NO;
        
        pvc.withoutCheckBox = YES;
        
        __weak typeof(self)ws = self;
        
        pvc.selectResult = ^(NSArray<NSString *> *contacts) {
            if (contacts.count == 1) {
                FootChatCardMessageContent *card = [FootChatCardMessageContent cardWithTarget:contacts[0] type:CardType_User from:[FootChatNetworkService sharedInstance].userId];
                
                FCNUOEYShareCardsPopView *popView = [[FCNUOEYShareCardsPopView alloc] init];
                [popView setCardsBlock:^{
                    FootChatCardMessageContent *card = [FootChatCardMessageContent cardWithTarget:contacts[0] type:CardType_User from:[FootChatNetworkService sharedInstance].userId];
                    
                    [[FootChatIMService sharedWFCIMService] send:ws.conversation content:card success:^(long long messageUid, long long timestamp) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [[ws.delegate requireNavi] dismissViewControllerAnimated:YES completion:nil];
                        });
                    } error:^(int error_code) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [ws makeToast:(_isChinese?@"发送失败":@"Send failure") duration:1 position:CSToastPositionCenter];
                        });
                    }];
                }];
            }
        };
        
        pvc.cancelSelect = ^(void) {
            NSLog(@"canceled");
        };
        
        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:pvc];
        [[self.delegate requireNavi] presentViewController:navi animated:YES completion:nil];
    */
    } else if(itemTag == 7) {
#ifdef WFC_PTT
        FootChatPttViewController *vc = [[FootChatPttViewController alloc] init];
        vc.conversation = self.conversation;
        UINavigationController *navi = [[UINavigationController alloc] initWithRootViewController:vc];
        navi.modalPresentationStyle = UIModalPresentationFullScreen;
        [[self.delegate requireNavi] presentViewController:navi animated:YES completion:nil];
#endif
    }
}

- (void)checkAndAlertCameraAccessRight {
    AVAuthorizationStatus authStatus =
    [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (authStatus == AVAuthorizationStatusDenied ||
        authStatus == AVAuthorizationStatusRestricted) {
        UIAlertView *alertView = [[UIAlertView alloc]
                                  initWithTitle:(_isChinese?@"拍照权限":@"Photo permission")
                                  message:(_isChinese?@"需要拍照权限，请在设置里打开":@"Photo permissions are required, please enable them in Settings")
                                  delegate:nil
                                  cancelButtonTitle:(_isChinese?@"确认":@"OK")
                                  otherButtonTitles:nil, nil];
        [alertView show];
    }
}

#define k_THUMBNAIL_IMG_WIDTH  120//缩略图及cell大小
#define k_FPS 1//一秒想取多少帧

//这本来是个异步调用，但写成这种方便大家看和复制来直接测试
- (UIImage*)getVideoThumbnailWithUrl:(NSURL*)videoUrl second:(CGFloat)second
{
    if (!videoUrl)
    {
        NSLog(@"WARNING:videoUrl为空");
        return nil;
    }
    AVURLAsset *urlSet = [AVURLAsset assetWithURL:videoUrl];
    AVAssetImageGenerator *imageGenerator = [AVAssetImageGenerator assetImageGeneratorWithAsset:urlSet];
    imageGenerator.appliesPreferredTrackTransform = YES;
    imageGenerator.apertureMode = AVAssetImageGeneratorApertureModeEncodedPixels;
    
    /*
     如果不需要获取缩略图，就设置为NO，如果需要获取缩略图，则maximumSize为获取的最大尺寸。
     以BBC为例，getThumbnail = NO时，打印宽高数据为：1920*1072。
     getThumbnail = YES时，maximumSize为100*100。打印宽高数据为：100*55.
     注：不乘[UIScreen mainScreen].scale，会发现缩略图在100*100很虚。
     */
    BOOL getThumbnail = YES; // 默认为YES  0229改为NO
    if (getThumbnail)
    {
        CGFloat width = [UIScreen mainScreen].scale * k_THUMBNAIL_IMG_WIDTH;
        imageGenerator.maximumSize =  CGSizeMake(width, width);
    }
    NSError *error = nil;
    CMTime time = CMTimeMake(second,k_FPS);
    CMTime actucalTime;
    CGImageRef cgImage = [imageGenerator copyCGImageAtTime:time actualTime:&actucalTime error:&error];
    if (error) {
        NSLog(@"ERROR:获取视频图片失败,%@",error.domain);
    }
    CMTimeShow(actucalTime);
    UIImage *image = [UIImage imageWithCGImage:cgImage];
    NSLog(@"imageWidth=%f,imageHeight=%f",image.size.width,image.size.height);
    CGImageRelease(cgImage);
    return image;
}

#pragma mark  UIDocumentDelegate 文件选择回调
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [controller dismissViewControllerAnimated:NO completion:nil];
    __block NSMutableArray *arr = [NSMutableArray array];

    [MBProgressHUD showHUDAddedTo:self.parentView animated:YES];
    [MBProgressHUD HUDForView:self.parentView].mode = MBProgressHUDModeDeterminate;
    [MBProgressHUD HUDForView:self.parentView].label.text = (_isChinese?@"处理中...":@"Processing");
    
    for (NSURL *url in urls) {
       //获取授权
       BOOL fileUrlAuthozied = [url startAccessingSecurityScopedResource];
       if(fileUrlAuthozied){
           //通过文件协调工具来得到新的文件地址，以此得到文件保护功能
           NSFileCoordinator *fileCoordinator = [[NSFileCoordinator alloc] init];
           NSError *error;
           
           [fileCoordinator coordinateReadingItemAtURL:url options:0 error:&error byAccessor:^(NSURL *newURL) {
               if (!error) {
                   NSData *fileData = [NSData dataWithContentsOfURL:newURL];
                   NSString *cacheDir = [[FootChatConfigManager globalManager] cachePathOf:self.conversation mediaType:Media_Type_FILE];
                   NSString *desFileName = [cacheDir stringByAppendingPathComponent:[newURL lastPathComponent]];
                   [fileData writeToFile:desFileName atomically:YES];
                   [arr addObject:desFileName];
               }
           }];
           
           [url stopAccessingSecurityScopedResource];

       }else{
           NSLog(@"授权失败");
       }
    }
    [MBProgressHUD hideHUDForView:self.parentView animated:YES];
    [self.delegate didSelectFiles:arr];
}

#pragma mark - UIImagePickerControllerDelegate<NSObject>
- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    NSString *mediaType = [info objectForKey:UIImagePickerControllerMediaType];
    NSString *mediaExtra = [self mediaExtraForCaption:nil];
    if ([mediaType isEqualToString:@"public.movie"]) {
        NSURL *videoURL = [info objectForKey:UIImagePickerControllerMediaURL];
        NSString *url = [videoURL absoluteString];
        url = [url stringByReplacingOccurrencesOfString:@"file:///private" withString:@""];
        //获取视频的thumbnail
        AVURLAsset *asset1 = [[AVURLAsset alloc] initWithURL:videoURL options:nil];
        AVAssetImageGenerator *generate1 = [[AVAssetImageGenerator alloc] initWithAsset:asset1];
        generate1.appliesPreferredTrackTransform = YES;
        NSError *err = NULL;
        CMTime time = CMTimeMake(1, 2);
        CGImageRef oneRef = [generate1 copyCGImageAtTime:time actualTime:NULL error:&err];
        UIImage *thumbnail = [[UIImage alloc] initWithCGImage:oneRef];
        if (oneRef) CGImageRelease(oneRef); // 2026-11-11 copy 出来的 CGImage 需手动释放，原来每发一个视频漏一帧
        thumbnail = [FootChatUtilities generateThumbnail:thumbnail withWidth:301 withHeight:301];
        
        AVURLAsset *avAsset = [AVURLAsset URLAssetWithURL:videoURL options:nil];
//        NSArray *compatiblePresets = [AVAssetExportSession exportPresetsCompatibleWithAsset:avAsset];
        
        NSString *CompressionVideoPaht = [FootChatUtilities getDocumentPathWithComponent:@"/VIDEO"];
        AVAssetExportSession *exportSession = [[AVAssetExportSession alloc] initWithAsset:avAsset presetName:@"AVAssetExportPreset960x540"];
        
        NSDateFormatter *formater = [[NSDateFormatter alloc] init];// 用时间, 给文件重新命名, 防止视频存储覆盖,
        
        [formater setDateFormat:@"yyyy-MM-dd_HH-mm-ss"];
        
        NSFileManager *manager = [NSFileManager defaultManager];
        
        BOOL isExists = [manager fileExistsAtPath:CompressionVideoPaht];
        if (!isExists) {
             [manager createDirectoryAtPath:CompressionVideoPaht withIntermediateDirectories:YES attributes:nil error:nil];
         }
//        
        NSString *resultPath = [CompressionVideoPaht stringByAppendingPathComponent:[NSString stringWithFormat:@"outputJFVideo-%@.mov", [formater stringFromDate:[NSDate date]]]];
        
        NSLog(@"resultPath = %@",resultPath);
        
        exportSession.outputURL = [NSURL fileURLWithPath:resultPath];
        
        exportSession.outputFileType = AVFileTypeMPEG4;
        
        exportSession.shouldOptimizeForNetworkUse = YES;
        
        // 0807注销
        MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:picker.view animated:YES];
        hud.label.text = (_isChinese?@"处理中...":@"Processing");
        [hud showAnimated:YES];
        
        __weak typeof(self)ws = self;
        [exportSession exportAsynchronouslyWithCompletionHandler:^(void){
             if (exportSession.status == AVAssetExportSessionStatusCompleted) {
                 // 原来把整个文件读进内存只为打印大小；改为取文件属性，并检查 200MB 上限。
                 if (QXQFileSizeAtPath(resultPath) > QXQMaxVideoUploadBytes) {
                     [[NSFileManager defaultManager] removeItemAtPath:resultPath error:nil];
                     dispatch_async(dispatch_get_main_queue(), ^{
                         [picker dismissViewControllerAnimated:YES completion:nil];
                         [ws.parentView makeToast:([FootChatIMService.main isChinese] ? @"视频超过 200MB，无法发送" : @"Video exceeds 200MB and cannot be sent") duration:2 position:CSToastPositionCenter];
                     });
                     return;
                 }
                 dispatch_async(dispatch_get_main_queue(), ^{
//                     [hud hideAnimated:YES];
                     [picker dismissViewControllerAnimated:YES completion:nil];
                     if (mediaExtra.length > 0 &&
                         [ws.delegate respondsToSelector:@selector(videoDidCapture:thumbnail:duration:extra:)]) {
                         [ws.delegate videoDidCapture:resultPath
                                           thumbnail:thumbnail
                                            duration:10
                                               extra:mediaExtra];
                     } else {
                         [ws.delegate videoDidCapture:resultPath thumbnail:thumbnail duration:10];
                     }
                 });
             } else {
                 dispatch_async(dispatch_get_main_queue(), ^{
//                     [hud hideAnimated:YES];
                     [picker dismissViewControllerAnimated:YES completion:nil];
                 });
                 NSLog(@"压缩失败");
             }
         }];
        

    } else if ([mediaType isEqualToString:@"public.image"]) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        UIImage* image = [info objectForKey:UIImagePickerControllerEditedImage];
        if (!image)
            image = [info objectForKey:UIImagePickerControllerOriginalImage];
        if (mediaExtra.length > 0 &&
            [self.delegate respondsToSelector:@selector(imageDidCapture:fullImage:extra:)]) {
            [self.delegate imageDidCapture:image fullImage:NO extra:mediaExtra];
        } else {
            [self.delegate imageDidCapture:image fullImage:NO];
        }
    }
    [self clearQuoteAfterMediaSendIfNeeded];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - LocationViewControllerDelegate <NSObject>

- (void)onSendLocation:(WDCARLocationPoint *)locationPoint {
    [self.delegate locationDidSelect:locationPoint.coordinate locationName:locationPoint.title mapScreenShot:locationPoint.thumbnail];
}

#pragma mark - UIActionSheetDelegate
- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == 0) {
#if WFCU_SUPPORT_VOIP
        [self.delegate didTouchVideoBtn:NO];
#endif
    } else if(buttonIndex == 1) {
#if WFCU_SUPPORT_VOIP
        [self.delegate didTouchVideoBtn:YES];
#endif
    }
}

#pragma mark - WDCARPublicMenuButtonDelegate
- (void)didTapButton:(WDCARPublicMenuButton *)button menu:(FootChatChannelMenu *)channelMenu {
    for (WDCARPublicMenuButton *menuButton in self.menuButtons) {
        if (button != menuButton) {
            menuButton.expended = NO;
        }
    }
    FootChatChannelMenuEventMessageContent *content = [[FootChatChannelMenuEventMessageContent alloc] init];
    content.menu = channelMenu;
    [[FootChatIMService sharedWFCIMService] send:self.conversation content:content success:nil error:nil];
    if ([self.delegate respondsToSelector:@selector(didTapChannelMenu:)]) {
        [self.delegate didTapChannelMenu:channelMenu];
    }
}

#pragma mark - WFCUMentionUserDelegate
- (void)didMentionType:(int)type user:(NSString *)userId range:(NSRange)range text:(NSString *)text {
    // 2026-12-03 同 didCancelMentionAtRange：选人返回时位置可能已超出当前文字长度（QXQ-IOS-1-22）。
    NSUInteger textLength = self.textInputView.textStorage.length;
    if (range.location > textLength) {
        range.location = textLength;
    }
    [self textView:self.textInputView shouldChangeTextInRange:NSMakeRange(range.location, 0) replacementText:text];
    
    [self.mentionInfos addObject:[[WFCUMetionInfo alloc] initWithType:type target:userId range:NSMakeRange(range.location, range.length)]];
    
    NSMutableAttributedString *attStr = [[NSMutableAttributedString alloc]initWithString:text];
    UIFont *font = [UIFont fontWithName:@"Heiti SC-Bold" size:16];
    [attStr addAttribute:(__bridge NSString*)kCTFontAttributeName value:(id)CFBridgingRelease(CTFontCreateWithName((CFStringRef)font.fontName,
                                                                                                                   16,
                                                                                                                   NULL)) range:NSMakeRange(0, text.length)];
    
    [self.textInputView.textStorage
     insertAttributedString:attStr  atIndex:range.location];
    range.location += range.length;
    range.length = 0;
    self.textInputView.selectedRange = range;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.textInputView.isFirstResponder) {
            [self.textInputView becomeFirstResponder];
        }
    });
}

- (void)didCancelMentionAtRange:(NSRange)range {
    NSMutableAttributedString *attStr = [[NSMutableAttributedString alloc]initWithString:@"@"];
    UIFont *font = [UIFont fontWithName:@"Heiti SC-Bold" size:16];
    [attStr addAttribute:(__bridge NSString*)kCTFontAttributeName value:(id)CFBridgingRelease(CTFontCreateWithName((CFStringRef)font.fontName,
                                                                                                                   16,
                                                                                                                   NULL)) range:NSMakeRange(0, 1)];
    

    // 2026-12-03 Rustrak QXQ-IOS-1-22：选人页打开期间输入框内容可能变了（被清空、草稿替换），
    // 打开时记下的位置已超出当前长度，直接插入会抛 NSRangeException。超出时改为插到末尾。
    NSUInteger textLength = self.textInputView.textStorage.length;
    if (range.location > textLength) {
        range.location = textLength;
    }
    [self.textInputView.textStorage
     insertAttributedString:attStr  atIndex:range.location];
    range.location += 1;
    range.length = 0;
    
    self.textInputView.selectedRange = range;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.textInputView.isFirstResponder) {
            [self.textInputView becomeFirstResponder];
        }
    });
}

- (void)convertAvcompositionToAvasset:(AVComposition *)composition completion:(void (^)(AVAsset *asset))completion {
    // 导出视频
    AVAssetExportSession *exporter = [AVAssetExportSession exportSessionWithAsset:composition presetName:AVAssetExportPresetHighestQuality];
    // 生成一个文件路径
    NSInteger randNumber = arc4random();
    NSString *exportPath = [NSTemporaryDirectory() stringByAppendingString:[NSString stringWithFormat:@"%ldvideo.mov", randNumber]];
    NSURL *exportURL = [NSURL fileURLWithPath:exportPath];
    // 导出
    if (exporter) {
        exporter.outputURL = exportURL;  // 设置路径
        exporter.outputFileType = AVFileTypeQuickTimeMovie;
        exporter.shouldOptimizeForNetworkUse = YES;
        [exporter exportAsynchronouslyWithCompletionHandler:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (AVAssetExportSessionStatusCompleted == exporter.status) {   // 导出完成
                    NSURL *URL = exporter.outputURL;
                    AVAsset *avAsset = [AVAsset assetWithURL:URL];
                     if (completion) {
                        completion(avAsset);
                    }
                } else {
                    if (completion) {
                        completion(nil);
                    }
                }
            });
        }];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion(nil);
            }
        });
    }
}
- (void)handleVideo:(NSURL *)url
             photos:(NSMutableArray<PHAsset *> *)photos
        isFullImage:(BOOL)isFullImage
              extra:(NSString *)extra {
    AVURLAsset *asset1 = [[AVURLAsset alloc] initWithURL:url options:nil];
    AVAssetImageGenerator *generate1 = [[AVAssetImageGenerator alloc] initWithAsset:asset1];
    generate1.appliesPreferredTrackTransform = YES;
    NSError *err = NULL;
    CMTime time = CMTimeMake(1, 2);
    CGImageRef oneRef = [generate1 copyCGImageAtTime:time actualTime:NULL error:&err];
    UIImage *thumbnail = [[UIImage alloc] initWithCGImage:oneRef];
    if (oneRef) CGImageRelease(oneRef); // 2026-11-11 copy 出来的 CGImage 需手动释放，原来每发一个视频漏一帧
//    thumbnail = [FootChatUtilities generateThumbnail:thumbnail withWidth:(UIScreen.mainScreen.bounds.size.width + 1) withHeight:(UIScreen.mainScreen.bounds.size.width + 1)];
    thumbnail = [FootChatUtilities generateThumbnail:thumbnail withWidth:750 withHeight:750];

    AVURLAsset *avAsset = [AVURLAsset URLAssetWithURL:url options:nil];
//    NSArray *compatiblePresets = [AVAssetExportSession exportPresetsCompatibleWithAsset:avAsset];

    NSString *CompressionVideoPaht = [FootChatUtilities getDocumentPathWithComponent:@"/VIDEO"];
    
    AVAssetExportSession *exportSession = [[AVAssetExportSession alloc] initWithAsset:avAsset presetName:(isFullImage ? @"AVAssetExportPresetHighestQuality" : @"AVAssetExportPreset960x540")];
//    AVAssetExportPreset1280x720
    NSDateFormatter *formater = [[NSDateFormatter alloc] init];// 用时间, 给文件重新命名, 防止视频存储覆盖,

    /**
     AVAssetExportPresetMediumQuality   0.9M
     AVAssetExportPreset640x480    2.916352M
     AVAssetExportPreset960x540    5.536203
     AVAssetExportPresetHighestQuality   11.173965
     
     
     AVAssetExportPresetHighestQuality
     51M
     */
    
    [formater setDateFormat:@"yyyy-MM-dd_HH-mm-ss"];

    NSFileManager *manager = [NSFileManager defaultManager];

    BOOL isExists = [manager fileExistsAtPath:CompressionVideoPaht];
    if (!isExists) {
         [manager createDirectoryAtPath:CompressionVideoPaht withIntermediateDirectories:YES attributes:nil error:nil];
     }
//
    NSString *resultPath = [CompressionVideoPaht stringByAppendingPathComponent:[NSString stringWithFormat:@"outputJFVideo-%@.mov", [formater stringFromDate:[NSDate date]]]];
    
    exportSession.outputURL = [NSURL fileURLWithPath:resultPath];
    
    NSLog(@"resultPath = %@",resultPath);
    
    exportSession.outputFileType = AVFileTypeMPEG4;

    exportSession.shouldOptimizeForNetworkUse = YES;

    CMTime time2 = [asset1 duration];
    int seconds = ceil(time2.value/time2.timescale);
    
    
    dispatch_async(dispatch_get_main_queue(), ^{
        [MBProgressHUD showHUDAddedTo:self.parentView animated:YES];
        [MBProgressHUD HUDForView:self.parentView].mode = MBProgressHUDModeDeterminate;
        [MBProgressHUD HUDForView:self.parentView].label.text = (self->_isChinese?@"处理中...":@"Processing");
    });
    
    __weak typeof(self)ws = self;
    [exportSession exportAsynchronouslyWithCompletionHandler:^(void) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (exportSession.status == AVAssetExportSessionStatusCompleted) {
                // 原来把整个文件读进内存只为打印大小；改为取文件属性，并检查 200MB 上限。
                // 超过上限：删掉导出文件并提示，跳过这个视频，继续处理剩下选中的图片 / 视频。
                if (QXQFileSizeAtPath(resultPath) > QXQMaxVideoUploadBytes) {
                    [[NSFileManager defaultManager] removeItemAtPath:resultPath error:nil];
                    [MBProgressHUD hideHUDForView:ws.parentView animated:YES];
                    [ws.parentView makeToast:([FootChatIMService.main isChinese] ? @"视频超过 200MB，无法发送" : @"Video exceeds 200MB and cannot be sent") duration:2 position:CSToastPositionCenter];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [ws recursiveHandle:photos isFullImage:isFullImage extra:nil];
                    });
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [MBProgressHUD hideHUDForView:ws.parentView animated:YES];
                    if (extra.length > 0 &&
                        [ws.delegate respondsToSelector:@selector(videoDidCapture:thumbnail:duration:extra:)]) {
                        [ws.delegate videoDidCapture:resultPath
                                          thumbnail:thumbnail
                                           duration:seconds
                                              extra:extra];
                    } else {
                        [ws.delegate videoDidCapture:resultPath thumbnail:thumbnail duration:seconds];
                    }
                });
                    // 0529 解决多个视频处理失败的问题、有了延迟就没问题了
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [ws recursiveHandle:photos isFullImage:isFullImage extra:nil];
                    });
//                    [ws recursiveHandle:photos isFullImage:isFullImage];
            } else {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [MBProgressHUD hideHUDForView:ws.parentView animated:YES];
                    [ws.parentView makeToast:(self->_isChinese?@"视频处理失败":@"Video processing failure") duration:1 position:CSToastPositionCenter];
                });
                NSLog(@"压缩失败");
            }
        });
     }];
//    [exportSession exportAsynchronouslyWithCompletionHandler:^(void) {
//         if (exportSession.status == AVAssetExportSessionStatusCompleted) {
//             NSData *data = [NSData dataWithContentsOfFile:resultPath];
//             float memorySize = (float)data.length / 1024 / 1024;
//             NSLog(@"resultPath===%@\n视频压缩后大小 %f",resultPath, memorySize);
//             dispatch_async(dispatch_get_main_queue(), ^{
//                 [MBProgressHUD hideHUDForView:self.parentView animated:YES];
//                 [ws.delegate videoDidCapture:resultPath thumbnail:thumbnail duration:seconds];
//             });
//             [ws recursiveHandle:photos isFullImage:isFullImage];
//         } else {
//             dispatch_async(dispatch_get_main_queue(), ^{
//                 [MBProgressHUD hideHUDForView:self.parentView animated:YES];
//                 [self.parentView makeToast:(self->_isChinese?@"视频处理失败":@"Video processing failure") duration:1 position:CSToastPositionCenter];
//             });
//             NSLog(@"压缩失败");
//         }
//     }];
}
- (void)recursiveHandle:(NSMutableArray<PHAsset *> *)photos
            isFullImage:(BOOL)isFullImage
                  extra:(NSString *)extra {
    if (photos.count == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [MBProgressHUD hideHUDForView:self.parentView animated:YES];
        });
    }else{
        PHAsset *phAsset = photos[0];
        [photos removeObjectAtIndex:0];
        __weak typeof(self) weakself = self;
        if (phAsset.mediaType == PHAssetMediaTypeVideo) {
            PHVideoRequestOptions *options = [[PHVideoRequestOptions alloc] init];
            options.networkAccessAllowed = YES;
            options.version = PHImageRequestOptionsVersionCurrent;
            options.deliveryMode = PHVideoRequestOptionsDeliveryModeAutomatic;
            
            PHImageManager *manager = [PHImageManager defaultManager];
            [manager requestAVAssetForVideo:phAsset options:options resultHandler:^(AVAsset * _Nullable asset, AVAudioMix * _Nullable audioMix, NSDictionary * _Nullable info) {

                if ([asset isKindOfClass:[AVComposition class]]) {
                    [weakself convertAvcompositionToAvasset:(AVComposition *)asset completion:^(AVAsset *asset) {
                        AVURLAsset *urlAsset = (AVURLAsset *)asset;
                        [weakself handleVideo:urlAsset.URL
                                      photos:photos
                                 isFullImage:isFullImage
                                       extra:extra];
                    }];
                } else {
                    // 相册视频走这儿
                    AVURLAsset *urlAsset = (AVURLAsset *)asset;
                    [weakself handleVideo:urlAsset.URL
                                  photos:photos
                             isFullImage:isFullImage
                                   extra:extra];
                }
            }];
        } else if(phAsset.mediaType == PHAssetMediaTypeImage) {
            PHImageRequestOptions *imageRequestOption = [[PHImageRequestOptions alloc] init];
            imageRequestOption.networkAccessAllowed = YES;
            imageRequestOption.version = isFullImage ? PHImageRequestOptionsVersionOriginal : PHImageRequestOptionsVersionCurrent;
            imageRequestOption.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
            PHCachingImageManager *cachingImageManager = [[PHCachingImageManager alloc] init];
            cachingImageManager.allowsCachingHighQualityImages = NO;
            [cachingImageManager
             requestImageDataForAsset:phAsset
             
             options:imageRequestOption
             
             resultHandler:^(NSData *_Nullable imageData, NSString *_Nullable dataUTI,
                                                                   UIImageOrientation orientation, NSDictionary *_Nullable info) {
                   BOOL downloadFinined = (![[info objectForKey:PHImageCancelledKey] boolValue] && ![info objectForKey:PHImageErrorKey] && ![[info objectForKey:PHImageResultIsDegradedKey] boolValue]);
                   if (downloadFinined) {
                       UIImage *selectedImage = [UIImage imageWithData:imageData];
                       if (extra.length == 0 &&
                           [weakself isGifWithImageData:imageData] &&
                           [weakself.delegate respondsToSelector:@selector(gifDidCapture:)]) {
                           [weakself.delegate gifDidCapture:imageData];
                       } else if (isFullImage &&
                                  [weakself.delegate respondsToSelector:@selector(originalImageDataDidCapture:image:fileExtension:extra:)]) {
                           PHAssetResource *resource = [PHAssetResource assetResourcesForAsset:phAsset].firstObject;
                           NSString *fileExtension = resource.originalFilename.pathExtension.lowercaseString;
                           [weakself.delegate originalImageDataDidCapture:imageData
                                                                    image:selectedImage
                                                            fileExtension:fileExtension
                                                                    extra:extra];
                       } else if (extra.length > 0 &&
                                  [weakself.delegate respondsToSelector:@selector(imageDidCapture:fullImage:extra:)]) {
                           [weakself.delegate imageDidCapture:selectedImage
                                                   fullImage:isFullImage
                                                       extra:extra];
                       } else if ([weakself.delegate respondsToSelector:@selector(imageDidCapture:fullImage:)]) {
                           [weakself.delegate imageDidCapture:selectedImage fullImage:isFullImage];
                       }
                       
                       [weakself recursiveHandle:photos isFullImage:isFullImage extra:nil];
                   }

                   if ([info objectForKey:PHImageErrorKey]) {
                       [weakself.parentView makeToast:(self->_isChinese?@"下载图片失败":@"Failed to download image")];
                       [weakself recursiveHandle:photos isFullImage:isFullImage extra:nil];
                   }
                                                       
            }];
        }
        
    }
        
}

- (BOOL)isGifWithImageData: (NSData *)data {
    if ([[self contentTypeWithImageData:data] isEqualToString:@"gif"]) {
        return YES;
    }
    return NO;
}

- (NSString *)contentTypeWithImageData: (NSData *)data {
    uint8_t c;
    [data getBytes:&c length:1];
    switch (c) {
        case 0xFF:
            return @"jpeg";
        case 0x89:
            return @"png";
        case 0x47:
            return @"gif";
        case 0x49:
        case 0x4D:
            return @"tiff";
        case 0x52:
            if ([data length] < 12) {
                return nil;
            }
            
            NSString *testString = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, 12)] encoding:NSASCIIStringEncoding];
            if ([testString hasPrefix:@"RIFF"] && [testString hasSuffix:@"WEBP"]) {
                return @"webp";
            }
            return nil;
    }
    return nil;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end

#pragma mark - QXQMediaSendQueue（2026-11-22 多选图片/视频后台发送）

// 一项待发送的媒体。message 为空表示没有占位气泡（GIF 走表情发送，与原来一致）。
@interface QXQMediaSendJob : NSObject
@property (nonatomic, copy) NSString *assetId;
@property (nonatomic, assign) BOOL fullImage;
@property (nonatomic, copy) NSString *extra;
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, assign) BOOL isGif;
@property (nonatomic, strong) FootChatConversation *conversation;
@property (nonatomic, copy) NSArray<NSString *> *toUsers;
@property (nonatomic, strong) FootChatMessage *message;
@end
@implementation QXQMediaSendJob
@end

// 持久化：占位消息 messageId → 相册资源 id 等，用于 App 被杀后标记失败、点重发时重新读取。
static NSString * const kQXQPendingMediaKey = @"qxq.media.send.pending";

@implementation QXQMediaSendQueue {
    NSMutableArray<QXQMediaSendJob *> *_jobs;
    QXQMediaSendJob *_current;
    UIBackgroundTaskIdentifier _bgTask;
}

+ (instancetype)sharedQueue {
    static QXQMediaSendQueue *queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = [QXQMediaSendQueue new]; });
    return queue;
}

- (instancetype)init {
    if ((self = [super init])) {
        _jobs = [NSMutableArray array];
        _bgTask = UIBackgroundTaskInvalid;
    }
    return self;
}

#pragma mark 持久化（只存 id 和选项，不存任何内容）

- (NSString *)qxq_currentUserId {
    return [FootChatNetworkService sharedInstance].userId ?: @"";
}

- (NSMutableDictionary *)qxq_pendingRecords {
    NSDictionary *all = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kQXQPendingMediaKey];
    NSDictionary *mine = [all[[self qxq_currentUserId]] isKindOfClass:NSDictionary.class] ? all[[self qxq_currentUserId]] : nil;
    return mine ? [mine mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)qxq_savePendingRecords:(NSDictionary *)records {
    NSMutableDictionary *all = [[[NSUserDefaults standardUserDefaults] dictionaryForKey:kQXQPendingMediaKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (records.count) all[[self qxq_currentUserId]] = records;
    else [all removeObjectForKey:[self qxq_currentUserId]];
    [[NSUserDefaults standardUserDefaults] setObject:all forKey:kQXQPendingMediaKey];
}

- (void)qxq_recordJob:(QXQMediaSendJob *)job {
    if (job.message.messageId <= 0 || job.assetId.length == 0) return;
    NSMutableDictionary *records = [self qxq_pendingRecords];
    NSMutableDictionary *r = [@{@"a": job.assetId, @"f": @(job.fullImage), @"v": @(job.isVideo)} mutableCopy];
    if (job.extra.length) r[@"e"] = job.extra;
    records[[@(job.message.messageId) stringValue]] = r;
    [self qxq_savePendingRecords:records];
}

- (void)qxq_removeRecordForMessageId:(long)messageId {
    NSMutableDictionary *records = [self qxq_pendingRecords];
    NSString *key = [@(messageId) stringValue];
    if (!records[key]) return;
    [records removeObjectForKey:key];
    [self qxq_savePendingRecords:records];
}

- (BOOL)qxq_isActiveMessageId:(long)messageId {
    if (_current.message.messageId == messageId) return YES;
    for (QXQMediaSendJob *job in _jobs) if (job.message.messageId == messageId) return YES;
    return NO;
}

#pragma mark 通知界面

- (void)qxq_postStatus:(FootChatMessageStatus)status forMessage:(FootChatMessage *)message {
    if (!message) return;
    [[NSNotificationCenter defaultCenter] postNotificationName:kSendingMessageStatusUpdated
                                                        object:@(message.messageId)
                                                      userInfo:@{@"status": @(status),
                                                                 @"message": message,
                                                                 @"savedTime": @(message.serverTime)}];
}

- (void)qxq_failJob:(QXQMediaSendJob *)job toast:(NSString *)toast {
    if (job.message) {
        job.message.status = Message_Status_Send_Failure;
        [[FootChatIMService sharedWFCIMService] updateMessage:job.message.messageId status:Message_Status_Send_Failure];
        [self qxq_postStatus:Message_Status_Send_Failure forMessage:job.message];
    }
    if (toast.length) {
        UIWindow *window = UIApplication.sharedApplication.keyWindow;
        [window makeToast:toast duration:2 position:CSToastPositionCenter];
    }
}

#pragma mark 入队：先插入占位气泡

// 相册缩略图（本机已有的那份，不联网），用作占位气泡的封面
- (void)qxq_requestThumbnailsForAssets:(NSArray<PHAsset *> *)assets completion:(void (^)(NSArray *thumbs))completion {
    NSMutableArray *thumbs = [NSMutableArray arrayWithCapacity:assets.count];
    for (NSUInteger i = 0; i < assets.count; i++) [thumbs addObject:[NSNull null]];
    dispatch_group_t group = dispatch_group_create();
    PHImageRequestOptions *options = [PHImageRequestOptions new];
    options.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat; // 只回调一次
    options.resizeMode = PHImageRequestOptionsResizeModeFast;
    options.networkAccessAllowed = NO;
    [assets enumerateObjectsUsingBlock:^(PHAsset *asset, NSUInteger idx, BOOL *stop) {
        dispatch_group_enter(group);
        [[PHImageManager defaultManager] requestImageForAsset:asset targetSize:CGSizeMake(750, 750)
                                                  contentMode:PHImageContentModeAspectFit options:options
                                                resultHandler:^(UIImage *result, NSDictionary *info) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (result) thumbs[idx] = result;
                dispatch_group_leave(group);
            });
        }];
    }];
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{ completion(thumbs); });
}

static BOOL QXQAssetIsGif(PHAsset *asset) {
    for (PHAssetResource *r in [PHAssetResource assetResourcesForAsset:asset]) {
        if ([r.uniformTypeIdentifier.lowercaseString containsString:@"gif"]) return YES;
    }
    return NO;
}

// 按资源像素尺寸缩到 750 以内，作为占位气泡的宽高（缩略图取不到时也不会是 0，气泡不会缩成一团）
static CGSize QXQPlaceholderSize(PHAsset *asset, UIImage *thumb) {
    if (thumb) return thumb.size;
    CGFloat w = asset.pixelWidth, h = asset.pixelHeight;
    if (w <= 0 || h <= 0) return CGSizeMake(240, 240);
    CGFloat ratio = MIN(1.0, 750.0 / MAX(w, h));
    return CGSizeMake(floor(w * ratio), floor(h * ratio));
}

- (void)enqueueAssets:(NSArray<PHAsset *> *)assets
         conversation:(FootChatConversation *)conversation
              toUsers:(NSArray<NSString *> *)toUsers
            fullImage:(BOOL)fullImage
                extra:(NSString *)extra {
    if (assets.count == 0 || !conversation) return;
    [self qxq_requestThumbnailsForAssets:assets completion:^(NSArray *thumbs) {
        long long baseTime = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
        NSString *me = [self qxq_currentUserId];
        [assets enumerateObjectsUsingBlock:^(PHAsset *asset, NSUInteger idx, BOOL *stop) {
            QXQMediaSendJob *job = [QXQMediaSendJob new];
            job.assetId = asset.localIdentifier;
            job.fullImage = fullImage;
            job.extra = (idx == 0) ? extra : nil;
            job.isVideo = (asset.mediaType == PHAssetMediaTypeVideo);
            job.conversation = conversation;
            job.toUsers = toUsers;
            // 原来：没有附言时 GIF 按表情发送。表情没有占位气泡，按顺序处理到它时直接发。
            job.isGif = !job.isVideo && job.extra.length == 0 && QXQAssetIsGif(asset);
            if (!job.isGif) {
                UIImage *thumb = [thumbs[idx] isKindOfClass:UIImage.class] ? thumbs[idx] : nil;
                FootChatMediaMessageContent *content;
                if (job.isVideo) {
                    FootChatVideoMessageContent *video = [FootChatVideoMessageContent new];
                    video.thumbnail = thumb;
                    video.size = QXQPlaceholderSize(asset, thumb);
                    video.duration = (long)ceil(asset.duration);
                    content = video;
                } else {
                    FootChatImageMessageContent *image = [FootChatImageMessageContent new];
                    image.thumbnail = thumb;
                    image.size = asset.pixelWidth > 0 ? CGSizeMake(asset.pixelWidth, asset.pixelHeight) : QXQPlaceholderSize(asset, thumb);
                    content = image;
                }
                content.extra = job.extra;
                // 时间逐项 +1ms，保证聊天里的顺序和选择顺序一致
                FootChatMessage *message = [[FootChatIMService sharedWFCIMService] insert:conversation sender:me content:content
                                                                              status:Message_Status_Sending notify:NO
                                                                             toUsers:toUsers serverTime:baseTime + (long long)idx];
                message.toUsers = toUsers;
                message.localExtra = job.extra;
                job.message = message;
                [self qxq_recordJob:job];
                [self qxq_postStatus:Message_Status_Sending forMessage:message];
            }
            [self->_jobs addObject:job];
        }];
        [self qxq_processNext];
    }];
}
#pragma mark 逐个处理

- (void)qxq_beginBackgroundTaskIfNeeded {
    if (_bgTask != UIBackgroundTaskInvalid) return;
    __weak typeof(self) ws = self;
    // 切到后台时多争取一点时间把当前这个压缩完（系统通常给约 30 秒）
    _bgTask = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"qxq.media.send" expirationHandler:^{
        [ws qxq_endBackgroundTask];
    }];
}

- (void)qxq_endBackgroundTask {
    if (_bgTask == UIBackgroundTaskInvalid) return;
    [UIApplication.sharedApplication endBackgroundTask:_bgTask];
    _bgTask = UIBackgroundTaskInvalid;
}

// 一次只处理一个（同时压缩多个视频内存和耗时都高；原来也是逐个处理）。
// 原来每个之间等 1 秒是因为输出文件名按秒命名，同一秒两个视频会重名导出失败；现在用 UUID 命名，不再需要等。
- (void)qxq_processNext {
    if (_current) return;
    if (_jobs.count == 0) { [self qxq_endBackgroundTask]; return; }
    [self qxq_beginBackgroundTaskIfNeeded];
    _current = _jobs.firstObject;
    [_jobs removeObjectAtIndex:0];
    QXQMediaSendJob *job = _current;
    PHAsset *asset = job.assetId.length ? [PHAsset fetchAssetsWithLocalIdentifiers:@[job.assetId] options:nil].firstObject : nil;
    if (!asset) {
        [self qxq_finishJob:job failToast:([FootChatIMService.main isChinese] ? @"相册里找不到这个图片/视频" : @"Media not found in album")];
        return;
    }
    if (job.isVideo) [self qxq_processVideo:asset job:job];
    else [self qxq_processImage:asset job:job];
}

- (void)qxq_finishJob:(QXQMediaSendJob *)job failToast:(NSString *)failToast {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (failToast) [self qxq_failJob:job toast:failToast];
        if (self->_current == job) self->_current = nil;
        [self qxq_processNext];
    });
}

- (void)qxq_sendJob:(QXQMediaSendJob *)job content:(FootChatMessageContent *)content {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (job.message) {
            // 内容已是本地真实文件，失败后走原来的重发即可，不再需要从相册重读
            [self qxq_removeRecordForMessageId:job.message.messageId];
            [[FootChatIMService sharedWFCIMService] sendMediaWithPlaceholder:job.message content:content expireDuration:0
                                                                     success:nil progress:nil error:nil];
        } else {
            [[FootChatIMService sharedWFCIMService] send:job.conversation content:content toUsers:job.toUsers
                                          expireDuration:0 success:nil error:nil];
        }
        [self qxq_finishJob:job failToast:nil];
    });
}

- (void)qxq_processVideo:(PHAsset *)asset job:(QXQMediaSendJob *)job {
    PHVideoRequestOptions *options = [PHVideoRequestOptions new];
    options.networkAccessAllowed = YES;
    options.version = PHImageRequestOptionsVersionCurrent;
    options.deliveryMode = PHVideoRequestOptionsDeliveryModeAutomatic;
    BOOL zh = [FootChatIMService.main isChinese];
    [[PHImageManager defaultManager] requestAVAssetForVideo:asset options:options resultHandler:^(AVAsset *avAsset, AVAudioMix *audioMix, NSDictionary *info) {
        if (!avAsset) { [self qxq_finishJob:job failToast:(zh ? @"视频读取失败" : @"Failed to read video")]; return; }
        NSString *dir = [FootChatUtilities getDocumentPathWithComponent:@"/VIDEO"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *resultPath = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"outputJFVideo-%@.mp4", NSUUID.UUID.UUIDString]];
        // 慢动作等 AVComposition 也能直接导出，不需要原来先导出一遍 mov 再压缩
        NSString *preset = job.fullImage ? AVAssetExportPresetHighestQuality : AVAssetExportPreset960x540;
        AVAssetExportSession *export = [[AVAssetExportSession alloc] initWithAsset:avAsset presetName:preset];
        if (!export) { [self qxq_finishJob:job failToast:(zh ? @"视频处理失败" : @"Video processing failure")]; return; }
        export.outputURL = [NSURL fileURLWithPath:resultPath];
        export.outputFileType = AVFileTypeMPEG4;
        export.shouldOptimizeForNetworkUse = YES; // moov 放文件头，对方可以边下边播
        [export exportAsynchronouslyWithCompletionHandler:^{
            if (export.status != AVAssetExportSessionStatusCompleted) {
                [[NSFileManager defaultManager] removeItemAtPath:resultPath error:nil];
                [self qxq_finishJob:job failToast:(zh ? @"视频处理失败" : @"Video processing failure")];
                return;
            }
            if (QXQFileSizeAtPath(resultPath) > QXQMaxVideoUploadBytes) {
                [[NSFileManager defaultManager] removeItemAtPath:resultPath error:nil];
                [self qxq_finishJob:job failToast:(zh ? @"视频超过 200MB，无法发送" : @"Video exceeds 200MB and cannot be sent")];
                return;
            }
            AVURLAsset *output = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:resultPath] options:nil];
            AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:output];
            gen.appliesPreferredTrackTransform = YES;
            CGImageRef cg = [gen copyCGImageAtTime:CMTimeMake(1, 2) actualTime:NULL error:NULL];
            UIImage *thumb = cg ? [UIImage imageWithCGImage:cg] : nil;
            if (cg) CGImageRelease(cg);
            if (thumb) thumb = [FootChatUtilities generateThumbnail:thumb withWidth:750 withHeight:750]; // 与原来相同
            if (!thumb) thumb = ((FootChatVideoMessageContent *)job.message.content).thumbnail;
            CMTime d = output.duration;
            long seconds = d.timescale > 0 ? (long)ceil((double)d.value / d.timescale) : (long)ceil(asset.duration);
            FootChatVideoMessageContent *content = [FootChatVideoMessageContent contentPath:resultPath thumbnail:thumb];
            content.duration = seconds;
            content.extra = job.extra;
            [self qxq_sendJob:job content:content];
        }];
    }];
}

- (void)qxq_processImage:(PHAsset *)asset job:(QXQMediaSendJob *)job {
    PHImageRequestOptions *options = [PHImageRequestOptions new];
    options.networkAccessAllowed = YES;
    options.version = job.fullImage ? PHImageRequestOptionsVersionOriginal : PHImageRequestOptionsVersionCurrent;
    options.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
    BOOL zh = [FootChatIMService.main isChinese];
    [[PHImageManager defaultManager] requestImageDataForAsset:asset options:options resultHandler:^(NSData *data, NSString *uti, UIImageOrientation orientation, NSDictionary *info) {
        if ([info[PHImageResultIsDegradedKey] boolValue]) return; // 只处理最终结果
        if (!data || info[PHImageErrorKey] || [info[PHImageCancelledKey] boolValue]) {
            [self qxq_finishJob:job failToast:(zh ? @"下载图片失败" : @"Failed to download image")];
            return;
        }
        // 解码、落盘放到后台，不占主线程
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (job.isGif) {
                NSString *dir = [[FootChatConfigManager globalManager] cachePathOf:job.conversation mediaType:Media_Type_STICKER];
                NSString *path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"gif%lld.jpg", (long long)([[NSDate date] timeIntervalSince1970] * 1000)]];
                [data writeToFile:path atomically:YES];
                [self qxq_sendJob:job content:[FootChatStickerMessageContent contentFrom:path]];
                return;
            }
            UIImage *image = [UIImage imageWithData:data];
            if (!image) { [self qxq_finishJob:job failToast:(zh ? @"图片处理失败" : @"Image processing failure")]; return; }
            NSString *dir = [[FootChatConfigManager globalManager] cachePathOf:job.conversation mediaType:Media_Type_IMAGE];
            FootChatImageMessageContent *content = nil;
            if (job.fullImage) {
                PHAssetResource *resource = [PHAssetResource assetResourcesForAsset:asset].firstObject;
                NSString *ext = resource.originalFilename.pathExtension.lowercaseString;
                content = [FootChatImageMessageContent contentFromOriginalData:data image:image fileExtension:ext cacheDirectory:dir];
            }
            if (!content) {
                NSString *path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"img%@.jpg", NSUUID.UUID.UUIDString]];
                content = [FootChatImageMessageContent contentFrom:image cachePath:path fullImage:job.fullImage];
            }
            content.extra = job.extra;
            [self qxq_sendJob:job content:content];
        });
    }];
}

#pragma mark 重发、异常退出

- (BOOL)resendPlaceholderMessage:(FootChatMessage *)message {
    if (message.messageId <= 0 || [self qxq_isActiveMessageId:message.messageId]) return [self qxq_isActiveMessageId:message.messageId];
    NSDictionary *r = [self qxq_pendingRecords][[@(message.messageId) stringValue]];
    if (![r isKindOfClass:NSDictionary.class] || ![r[@"a"] isKindOfClass:NSString.class]) return NO;
    QXQMediaSendJob *job = [QXQMediaSendJob new];
    job.assetId = r[@"a"];
    job.fullImage = [r[@"f"] boolValue];
    job.isVideo = [r[@"v"] boolValue];
    job.extra = [r[@"e"] isKindOfClass:NSString.class] ? r[@"e"] : nil;
    job.conversation = message.conversation;
    job.toUsers = message.toUsers;
    job.message = message;
    message.status = Message_Status_Sending;
    [[FootChatIMService sharedWFCIMService] updateMessage:message.messageId status:Message_Status_Sending];
    [_jobs addObject:job];
    [self qxq_processNext];
    return YES;
}

- (void)markStalePlaceholdersFailed {
    NSMutableDictionary *records = [self qxq_pendingRecords];
    if (records.count == 0) return;
    BOOL changed = NO;
    for (NSString *key in records.allKeys) {
        long messageId = (long)key.longLongValue;
        if ([self qxq_isActiveMessageId:messageId]) continue;
        FootChatMessage *message = [[FootChatIMService sharedWFCIMService] getMessage:messageId];
        if (!message) { [records removeObjectForKey:key]; changed = YES; continue; } // 消息已删除
        if (message.status == Message_Status_Sending) {
            [[FootChatIMService sharedWFCIMService] updateMessage:messageId status:Message_Status_Send_Failure];
        }
    }
    if (changed) [self qxq_savePendingRecords:records];
}

@end
