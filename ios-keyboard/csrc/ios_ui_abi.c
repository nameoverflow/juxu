/*
 * Pure C11 iOS UIKit / QuartzCore / CoreHaptics ABI Bridge (`ios-keyboard/csrc/ios_ui_abi.c`).
 * Compiles cleanly under `-fapplication-extension` on `ios-app` & `ios-sim-app`,
 * and compiles to safe no-op stubs on `macos` (`geisha test`).
 */

#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

#if defined(__APPLE__) && TARGET_OS_IOS

#include <CoreGraphics/CoreGraphics.h>
#include <dispatch/dispatch.h>
#include <objc/message.h>
#include <objc/objc.h>
#include <objc/runtime.h>

/* ---- Apple SDK Extern Constants (UIKit / Foundation / CoreHaptics) ---- */

extern double const UIFontWeightRegular;

extern id const NSFontAttributeName;
extern id const NSForegroundColorAttributeName;
extern id const NSParagraphStyleAttributeName;
extern id const NSRunLoopCommonModes;

extern id const CHHapticEventTypeHapticTransient;
extern id const CHHapticEventParameterIDHapticIntensity;
extern id const CHHapticEventParameterIDHapticSharpness;

extern void *_NSConcreteStackBlock[32];

typedef struct juxu_ios_simple_desc {
    unsigned long reserved;
    unsigned long size;
} juxu_ios_simple_desc_t;

/* ---- Edge Fade Mask Helpers ---- */

static void catransaction_begin_no_actions(void)
{
    Class cls = objc_getClass("CATransaction");
    if (cls == Nil) return;
    ((void (*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("begin"));
    ((void (*)(id, SEL, bool))objc_msgSend)((id)cls, sel_registerName("setDisableActions:"), true);
}

static void catransaction_commit(void)
{
    Class cls = objc_getClass("CATransaction");
    if (cls == Nil) return;
    ((void (*)(id, SEL))objc_msgSend)((id)cls, sel_registerName("commit"));
}

static id make_nsstring_utf8(const char *s)
{
    Class cls = objc_getClass("NSString");
    if (cls == Nil) return nil;
    return ((id (*)(id, SEL, const char *))objc_msgSend)((id)cls, sel_registerName("stringWithUTF8String:"), s ? s : "");
}

static id make_array_objects(const id *objs, uint64_t count)
{
    Class cls = objc_getClass("NSArray");
    if (cls == Nil) return nil;
    return ((id (*)(id, SEL, const id *, uint64_t))objc_msgSend)((id)cls, sel_registerName("arrayWithObjects:count:"), objs, count);
}

static id make_dict_objects_keys(const id *objs, const id *keys, uint64_t count)
{
    Class cls = objc_getClass("NSDictionary");
    if (cls == Nil) return nil;
    return ((id (*)(id, SEL, const id *, const id *, uint64_t))objc_msgSend)(
        (id)cls, sel_registerName("dictionaryWithObjects:forKeys:count:"), objs, keys, count
    );
}

void juxu_ios_init_edge_fade_layer(void *grad_layer_ptr)
{
    id grad = (id)grad_layer_ptr;
    if (grad == nil) return;
    Class colCls = objc_getClass("UIColor");
    Class numCls = objc_getClass("NSNumber");
    id blackCol = ((id (*)(id, SEL))objc_msgSend)((id)colCls, sel_registerName("blackColor"));
    id clearCol = ((id (*)(id, SEL))objc_msgSend)((id)colCls, sel_registerName("clearColor"));
    id solidCg = ((id (*)(id, SEL))objc_msgSend)(blackCol, sel_registerName("CGColor"));
    id clearCg = ((id (*)(id, SEL))objc_msgSend)(clearCol, sel_registerName("CGColor"));
    id cols[3] = { solidCg, solidCg, clearCg };
    id locs[3] = {
        ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), 0.0),
        ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), 0.91),
        ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), 1.0)
    };
    ((void (*)(id, SEL, id))objc_msgSend)(grad, sel_registerName("setColors:"), make_array_objects(cols, 3));
    ((void (*)(id, SEL, id))objc_msgSend)(grad, sel_registerName("setLocations:"), make_array_objects(locs, 3));
    ((void (*)(id, SEL, CGPoint))objc_msgSend)(grad, sel_registerName("setStartPoint:"), CGPointMake(0.0, 0.5));
    ((void (*)(id, SEL, CGPoint))objc_msgSend)(grad, sel_registerName("setEndPoint:"), CGPointMake(1.0, 0.5));
}

