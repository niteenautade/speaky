#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PermissionManager : NSObject

@property (nonatomic, assign, readonly) BOOL hasMicrophonePermission;
@property (nonatomic, assign, readonly) BOOL hasAccessibilityPermission;

- (void)requestMicrophonePermissionWithCompletion:(void (^)(BOOL granted))completion;
- (BOOL)promptAccessibilityPermissionIfNeeded;
- (void)openMicrophoneSettings;
- (void)openAccessibilitySettings;

@end

NS_ASSUME_NONNULL_END
