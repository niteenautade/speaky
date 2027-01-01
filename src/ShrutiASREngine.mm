#import "ShrutiASREngine.h"
#import "GzipDecoder.h"
#import "TinyASREngine.h"
#import <QuartzCore/QuartzCore.h>
#include <onnxruntime_cxx_api.h>
#include <dlfcn.h>
#include <sys/stat.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <memory>
#include <string>
#include <vector>

static NSString *const kShrutiErrorDomain = @"com.tinyasr.handy.shruti";

// ONNX Runtime is loaded on first use, not at app launch. The app bundle ships
// a compressed copy in Resources; we unpack it once into Application Support.
// This keeps the bundle small and avoids loading 29 MB for models that do not
// use ONNX.
static const OrtApiBase *SpeakyLoadOrtApiBase(void) {
    static const OrtApiBase *base = nullptr;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *appSupport = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *runtimeDir = [[appSupport URLByAppendingPathComponent:@"Speaky" isDirectory:YES]
                             URLByAppendingPathComponent:@"runtime" isDirectory:YES];
        NSURL *dest = [runtimeDir URLByAppendingPathComponent:@"libonnxruntime.1.16.3.dylib"];
        BOOL haveDest = [fm fileExistsAtPath:dest.path];

        NSMutableArray<NSString *> *candidates = [NSMutableArray array];
        if (haveDest) [candidates addObject:dest.path];

        if (!haveDest) {
            NSString *resourceDir = [NSBundle mainBundle].resourceURL.path;
            NSURL *gz = resourceDir ? [NSURL fileURLWithPath:[resourceDir stringByAppendingPathComponent:@"libonnxruntime.1.16.3.dylib.gz"]] : nil;
            if (gz && [fm fileExistsAtPath:gz.path]) {
                NSURL *tmp = [dest URLByAppendingPathExtension:@"tmp"];
                [fm removeItemAtURL:tmp error:nil];
                NSError *err = nil;
                if ([GzipDecoder decompressFileAtURL:gz toURL:tmp error:&err]) {
                    [fm removeItemAtURL:dest error:nil];
                    if ([fm moveItemAtURL:tmp toURL:dest error:&err]) {
                        chmod(dest.path.fileSystemRepresentation, 0755);
                        [candidates addObject:dest.path];
                    }
                }
            }
        }

        NSString *exeDir = [[NSBundle mainBundle].executableURL URLByDeletingLastPathComponent].path;
        if (exeDir.length > 0) {
            [candidates addObject:[exeDir stringByAppendingPathComponent:@"libonnxruntime.1.16.3.dylib"]];
            [candidates addObject:[exeDir stringByAppendingPathComponent:@"../vendor/onnxruntime/lib/libonnxruntime.1.16.3.dylib"]];
            [candidates addObject:[exeDir stringByAppendingPathComponent:@"../../vendor/onnxruntime/lib/libonnxruntime.1.16.3.dylib"]];
        }
        [candidates addObject:@"vendor/onnxruntime/lib/libonnxruntime.1.16.3.dylib"];

        for (NSString *path in candidates) {
            if (![fm fileExistsAtPath:path]) continue;
            void *lib = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
            if (!lib) continue;
            auto fn = reinterpret_cast<const OrtApiBase *(*)(void)>(dlsym(lib, "OrtGetApiBase"));
            if (fn) {
                base = fn();
                if (base) break;
            }
            dlclose(lib);
        }
    });
    return base;
}

extern "C" const OrtApiBase *OrtGetApiBase(void) noexcept {
    return SpeakyLoadOrtApiBase();
}

namespace {

struct StateSpec {
    std::string name;
    int kind; // 0 pos, 1 hist, 2 tap, 3 k, 4 v, 5 ev
    bool isInt = false;
};

struct DState {
    int batch = 0;
    int past = 0;
    int64_t pos = 0;
    std::vector<std::vector<int64_t>> ints;
    std::vector<std::vector<float>> floats;
};

static std::string LowerAscii(std::string s) {
    for (char &c : s) {
        if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
    }
    return s;
}

static bool StartsWith(const std::string &s, const char *prefix) {
    size_t n = strlen(prefix);
    return s.size() >= n && s.compare(0, n, prefix) == 0;
}

struct ShrutiImpl {
    Ort::Env env{ORT_LOGGING_LEVEL_WARNING, "speaky-shruti"};
    Ort::SessionOptions options;
    std::unique_ptr<Ort::Session> frontend;
    std::unique_ptr<Ort::Session> encoder;
    std::unique_ptr<Ort::Session> decoder;

