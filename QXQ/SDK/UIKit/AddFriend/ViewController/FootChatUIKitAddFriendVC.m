//
//  FootChatUIKitAddFriendVC.m
//  WFChat UIKit
//
//  Created by WF Chat on 2017/10/7.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#import "FootChatUIKitAddFriendVC.h"
#import <WFChatClient/WFCChatClient.h>
#import "FootChatProfileTableVC.h"
#import <SDWebImage/SDWebImage.h>
#import "MBProgressHUD.h"
#import "FootChatConfigManager.h"
#import <WFChatUIKit/UIImage+ERCategory.h>
#import "FootChatImage.h"
#import "FootChatGeneralImageTextTVCell.h"

#define CELL_HEIGHT 56

@interface FootChatUIKitAddFriendVC () <UITableViewDataSource, UISearchControllerDelegate, UISearchResultsUpdating, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong)  UITableView              *tableView;
@property (nonatomic, strong)  UISearchController       *searchController;
@property (nonatomic, strong) NSArray            *searchList;
@property (nonatomic, assign) BOOL texting;

@property (nonatomic, strong) UITextView       *noUserView;
@end

@implementation FootChatUIKitAddFriendVC

- (void)viewDidLoad {
    [super viewDidLoad];
    [self initSearchUIAndData];
    self.extendedLayoutIncludesOpaqueBars = YES;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [[FootChatIMService sharedWFCIMService] clearUnreadFriendRequestStatus];
}

- (void)initSearchUIAndData {
    self.view.backgroundColor = [FootChatConfigManager globalManager].backgroudColor;
    self.navigationItem.title = WFCString(@"AddFriend");

    _searchList = [NSMutableArray array];
        
    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.dimsBackgroundDuringPresentation = NO;
    
    if (@available(iOS 9.1, *)) {
        self.searchController.obscuresBackgroundDuringPresentation = NO;
    }
    
    if (@available(iOS 13, *)) {
        self.searchController.searchBar.searchBarStyle = UISearchBarStyleDefault;
        self.searchController.searchBar.searchTextField.backgroundColor = [FootChatConfigManager globalManager].naviBackgroudColor;
        UIImage* searchBarBg = [UIImage imageWithColor:[UIColor whiteColor] size:CGSizeMake(self.view.frame.size.width - 8 * 2, 36) cornerRadius:4];
        [self.searchController.searchBar setSearchFieldBackgroundImage:searchBarBg forState:UIControlStateNormal];
    } else {
        [self.searchController.searchBar setValue:WFCString(@"Cancel") forKey:@"_cancelButtonText"];
    }
    
    self.searchController.searchBar.placeholder = WFCString(@"SearchUserHint");
    self.searchController.searchBar.delegate = self;
    
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    [self.view addSubview:self.tableView];
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    if (@available(iOS 15, *)) {
        self.tableView.sectionHeaderTopPadding = 0;
    }
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    
    if (@available(iOS 11.0, *)) {
        self.navigationItem.searchController = _searchController;
        self.navigationItem.hidesSearchBarWhenScrolling = false;
        _searchController.hidesNavigationBarDuringPresentation = YES;
    } else {
        self.tableView.tableHeaderView = _searchController.searchBar;
    }
    
    self.definesPresentationContext = YES;
    [self.view addSubview:_tableView];
    
    self.noUserView = [[UITextView alloc] initWithFrame:CGRectMake(0, 200, self.view.bounds.size.width, 400)];
    self.noUserView.textAlignment = NSTextAlignmentCenter;
    self.noUserView.text = @"用户不存在";
    self.noUserView.font = [UIFont systemFontOfSize:18];
    self.noUserView.hidden = YES;
    [self.view addSubview:self.noUserView];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.tabBarController.tabBar.hidden = YES;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.searchController.active = YES;
    [self.searchController.searchBar becomeFirstResponder];
}

- (void)setTexting:(BOOL)texting {
    _texting = texting;
    [self.tableView reloadData];
}

#pragma mark - UISearchBarDelegate
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [self onSearch:searchBar];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.texting = YES;
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [self.navigationController popViewControllerAnimated:YES];
}

