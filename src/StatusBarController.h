#import <AppKit/AppKit.h>
#import "AppSettings.h"

NS_ASSUME_NONNULL_BEGIN

@interface StatusBarController : NSObject

@property (nonatomic, copy, nullable) void (^onSettingsChanged)(void);
@property (nonatomic, copy, nullable) void (^onOpenSettings)(void);
@property (nonatomic, copy, nullable) void (^onRequestPermissions)(void);
@property (nonatomic, copy, nullable) void (^onRetryModelDownload)(void);

- (instancetype)initWithSettings:(AppSettings *)settings;
- (void)setStatusText:(NSString *)text ready:(BOOL)ready recording:(BOOL)recording;
- (void)setPermissionsGranted:(BOOL)granted;
- (void)setLastTranscript:(NSString *)text;
- (void)syncSettingsUI;

@end

NS_ASSUME_NONNULL_END
