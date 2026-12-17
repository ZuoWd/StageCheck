//
//  FootChatCompositeMessageVC.m
//  WFChatUIKit
//
//  Created by Tom Lee on 2020/10/4.
//  Copyright © 2020 WildFireChat. All rights reserved.
//

#import "FootChatCompositeCell.h"
#import "FootChatCompositeUnknownCell.h"
#import "FootChatCompositeMessageVC.h"
#import <WFChatClient/WFCChatClient.h>
#import <AVFoundation/AVFoundation.h>
#import "FootChatUIKitUtilities.h"
#import "FootChatCompositeBaseCell.h"
#import "FootChatCompositeTextCell.h"
#import <CommonCrypto/CommonCrypto.h>
#import "MBProgressHUD.h"
#import "MWPhotoBrowser.h"
#import "UIView+Toast.h"
#import "FootChatMediaMessageDownloader.h"


@interface FootChatCompositeMessageVC () <UITableViewDelegate, UITableViewDataSource, MWPhotoBrowserDelegate, AVAudioPlayerDelegate>
@property(nonatomic, strong)UITableView *tableView;
@property(nonatomic, strong)NSMutableArray<FootChatMessage *> *messages;
@property (nonatomic, strong)FootChatCompositeMessageContent *compositeContent;
// 点开图片/视频时，聊天记录里全部图片和视频，供浏览器左右滑动。
@property (nonatomic, strong)NSArray<FootChatMessage *> *mediaMessages;
@property (nonatomic, strong)AVAudioPlayer *player;
@property (nonatomic, weak)FootChatMessage *playingMessage;
@end

@implementation FootChatCompositeMessageVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor whiteColor];
    self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, self.view.frame.size.width, self.view.frame.size.height) style:UITableViewStylePlain];
    if (@available(iOS 15, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.messages = [[NSMutableArray alloc] initWithArray:self.compositeContent.messages];

    [self setupTableHeaderView];
    
    self.title = self.compositeContent.title;
    
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    [self.tableView reloadData];
    
    [self.view addSubview:self.tableView];
    
#if DEBUG
    NSLog(@"[Composite open] loaded=%d hasRemoteUrl=%d hasLocalPath=%d messages=%lu",
          self.compositeContent.loaded, self.compositeContent.remoteUrl.length > 0,
          self.compositeContent.localPath.length > 0, (unsigned long)self.compositeContent.messages.count);
#endif
    if (!self.compositeContent.loaded && self.compositeContent.remoteUrl) {
        [self downloadComositeContent];
    }
}
- (void)downloadComositeContent {
    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = [FootChatIMService.main isChinese] ? @"加载中" : @"Loading";
    [hud showAnimated:YES];
    __weak typeof(self) ws = self;
    // 与聊天页卡片共用下载（同一地址只下一次；卡片已在下载时这里直接等同一个结果）
    [FootChatCompositeCell loadContentOfMessage:self.message completion:^(BOOL success) {
        __strong typeof(ws) self = ws;
        if (!self) return;
        [hud hideAnimated:YES];
#if DEBUG
        NSLog(@"[Composite parsed] success=%d messages=%lu", success, (unsigned long)self.compositeContent.messages.count);
#endif
        if (success) {
            self.messages = [[NSMutableArray alloc] initWithArray:self.compositeContent.messages];
            // 顶部时间要等内容下载后才有；原来只在 viewDidLoad 时按空列表生成，显示 1970（时区下为 1870 等）
            [self setupTableHeaderView];
            [self.tableView reloadData];
        } else {
            MBProgressHUD *tip = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
            tip.mode = MBProgressHUDModeText;
            tip.label.text = [FootChatIMService.main isChinese] ? @"加载失败" : @"Failed to load";
            tip.offset = CGPointMake(0.f, MBProgressMaxOffset);
            [tip hideAnimated:YES afterDelay:1.f];
        }
    }];
}
- (NSString *)getMD5WithData:(NSData *)data {
    CC_MD5_CTX md5;
    CC_MD5_Init(&md5);
    CC_MD5_Update(&md5, data.bytes, (uint32_t)data.length);
    unsigned char result[CC_MD5_DIGEST_LENGTH];
    CC_MD5_Final(result, &md5);
    NSMutableString *resultString = [NSMutableString string];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
      [resultString appendFormat:@"%02x", result[i]];
    }
    return resultString;
}

- (FootChatCompositeMessageContent *)compositeContent {
    return (FootChatCompositeMessageContent *)self.message.content;
}

