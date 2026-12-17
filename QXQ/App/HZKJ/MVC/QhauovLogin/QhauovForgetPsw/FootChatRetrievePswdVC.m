//
//  FootChatRetrievePswdVC.m
//  WUHOIBDK
//
//  Created by Ruby on 12/26/23.
//  Copyright © 2023 WildFireChat. All rights reserved.
//

#import "FootChatRetrievePswdVC.h"
#import "FootChatMobileEmailPswdVC.h"

@interface FootChatRetrievePswdVC ()

@property (weak, nonatomic) IBOutlet UILabel *qoynruPhoneBackL;
@property (weak, nonatomic) IBOutlet UILabel *qoynruEmailBackL;

@end

@implementation FootChatRetrievePswdVC

- (void)viewDidLoad {
    [super viewDidLoad];
    if ([CommonHelper.main isChinese]) {
        self.navigationItem.title = @"找回密码";
    }else {
        self.navigationItem.title = @"Retrieve password";
        _qoynruPhoneBackL.text = @"Phone number retrieval";
        _qoynruEmailBackL.text = @"Email retrieval";
    }
}

- (IBAction)act:(UIButton *)sender {
    FootChatMobileEmailPswdVC *vc = FootChatMobileEmailPswdVC.new;
    vc.type = sender.tag;
    [self.navigationController pushViewController:vc animated:YES];
}


@end