    std::vector<std::string> frontendInNames, frontendOutNames;
    std::vector<std::string> encoderInNames, encoderOutNames;
    std::vector<std::string> decoderInNames, decoderOutNames;
    std::vector<const char *> frontendInC, frontendOutC;
    std::vector<const char *> encoderInC, encoderOutC;
    std::vector<const char *> decoderInC, decoderOutC;

    std::vector<StateSpec> stateSpecs;
    std::vector<int> outSpecIndex; // decoder output index (starting at 1) -> stateSpecs index

    int vocabSize = 0;
    int textLimit = 0;
    int64_t bos = 2;
    int64_t eos = 1;
    int hop = 160;
    double windowSeconds = 30.0;
    int maxTokens = 320;
    std::string ownLanguage;
    std::vector<std::string> vocab;
    std::vector<std::string> languages;
    int ownTag = -1;
    int enTag = -1;

};

static std::vector<std::string> GetNames(Ort::Session &session, bool inputs) {
    std::vector<std::string> names;
    Ort::AllocatorWithDefaultOptions alloc;
    size_t count = inputs ? session.GetInputCount() : session.GetOutputCount();
    names.reserve(count);
    for (size_t i = 0; i < count; i++) {
        auto n = inputs ? session.GetInputNameAllocated(i, alloc) : session.GetOutputNameAllocated(i, alloc);
        names.push_back(n.get());
    }
    return names;
}

static std::vector<int64_t> GetTensorShape(Ort::Session &session, size_t index, bool isInput, int *elementType) {
    auto info = isInput ? session.GetInputTypeInfo(index) : session.GetOutputTypeInfo(index);
    auto ti = info.GetTensorTypeAndShapeInfo();
    if (elementType) *elementType = (int)ti.GetElementType();
    return ti.GetShape();
}

} // namespace

@implementation ShrutiASREngine {
    ShrutiImpl *_impl;
    dispatch_queue_t _queue;
    NSString *_modelID;
    BOOL _sessionActive;
    uint32_t _beamWidth;
    std::vector<float> _samples;
}

@synthesize modelID = _modelID;

