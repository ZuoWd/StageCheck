//
//  Config.h
//  Wildfire Chat
//
//  Created by WF Chat on 2017/10/5.
//  Copyright © 2024 WildFireChat. All rights reserved.
//

#ifndef Config_h
#define Config_h
#import <Foundation/Foundation.h>

extern NSString *IM_SERVER_HOST;

extern NSString *APP_SERVER_ADDRESS;
FOUNDATION_EXPORT BOOL QXQUsesTestEnvironment(void);
FOUNDATION_EXPORT void QXQSetTestEnvironment(BOOL enabled);
FOUNDATION_EXPORT void QXQApplySavedEnvironment(void);
// 2026-12-03 备用线路：HTTP 失败上报（只对网络不可达计数，连续 3 次切下一条线路，返回是否切了）；收到响应时清零；
// /global_config 拿到 version[0].backupDomains 时更新线路表。
FOUNDATION_EXPORT BOOL QXQReportAPIFailure(NSError *error);
FOUNDATION_EXPORT void QXQReportAPISuccess(void);
FOUNDATION_EXPORT void QXQUpdateBackupDomains(id raw);
extern NSString *ORG_SERVER_ADDRESS;


extern NSString *ICE_ADDRESS;
extern NSString *ICE_USERNAME;
extern NSString *ICE_PASSWORD;

//用户协议和隐私政策，上线前请替换成您自己的内容
extern NSString *USER_PRIVACY_URL;
extern NSString *USER_AGREEMENT_URL;

//文件传输助手用户ID，服务器有个默认文件助手的机器人，如果修改它的ID，需要客户端和服务器数据库同步修改
extern NSString *FILE_TRANSFER_ID;

//如果想要关掉工作台，把WORK_PLATFORM_URL设置为nil就可以了
extern NSString *WORK_PLATFORM_URL;

//有2种登录方式，手机号码+验证码登录 和 手机号码+密码登录。
//这个开关是否优先密码登录
extern BOOL Prefer_Password_Login;

//发送日志命令，当发送此文本消息时，会把协议栈日志发送到当前会话中，为空时关闭此功能。
extern NSString *Send_Log_Command;
#endif /* Config_h */