#pragma mark - UISearchControllerDelegate
-(void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSLog(@"updateSearchResultsForSearchController");
}

#pragma mark - UITableViewDataSource
//table 返回的行数
-(NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    self.noUserView.hidden = YES;
    if (self.searchController.active) {
        if(self.texting) {
            return self.searchController.searchBar.text.length?1:0;
        }
        if(![self.searchList count]) {
            self.noUserView.hidden = NO;
        }
        return [self.searchList count];
    } else {
      return 0;
    }
}

-(void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searchController.active) {
        if(self.texting) {
            [self onSearch:nil];
            return;
        }
        FootChatUserInfo *userInfo = self.searchList[indexPath.row];
        
        FootChatProfileTableVC *pvc = [[FootChatProfileTableVC alloc] init];
        pvc.userId = userInfo.userId;
        pvc.sourceType = FriendSource_Search;
        [self.navigationController pushViewController:pvc animated:YES];
    }
}
//返回单元格内容
-(UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *flag = @"cell";

    FootChatGeneralImageTextTVCell *cell = [tableView dequeueReusableCellWithIdentifier:flag];
    if (cell == nil) {
        cell = [[FootChatGeneralImageTextTVCell alloc] initWithReuseIdentifier:flag cellHeight:CELL_HEIGHT];
    }
    if(self.texting) {
        NSMutableAttributedString *attStr = [[NSMutableAttributedString alloc] initWithString:@"搜索："];
        [attStr appendAttributedString:[[NSAttributedString alloc] initWithString:self.searchController.searchBar.text attributes:@{NSForegroundColorAttributeName : [UIColor blueColor]}]];
        cell.titleLable.attributedText = attStr;
        cell.portraitIV.image = [FootChatImage imageNamed:@"search_icon"];
    } else {
        FootChatUserInfo *userInfo = self.searchList[indexPath.row];
        [cell.titleLable setText:userInfo.displayName];
        [cell.portraitIV sd_setImageWithURL:[NSURL URLWithString:[userInfo.portrait stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]] placeholderImage:[FootChatImage imageNamed:@"PersonalChat"] options:SDWebImageScaleDownLargeImages
                                    context:@{SDWebImageContextImageForceDecodePolicy : @(SDImageForceDecodePolicyNever), SDWebImageContextStoreCacheType : @(SDImageCacheTypeDisk)}];
    }
  
  return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return CELL_HEIGHT;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (self.searchController.active) {
        [self.searchController.searchBar resignFirstResponder];
    }
}

- (void)onSearch:(id)sender {
    __weak typeof(self) ws = self;
    NSString *searchString = [ws.searchController.searchBar text];
    if (searchString.length) {
        [[FootChatIMService sharedWFCIMService] searchUser:searchString
                                            searchType:SearchUserType_Name_Mobile
                                                  page:0
                                               success:^(NSArray<FootChatUserInfo *> *machedUsers) {
                                                   dispatch_async(dispatch_get_main_queue(), ^{
                                                       if([machedUsers count] == 1) {
                                                           ws.texting = YES;
                                                           FootChatUserInfo *userInfo = machedUsers[0];
                                                           FootChatProfileTableVC *pvc = [[FootChatProfileTableVC alloc] init];
                                                           pvc.userId = userInfo.userId;
                                                           pvc.sourceType = FriendSource_Search;
                                                           [ws.navigationController pushViewController:pvc animated:YES];
                                                       } else {
                                                           ws.texting = NO;
                                                           ws.searchList = machedUsers;
                                                           [ws.tableView reloadData];
                                                       }
                                                   });
                                               }
                                                 error:^(int errorCode) {
                                                     dispatch_async(dispatch_get_main_queue(), ^{
                                                         ws.searchList = nil;
                                                         [ws.tableView reloadData];
                                                     });
                                                     NSLog(@"Search failed, errorCode(%d)", errorCode);
                                                 }];
        
    } else {
        ws.searchList = nil;
        [ws.tableView reloadData];
    }
}

- (void)dealloc {
    _tableView        = nil;
    _searchController = nil;
    _searchList       = nil;
}
@end