- (nullable instancetype)initWithModelDirectoryURL:(NSURL *)modelDirectoryURL
                                           modelID:(NSString *)modelID
                                             error:(NSError **)error {
    self = [super init];
    if (!self) return nil;

    _modelID = [modelID copy];
    if (!SpeakyLoadOrtApiBase()) {
        if (error) {
            *error = [NSError errorWithDomain:kShrutiErrorDomain code:1 userInfo:@{
                NSLocalizedDescriptionKey: @"ONNX Runtime is not available for the Shruti model."
            }];
        }
        return nil;
    }
    auto impl = std::make_unique<ShrutiImpl>();
    try {
        NSData *metaData = [NSData dataWithContentsOfURL:[modelDirectoryURL URLByAppendingPathComponent:@"shruti.json"]];
        if (!metaData) {
            @throw [NSException exceptionWithName:@"ShrutiModelError" reason:@"Missing shruti.json" userInfo:nil];
        }
        id root = [NSJSONSerialization JSONObjectWithData:metaData options:0 error:nil];
        if (![root isKindOfClass:[NSDictionary class]]) {
            @throw [NSException exceptionWithName:@"ShrutiModelError" reason:@"Invalid shruti.json" userInfo:nil];
        }
        NSDictionary *rootDict = (NSDictionary *)root;
        NSDictionary *cfg = [rootDict[@"config"] isKindOfClass:[NSDictionary class]] ? rootDict[@"config"] : @{};
        NSArray<NSString *> *vocabArr = [rootDict[@"vocab"] isKindOfClass:[NSArray class]] ? rootDict[@"vocab"] : @[];
        NSArray<NSString *> *langs = [cfg[@"languages"] isKindOfClass:[NSArray class]] ? cfg[@"languages"] : @[];

        impl->textLimit = [cfg[@"text"] intValue];
        impl->bos = [cfg[@"bos"] longLongValue];
        impl->eos = [cfg[@"eos"] longLongValue];
        if (cfg[@"hop"]) impl->hop = [cfg[@"hop"] intValue];
        if (cfg[@"max_tokens"]) impl->maxTokens = [cfg[@"max_tokens"] intValue];
        impl->vocab.reserve(vocabArr.count);
        for (NSString *piece in vocabArr) { impl->vocab.push_back(piece.UTF8String ?: ""); }
        impl->vocabSize = (int)impl->vocab.size();
        static const std::vector<std::string> baseTags = {"en", "de", "fr", "es", "it", "nl", "pl"};
        for (NSUInteger i = 0; i < langs.count; i++) {
            std::string code = LowerAscii(langs[i].UTF8String ?: "");
            impl->languages.push_back(code);
            if (code == "en") impl->enTag = impl->textLimit + (int)i;
            bool isBase = std::find(baseTags.begin(), baseTags.end(), code) != baseTags.end();
            if (!isBase && impl->ownLanguage.empty()) {
                impl->ownLanguage = code;
                impl->ownTag = impl->textLimit + (int)i;
            }
        }
        if (impl->ownTag < 0) impl->ownTag = impl->textLimit;
        if (impl->enTag < 0) impl->enTag = impl->textLimit;

        impl->options.SetIntraOpNumThreads((int)MAX(1, MIN((int)[TinyASREngine recommendedThreadCount], 4)));
        impl->options.SetInterOpNumThreads(1);
        impl->options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);

        std::string dir = modelDirectoryURL.path.UTF8String;
        auto makeSession = [&](const char *file) {
            std::string path = dir + "/" + file;
            return std::make_unique<Ort::Session>(impl->env, path.c_str(), impl->options);
        };
        impl->frontend = makeSession("frontend.onnx");
        impl->encoder = makeSession("encoder.onnx");
        impl->decoder = makeSession("decoder.onnx");

        impl->frontendInNames = GetNames(*impl->frontend, true);
        impl->frontendOutNames = GetNames(*impl->frontend, false);
        impl->encoderInNames = GetNames(*impl->encoder, true);
        impl->encoderOutNames = GetNames(*impl->encoder, false);
        impl->decoderInNames = GetNames(*impl->decoder, true);
        impl->decoderOutNames = GetNames(*impl->decoder, false);
        for (auto &s : impl->frontendInNames) impl->frontendInC.push_back(s.c_str());
        for (auto &s : impl->frontendOutNames) impl->frontendOutC.push_back(s.c_str());
        for (auto &s : impl->encoderInNames) impl->encoderInC.push_back(s.c_str());
        for (auto &s : impl->encoderOutNames) impl->encoderOutC.push_back(s.c_str());
        for (auto &s : impl->decoderInNames) impl->decoderInC.push_back(s.c_str());
        for (auto &s : impl->decoderOutNames) impl->decoderOutC.push_back(s.c_str());

        for (size_t i = 2; i < impl->decoderInNames.size(); i++) {
            std::string name = impl->decoderInNames[i];
            int et = 0;
            GetTensorShape(*impl->decoder, i, true, &et);
            StateSpec spec;
            spec.name = name;
            spec.isInt = (et == ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64);
            if (name == "pos") spec.kind = 0;
            else if (name == "hist") spec.kind = 1;
            else if (StartsWith(name, "tap")) spec.kind = 2;
            else if (StartsWith(name, "k")) spec.kind = 3;
            else if (StartsWith(name, "v")) spec.kind = 4;
            else spec.kind = 5;
            impl->stateSpecs.push_back(spec);
        }
        impl->outSpecIndex.assign(impl->decoderOutNames.size() > 1 ? impl->decoderOutNames.size() - 1 : 0, -1);
        for (size_t oi = 1; oi < impl->decoderOutNames.size(); oi++) {
            const std::string &on = impl->decoderOutNames[oi];
            if (!StartsWith(on.c_str(), "new_")) continue;
            std::string base = on.substr(4);
            for (size_t si = 0; si < impl->stateSpecs.size(); si++) {
                if (impl->stateSpecs[si].name == base) {
                    impl->outSpecIndex[oi - 1] = (int)si;
                    break;
                }
            }
        }
    } catch (const Ort::Exception &e) {
        if (error) {
            *error = [NSError errorWithDomain:kShrutiErrorDomain code:1 userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to load Shruti model: %s", e.what()]
            }];
        }
        return nil;
    } catch (NSException *e) {
        if (error) {
            *error = [NSError errorWithDomain:kShrutiErrorDomain code:1 userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Failed to load Shruti model: %@", e.reason ?: @"invalid model files"]
            }];
        }
        return nil;
    }

    _impl = impl.release();
    dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
    _queue = dispatch_queue_create("com.tinyasr.handy.shruti", attr);
    return self;
}

