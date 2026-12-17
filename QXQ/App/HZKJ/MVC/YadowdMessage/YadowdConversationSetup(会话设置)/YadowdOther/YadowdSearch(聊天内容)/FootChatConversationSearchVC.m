//
//  FootChatConversationSearchVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/19/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatConversationSearchVC.h"
#import "FootChatMessageVC.h"

@interface FootChatConversationSearchVC ()<UISearchControllerDelegate, UISearchResultsUpdating, UITableViewDelegate, UITableViewDataSource, MWPhotoBrowserDelegate>

@property (nonatomic, strong) NSMutableArray<FootChatMessage* > *messages;
@property (nonatomic, strong)  UISearchController       *searchController;

@property (weak, nonatomic) IBOutlet UITableView *tableView;

@property (weak, nonatomic) IBOutlet UIView *otherView;
@property (strong, nonatomic) NSArray<FootChatMessage *> *imageMsgs;


@property (weak, nonatomic) IBOutlet UIButton *mediaBtn;
@property (weak, nonatomic) IBOutlet UIButton *fileBtn;

@end

@implementation FootChatConversationSearchVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = LLLLLL(@"FindChatHistory");
    self.messages = [[NSMutableArray alloc] init];
    [self initSearchUIAndTableView];

    self.extendedLayoutIncludesOpaqueBars = YES;
    [self.searchController.searchBar setText:self.keyword];
    self.searchController.active = YES;
    
    
    [_mediaBtn setTitle:LLLLLL(@"Media") forState:UIControlStateNormal];
    [_fileBtn setTitle:LLLLLL(@"File") forState:UIControlStateNormal];
}
- (void)initSearchUIAndTableView {
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    if (@available(iOS 15, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }
    
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.delegate = self;
    self.searchController.dimsBackgroundDuringPresentation = NO;
    if (@available(iOS 9.1, *)) {
        self.searchController.obscuresBackgroundDuringPresentation = NO;
    }
    if (@available(iOS 13, *)) {
        self.searchController.searchBar.searchBarStyle = UISearchBarStyleDefault;
        self.searchController.searchBar.searchTextField.backgroundColor = [FootChatConfigManager globalManager].naviBackgroudColor;
        UIImage* searchBarBg = [UIImage imageWithColor:RGBCOLOR(246.0, 246.0, 246.0) size:CGSizeMake(self.view.frame.size.width - 8 * 2, 36) cornerRadius:4];
        [self.searchController.searchBar setSearchFieldBackgroundImage:searchBarBg forState:UIControlStateNormal];
    }else {
        [self.searchController.searchBar setValue:LLLLLL(@"Cancel") forKey:@"_cancelButtonText"];
    }
    
    self.searchController.searchBar.placeholder = LLLLLL(@"Search");
    
    if (@available(iOS 11.0, *)) {
        self.navigationItem.searchController = _searchController;
        self.navigationItem.hidesSearchBarWhenScrolling = NO;
        _searchController.hidesNavigationBarDuringPresentation = YES;
    } else {
        self.tableView.tableHeaderView = _searchController.searchBar;
    }
    self.definesPresentationContext = YES;
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.messages.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatConversationSearchTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Cell"];
    if (!cell) {
        cell = [[FootChatConversationSearchTVCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"Cell"];
    }
    FootChatMessage *msg = [self.messages objectAtIndex:indexPath.row];
    cell.keyword = self.keyword;
    cell.message = msg;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatMessageVC *mvc = FootChatMessageVC.new;
    
    mvc.conversation = self.messages[indexPath.row].conversation;
    mvc.highlightMessageId = self.messages[indexPath.row].messageId;
    mvc.highlightText = self.keyword;
    mvc.multiSelecting = self.messageSelecting;
    mvc.selectedMessageIds = self.selectedMessageIds;
    [self.navigationController pushViewController:mvc animated:YES];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
  return 68.0;
}

//- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
//    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.frame.size.width, 40)];
//    UIImageView *trewqPortraitView = [[UIImageView alloc] initWithFrame:CGRectMake(4, 4, 32, 32)];
//    trewqPortraitView.layer.cornerRadius = 16.f;
//    trewqPortraitView.layer.masksToBounds = YES;
//    
//    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(40, 0, self.tableView.frame.size.width, 40)];
//    
//    label.font = [UIFont boldSystemFontOfSize:18];
//    label.textColor = [UIColor blackColor];
//    label.textAlignment = NSTextAlignmentLeft;
//    header.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
//    if (self.conversation.type == Single_Type) {
//        FootChatUserInfo *userInfo = [[FootChatIMService sharedWFCIMService] getUserInfo:self.conversation.target refresh:NO];
//        [trewqPortraitView sd_setImageWithURL:[NSURL URLWithString:[userInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"]];
//        label.text = [NSString stringWithFormat:@"\"%@\"的聊天记录", userInfo.displayName];
//    } else if (self.conversation.type == Group_Type) {
//        FootChatGroupInfo *groupInfo = [[FootChatIMService sharedWFCIMService] getGroupInfo:self.conversation.target refresh:NO];
//        [trewqPortraitView sd_setImageWithURL:[NSURL URLWithString:[groupInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"GroupChatRound"]];
//        label.text = [NSString stringWithFormat:@"\"%@\"的聊天记录", groupInfo.displayName];
//    } else if(self.conversation.type == Channel_Type) {
//        FootChatChannelInfo *channelInfo = [[FootChatIMService sharedWFCIMService] getChannelInfo:self.conversation.target refresh:NO];
//        [trewqPortraitView sd_setImageWithURL:[NSURL URLWithString:[channelInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"GroupChatRound"]];
//        label.text = [NSString stringWithFormat:@"\"%@\"的聊天记录", channelInfo.name];
//    } else if(self.conversation.type == SecretChat_Type) {
//        NSString *userId = [[FootChatIMService sharedWFCIMService] getSecretChatInfo:self.conversation.target].userId;
//        
//        FootChatUserInfo *userInfo = [[FootChatIMService sharedWFCIMService] getUserInfo:userId refresh:NO];
//        [trewqPortraitView sd_setImageWithURL:[NSURL URLWithString:[userInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"]];
//        label.text = [NSString stringWithFormat:@"\"%@\"的聊天记录", userInfo.displayName];
//    }
//    
//    [header addSubview:label];
//    [header addSubview:trewqPortraitView];
//    return header;
//}
//
//- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
//    return 40;
//}



- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (self.searchController.active) {
        [self.searchController.searchBar resignFirstResponder];
    }
}



#pragma mark - UISearchControllerDelegate

- (void)willPresentSearchController:(UISearchController *)searchController {
    _otherView.hidden = YES;
}
- (void)willDismissSearchController:(UISearchController *)searchController {
    _otherView.hidden = NO;
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *searchString = [self.searchController.searchBar text];
    if (searchString.length) {
        self.messages = [[[FootChatIMService sharedWFCIMService] searchMessage:self.conversation keyword:searchString order:YES limit:100 offset:0 withUser:nil] mutableCopy];
        self.keyword = searchString;
    }else {
        [self.messages removeAllObjects];
    }
    //刷新表格
    [self.tableView reloadData];
}


#pragma mark  -  媒体和文件内容

- (IBAction)file:(UIButton *)sender {
    FootChatFilesVC *vc = [[FootChatFilesVC alloc] init];
    vc.conversation = _conversation;
    [self.navigationController pushViewController:vc animated:YES];
}

- (IBAction)media:(UIButton *)sender {
    if (self.conversation.type == SecretChat_Type) {
        
    }else {
        if (self.conversation.type == Chatroom_Type) {

        } else {
            // 取最近的 100 条图片/视频。原来用 getMessages:...from:0 count:100：取的是最早的 100 条消息、
            // 再在内存里筛图片视频，媒体稀疏时只剩几张，而且越早的媒体越可能已过期打不开。
            // 改用 getMediaMessages（SQL 按类型筛选，cursorTime 0 = 从最新开始往前，结果已按时间正序）。
            self.imageMsgs = [[FootChatIMService sharedWFCIMService] getMediaMessages:self.conversation
                                                                         contentTypes:@[@(MESSAGE_CONTENT_TYPE_IMAGE), @(MESSAGE_CONTENT_TYPE_VIDEO)]
                                                                           cursorTime:0
                                                                      cursorMessageId:0
                                                                                older:YES
                                                                                limit:100
                                                                             withUser:nil];
        }
        // 原比较函数返回 BOOL（只有 0/1），不是合法的 NSComparisonResult，排序结果是乱的。
        self.imageMsgs = [self.imageMsgs sortedArrayUsingComparator:^NSComparisonResult(FootChatMessage  * obj1, FootChatMessage  * obj2) {
            if (obj1.serverTime < obj2.serverTime) return NSOrderedAscending;
            if (obj1.serverTime > obj2.serverTime) return NSOrderedDescending;
            if (obj1.messageId < obj2.messageId) return NSOrderedAscending;
            if (obj1.messageId > obj2.messageId) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        
        // 点击视频触发的地方  视频视频
        MWPhotoBrowser *browser = [[MWPhotoBrowser alloc] initWithDelegate:self];
        browser.displayActionButton = YES;
        browser.displayNavArrows = NO;
        browser.displaySelectionButtons = NO;
        browser.alwaysShowControls = NO;
        browser.zoomPhotosToFill = NO;
        browser.enableGrid = YES;
        browser.startOnGrid = NO;
        browser.enableSwipeToDismiss = NO;
        browser.autoPlayOnAppear = NO;
        typeof(self) ws = self;
        [browser setScanResult:^(NSString *strScanned) {
            [gQrCodeDelegate handleUrl:strScanned withNav:ws.navigationController];
        }];
        [browser showGridAnimated];
        [self.navigationController pushViewController:browser animated:NO];
    }
}

#pragma mark - MWPhotoBrowserDelegate

// 地址先原样解析：已编码的地址再百分号编码会变成 %25xx，服务器找不到文件；原样解析失败（含中文/空格）才编码。
- (NSURL *)mediaURLFromString:(NSString *)string {
    if (string.length == 0) return nil;
    return [NSURL URLWithString:string] ?:
           [NSURL URLWithString:[string stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
}

// 原图/原视频：本地文件可读时优先用本地（自己发的、已下载的），否则用远程地址。
- (NSURL *)originalURLForMediaContent:(FootChatMediaMessageContent *)content {
    if (content.localPath.length && [[NSFileManager defaultManager] isReadableFileAtPath:content.localPath]) {
        return [NSURL fileURLWithPath:content.localPath];
    }
    return [self mediaURLFromString:content.remoteUrl];
}

- (NSUInteger)numberOfPhotosInPhotoBrowser:(MWPhotoBrowser *)photoBrowser {
    return self.imageMsgs.count;
}
//  点击图片视频的触发   视频视频
- (id <MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser photoAtIndex:(NSUInteger)index {
    if (index >= self.imageMsgs.count) return nil;
    FootChatMessage *msg = self.imageMsgs[index];
    MWPhoto *photo = nil;
    if([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)msg.content;
        NSURL *url = [self originalURLForMediaContent:imgCnt];
        // photoWithURL:nil 也会返回对象并显示加载失败；没有地址时先显示缩略图。
        photo = url ? [MWPhoto photoWithURL:url]
                    : [MWPhoto photoWithImage:imgCnt.thumbnail ?: [FootChatIMService sharedWFCIMService].defaultThumbnailImage];
    } else if([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
        NSURL *url = [self originalURLForMediaContent:videoCnt];
        photo = url ? [MWPhoto videoWithURL:url]
                    : [MWPhoto photoWithImage:videoCnt.thumbnail ?: [FootChatIMService sharedWFCIMService].defaultThumbnailImage];
    }
    photo.message = msg;
    return photo;
}

// 网格里的小图：只用缩略图，不加载原图。
// 原代码对视频也用 photoWithURL:视频 mp4 地址，SDWebImage 把 mp4 当图片解码必然失败；图片则下载整张原图且被二次编码。
// 顺序：本地缩略图 → 缩略图地址（图片 extra.thumbnail / 视频 thumbnailUrl）→ 图片原图地址 → 默认占位图。
- (id <MWPhoto>)photoBrowser:(MWPhotoBrowser *)photoBrowser thumbPhotoAtIndex:(NSUInteger)index {
    if (index >= self.imageMsgs.count) return nil;
    FootChatMessage *msg = self.imageMsgs[index];
    UIImage *image = nil;
    NSURL *thumbURL = nil;
    BOOL video = NO;
    if([msg.content isKindOfClass:[FootChatImageMessageContent class]]) {
        FootChatImageMessageContent *imgCnt = (FootChatImageMessageContent *)msg.content;
        image = imgCnt.thumbnail;
        NSDictionary *extra = imgCnt.extra.length ? [FootChatJSONHelper jsonObjectFromString:imgCnt.extra] : nil;
        NSString *thumb = [extra isKindOfClass:NSDictionary.class] && [extra[@"thumbnail"] isKindOfClass:NSString.class] ? extra[@"thumbnail"] : nil;
        thumbURL = [self mediaURLFromString:thumb] ?: [self originalURLForMediaContent:imgCnt];
    } else if([msg.content isKindOfClass:[FootChatVideoMessageContent class]]) {
        FootChatVideoMessageContent *videoCnt = (FootChatVideoMessageContent *)msg.content;
        image = videoCnt.thumbnail;
        thumbURL = [self mediaURLFromString:videoCnt.thumbnailUrl];
        video = YES;
    }
    MWPhoto *photo = nil;
    if (image && image != [FootChatIMService sharedWFCIMService].defaultThumbnailImage) {
        photo = [MWPhoto photoWithImage:image];
    } else if (thumbURL) {
        photo = [MWPhoto photoWithURL:thumbURL];
    } else {
        photo = [MWPhoto photoWithImage:[FootChatIMService sharedWFCIMService].defaultThumbnailImage];
    }
    photo.isVideo = video;
    return photo;
}

- (void)photoBrowser:(MWPhotoBrowser *)photoBrowser didDisplayPhotoAtIndex:(NSUInteger)index {
    NSLog(@"开始显示媒体文件索引 %lu", (unsigned long)index);
}

- (BOOL)photoBrowser:(MWPhotoBrowser *)photoBrowser isPhotoSelectedAtIndex:(NSUInteger)index {
    return NO;
}

- (void)photoBrowser:(MWPhotoBrowser *)photoBrowser photoAtIndex:(NSUInteger)index selectedChanged:(BOOL)selected {
    NSLog(@"Photo at index %lu selected %@", (unsigned long)index, selected ? @"YES" : @"NO");
}

- (void)photoBrowserDidFinishModalPresentation:(MWPhotoBrowser *)photoBrowser {
    NSLog(@"完成媒体文件的显示");
    [self dismissViewControllerAnimated:YES completion:nil];
}








- (NSArray<FootChatMessage *> *)imageMsgs {
    if (!_imageMsgs) {
        _imageMsgs = NSArray.new;
    }return _imageMsgs;
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
}

- (void)dealloc {
  [[NSNotificationCenter defaultCenter] removeObserver:self];
    _searchController = nil;
}

@end
