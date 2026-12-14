// AUv3 with a host-provided parameter editor. No Objective-C calls, allocation
// or file access in the render path. Bus format is planar Float32 stereo.
#import <AVFoundation/AVFoundation.h>
#import <CoreAudioKit/CoreAudioKit.h>
#import <AudioToolbox/AUAudioUnitImplementation.h>
#import "../../Sources/VinylDSP.h"
#include <stdatomic.h>

enum { Profile, Coloration, Noise, Tube, Drive, EQ, BandStart, Fields = 5,
       Count = BandStart + VINYL_EQ_BANDS * Fields };
typedef struct {
    _Atomic(float) parameters[Count];
    atomic_bool bypass;
    VinylDSP *dsp;
    UInt32 capacity;
    float *stereo, *left, *right;
} RenderState;

static void configure(RenderState *s) {
    VinylEQBand bands[VINYL_EQ_BANDS];
    for (int i=0; i<VINYL_EQ_BANDS; i++) {
        int base = BandStart + Fields*i;
        bands[i] = (VinylEQBand){(int)roundf(s->parameters[base+3]),s->parameters[base],
            s->parameters[base+1],s->parameters[base+2],s->parameters[base+4] >= .5f};
    }
    vinyl_configure(s->dsp, (int)roundf(s->parameters[Profile]), s->parameters[Coloration],
        s->parameters[Noise], bands, s->parameters[EQ] >= .5f ? VINYL_EQ_BANDS : 0,
        (unsigned)roundf(s->parameters[Tube]), s->parameters[Drive]);
}

static AUParameter *control(NSString *key, NSString *name, int address, float lo, float hi,
                            AudioUnitParameterUnit unit, NSArray *labels) {
    return [AUParameterTree createParameterWithIdentifier:key name:name address:address
        min:lo max:hi unit:unit unitName:nil flags:kAudioUnitParameterFlag_IsReadable |
        kAudioUnitParameterFlag_IsWritable valueStrings:labels dependentParameters:nil];
}

@interface VTProcessor : AUAudioUnit
@end

@implementation VTProcessor {
    AUAudioUnitBusArray *_inputs, *_outputs;
    AUParameterTree *_controls;
    RenderState _state;
}

- (instancetype)initWithComponentDescription:(AudioComponentDescription)desc
                                    options:(AudioComponentInstantiationOptions)options error:(NSError **)error {
    if (!(self = [super initWithComponentDescription:desc options:options error:error])) return nil;
    AVAudioFormat *fmt = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:2];
    AUAudioUnitBus *input = [[AUAudioUnitBus alloc] initWithFormat:fmt error:error];
    AUAudioUnitBus *output = [[AUAudioUnitBus alloc] initWithFormat:fmt error:error];
    if (!input || !output) return nil;
    input.maximumChannelCount = output.maximumChannelCount = 2;
    _inputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeInput busses:@[input]];
    _outputs = [[AUAudioUnitBusArray alloc] initWithAudioUnit:self busType:AUAudioUnitBusTypeOutput busses:@[output]];
    self.maximumFramesToRender = 4096;
    NSMutableArray *nodes = [@[
        control(@"profile",@"Vinyl",Profile,0,2,kAudioUnitParameterUnit_Indexed,@[@"Hi-Fi",@"Warm",@"Vintage"]),
        control(@"color",@"Coloration",Coloration,0,1,kAudioUnitParameterUnit_Generic,nil),
        control(@"noise",@"Record noise",Noise,0,1,kAudioUnitParameterUnit_Generic,nil),
        control(@"tube",@"Amplifier",Tube,0,5,kAudioUnitParameterUnit_Indexed,
                @[@"Off",@"300B SET",@"KT88 Push-Pull",@"EL84 Chime",@"6L6 Reserve",@"6V6 Velvet"]),
        control(@"drive",@"Saturation",Drive,0,1,kAudioUnitParameterUnit_Generic,nil),
        control(@"eq",@"Equalizer",EQ,0,1,kAudioUnitParameterUnit_Boolean,nil)
    ] mutableCopy];
    for (int i=0; i<Count; i++) atomic_init(&_state.parameters[i],0);
    atomic_init(&_state.bypass,false);
    _state.parameters[Coloration] = .65f;
    _state.parameters[Noise] = .15f;
    _state.parameters[Drive] = .45f;
    _state.parameters[EQ] = 1;
    const float freq[] = {170,350,1100,3200,4200};
    for (int i=0; i<VINYL_EQ_BANDS; i++) {
        int base = BandStart + Fields*i;
        NSString *name = [NSString stringWithFormat:@"Band %d",i+1];
        [nodes addObject:[AUParameterTree createGroupWithIdentifier:[NSString stringWithFormat:@"band%d",i+1]
            name:name children:@[
                control(@"hz",@"Frequency",base,20,20000,kAudioUnitParameterUnit_Hertz,nil),
                control(@"gain",@"Gain",base+1,-12,12,kAudioUnitParameterUnit_Decibels,nil),
                control(@"q",@"Q",base+2,.25,8,kAudioUnitParameterUnit_Generic,nil),
                control(@"shape",@"Shape",base+3,0,2,kAudioUnitParameterUnit_Indexed,@[@"Bell",@"Low shelf",@"High shelf"]),
                control(@"enabled",@"Enabled",base+4,0,1,kAudioUnitParameterUnit_Boolean,nil)
            ]]];
        _state.parameters[base] = freq[i];
        _state.parameters[base+2] = .71f;
        _state.parameters[base+3] = i==0 ? 1 : i==4 ? 2 : 0;
        _state.parameters[base+4] = 1;
    }
    _controls = [AUParameterTree createTreeWithChildren:nodes];
    __weak VTProcessor *weakSelf = self;
    _controls.implementorValueObserver = ^(AUParameter *param, AUValue value) {
        VTProcessor *unit = weakSelf;
        if (unit && isfinite(value)) unit->_state.parameters[param.address] = fminf(param.maxValue,fmaxf(param.minValue,value));
    };
    _controls.implementorValueProvider = ^AUValue(AUParameter *param) {
        VTProcessor *unit = weakSelf;
        return unit ? unit->_state.parameters[param.address] : 0;
    };
    return self;
}