- (void)setupTableHeaderView {
#define HEADER_HEIGHT 30
#define HEADER_FONT_SIZE 16
#define HEADER_LINE_PADDING 16
    // 还没有消息（内容在下载）或时间无效时不显示时间头，避免显示 1970 / 1870 这类日期
    long long firstTime = self.messages.firstObject.serverTime;
    long long lastTime = self.messages.lastObject.serverTime;
    if (self.messages.count == 0 || firstTime <= 0 || lastTime <= 0) {
        self.tableView.tableHeaderView = nil;
        return;
    }
    NSDate *from = [[NSDate alloc] initWithTimeIntervalSince1970:self.messages.firstObject.serverTime/1000];
    NSDate *to = [[NSDate alloc] initWithTimeIntervalSince1970:self.messages.lastObject.serverTime/1000];
    
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    [dateFormatter setDateFormat:@"yyyy-MM-dd"];
    [dateFormatter setTimeZone:[NSTimeZone localTimeZone]];
    
    NSString *fromString = [dateFormatter stringFromDate:from];
    NSString *toString = [dateFormatter stringFromDate:to];
    
    CGFloat width = self.view.frame.size.width;
    UIView *headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, HEADER_HEIGHT)];
    NSString *timeString;
    if ([fromString isEqualToString:toString]) {
        timeString = fromString;
    } else {
        timeString = [NSString stringWithFormat:@"%@ 至 %@", fromString, toString];
    }
    CGSize size = [FootChatUIKitUtilities getTextDrawingSize:timeString font:[UIFont systemFontOfSize:HEADER_FONT_SIZE] constrainedSize:CGSizeMake(width, HEADER_HEIGHT)];
    
    UIView *leftLine = [[UIView alloc] initWithFrame:CGRectMake(HEADER_LINE_PADDING, HEADER_HEIGHT/2, (width-size.width)/2-HEADER_LINE_PADDING-HEADER_LINE_PADDING, 1)];
    leftLine.backgroundColor = [UIColor grayColor];
    [headerView addSubview:leftLine];
    
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake((width-size.width)/2, (HEADER_HEIGHT-size.height)/2, size.width, size.height)];
    label.text = timeString;
    label.textColor = [UIColor grayColor];
    label.font = [UIFont systemFontOfSize:HEADER_FONT_SIZE];
    [headerView addSubview:label];
    
    UIView *rightLine = [[UIView alloc] initWithFrame:CGRectMake((width+size.width)/2+HEADER_LINE_PADDING, HEADER_HEIGHT/2, (width-size.width)/2-HEADER_LINE_PADDING-HEADER_LINE_PADDING, 1)];
    rightLine.backgroundColor = [UIColor grayColor];
    [headerView addSubview:rightLine];
    
    self.tableView.tableHeaderView = headerView;
}

#pragma mark - UITableViewDataSource
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.messages.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatMessage *msg = self.messages[indexPath.row];
    FootChatCompositeBaseCell *cell = [tableView dequeueReusableCellWithIdentifier:NSStringFromClass([msg.content class])];
    if (!cell) {
        cell = [FootChatCompositeBaseCell cellOfMessage:msg];
    }
    
    if (indexPath.row == self.messages.count-1) {
        cell.lastMessage = YES;
    } else {
        cell.lastMessage = NO;
    }
    
    BOOL sameUser = NO;
    if (indexPath.row != 0) {
        FootChatMessage *premsg = self.messages[indexPath.row-1];
        if ([premsg.fromUser isEqualToString:msg.fromUser]) {
            sameUser = YES;
        }
    }
    cell.hiddenPortrait = sameUser;
    
    cell.message = msg;
#if DEBUG
    // 排查"安卓转发的聊天记录详情字很大"：只打印类型、字号、行高和文字长度，不打印内容
    {
        UILabel *label = nil;
        @try { id v = [cell valueForKey:@"contentLabel"]; if ([v isKindOfClass:UILabel.class]) label = v; } @catch (NSException *e) {}
        UIFont *font = nil;
        if (label.attributedText.length) font = [label.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        NSLog(@"[Composite cell] row=%ld ctype=%d content=%@ cell=%@ font=%.1f len=%lu height=%.1f",
              (long)indexPath.row, [msg.content.class getContentType], NSStringFromClass(msg.content.class),
              NSStringFromClass(cell.class), (font ?: label.font).pointSize, (unsigned long)label.text.length,
              [cell.class heightForMessage:msg]);
    }
#endif
    // 语音：正在播放的那条显示"播放中"
    if ([cell isKindOfClass:FootChatCompositeUnknownCell.class]) {
        ((FootChatCompositeUnknownCell *)cell).voicePlaying = (self.player.isPlaying && self.playingMessage == msg);
    }
    return cell;
}