- (void)dealloc {
    delete _impl;
    _impl = nullptr;
}

- (BOOL)startSessionWithLanguage:(NSString *)language
                       beamWidth:(uint32_t)beamWidth
                           error:(NSError **)error {
    return [self startSessionWithLanguage:language beamWidth:beamWidth contextWords:nil error:error];
}

- (BOOL)startSessionWithLanguage:(NSString *)language
                       beamWidth:(uint32_t)beamWidth
                    contextWords:(nullable NSString *)contextWords
                           error:(NSError **)error {
    dispatch_sync(_queue, ^{
        self->_samples.clear();
        self->_sessionActive = YES;
        self->_beamWidth = beamWidth;
    });
    return YES;
}

- (void)pushFloatSamplesData:(NSData *)pcmFloat32Data
                   onPreview:(nullable ASRPreviewBlock)onPreview {
    if (pcmFloat32Data.length < sizeof(float)) return;
    __weak ShrutiASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        ShrutiASREngine *s = weakSelf;
        if (!s || !s->_sessionActive || !s->_impl) return;
        size_t count = pcmFloat32Data.length / sizeof(float);
        const float *ptr = (const float *)pcmFloat32Data.bytes;
        s->_samples.insert(s->_samples.end(), ptr, ptr + count);
    });
}

- (DState)initStateForBatch:(int)batch {
    DState st;
    st.batch = batch;
    st.past = 0;
    st.pos = 0;
    st.ints.resize(_impl->stateSpecs.size());
    st.floats.resize(_impl->stateSpecs.size());
    for (size_t i = 0; i < _impl->stateSpecs.size(); i++) {
        const StateSpec &sp = _impl->stateSpecs[i];
        switch (sp.kind) {
            case 0:
                st.ints[i] = {0};
                break;
            case 1:
                st.ints[i].assign((size_t)batch * 2, 0);
                break;
            case 2:
                st.floats[i].assign((size_t)batch * 2 * 608, 0.0f);
                break;
            case 3:
            case 4:
                st.floats[i].clear();
                break;
            case 5:
                st.floats[i].assign((size_t)batch * 9 * 512, 0.0f);
                break;
        }
    }
    return st;
}

- (DState)selectRows:(const DState &)src indices:(const std::vector<int> &)indices {
    DState dst;
    dst.batch = (int)indices.size();
    dst.past = src.past;
    dst.pos = src.pos;
    dst.ints.resize(src.ints.size());
    dst.floats.resize(src.floats.size());
    for (size_t i = 0; i < _impl->stateSpecs.size(); i++) {
        const StateSpec &sp = _impl->stateSpecs[i];
        if (sp.kind == 0) {
            dst.ints[i] = src.ints[i];
            continue;
        }
        if (sp.isInt) {
            size_t row = src.batch > 0 ? src.ints[i].size() / (size_t)src.batch : 0;
            dst.ints[i].resize(row * indices.size());
            for (size_t b = 0; b < indices.size(); b++) {
                int s = indices[b];
                if (s < 0 || s >= src.batch) s = 0;
                if (row > 0) {
                    memcpy(dst.ints[i].data() + b * row, src.ints[i].data() + (size_t)s * row, row * sizeof(int64_t));
                }
            }
        } else {
            size_t row = src.batch > 0 ? src.floats[i].size() / (size_t)src.batch : 0;
            dst.floats[i].resize(row * indices.size());
            for (size_t b = 0; b < indices.size(); b++) {
                int s = indices[b];
                if (s < 0 || s >= src.batch) s = 0;
                if (row > 0) {
                    memcpy(dst.floats[i].data() + b * row, src.floats[i].data() + (size_t)s * row, row * sizeof(float));
                }
            }
        }
    }
    return dst;
}

