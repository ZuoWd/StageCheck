//
//  FootChatJSONHelper.m
//  WFChatClient
//
//  Created by wtb on 2025/9/5.
//  Copyright © 2025 WildFireChat. All rights reserved.
//

#import "FootChatJSONHelper.h"

@implementation FootChatJSONHelper


+ (NSString *)jsonStringFromObject:(id)object {
    if (!object) {
        return nil;
    }
    
    // 判断是否可序列化
    if (![NSJSONSerialization isValidJSONObject:object]) {
        NSLog(@"对象无法序列化为JSON: %@", object);
        return nil;
    }
    
    NSError *error = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:object
                                                       options:NSJSONWritingPrettyPrinted
                                                         error:&error];
    if (error) {
        NSLog(@"JSON序列化失败: %@", error);
        return nil;
    }
    
    return [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
}

+ (id)jsonObjectFromString:(NSString *)jsonString {
    // 2026-11-11 入参本来就是字典/数组（服务端直接给了对象）时原样返回；其他非字符串（NSNumber 等）调用 length 会崩，返回 nil。
    // 注意：字符串不是 JSON 时仍原样返回字符串（有调用方依赖），调用方取值前要自己判断是不是字典。
    if ([jsonString isKindOfClass:[NSDictionary class]] || [jsonString isKindOfClass:[NSArray class]]) return jsonString;
    if (![jsonString isKindOfClass:[NSString class]]) return nil;
    if (!jsonString || [jsonString isKindOfClass:[NSNull class]] || jsonString.length == 0) {
        return nil;
    }

    NSSet *nullStrings = [NSSet setWithObjects:
                       @"<null>", @"(null)", @"null", @"nil", @"undefined", nil];
    if ([nullStrings containsObject:jsonString]) {
        return nil;
    }    

    // ① 预判断是否为 JSON 格式（以 { 或 [ 开头）
    unichar first = [jsonString characterAtIndex:0];
    if (first != '{' && first != '[') {
        // 不是 JSON，直接返回原始字符串
        return jsonString;
    }

    // ② 真正尝试解析 JSON
    NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    
    id obj = [NSJSONSerialization JSONObjectWithData:data
                                             options:NSJSONReadingMutableContainers
                                               error:&error];
    if (error) {
        NSLog(@"JSON解析失败: %@  jsonString: %@", error, jsonString);
        // ③ 解析失败，也直接返回原始字符串
        return jsonString;
    }

    return obj;  // NSDictionary / NSArray
}
@end
