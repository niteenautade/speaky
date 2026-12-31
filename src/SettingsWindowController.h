#import <AppKit/AppKit.h>
#import "AppSettings.h"
#import "ModelStore.h"

@class TranscriptHistoryStore;

NS_ASSUME_NONNULL_BEGIN

@interface SettingsWindowController : NSWindowController

@property (nonatomic, copy, nullable) void (^onSettingsChanged)(void);
@property (nonatomic, copy, nullable) void (^onRequestPermissions)(void);
@property (nonatomic, copy, nullable) void (^onReloadModels)(void);
@property (nonatomic, copy, nullable) void (^onSelectModel)(ASRModelDescriptor *model);
@property (nonatomic, copy, nullable) void (^onDownloadModel)(ASRModelDescriptor *model);
@property (nonatomic, copy, nullable) void (^onDeleteModel)(ASRModelDescriptor *model);
@property (nonatomic, copy, nullable) void (^onBenchmarkActiveModel)(void);
@property (nonatomic, copy, nullable) void (^onDownloadT5Grammar)(void);
@property (nonatomic, copy, nullable) void (^onDeleteT5Grammar)(void);
@property (nonatomic, copy, nullable) void (^onDownloadGrammarModel)(GrammarCleanupMode mode);
@property (nonatomic, copy, nullable) void (^onDeleteGrammarModel)(GrammarCleanupMode mode);

- (instancetype)initWithSettings:(AppSettings *)settings
                      modelStore:(ModelStore *)modelStore
                    historyStore:(TranscriptHistoryStore *)historyStore;
- (void)showAndFocus;
- (void)reloadHistory;
- (void)refreshStateWithActiveModelID:(nullable NSString *)activeModelID
                         modelsLoaded:(BOOL)modelsLoaded
                        micPermission:(BOOL)micGranted
                         axPermission:(BOOL)axGranted;
- (void)setDownloadProgress:(double)fraction status:(NSString *)status forModelID:(nullable NSString *)modelID;
- (void)setT5GrammarProgress:(double)fraction status:(nullable NSString *)status downloading:(BOOL)downloading;
- (void)setBenchmarkStatus:(nullable NSString *)status running:(BOOL)running;

@end

NS_ASSUME_NONNULL_END