- (std::vector<float>)decodeStepWithTokens:(const std::vector<int64_t> &)tokens
                                     state:(DState *)state
                                     cross:(const std::vector<float> &)cross
                                 crossFrames:(int)crossFrames {
    int B = (int)tokens.size();
    int past = state->past;
    auto memInfo = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    std::vector<Ort::Value> inputs;
    inputs.reserve(_impl->decoderInNames.size());

    std::vector<int64_t> tokenShape = {B, 1};
    inputs.push_back(Ort::Value::CreateTensor<int64_t>(memInfo, const_cast<int64_t *>(tokens.data()), tokens.size(),
                                                       tokenShape.data(), tokenShape.size()));
    std::vector<int64_t> crossShape = {1, (int64_t)crossFrames, 7168};
    inputs.push_back(Ort::Value::CreateTensor<float>(memInfo, const_cast<float *>(cross.data()), cross.size(),
                                                      crossShape.data(), crossShape.size()));

    int64_t posValue = state->pos;
    std::vector<int64_t> posShape = {1};
    for (size_t i = 0; i < _impl->stateSpecs.size(); i++) {
        const StateSpec &sp = _impl->stateSpecs[i];
        switch (sp.kind) {
            case 0: {
                inputs.push_back(Ort::Value::CreateTensor<int64_t>(memInfo, &posValue, 1,
                                                                   posShape.data(), posShape.size()));
                break;
            }
            case 1: {
                std::vector<int64_t> shape = {B, 2};
                inputs.push_back(Ort::Value::CreateTensor<int64_t>(memInfo, state->ints[i].data(),
                                                                   state->ints[i].size(), shape.data(), shape.size()));
                break;
            }
            case 2: {
                std::vector<int64_t> shape = {B, 2, 608};
                inputs.push_back(Ort::Value::CreateTensor<float>(memInfo, state->floats[i].data(),
                                                                 state->floats[i].size(), shape.data(), shape.size()));
                break;
            }
            case 3: {
                std::vector<int64_t> shape = {B, 2, past, 48};
                float *ptr = state->floats[i].empty() ? nullptr : state->floats[i].data();
                inputs.push_back(Ort::Value::CreateTensor<float>(memInfo, ptr, state->floats[i].size(),
                                                                 shape.data(), shape.size()));
                break;
            }
            case 4: {
                std::vector<int64_t> shape = {B, 2, past, 64};
                float *ptr = state->floats[i].empty() ? nullptr : state->floats[i].data();
                inputs.push_back(Ort::Value::CreateTensor<float>(memInfo, ptr, state->floats[i].size(),
                                                                 shape.data(), shape.size()));
                break;
            }
            case 5: {
                std::vector<int64_t> shape = {B, 9, 512};
                inputs.push_back(Ort::Value::CreateTensor<float>(memInfo, state->floats[i].data(),
                                                                 state->floats[i].size(), shape.data(), shape.size()));
                break;
            }
        }
    }

    std::vector<Ort::Value> outputs = _impl->decoder->Run(
        Ort::RunOptions{nullptr},
        _impl->decoderInC.data(),
        inputs.data(),
        inputs.size(),
        _impl->decoderOutC.data(),
        _impl->decoderOutC.size());

    auto logitsInfo = outputs[0].GetTensorTypeAndShapeInfo();
    auto logitsShape = logitsInfo.GetShape();
    int64_t logitsCount = logitsInfo.GetElementCount();
    std::vector<float> logits((size_t)logitsCount);
    if (logitsCount > 0) {
        memcpy(logits.data(), outputs[0].GetTensorData<float>(), (size_t)logitsCount * sizeof(float));
    }
    (void)logitsShape;

    DState next;
    next.batch = B;
    next.past = past + 1;
    next.ints.resize(_impl->stateSpecs.size());
    next.floats.resize(_impl->stateSpecs.size());
    for (size_t oi = 1; oi < outputs.size(); oi++) {
        int si = (oi - 1 < _impl->outSpecIndex.size()) ? _impl->outSpecIndex[oi - 1] : -1;
        if (si < 0) continue;
        const StateSpec &sp = _impl->stateSpecs[si];
        auto info = outputs[oi].GetTensorTypeAndShapeInfo();
        int64_t count = info.GetElementCount();
        if (sp.kind == 0) {
            int64_t v = 0;
            if (count > 0) v = outputs[oi].GetTensorData<int64_t>()[0];
            next.pos = v;
            next.ints[si] = {v};
        } else if (sp.isInt) {
            next.ints[si].resize((size_t)count);
            if (count > 0) memcpy(next.ints[si].data(), outputs[oi].GetTensorData<int64_t>(), (size_t)count * sizeof(int64_t));
        } else {
            next.floats[si].resize((size_t)count);
            if (count > 0) memcpy(next.floats[si].data(), outputs[oi].GetTensorData<float>(), (size_t)count * sizeof(float));
        }
    }
    *state = std::move(next);
    return logits;
}

