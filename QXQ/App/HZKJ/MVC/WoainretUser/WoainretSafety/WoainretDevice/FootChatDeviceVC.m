//
//  FootChatDeviceVC.m
//  WUHOIBDK
//
//  Created by Ruby on 2/1/24.
//

#import "FootChatDeviceVC.h"

#import "FootChatDeviceDetailsVC.h"

@interface FootChatDeviceVC ()<UITableViewDelegate, UITableViewDataSource>

@property (weak, nonatomic) IBOutlet UILabel *descL;

@property (weak, nonatomic) IBOutlet UITableView *tableView;
@property (nonatomic, strong) NSMutableArray<DeviceHistory *>    *dataList;

@end

@implementation FootChatDeviceVC


- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = LLLLLL(@"Equipment");
    if ([CommonHelper.main isChinese]) {
    }else {
        _descL.text = @"This page shows all the devices you have logged in, please pay attention to whether your account has logged in on strange devices, beware of theft!";
    }
    [self requestData];
    
    _tableView.delegate = self;
    _tableView.dataSource = self;
    _tableView.rowHeight = 130.0;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [_tableView registerNib:[UINib nibWithNibName:@"FootChatDeviceTVCell" bundle:NSBundle.mainBundle] forCellReuseIdentifier:@"FootChatDeviceTVCell"];
}

- (void)requestData {

    [self.dataList removeAllObjects];

    __block MBProgressHUD *hud = [MBProgressHUD showHUDAddedTo:self.view animated:YES];
    hud.label.text = LLLLLL(@"OperationInProgress");
    [hud showAnimated:YES];

    WS(weakself)

    [AppService.sharedAppService requestUrl:@"/device_history" params:@{} success:^(NSDictionary * _Nonnull dict) {

        [hud hideAnimated:YES];

        NSArray *datas = dict[@"result"];

        // 使用字典保存每种设备最近一次登录的记录
        NSMutableDictionary<NSString *, DeviceHistory *> *latestDeviceDict = NSMutableDictionary.new;

        for (DeviceHistory *device in [DeviceHistory mj_objectArrayWithKeyValuesArray:datas]) {

            // 设备名称作为分组依据
            NSString *deviceKey = device.type.length > 0 ? device.type : [NSString stringWithFormat:@"unknown_%@", device.id];

            DeviceHistory *existingDevice = latestDeviceDict[deviceKey];

            // 不存在该设备，或者当前记录登录时间更新，则替换
            if (!existingDevice || device.lastLogin > existingDevice.lastLogin) {
                latestDeviceDict[deviceKey] = device;
            }
        }

        // 转换为数组
        NSArray<DeviceHistory *> *uniqueDevices = latestDeviceDict.allValues;

        // 按最近登录时间倒序排列
        weakself.dataList = [uniqueDevices sortedArrayUsingComparator:^NSComparisonResult(DeviceHistory *obj1, DeviceHistory *obj2) {

            if (obj1.lastLogin > obj2.lastLogin) {
                return NSOrderedAscending;
            } else if (obj1.lastLogin < obj2.lastLogin) {
                return NSOrderedDescending;
            }

            return NSOrderedSame;
        }].mutableCopy;

        [weakself.tableView reloadData];

    } error:^(int errCode, NSString * _Nonnull message) {

        [hud hideAnimated:YES];

        NSString *text = @"";

        if ([CommonHelper.main isChinese]) {
            text = message;
        } else {
            if ([message containsString:@"失败"]) {
                text = @"Failure...";
            } else if ([message containsString:@"错误"]) {
                text = @"Error...";
            } else {
                text = @"Error...";
            }
        }

        [weakself.view makeToast:text duration:1.0 position:CSToastPositionCenter];

    }];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return _dataList.count;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return 1;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatDeviceTVCell *cell = [tableView dequeueReusableCellWithIdentifier:@"FootChatDeviceTVCell" forIndexPath:indexPath];
    cell.model = _dataList[indexPath.section];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    FootChatDeviceDetailsVC *vc = FootChatDeviceDetailsVC.new;
    vc.model = _dataList[indexPath.section];
    [self.navigationController pushViewController:vc animated:YES];
}




- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        WS(weakself)
        // FootChatConfigManager.globalManager.appServiceProvider
        [AppService.sharedAppService requestUrl:@"/delete_device_history" params:@{@"deviceId":_dataList[indexPath.section].id} success:^(NSDictionary * _Nonnull dict) {
        } error:^(int errCode, NSString * _Nonnull message) {
        }];
        [weakself.dataList removeObjectAtIndex:indexPath.section];
        [tableView deleteSections:[NSIndexSet indexSetWithIndex:indexPath.section] withRowAnimation:UITableViewRowAnimationFade];
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return 10.0;
}
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, WIDTH, 10.0)];
    view.backgroundColor = UIColor.groupTableViewBackgroundColor;
    return view;
}


- (NSMutableArray<DeviceHistory *> *)dataList {
    if (!_dataList) {
        _dataList = NSMutableArray.new;
    }return _dataList;
}

@end









@interface FootChatDeviceTVCell ()

@property (weak, nonatomic) IBOutlet UIImageView *deviceImgView;
@property (weak, nonatomic) IBOutlet UILabel *devicetzboeuNameLabel;
@property (weak, nonatomic) IBOutlet UILabel *isCurrentDeviceLabel;

@property (weak, nonatomic) IBOutlet UILabel *lastLoginTimeLabel;
@property (weak, nonatomic) IBOutlet UILabel *ipLabel;

@property (weak, nonatomic) IBOutlet UILabel *lastLoginTimeL;
@property (weak, nonatomic) IBOutlet UILabel *ipL;
@end

@implementation FootChatDeviceTVCell

- (void)awakeFromNib {
    [super awakeFromNib];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _isCurrentDeviceLabel.text = LLLLLL(@"CurrentDevice");
    _lastLoginTimeL.text = LLLLLL(@"LastOnlineTime");
    _ipL.text = LLLLLL(@"IPAddress");
}

- (void)setModel:(DeviceHistory *)model {
    _model = model;
    
    _devicetzboeuNameLabel.text = _model.type;
    _isCurrentDeviceLabel.hidden = ![_model.type isEqualToString:UIDevice.currentDevice.name];
 
    _lastLoginTimeLabel.text = [UNString(@"%lld", _model.lastLogin) timeIntervalDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    _ipLabel.text = _model.ip;
    
    if ([_model.type.lowercaseString containsString:@"Mac".lowercaseString]) {
        _deviceImgView.image = IMAGENAME(@"device1");
    }else if ([_model.type.lowercaseString containsString:@"iPad".lowercaseString]) {
        _deviceImgView.image = IMAGENAME(@"device2");
    }else {
        _deviceImgView.image = IMAGENAME(@"device0");
    }
}


@end
