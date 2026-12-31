#import "AudioCapture.h"
#import "AudioGainProcessor.h"
#import "AppLogger.h"
#import "AudioResampler.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <unistd.h>

static NSString *const kAudioCaptureErrorDomain = @"com.tinyasr.handy.audio";
static const int kNumQueueBuffers = 4;
static const UInt32 kBufferByteSize = 1600 * sizeof(float); // 100 ms @ 16 kHz mono float32

@interface AudioCapture ()
- (void)handleAudioQueueBuffer:(AudioQueueBufferRef)buffer;
@end

static void TinyAudioQueueInputCallback(
    void *inUserData,
    AudioQueueRef inAQ,
    AudioQueueBufferRef inBuffer,
    const AudioTimeStamp *inStartTime,
    UInt32 inNumPackets,
    const AudioStreamPacketDescription *inPacketDesc
) {
    if (!inUserData) return;
    AudioCapture *capture = (__bridge AudioCapture *)inUserData;
    [capture handleAudioQueueBuffer:inBuffer];
}

@implementation AudioCapture {
    AudioQueueRef _queue;
    AudioQueueBufferRef _buffers[4];
    AudioSamplesCallback _callback;
    AudioGainProcessor *_gainProcessor;
    NSLock *_lock;
    BOOL _isRunning;
    BOOL _loggedFirstBuffer;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = [[NSLock alloc] init];
        _gainProcessor = [[AudioGainProcessor alloc] initWithMode:MicGainModeAuto];
    }
    return self;
}

- (void)setMicGainMode:(MicGainMode)micGainMode {
    [_lock lock];
    _micGainMode = micGainMode;
    _gainProcessor.mode = micGainMode;
    [_lock unlock];
}

- (void)dealloc {
    [self stop];
}

- (BOOL)startWithCallback:(AudioSamplesCallback)callback error:(NSError **)error {
    [self stop];

    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
    if (!device) {
        if (error) {
            *error = [NSError errorWithDomain:kAudioCaptureErrorDomain code:1 userInfo:@{
                NSLocalizedDescriptionKey: @"No active microphone input device found."
            }];
        }
        return NO;
    }

    AudioStreamBasicDescription fmt = {0};
    fmt.mSampleRate = 16000.0;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked;
    fmt.mBitsPerChannel = 32;
    fmt.mChannelsPerFrame = 1;
    fmt.mBytesPerFrame = sizeof(float);
    fmt.mFramesPerPacket = 1;
    fmt.mBytesPerPacket = sizeof(float);

    AudioQueueRef queue = NULL;
    OSStatus st = AudioQueueNewInput(&fmt, TinyAudioQueueInputCallback, (__bridge void *)self, NULL, NULL, 0, &queue);
    if (st != noErr || !queue) {
        TinyLog(@"AudioQueueNewInput failed: %d", (int)st);
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:st userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Microphone init failed (OSStatus %d)", (int)st]
            }];
        }
        return NO;
    }

    NSString *deviceUID = self.preferredDeviceUID;
    if (deviceUID.length > 0) {
        CFStringRef uidRef = (__bridge CFStringRef)deviceUID;
        OSStatus devSt = AudioQueueSetProperty(queue, kAudioQueueProperty_CurrentDevice, &uidRef, sizeof(uidRef));
        if (devSt != noErr) {
            TinyLog(@"AudioQueueSetProperty(CurrentDevice=%@) failed (%d), using system default", deviceUID, (int)devSt);
        } else {
            TinyLog(@"AudioCapture bound to device UID: %@", deviceUID);
        }
    }

    for (int i = 0; i < kNumQueueBuffers; i++) {
        AudioQueueBufferRef buf = NULL;
        OSStatus allocSt = AudioQueueAllocateBuffer(queue, kBufferByteSize, &buf);
        if (allocSt != noErr || !buf) {
            AudioQueueDispose(queue, true);
            if (error) {
                *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:allocSt userInfo:@{
                    NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Audio buffer allocation failed (%d)", (int)allocSt]
                }];
            }
            return NO;
        }
        _buffers[i] = buf;
        AudioQueueEnqueueBuffer(queue, buf, 0, NULL);
    }

    [_lock lock];
    _queue = queue;
    _callback = [callback copy];
    _gainProcessor.mode = _micGainMode;
    [_gainProcessor reset];
    _isRunning = YES;
    _loggedFirstBuffer = NO;
    [_lock unlock];

    OSStatus startSt = noErr;
    for (int attempt = 0; attempt < 3; attempt++) {
        startSt = AudioQueueStart(queue, NULL);
        if (startSt == noErr) break;
        TinyLog(@"AudioQueueStart attempt %d failed with OSStatus %d", attempt + 1, (int)startSt);
        usleep(120000);
    }

    if (startSt != noErr) {
        [self stop];
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:startSt userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Microphone start failed (OSStatus %d)", (int)startSt]
            }];
        }
        return NO;
    }

    TinyLog(@"AudioCapture started via AudioQueue (16000 Hz, 1 ch, Float32)");
    return YES;
}

- (void)handleAudioQueueBuffer:(AudioQueueBufferRef)buffer {
    [_lock lock];
    BOOL running = _isRunning;
    AudioQueueRef queue = _queue;
    AudioSamplesCallback cb = _callback;
    BOOL shouldLog = !_loggedFirstBuffer && buffer->mAudioDataByteSize > 0;
    if (shouldLog) _loggedFirstBuffer = YES;
    [_lock unlock];

    if (!running || !queue) return;

    if (buffer->mAudioDataByteSize >= sizeof(float) && cb) {
        NSData *rawPCM = [NSData dataWithBytes:buffer->mAudioData length:buffer->mAudioDataByteSize];
        NSData *pcm = [_gainProcessor processFloat32Data:rawPCM];
        float level = [AudioResampler normalizedLevelForFloat32Data:pcm];
        if (shouldLog) {
            TinyLog(@"AudioCapture first AudioQueue buffer: %u bytes, level=%.3f (gainMode=%ld)",
                    (unsigned int)buffer->mAudioDataByteSize, level, (long)_micGainMode);
        }
        cb(pcm, level);
    }

    AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
}

- (void)stop {
    [_lock lock];
    _isRunning = NO;
    _callback = nil;
    AudioQueueRef queue = _queue;
    _queue = NULL;
    memset(_buffers, 0, sizeof(_buffers));
    [_lock unlock];

    if (!queue) return;
    AudioQueueStop(queue, true);
    AudioQueueDispose(queue, true);
}

@end