void juxu_ios_apply_edge_fade_mask(
    void *grad_layer_ptr,
    void *clip_view_ptr,
    bool has_left,
    bool has_right,
    double avail_w,
    double avail_h
)
{
    id grad = (id)grad_layer_ptr;
    id clipView = (id)clip_view_ptr;
    if (grad == nil || clipView == nil) return;
    id clipLayer = ((id (*)(id, SEL))objc_msgSend)(clipView, sel_registerName("layer"));
    if (clipLayer == nil) return;

    catransaction_begin_no_actions();
    if ((has_left || has_right) && avail_w > 0.0) {
        double fade = 18.0 / avail_w;
        if (fade > 0.25) fade = 0.25;
        Class colCls = objc_getClass("UIColor");
        Class numCls = objc_getClass("NSNumber");
        id blackCol = ((id (*)(id, SEL))objc_msgSend)((id)colCls, sel_registerName("blackColor"));
        id clearCol = ((id (*)(id, SEL))objc_msgSend)((id)colCls, sel_registerName("clearColor"));
        id solidCg = ((id (*)(id, SEL))objc_msgSend)(blackCol, sel_registerName("CGColor"));
        id clearCg = ((id (*)(id, SEL))objc_msgSend)(clearCol, sel_registerName("CGColor"));

        ((void (*)(id, SEL, CGRect))objc_msgSend)(grad, sel_registerName("setFrame:"), CGRectMake(0.0, 0.0, avail_w, avail_h));
        id cols[4] = {
            has_left ? clearCg : solidCg,
            solidCg,
            solidCg,
            has_right ? clearCg : solidCg
        };
        id locs[4] = {
            ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), 0.0),
            ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), has_left ? fade : 0.0),
            ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), has_right ? (1.0 - fade) : 1.0),
            ((id (*)(id, SEL, double))objc_msgSend)((id)numCls, sel_registerName("numberWithDouble:"), 1.0)
        };
        ((void (*)(id, SEL, id))objc_msgSend)(grad, sel_registerName("setColors:"), make_array_objects(cols, 4));
        ((void (*)(id, SEL, id))objc_msgSend)(grad, sel_registerName("setLocations:"), make_array_objects(locs, 4));
        id curMask = ((id (*)(id, SEL))objc_msgSend)(clipLayer, sel_registerName("mask"));
        if (curMask != grad) {
            ((void (*)(id, SEL, id))objc_msgSend)(clipLayer, sel_registerName("setMask:"), grad);
        }
    } else {
        id curMask = ((id (*)(id, SEL))objc_msgSend)(clipLayer, sel_registerName("mask"));
        if (curMask != nil) {
            ((void (*)(id, SEL, id))objc_msgSend)(clipLayer, sel_registerName("setMask:"), nil);
        }
    }
    catransaction_commit();
}

/* ---- Attributed Strings & Text Measurement ---- */

double juxu_ios_measure_text_width(const char *text, void *ui_font)
{
    if (text == NULL || text[0] == '\0' || ui_font == NULL) return 0.0;
    id ns = make_nsstring_utf8(text);
    id objs[1] = { (id)ui_font };
    id keys[1] = { NSFontAttributeName };
    id attrs = make_dict_objects_keys(objs, keys, 1);
    CGSize sz = ((CGSize (*)(id, SEL, id))objc_msgSend)(ns, sel_registerName("sizeWithAttributes:"), attrs);
    return sz.width;
}

double juxu_ios_set_dual_attributed_label(
    void *ui_label,
    const char *primary,
    void *primary_font,
    void *primary_color,
    const char *secondary,
    void *secondary_font,
    void *secondary_color
)
{
    if (ui_label == NULL || primary_font == NULL || primary_color == NULL) return 0.0;
    Class mutAttrCls = objc_getClass("NSMutableAttributedString");
    Class attrCls = objc_getClass("NSAttributedString");
    if (mutAttrCls == Nil || attrCls == Nil) return 0.0;

    id pObjs[2] = { (id)primary_font, (id)primary_color };
    id pKeys[2] = { NSFontAttributeName, NSForegroundColorAttributeName };
    id pDict = make_dict_objects_keys(pObjs, pKeys, 2);

    id allocMut = ((id (*)(id, SEL))objc_msgSend)((id)mutAttrCls, sel_registerName("alloc"));
    id mut = ((id (*)(id, SEL, id, id))objc_msgSend)(
        allocMut, sel_registerName("initWithString:attributes:"), make_nsstring_utf8(primary), pDict
    );

    if (secondary != NULL && secondary[0] != '\0' && secondary_font != NULL && secondary_color != NULL) {
        id sObjs[2] = { (id)secondary_font, (id)secondary_color };
        id sKeys[2] = { NSFontAttributeName, NSForegroundColorAttributeName };
        id sDict = make_dict_objects_keys(sObjs, sKeys, 2);
        id allocSub = ((id (*)(id, SEL))objc_msgSend)((id)attrCls, sel_registerName("alloc"));
        id sub = ((id (*)(id, SEL, id, id))objc_msgSend)(
            allocSub, sel_registerName("initWithString:attributes:"), make_nsstring_utf8(secondary), sDict
        );
        ((void (*)(id, SEL, id))objc_msgSend)(mut, sel_registerName("appendAttributedString:"), sub);
        ((void (*)(id, SEL))objc_msgSend)(sub, sel_registerName("release"));
    }

    ((void (*)(id, SEL, id))objc_msgSend)((id)ui_label, sel_registerName("setAttributedText:"), mut);
    CGSize sz = ((CGSize (*)(id, SEL))objc_msgSend)(mut, sel_registerName("size"));
    ((void (*)(id, SEL))objc_msgSend)(mut, sel_registerName("release"));
    return ceil(sz.width);
}

