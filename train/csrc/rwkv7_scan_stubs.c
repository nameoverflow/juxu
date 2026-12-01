#include <stdint.h>

__attribute__((weak)) void juxu_rwkv7_scan_fwd_cuda(
    int32_t dev,
    const float *r, const float *k_hat, const float *v,
    const float *w_dec, const float *beta, const float *bos,
    float *y, float *s_ckp,
    int32_t B, int32_t T, int32_t H, int32_t num_ckp
) {
    (void)dev; (void)r; (void)k_hat; (void)v; (void)w_dec; (void)beta; (void)bos;
    (void)y; (void)s_ckp; (void)B; (void)T; (void)H; (void)num_ckp;
}

__attribute__((weak)) void juxu_rwkv7_scan_bwd_cuda(
    int32_t dev,
    const float *r, const float *k_hat, const float *v,
    const float *w_dec, const float *beta, const float *bos,
    const float *s_ckp, const float *dy,
    float *dr, float *dk_hat, float *dv, float *dw_dec, float *dbeta,
    int32_t B, int32_t T, int32_t H, int32_t num_ckp
) {
    (void)dev; (void)r; (void)k_hat; (void)v; (void)w_dec; (void)beta; (void)bos;
    (void)s_ckp; (void)dy; (void)dr; (void)dk_hat; (void)dv; (void)dw_dec; (void)dbeta;
    (void)B; (void)T; (void)H; (void)num_ckp;
}
