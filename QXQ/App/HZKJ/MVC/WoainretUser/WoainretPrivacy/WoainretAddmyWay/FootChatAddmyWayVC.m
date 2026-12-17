//
//  FootChatAddmyWayVC.m
//  WUHOIBDK
//
//  Created by Ruby on 1/30/24.
//

#import "FootChatAddmyWayVC.h"

@interface FootChatAddmyWayVC ()

@property (weak, nonatomic) IBOutlet UISwitch *mobileSW;

@property (weak, nonatomic) IBOutlet UISwitch *idSW;

@property (nonatomic, strong) FootChatUserInfo *userInfo;


@property (weak, nonatomic) IBOutlet UILabel *descL;
@property (weak, nonatomic) IBOutlet UILabel *phoneL;

@end

@implementation FootChatAddmyWayVC

- (void)viewDidLoad {
    [super viewDidLoad];
    if ([CommonHelper.main isChinese]) {
        self.navigationItem.title = @"添加我的方式";
    }else {
        self.navigationItem.title = @"Add my way";
        _descL.text = @"    You can find me in the following ways";
    }
    _phoneL.text = LLLLLL(@"MobileNumbers");
    
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    self.userInfo = [[FootChatAppCache sharedAppCache] getMyInfo];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onUserInfoUpdated:) name:kUserInfoUpdated object:nil];
}

- (void)onUserInfoUpdated:(NSNotification *)notification {
    NSString *userId = [[NSUserDefaults standardUserDefaults] objectForKey:@"savedUserId"];
    NSArray<FootChatUserInfo *> *userInfoList = notification.userInfo[@"userInfoList"];
    for (FootChatUserInfo *userInfo in userInfoList) {
        if ([userId isEqualToString:userInfo.userId]) {
            self.userInfo = userInfo;
            break;
        }
    }
}
- (void)setUserInfo:(FootChatUserInfo *)userInfo {
    _userInfo = userInfo;
    FootChatUserProfileExtra *extraInfo = [FootChatUserProfileExtra mj_objectWithKeyValues:_userInfo.extra];
    
    _mobileSW.on = (extraInfo.openMobileSearch == 1);
    
    _idSW.on = extraInfo.openAccountSearch;
    
}

- (IBAction)actionSW:(UISwitch *)sender {
    if ([sender isEqual:_mobileSW]) {
        [self requestStateSW:sender params:@{@"openMobileSearch":@(sender.on ? 1 : 0)}];
    }else if ([sender isEqual:_idSW]) {
        [self requestStateSW:sender params:@{@"openAccountSearch":@(sender.on ? 1 : 0)}];
    }
}

- (void)requestStateSW:(UISwitch *)sw params:(NSDictionary *)params {
    [AppService.sharedAppService userExtra:params success:^ {
    } error:^(int errCode, NSString * _Nonnull message) {
        // 2026-12-11 保存失败时开关弹回原状态，避免显示与后端不一致。
        if (sw) {
            sw.on = !sw.on;
        }
    }];
}

@end