-(CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatMessage *msg = self.messages[indexPath.row];
    FootChatCompositeBaseCell *cell = [tableView dequeueReusableCellWithIdentifier:NSStringFromClass([msg.content class])];
    if (!cell) {
        cell = [FootChatCompositeBaseCell cellOfMessage:msg];
    }
    
    return [cell.class heightForMessage:msg];
}

#pragma mark - 点击查看详情（图片/视频/语音/嵌套聊天记录）

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= self.messages.count) return;
    FootChatMessage *msg = self.messages[indexPath.row];
    FootChatMessageContent *content = msg.content;

    if ([content isKindOfClass:[FootChatVideoMessageContent class]] && self.playVideoHandler) {
        // 与聊天页同一个播放器（全屏、右侧"保存 / 转发"、长按菜单、边下边播失败自动下载重试）
        [self stopVoice];
        self.playVideoHandler(msg);
    } else if ([content isKindOfClass:[FootChatImageMessageContent class]] ||
        [content isKindOfClass:[FootChatVideoMessageContent class]]) {
        [self openMediaBrowserAtMessage:msg];
    } else if ([content isKindOfClass:[FootChatSoundMessageContent class]]) {
        [self toggleVoice:msg];
    } else if ([content isKindOfClass:[FootChatCompositeMessageContent class]]) {
        // 聊天记录里又嵌套了聊天记录，继续打开下一层。
        FootChatCompositeMessageVC *vc = [[FootChatCompositeMessageVC alloc] init];
        vc.message = msg;
        vc.playVideoHandler = self.playVideoHandler;
        vc.didAppearHandler = self.didAppearHandler;
        [self.navigationController pushViewController:vc animated:YES];
    }
}

- (void)openMediaBrowserAtMessage:(FootChatMessage *)target {
    NSMutableArray<FootChatMessage *> *media = [NSMutableArray array];
    NSUInteger startIndex = 0;
    BOOL videosUsePlayer = self.playVideoHandler != nil;
    for (FootChatMessage *msg in self.messages) {
        if ([msg.content isKindOfClass:[FootChatImageMessageContent class]] ||
            (!videosUsePlayer && [msg.content isKindOfClass:[FootChatVideoMessageContent class]])) {
            if (msg == target) startIndex = media.count;
            [media addObject:msg];
        }
    }
    if (media.count == 0) return;
    self.mediaMessages = media;

    [self stopVoice];
    MWPhotoBrowser *browser = [[MWPhotoBrowser alloc] initWithDelegate:self];
    browser.displayActionButton = NO;
    browser.displayNavArrows = NO;
    browser.displaySelectionButtons = NO;
    browser.alwaysShowControls = NO;
    browser.zoomPhotosToFill = NO;
    browser.enableGrid = NO;
    browser.startOnGrid = NO;
    browser.enableSwipeToDismiss = NO;
    browser.autoPlayOnAppear = [target.content isKindOfClass:[FootChatVideoMessageContent class]];
    [browser setCurrentPhotoIndex:startIndex];
    [self.navigationController pushViewController:browser animated:YES];
}

