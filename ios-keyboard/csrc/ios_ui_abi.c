/*
 * Pure C11 iOS UIKit / QuartzCore / CoreHaptics ABI Bridge (`ios-keyboard/csrc/ios_ui_abi.c`).
 * Compiles cleanly under `-fapplication-extension` on `ios-app` & `ios-sim-app`,
 * and compiles to safe no-op stubs on `macos` (`geisha test`).
 */

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

#if defined(__APPLE__) && TARGET_OS_IOS

#include <CoreGraphics/CoreGraphics.h>
#include <dispatch/dispatch.h>
#include <objc/message.h>
#include <objc/objc.h>
#include <objc/runtime.h>

/* ---- Apple SDK Extern Constants (Foundation / CoreHaptics) ---- */

extern id const NSRunLoopCommonModes;

extern id const CHHapticEventTypeHapticTransient;
extern id const CHHapticEventParameterIDHapticIntensity;
extern id const CHHapticEventParameterIDHapticSharpness;

extern void *_NSConcreteStackBlock[32];

typedef struct juxu_ios_simple_desc {
    unsigned long reserved;
    unsigned long size;
} juxu_ios_simple_desc_t;

static id make_array_objects(const id *objs, uint64_t count)
{
    Class cls = objc_getClass("NSArray");
    if (cls == Nil) return nil;
    return ((id (*)(id, SEL, const id *, uint64_t))objc_msgSend)((id)cls, sel_registerName("arrayWithObjects:count:"), objs, count);
}

/* ---- Touch Sorting & `objc_msgSendSuper` ---- */

void *juxu_ios_extract_sorted_touches(void *ui_set_ptr)
{
    id setObj = (id)ui_set_ptr;
    if (setObj == nil) return NULL;
    id all = ((id (*)(id, SEL))objc_msgSend)(setObj, sel_registerName("allObjects"));
    if (all == nil) return NULL;
    int64_t cnt = ((int64_t (*)(id, SEL))objc_msgSend)(all, sel_registerName("count"));
    if (cnt <= 1) return (void *)all;

    id buf[32];
    int64_t n = cnt < 32 ? cnt : 32;
    SEL objAtSel = sel_registerName("objectAtIndex:");
    SEL tsSel = sel_registerName("timestamp");
    double ts[32];
    for (int64_t i = 0; i < n; i++) {
        buf[i] = ((id (*)(id, SEL, uint64_t))objc_msgSend)(all, objAtSel, (uint64_t)i);
        ts[i] = ((double (*)(id, SEL))objc_msgSend)(buf[i], tsSel);
    }
    /* Insertion sort ascending by `touch.timestamp` (preserving stability) */
    for (int64_t i = 1; i < n; i++) {
        id keyObj = buf[i];
        double keyTs = ts[i];
        int64_t j = i - 1;
        while (j >= 0 && ts[j] > keyTs) {
            buf[j + 1] = buf[j];
            ts[j + 1] = ts[j];
            j--;
        }
        buf[j + 1] = keyObj;
        ts[j + 1] = keyTs;
    }
    return (void *)make_array_objects(buf, (uint64_t)n);
}

void *juxu_ios_msgSendSuper_hitTest(void *receiver, const char *super_cls_name, void *sel, double px, double py, void *ev)
{
    if (receiver == NULL || super_cls_name == NULL || sel == NULL) return NULL;
    Class supCls = objc_getClass(super_cls_name);
    if (supCls == Nil) return NULL;
    struct objc_super sup = { (id)receiver, supCls };
    typedef id (*fn_t)(struct objc_super *, SEL, CGPoint, id);
    return (void *)((fn_t)objc_msgSendSuper)(&sup, (SEL)sel, CGPointMake(px, py), (id)ev);
}

/* ---- CoreHaptics Shared Driver (`SharedCoreHapticsDriver` 1:1) ---- */

static bool g_haptics_initialized = false;
static id g_haptic_engine = nil;
static id g_key_tap_player = nil;
static id g_soft_tick_player = nil;
static bool g_haptic_running = false;
static int g_haptic_clients = 0;

static void juxu_haptics_rebuild_players_and_start(void);

typedef struct juxu_haptic_stop_blk {
    void *isa;
    int flags;
    int reserved;
    void *invoke;
    void *descriptor;
} juxu_haptic_stop_blk_t;

static juxu_ios_simple_desc_t g_haptic_cb_desc = { 0, sizeof(juxu_haptic_stop_blk_t) };

static void juxu_haptics_on_stopped_main(void *ctx)
{
    int64_t reason = (int64_t)(intptr_t)ctx;
    /* CHHapticEngineStoppedReasonIdleTimeout == 3 */
    if (reason != 3LL) {
        g_haptic_running = false;
    }
}