- (std::vector<float>)encodeWindow:(const std::vector<float> &)audio crossFrames:(int *)outFrames {
    auto memInfo = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    int64_t N = (int64_t)audio.size();
    std::vector<int64_t> audioShape = {1, N};
    std::vector<Ort::Value> feInputs;
    feInputs.push_back(Ort::Value::CreateTensor<float>(memInfo, const_cast<float *>(audio.data()), audio.size(),
                                                       audioShape.data(), audioShape.size()));
    std::vector<Ort::Value> feOutputs = _impl->frontend->Run(
        Ort::RunOptions{nullptr},
        _impl->frontendInC.data(),
        feInputs.data(),
        feInputs.size(),
        _impl->frontendOutC.data(),
        _impl->frontendOutC.size());
    auto featInfo = feOutputs[0].GetTensorTypeAndShapeInfo();
    auto featShape = featInfo.GetShape();
    int64_t T = featShape.size() >= 2 ? featShape[1] : 0;
    int64_t D = featShape.size() >= 3 ? featShape[2] : 80;
    int64_t featCount = featInfo.GetElementCount();
    std::vector<float> feats((size_t)featCount);
    if (featCount > 0) memcpy(feats.data(), feOutputs[0].GetTensorData<float>(), (size_t)featCount * sizeof(float));

    std::vector<int64_t> featShapeVec = {1, T, D};
    int64_t framesValue = N / _impl->hop;
    std::vector<int64_t> framesShape = {1};
    std::vector<Ort::Value> encInputs;
    encInputs.push_back(Ort::Value::CreateTensor<float>(memInfo, feats.data(), feats.size(),
                                                        featShapeVec.data(), featShapeVec.size()));
    encInputs.push_back(Ort::Value::CreateTensor<int64_t>(memInfo, &framesValue, 1,
                                                          framesShape.data(), framesShape.size()));
    std::vector<Ort::Value> encOutputs = _impl->encoder->Run(
        Ort::RunOptions{nullptr},
        _impl->encoderInC.data(),
        encInputs.data(),
        encInputs.size(),
        _impl->encoderOutC.data(),
        _impl->encoderOutC.size());
    auto crossInfo = encOutputs[0].GetTensorTypeAndShapeInfo();
    auto crossShape = crossInfo.GetShape();
    int64_t crossCount = crossInfo.GetElementCount();
    std::vector<float> cross((size_t)crossCount);
    if (crossCount > 0) memcpy(cross.data(), encOutputs[0].GetTensorData<float>(), (size_t)crossCount * sizeof(float));
    if (outFrames) {
        *outFrames = crossShape.size() >= 2 ? (int)crossShape[1] : 0;
    }
    return cross;
}

static void LogSoftmaxRow(float *row, int n) {
    float m = -INFINITY;
    for (int i = 0; i < n; i++) if (row[i] > m) m = row[i];
    double sum = 0.0;
    for (int i = 0; i < n; i++) {
        row[i] = (float)std::exp((double)row[i] - (double)m);
        sum += row[i];
    }
    double logSum = std::log(sum > 0.0 ? sum : 1.0);
    for (int i = 0; i < n; i++) {
        row[i] = (float)((double)row[i] > 0.0 ? std::log((double)row[i]) - logSum : -1e30);
    }
}

- (NSString *)detokenize:(const std::vector<int64_t> &)ids {
    std::string out;
    std::vector<unsigned char> raw;
    auto flushRaw = [&]() {
        if (raw.empty()) return;
        out.append((const char *)raw.data(), raw.size());
        raw.clear();
    };
    for (int64_t id : ids) {
        if (id < 0 || id >= (int64_t)_impl->vocab.size()) continue;
        const std::string &p = _impl->vocab[(size_t)id];
        if (p.size() == 6 && p[0] == '<' && p[1] == '0' && p[2] == 'x' && p[5] == '>') {
            char hex[3] = {p[3], p[4], 0};
            unsigned int byteVal = 0;
            if (sscanf(hex, "%x", &byteVal) == 1) raw.push_back((unsigned char)byteVal);
            continue;
        }
        flushRaw();
        if (!(p.size() >= 2 && p.front() == '<' && p.back() == '>')) {
            out += p;
        }
    }
    flushRaw();
    const std::string marker = "\xE2\x96\x81"; // ▁
    size_t pos = 0;
    while ((pos = out.find(marker, pos)) != std::string::npos) {
        out.replace(pos, marker.size(), " ");
        pos += 1;
    }
    while (!out.empty() && (out.front() == ' ' || out.front() == '\n' || out.front() == '\t')) out.erase(out.begin());
    while (!out.empty() && (out.back() == ' ' || out.back() == '\n' || out.back() == '\t')) out.pop_back();
    return [NSString stringWithUTF8String:out.c_str()] ?: @"";
}