// 先原样解析：地址已含 %xx 时再百分号编码会变成 %25xx，服务器找不到文件。原样解析失败（含中文/空格）才编码。
- (NSURL *)URLFromString:(NSString *)string {
    if (string.length == 0) return nil;
    return [NSURL URLWithString:string] ?:
           [NSURL URLWithString:[string stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
}

- (NSUInteger)numberOfPhotosInPhotoBrowser:(MWPhotoBrowser *)photoBrowser {
    return self.mediaMessages.count;
}

- (id<MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser photoAtIndex:(NSUInteger)index {
    if (index >= self.mediaMessages.count) return nil;
    FootChatMessage *msg = self.mediaMessages[index];
    MWPhoto *photo = nil;
    if ([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        photo = [MWPhoto photoWithURL:[self URLFromString:((FootChatImageMessageContent *)msg.content).remoteUrl]];
    } else if ([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        photo = [MWPhoto videoWithURL:[self URLFromString:((FootChatVideoMessageContent *)msg.content).remoteUrl]];
    }
    photo.message = msg;
    return photo;
}

- (id<MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser thumbPhotoAtIndex:(NSUInteger)index {
    if (index >= self.mediaMessages.count) return nil;
    FootChatMessage *msg = self.mediaMessages[index];
    UIImage *thumb = nil;
    BOOL video = NO;
    if ([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        thumb = ((FootChatImageMessageContent *)msg.content).thumbnail;
    } else if ([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        thumb = ((FootChatVideoMessageContent *)msg.content).thumbnail;
        video = YES;
    }
    MWPhoto *photo = [MWPhoto photoWithImage:thumb];
    photo.isVideo = video;
    return photo;
}

// 语音：点一下播放，再点同一条停止；播放中点另一条则切换。
- (void)toggleVoice:(FootChatMessage *)msg {
    if (self.player.isPlaying && self.playingMessage == msg) {
        [self stopVoice];
        return;
    }
    [self stopVoice];

    FootChatSoundMessageContent *sound = (FootChatSoundMessageContent *)msg.content;
    if (sound.localPath.length && [[NSFileManager defaultManager] fileExistsAtPath:sound.localPath]) {
        [self playVoice:msg];
        return;
    }
    NSURL *remoteURL = [self URLFromString:sound.remoteUrl];
    if (!remoteURL) {
        [self.view makeToast:@"语音不可用" duration:1.5 position:CSToastPositionCenter];
        return;
    }

    // 不用 FootChatMediaMessageDownloader：它 uid 为 0 时直接失败、成功回调给的是 file:// 字符串而不是路径、
    // 固定存成 .wav 导致 AMR 不解码。聊天记录里的语音自己下载，按远程地址的扩展名保存（AMR 才会被 getWavData 解码）。
    NSString *ext = remoteURL.pathExtension.length ? remoteURL.pathExtension.lowercaseString : @"amr";
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"composite_voice"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *savedPath = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%lu.%@", (unsigned long)sound.remoteUrl.hash, ext]];
    NSString *amrPath = [[savedPath stringByDeletingPathExtension] stringByAppendingPathExtension:@"amr"];
    for (NSString *cached in @[savedPath, amrPath]) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:cached]) {
            sound.localPath = cached;
            [self playVoice:msg];
            return;
        }
    }

    MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    __weak typeof(self) weakSelf = self;
    NSURLSessionDownloadTask *task = [[NSURLSession sharedSession] downloadTaskWithURL:remoteURL completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 200;
        NSString *finalPath = savedPath;
        BOOL ok = location && !error && status >= 200 && status < 300;
        if (ok) {
            // 录音是 AMR 格式，但服务器地址未必以 .amr 结尾；按文件头 "#!AMR" 判断，
            // 是 AMR 就改存为 .amr，getWavData 只对 .amr 扩展名解码。
            NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:location error:nil];
            NSData *head = [fh readDataOfLength:5];
            [fh closeFile];
            if ([head isEqualToData:[@"#!AMR" dataUsingEncoding:NSASCIIStringEncoding]] && ![ext isEqualToString:@"amr"]) {
                finalPath = [[savedPath stringByDeletingPathExtension] stringByAppendingPathExtension:@"amr"];
            }
            [[NSFileManager defaultManager] removeItemAtPath:finalPath error:nil];
            ok = [[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:finalPath] error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [hud hideAnimated:YES];
            if (!ok) {
                [weakSelf.view makeToast:@"语音下载失败" duration:1.5 position:CSToastPositionCenter];
                return;
            }
            sound.localPath = finalPath;
            [weakSelf playVoice:msg];
        });
    }];
    [task resume];
}

- (void)playVoice:(FootChatMessage *)msg {
    FootChatSoundMessageContent *sound = (FootChatSoundMessageContent *)msg.content;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayAndRecord
             withOptions:AVAudioSessionCategoryOptionAllowBluetooth | AVAudioSessionCategoryOptionDefaultToSpeaker
                   error:nil];
    [session overrideOutputAudioPort:AVAudioSessionPortOverrideSpeaker error:nil];

    NSError *error = nil;
    self.player = [[AVAudioPlayer alloc] initWithData:[sound getWavData] error:&error];
    if (!self.player || error) {
        [self.view makeToast:@"语音播放失败" duration:1.5 position:CSToastPositionCenter];
        return;
    }
    self.player.delegate = self;
    self.playingMessage = msg;
    [self.player prepareToPlay];
    [self.player play];
    [self reloadRowOfMessage:msg];
}

- (void)stopVoice {
    FootChatMessage *was = self.playingMessage;
    if (self.player.isPlaying) [self.player stop];
    self.player = nil;
    self.playingMessage = nil;
    if (was) [self reloadRowOfMessage:was];
}

// 只刷新这条消息所在的行（播放状态变化）
- (void)reloadRowOfMessage:(FootChatMessage *)msg {
    NSUInteger idx = [self.messages indexOfObjectIdenticalTo:msg];
    if (idx == NSNotFound || idx >= (NSUInteger)[self.tableView numberOfRowsInSection:0]) return;
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:idx inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    [self stopVoice];
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    [self stopVoice];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.presentedViewController && self.didAppearHandler) self.didAppearHandler();
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopVoice];
}
@end