static void juxu_haptics_stopped_invoke(juxu_haptic_stop_blk_t *b, int64_t reason)
{
    (void)b;
    dispatch_async_f(dispatch_get_main_queue(), (void *)(intptr_t)reason, juxu_haptics_on_stopped_main);
}

static void juxu_haptics_on_reset_main(void *ctx)
{
    (void)ctx;
    juxu_haptics_rebuild_players_and_start();
}

static void juxu_haptics_reset_invoke(juxu_haptic_stop_blk_t *b)
{
    (void)b;
    dispatch_async_f(dispatch_get_main_queue(), NULL, juxu_haptics_on_reset_main);
}

static id make_transient_player(id eng, float intensity, float sharpness)
{
    Class paramCls = objc_getClass("CHHapticEventParameter");
    Class evCls = objc_getClass("CHHapticEvent");
    Class patCls = objc_getClass("CHHapticPattern");
    if (paramCls == Nil || evCls == Nil || patCls == Nil) return nil;

    id pInt = ((id (*)(id, SEL, id, float))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)paramCls, sel_registerName("alloc")),
        sel_registerName("initWithParameterID:value:"),
        CHHapticEventParameterIDHapticIntensity,
        intensity
    );
    id pSharp = ((id (*)(id, SEL, id, float))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)paramCls, sel_registerName("alloc")),
        sel_registerName("initWithParameterID:value:"),
        CHHapticEventParameterIDHapticSharpness,
        sharpness
    );
    id params[2] = { pInt, pSharp };
    id paramArr = make_array_objects(params, 2);

    id ev = ((id (*)(id, SEL, id, id, double))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)evCls, sel_registerName("alloc")),
        sel_registerName("initWithEventType:parameters:relativeTime:"),
        CHHapticEventTypeHapticTransient,
        paramArr,
        0.0
    );
    id events[1] = { ev };
    id evArr = make_array_objects(events, 1);
    id emptyArr = ((id (*)(id, SEL))objc_msgSend)((id)objc_getClass("NSArray"), sel_registerName("array"));

    id err = nil;
    id pat = ((id (*)(id, SEL, id, id, id *))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)patCls, sel_registerName("alloc")),
        sel_registerName("initWithEvents:parameters:error:"),
        evArr,
        emptyArr,
        &err
    );
    ((void (*)(id, SEL))objc_msgSend)(pInt, sel_registerName("release"));
    ((void (*)(id, SEL))objc_msgSend)(pSharp, sel_registerName("release"));
    ((void (*)(id, SEL))objc_msgSend)(ev, sel_registerName("release"));
    if (pat == nil || err != nil) {
        if (pat != nil) ((void (*)(id, SEL))objc_msgSend)(pat, sel_registerName("release"));
        return nil;
    }

    id playerErr = nil;
    id player = ((id (*)(id, SEL, id, id *))objc_msgSend)(
        eng, sel_registerName("createPlayerWithPattern:error:"), pat, &playerErr
    );
    ((void (*)(id, SEL))objc_msgSend)(pat, sel_registerName("release"));
    if (player == nil || playerErr != nil) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(player, sel_registerName("retain"));
}

static void juxu_haptics_rebuild_players_and_start(void)
{
    if (g_haptic_engine == nil) return;
    if (g_key_tap_player != nil) {
        ((void (*)(id, SEL))objc_msgSend)(g_key_tap_player, sel_registerName("release"));
        g_key_tap_player = nil;
    }
    if (g_soft_tick_player != nil) {
        ((void (*)(id, SEL))objc_msgSend)(g_soft_tick_player, sel_registerName("release"));
        g_soft_tick_player = nil;
    }
    g_key_tap_player = make_transient_player(g_haptic_engine, 0.45f, 0.88f);
    g_soft_tick_player = make_transient_player(g_haptic_engine, 0.31f, 0.80f);
    if (g_key_tap_player == nil || g_soft_tick_player == nil) {
        g_haptic_running = false;
        return;
    }
    id startErr = nil;
    bool ok = ((bool (*)(id, SEL, id *))objc_msgSend)(
        g_haptic_engine, sel_registerName("startAndReturnError:"), &startErr
    );
    g_haptic_running = (ok && startErr == nil);
}