- (AUAudioUnitBusArray *)inputBusses { return _inputs; }
- (AUAudioUnitBusArray *)outputBusses { return _outputs; }
- (NSArray<NSNumber *> *)channelCapabilities { return @[@2,@2]; }
- (AUParameterTree *)parameterTree { return _controls; }
- (BOOL)shouldBypassEffect { return _state.bypass; }
- (void)setShouldBypassEffect:(BOOL)flag { _state.bypass = flag; }

- (BOOL)allocateRenderResourcesAndReturnError:(NSError **)error {
    AVAudioFormat *fmt = _inputs[0].format;
    if (![fmt isEqual:_outputs[0].format] || fmt.channelCount != 2 || fmt.interleaved ||
        fmt.commonFormat != AVAudioPCMFormatFloat32) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:kAudioUnitErr_FormatNotSupported userInfo:nil];
        return NO;
    }
    if (![super allocateRenderResourcesAndReturnError:error]) return NO;
    _state.capacity = self.maximumFramesToRender;
    _state.dsp = vinyl_create(fmt.sampleRate);
    _state.stereo = calloc(_state.capacity,4*sizeof(float));
    if (!_state.dsp || !_state.stereo) {
        [self deallocateRenderResources];
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:kAudioUnitErr_FailedInitialization userInfo:nil];
        return NO;
    }
    _state.left = _state.stereo + _state.capacity*2;
    _state.right = _state.left + _state.capacity;
    return YES;
}

- (void)deallocateRenderResources {
    vinyl_destroy(_state.dsp);
    free(_state.stereo);
    _state.dsp = NULL;
    _state.stereo = NULL;
    [super deallocateRenderResources];
}

- (void)dealloc {
    vinyl_destroy(_state.dsp);
    free(_state.stereo);
}

- (AUInternalRenderBlock)internalRenderBlock {
    RenderState *s = &_state;
    return ^AUAudioUnitStatus(AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
        AVAudioFrameCount frames, NSInteger bus, AudioBufferList *out, const AURenderEvent *events,
        AURenderPullInputBlock pull) {
        if (!s->dsp || !pull) return kAudioUnitErr_NoConnection;
        if (bus != 0 || !out || out->mNumberBuffers != 2) return kAudioUnitErr_InvalidElement;
        if (frames > s->capacity) return kAudioUnitErr_TooManyFramesToProcess;
        for (int ch=0; ch<2; ch++) {
            AudioBuffer *b = &out->mBuffers[ch];
            if (!b->mData) b->mData = ch ? s->right : s->left;
            else if (b->mDataByteSize < frames*sizeof(float)) return kAudio_ParamError;
            b->mDataByteSize = frames*sizeof(float);
        }
        AUAudioUnitStatus status = pull(flags,time,frames,0,out);
        if (status != noErr) return status;
        float *l = out->mBuffers[0].mData, *r = out->mBuffers[1].mData;
        if (!l || !r) return kAudio_ParamError;
        if (*flags & kAudioUnitRenderAction_OutputIsSilence) {
            memset(l,0,frames*sizeof(float)); memset(r,0,frames*sizeof(float));
        }
        for (UInt32 i=0;i<frames;i++) { s->stereo[2*i] = l[i]; s->stereo[2*i+1] = r[i]; }
        UInt32 cursor = 0;
        while (events) {
            if (events->head.eventType == AURenderEventParameter && events->parameter.parameterAddress < Count &&
                isfinite(events->parameter.value)) {
                double offset = (double)events->head.eventSampleTime - time->mSampleTime;
                UInt32 end = (UInt32)fmin(frames,fmax(cursor,offset));
                if (end > cursor) {
                    configure(s);
                    vinyl_process_stereo(s->dsp,s->stereo+2*cursor,end-cursor);
                    cursor = end;
                }
                s->parameters[events->parameter.parameterAddress] = events->parameter.value;
            }
            events = events->head.next;
        }
        configure(s);
        vinyl_process_stereo(s->dsp,s->stereo+2*cursor,frames-cursor);
        if (!s->bypass) {
            *flags &= ~kAudioUnitRenderAction_OutputIsSilence;
            for (UInt32 i=0;i<frames;i++) { l[i]=s->stereo[2*i]; r[i]=s->stereo[2*i+1]; }
        }
        return noErr;
    };
}
@end

@interface VTFactory : NSObject <AUAudioUnitFactory>
@end
@implementation VTFactory
- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {}
- (AUAudioUnit *)createAudioUnitWithComponentDescription:(AudioComponentDescription)description error:(NSError **)error {
    return [[VTProcessor alloc] initWithComponentDescription:description options:0 error:error];
}
@end