- (NSString *)transcribeWindow:(const std::vector<float> &)audio {
    int crossFrames = 0;
    std::vector<float> cross = [self encodeWindow:audio crossFrames:&crossFrames];
    if (crossFrames <= 0) return @"";
    int V = _impl->vocabSize;
    DState st = [self initStateForBatch:1];

    std::vector<int64_t> bosTok = {_impl->bos};
    std::vector<float> lg = [self decodeStepWithTokens:bosTok state:&st cross:cross crossFrames:crossFrames];
    if ((int)lg.size() < V) return @"";
    // Pick language tag: model's own language or English.
    int chosenTag = _impl->ownTag;
    if (_impl->enTag >= 0 && _impl->enTag < V && _impl->ownTag >= 0 && _impl->ownTag < V) {
        if (lg[(size_t)_impl->enTag] > lg[(size_t)_impl->ownTag]) chosenTag = _impl->enTag;
    }
    std::vector<int64_t> tagTok = {(int64_t)chosenTag};
    lg = [self decodeStepWithTokens:tagTok state:&st cross:cross crossFrames:crossFrames];
    if ((int)lg.size() < V) return @"";
    for (int i = _impl->textLimit; i < V; i++) lg[(size_t)i] = -1e30f;

    int seconds = (int)(audio.size() / 16000);
    int cap = std::min(_impl->maxTokens - 2, (int)((double)audio.size() / 16000.0 * 12.0 + 8.0));
    if (cap < 1) cap = 1;
    (void)seconds;

    double beamWidthD = _beamWidth > 0 ? _beamWidth : 5.0;
    int beams = MAX(1, (int)beamWidthD);
    beams = MIN(beams, 5);

    // First-token distribution
    LogSoftmaxRow(lg.data(), V);
    std::vector<std::pair<float, int>> top;
    top.reserve(V);
    for (int i = 0; i < _impl->textLimit; i++) top.push_back({lg[(size_t)i], i});
    int initCount = MIN(beams, (int)top.size());
    std::partial_sort(top.begin(), top.begin() + initCount, top.end(),
                      [](const auto &a, const auto &b) { return a.first > b.first; });

    std::vector<std::vector<int64_t>> seqs;
    std::vector<double> scores;
    std::vector<std::pair<double, std::vector<int64_t>>> finished;
    for (int i = 0; i < initCount; i++) {
        int k = top[i].second;
        double sc = top[i].first;
        if (k == (int)_impl->eos) {
            finished.push_back({sc, {}});
        } else {
            seqs.push_back({(int64_t)k});
            scores.push_back(sc);
        }
    }

    auto norm = [](double sc, const std::vector<int64_t> &s) -> double {
        return sc / (double)(s.size() + 1);
    };

    if (!seqs.empty()) {
        std::vector<int> repeatIdx(seqs.size(), 0);
        DState beamState = [self selectRows:st indices:repeatIdx];

        for (int step = 1; step < cap; step++) {
            if (seqs.empty()) break;
            std::vector<int64_t> tokens;
            tokens.reserve(seqs.size());
            for (auto &s : seqs) tokens.push_back(s.back());
            std::vector<float> logits = [self decodeStepWithTokens:tokens state:&beamState cross:cross crossFrames:crossFrames];
            int B = (int)tokens.size();
            if ((int)logits.size() < B * V) break;

            struct Cand { double score; int b; int k; };
            std::vector<Cand> cands;
            cands.reserve((size_t)B * V);
            for (int b = 0; b < B; b++) {
                float *row = logits.data() + (size_t)b * V;
                for (int i = _impl->textLimit; i < V; i++) row[i] = -1e30f;
                LogSoftmaxRow(row, V);
                for (int k = 0; k < _impl->textLimit; k++) {
                    cands.push_back({scores[(size_t)b] + (double)row[k], b, k});
                }
            }
            int keep = MIN((int)cands.size(), 2 * beams);
            std::partial_sort(cands.begin(), cands.begin() + keep, cands.end(),
                              [](const Cand &a, const Cand &b) { return a.score > b.score; });

            std::vector<std::vector<int64_t>> newSeqs;
            std::vector<double> newScores;
            std::vector<int> src;
            for (int i = 0; i < keep; i++) {
                const Cand &c = cands[(size_t)i];
                if (c.k == (int)_impl->eos) {
                    finished.push_back({c.score, seqs[(size_t)c.b]});
                } else {
                    std::vector<int64_t> ns = seqs[(size_t)c.b];
                    ns.push_back((int64_t)c.k);
                    newSeqs.push_back(std::move(ns));
                    newScores.push_back(c.score);
                    src.push_back(c.b);
                }
                if ((int)newSeqs.size() == beams) break;
            }

            double bestDone = -INFINITY;
            for (auto &f : finished) bestDone = std::max(bestDone, norm(f.first, f.second));
            double bestLive = -INFINITY;
            for (size_t i = 0; i < newScores.size(); i++) bestLive = std::max(bestLive, norm(newScores[i], newSeqs[i]));
            if ((int)finished.size() >= beams && (newScores.empty() || bestLive < bestDone)) {
                break;
            }
            if (newSeqs.empty()) break;
            beamState = [self selectRows:beamState indices:src];
            seqs = std::move(newSeqs);
            scores = std::move(newScores);
        }
        if (finished.empty()) {
            for (size_t i = 0; i < seqs.size(); i++) finished.push_back({scores[i], seqs[i]});
        }
    }

    if (finished.empty()) return @"";
    auto best = std::max_element(finished.begin(), finished.end(),
        [&](const auto &a, const auto &b) { return norm(a.first, a.second) < norm(b.first, b.second); });
    return [self detokenize:best->second];
}