static void juxu_haptics_ensure_setup(void)
{
    if (g_haptics_initialized) return;
    g_haptics_initialized = true;

    Class engCls = objc_getClass("CHHapticEngine");
    if (engCls == Nil) return;
    id caps = ((id (*)(id, SEL))objc_msgSend)((id)engCls, sel_registerName("capabilitiesForHardware"));
    if (caps == nil || !((bool (*)(id, SEL))objc_msgSend)(caps, sel_registerName("supportsHaptics"))) {
        return;
    }

    id err = nil;
    id eng = ((id (*)(id, SEL, id *))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)engCls, sel_registerName("alloc")),
        sel_registerName("initAndReturnError:"),
        &err
    );
    if (eng == nil || err != nil) {
        if (eng != nil) ((void (*)(id, SEL))objc_msgSend)(eng, sel_registerName("release"));
        return;
    }

    ((void (*)(id, SEL, bool))objc_msgSend)(eng, sel_registerName("setPlaysHapticsOnly:"), true);
    ((void (*)(id, SEL, bool))objc_msgSend)(eng, sel_registerName("setAutoShutdownEnabled:"), true);

    juxu_haptic_stop_blk_t stopStack = {
        _NSConcreteStackBlock, 0, 0, (void *)juxu_haptics_stopped_invoke, &g_haptic_cb_desc
    };
    void *stopHeap = _Block_copy(&stopStack);
    ((void (*)(id, SEL, void *))objc_msgSend)(eng, sel_registerName("setStoppedHandler:"), stopHeap);
    _Block_release(stopHeap);

    juxu_haptic_stop_blk_t resetStack = {
        _NSConcreteStackBlock, 0, 0, (void *)juxu_haptics_reset_invoke, &g_haptic_cb_desc
    };
    void *resetHeap = _Block_copy(&resetStack);
    ((void (*)(id, SEL, void *))objc_msgSend)(eng, sel_registerName("setResetHandler:"), resetHeap);
    _Block_release(resetHeap);

    g_haptic_engine = eng;
    juxu_haptics_rebuild_players_and_start();
}

static bool juxu_haptics_play_player(id player)
{
    if (player == nil || g_haptic_engine == nil) return false;
    if (!g_haptic_running) {
        id err = nil;
        ((bool (*)(id, SEL, id *))objc_msgSend)(g_haptic_engine, sel_registerName("startAndReturnError:"), &err);
        g_haptic_running = (err == nil);
    }
    id pErr = nil;
    /* CHHapticTimeImmediate == 0.0 */
    if (((bool (*)(id, SEL, double, id *))objc_msgSend)(player, sel_registerName("startAtTime:error:"), 0.0, &pErr)
        && pErr == nil) {
        return true;
    }
    id restartErr = nil;
    if (((bool (*)(id, SEL, id *))objc_msgSend)(g_haptic_engine, sel_registerName("startAndReturnError:"), &restartErr)
        && restartErr == nil) {
        g_haptic_running = true;
        id retryErr = nil;
        if (((bool (*)(id, SEL, double, id *))objc_msgSend)(player, sel_registerName("startAtTime:error:"), 0.0, &retryErr)
            && retryErr == nil) {
            return true;
        }
    }
    g_haptic_running = false;
    return false;
}

void juxu_ios_haptics_acquire(void)
{
    juxu_haptics_ensure_setup();
    g_haptic_clients += 1;
    if (g_haptic_engine != nil && !g_haptic_running) {
        id err = nil;
        bool ok = ((bool (*)(id, SEL, id *))objc_msgSend)(
            g_haptic_engine, sel_registerName("startAndReturnError:"), &err
        );
        g_haptic_running = (ok && err == nil);
    }
}

void juxu_ios_haptics_release(void)
{
    if (g_haptic_clients > 0) g_haptic_clients -= 1;
    if (g_haptic_clients == 0 && g_haptic_engine != nil) {
        ((void (*)(id, SEL, void *))objc_msgSend)(g_haptic_engine, sel_registerName("stopWithCompletionHandler:"), NULL);
        g_haptic_running = false;
    }
}

bool juxu_ios_haptics_play_key_tap(void)
{
    juxu_haptics_ensure_setup();
    return juxu_haptics_play_player(g_key_tap_player);
}

bool juxu_ios_haptics_play_soft_tick(void)
{
    juxu_haptics_ensure_setup();
    return juxu_haptics_play_player(g_soft_tick_player);
}

#else

/* ---- Non-iOS (`macos` unit-test host) Safe No-Op Stubs ---- */

void *juxu_ios_extract_sorted_touches(void *s) { (void)s; return NULL; }
void *juxu_ios_msgSendSuper_hitTest(void *r, const char *c, void *s, double x, double y, void *e) {
    (void)r; (void)c; (void)s; (void)x; (void)y; (void)e; return NULL;
}
void juxu_ios_haptics_acquire(void) {}
void juxu_ios_haptics_release(void) {}
bool juxu_ios_haptics_play_key_tap(void) { return false; }
bool juxu_ios_haptics_play_soft_tick(void) { return false; }

#endif