void juxu_ios_set_radical_attributed_label(
    void *ui_label,
    const char *radicals,
    double font_size,
    void *text_color,
    double line_height_multiple,
    double line_spacing
)
{
    if (ui_label == NULL || text_color == NULL) return;
    Class fontCls = objc_getClass("UIFont");
    Class paraCls = objc_getClass("NSMutableParagraphStyle");
    Class attrCls = objc_getClass("NSAttributedString");
    if (fontCls == Nil || paraCls == Nil || attrCls == Nil) return;

    id para = ((id (*)(id, SEL))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)paraCls, sel_registerName("alloc")),
        sel_registerName("init")
    );
    /* NSTextAlignmentCenter == 1 */
    ((void (*)(id, SEL, int64_t))objc_msgSend)(para, sel_registerName("setAlignment:"), 1LL);
    ((void (*)(id, SEL, double))objc_msgSend)(para, sel_registerName("setLineHeightMultiple:"), line_height_multiple);
    ((void (*)(id, SEL, double))objc_msgSend)(para, sel_registerName("setLineSpacing:"), line_spacing);

    id font = ((id (*)(id, SEL, double, double))objc_msgSend)(
        (id)fontCls, sel_registerName("systemFontOfSize:weight:"), font_size, UIFontWeightRegular
    );
    id objs[3] = { font, (id)text_color, para };
    id keys[3] = { NSFontAttributeName, NSForegroundColorAttributeName, NSParagraphStyleAttributeName };
    id dict = make_dict_objects_keys(objs, keys, 3);

    id attr = ((id (*)(id, SEL, id, id))objc_msgSend)(
        ((id (*)(id, SEL))objc_msgSend)((id)attrCls, sel_registerName("alloc")),
        sel_registerName("initWithString:attributes:"),
        make_nsstring_utf8(radicals),
        dict
    );
    ((void (*)(id, SEL, id))objc_msgSend)((id)ui_label, sel_registerName("setAttributedText:"), attr);
    ((void (*)(id, SEL))objc_msgSend)(attr, sel_registerName("release"));
    ((void (*)(id, SEL))objc_msgSend)(para, sel_registerName("release"));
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

void juxu_ios_init_edge_fade_layer(void *g) { (void)g; }
void juxu_ios_apply_edge_fade_mask(void *g, void *c, bool l, bool r, double w, double h) {
    (void)g; (void)c; (void)l; (void)r; (void)w; (void)h;
}
double juxu_ios_measure_text_width(const char *t, void *f) { (void)t; (void)f; return 0.0; }
double juxu_ios_set_dual_attributed_label(
    void *l, const char *p, void *pf, void *pc, const char *s, void *sf, void *sc
) {
    (void)l; (void)p; (void)pf; (void)pc; (void)s; (void)sf; (void)sc; return 0.0;
}
void juxu_ios_set_radical_attributed_label(
    void *l, const char *r, double f, void *c, double m, double sp
) {
    (void)l; (void)r; (void)f; (void)c; (void)m; (void)sp;
}
void *juxu_ios_extract_sorted_touches(void *s) { (void)s; return NULL; }
void *juxu_ios_msgSendSuper_hitTest(void *r, const char *c, void *s, double x, double y, void *e) {
    (void)r; (void)c; (void)s; (void)x; (void)y; (void)e; return NULL;
}
void juxu_ios_haptics_acquire(void) {}
void juxu_ios_haptics_release(void) {}
bool juxu_ios_haptics_play_key_tap(void) { return false; }
bool juxu_ios_haptics_play_soft_tick(void) { return false; }

#endif