- (NSString *)transcribeSamples:(const std::vector<float> &)samples {
    if (!_impl || samples.empty()) return @"";
    float maxAbs = 0.0f;
    for (float v : samples) maxAbs = std::max(maxAbs, std::fabs(v));
    if (maxAbs < 1e-4f) return @"";

    size_t total = samples.size();
    int windows = (int)std::ceil((double)total / (_impl->windowSeconds * 16000.0));
    windows = std::max(1, windows);
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    size_t base = total / (size_t)windows;
    size_t rem = total % (size_t)windows;
    size_t offset = 0;
    for (int i = 0; i < windows; i++) {
        size_t len = base + ((size_t)i < rem ? 1 : 0);
        if (len == 0) continue;
        std::vector<float> chunk(samples.begin() + (long)offset, samples.begin() + (long)(offset + len));
        offset += len;
        NSString *text = [self transcribeWindow:chunk];
        if (text.length > 0) [parts addObject:text];
    }
    return [parts componentsJoinedByString:@" "];
}

- (void)finishSessionWithCompletion:(ASRCompletionBlock)completion {
    __weak ShrutiASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        ShrutiASREngine *s = weakSelf;
        if (!s || !s->_sessionActive || !s->_impl) {
            if (completion) completion(@"", 0.0, 0.0);
            return;
        }
        s->_sessionActive = NO;
        double audioSeconds = (double)s->_samples.size() / 16000.0;
        if (s->_samples.size() < 1600) {
            s->_samples.clear();
            if (completion) completion(@"", audioSeconds, 0.0);
            return;
        }
        CFTimeInterval t0 = CACurrentMediaTime();
        NSString *text = nil;
        try {
            text = [s transcribeSamples:s->_samples];
        } catch (const std::exception &e) {
            text = @"";
            NSLog(@"Shruti transcription failed: %s", e.what());
        }
        double decodeSeconds = CACurrentMediaTime() - t0;
        s->_samples.clear();
        if (completion) completion(text ?: @"", audioSeconds, decodeSeconds);
    });
}

- (void)cancelSession {
    __weak ShrutiASREngine *weakSelf = self;
    dispatch_async(_queue, ^{
        ShrutiASREngine *s = weakSelf;
        if (!s) return;
        s->_sessionActive = NO;
        s->_samples.clear();
    });
}

@end
