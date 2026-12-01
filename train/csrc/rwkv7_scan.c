#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define HD 32
#define CKP 16

int32_t juxu_write_file_bytes(const char *path, const char *data, int32_t len) {
    FILE *fp = fopen(path, "wb");
    if (!fp) return -1;
    size_t written = (len > 0) ? fwrite(data, 1, (size_t)len, fp) : 0;
    int rc = fclose(fp);
    return (written == (size_t)len && rc == 0) ? 0 : -1;
}

void *juxu_bin_open(const char *path) {
    return (void *)fopen(path, "wb");
}

void juxu_bin_u8(void *fp, int32_t v) {
    if (!fp) return;
    uint8_t b = (uint8_t)(v & 0xFF);
    fwrite(&b, 1, 1, (FILE *)fp);
}

void juxu_bin_u16(void *fp, int32_t v) {
    if (!fp) return;
    uint8_t b[2] = { (uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF) };
    fwrite(b, 1, 2, (FILE *)fp);
}

void juxu_bin_u32(void *fp, int32_t v) {
    if (!fp) return;
    uint32_t u = (uint32_t)v;
    uint8_t b[4] = {
        (uint8_t)(u & 0xFF), (uint8_t)((u >> 8) & 0xFF),
        (uint8_t)((u >> 16) & 0xFF), (uint8_t)((u >> 24) & 0xFF)
    };
    fwrite(b, 1, 4, (FILE *)fp);
}

void juxu_bin_f32(void *fp, float v) {
    if (!fp) return;
    int32_t bits = 0;
    memcpy(&bits, &v, 4);
    juxu_bin_u32(fp, bits);
}

void juxu_bin_str(void *fp, const char *s, int32_t len) {
    if (!fp || !s || len <= 0) return;
    fwrite(s, 1, (size_t)len, (FILE *)fp);
}

void juxu_bin_ptr(void *fp, const uint8_t *p, int32_t off, int32_t len) {
    if (!fp || !p || len <= 0) return;
    fwrite(p + off, 1, (size_t)len, (FILE *)fp);
}

int32_t juxu_bin_tell(void *fp) {
    if (!fp) return 0;
    long pos = ftell((FILE *)fp);
    return (pos >= 0) ? (int32_t)pos : 0;
}

void juxu_bin_align4(void *fp) {
    if (!fp) return;
    int32_t pos = juxu_bin_tell(fp);
    int32_t pad = (4 - (pos % 4)) % 4;
    static const uint8_t zeros[4] = {0, 0, 0, 0};
    if (pad > 0) fwrite(zeros, 1, (size_t)pad, (FILE *)fp);
}

int32_t juxu_bin_close(void *fp) {
    if (!fp) return -1;
    int32_t n = juxu_bin_tell(fp);
    int rc = fclose((FILE *)fp);
    return (rc == 0) ? n : -1;
}

int32_t juxu_f32_to_bits(float v) {
    int32_t bits = 0;
    memcpy(&bits, &v, 4);
    return bits;
}

float juxu_bits_to_f32(int32_t bits) {
    float v = 0.0f;
    memcpy(&v, &bits, 4);
    return v;
}

void juxu_rwkv7_scan_fwd_cpu(
    const float *r,
    const float *k_hat,
    const float *v,
    const float *w_dec,
    const float *beta,
    const float *bos,
    float *y,
    float *s_ckp,
    int32_t B,
    int32_t T,
    int32_t H,
    int32_t num_ckp
) {
    for (int32_t b = 0; b < B; ++b) {
        for (int32_t h = 0; h < H; ++h) {
            float S[HD][HD];
            memset(S, 0, sizeof(S));
            for (int32_t t = 0; t < T; ++t) {
                if ((t % CKP) == 0) {
                    int32_t c_idx = t / CKP;
                    float *dst = s_ckp + (size_t)(((b * num_ckp + c_idx) * H + h) * HD * HD);
                    memcpy(dst, S, sizeof(S));
                }
                if (bos[b * T + t] > 0.5f) {
                    memset(S, 0, sizeof(S));
                }
                size_t off = (size_t)(((b * T + t) * H + h) * HD);
                const float *rt = r + off;
                const float *kt = k_hat + off;
                const float *vt = v + off;
                const float *wt = w_dec + off;
                const float *bt = beta + off;
                float *yt = y + off;

                for (int32_t i = 0; i < HD; ++i) {
                    float v_pred = 0.0f;
                    for (int32_t j = 0; j < HD; ++j) {
                        float sj = S[i][j] * wt[j];
                        S[i][j] = sj;
                        v_pred += sj * kt[j];
                    }
                    float delta = bt[i] * (vt[i] - v_pred);
                    float out = 0.0f;
                    for (int32_t j = 0; j < HD; ++j) {
                        float ns = S[i][j] + delta * kt[j];
                        S[i][j] = ns;
                        out += ns * rt[j];
                    }
                    yt[i] = out;
                }
            }
        }
    }
}

void juxu_rwkv7_scan_bwd_cpu(
    const float *r,
    const float *k_hat,
    const float *v,
    const float *w_dec,
    const float *beta,
    const float *bos,
    const float *s_ckp,
    const float *dy,
    float *dr,
    float *dk_hat,
    float *dv,
    float *dw_dec,
    float *dbeta,
    int32_t B,
    int32_t T,
    int32_t H,
    int32_t num_ckp
) {
    for (int32_t b = 0; b < B; ++b) {
        for (int32_t h = 0; h < H; ++h) {
            float dS[HD][HD];
            memset(dS, 0, sizeof(dS));
            float s_hist[CKP][HD][HD];
            float s_cur[HD][HD];

            for (int32_t c_idx = num_ckp - 1; c_idx >= 0; --c_idx) {
                int32_t t_start = c_idx * CKP;
                int32_t len = (T - t_start < CKP) ? (T - t_start) : CKP;

                const float *src = s_ckp + (size_t)(((b * num_ckp + c_idx) * H + h) * HD * HD);
                memcpy(s_cur, src, sizeof(s_cur));

                for (int32_t lt = 0; lt < len; ++lt) {
                    int32_t t = t_start + lt;
                    if (bos[b * T + t] > 0.5f) {
                        memset(s_cur, 0, sizeof(s_cur));
                    }
                    memcpy(s_hist[lt], s_cur, sizeof(s_cur));

                    size_t off = (size_t)(((b * T + t) * H + h) * HD);
                    const float *kt = k_hat + off;
                    const float *vt = v + off;
                    const float *wt = w_dec + off;
                    const float *bt = beta + off;

                    for (int32_t i = 0; i < HD; ++i) {
                        float vp = 0.0f;
                        for (int32_t j = 0; j < HD; ++j) {
                            s_cur[i][j] *= wt[j];
                            vp += s_cur[i][j] * kt[j];
                        }
                        float dl = bt[i] * (vt[i] - vp);
                        for (int32_t j = 0; j < HD; ++j) {
                            s_cur[i][j] += dl * kt[j];
                        }
                    }
                }

                for (int32_t lt = len - 1; lt >= 0; --lt) {
                    int32_t t = t_start + lt;
                    size_t off = (size_t)(((b * T + t) * H + h) * HD);
                    const float *rt = r + off;
                    const float *kt = k_hat + off;
                    const float *vt = v + off;
                    const float *wt = w_dec + off;
                    const float *bt = beta + off;
                    const float *dyt = dy + off;

                    float dr_t[HD] = {0};
                    float dk_t[HD] = {0};
                    float dw_t[HD] = {0};
                    int is_bos = (bos[b * T + t] > 0.5f);

                    for (int32_t i = 0; i < HD; ++i) {
                        float sd[HD];
                        float vp = 0.0f;
                        for (int32_t j = 0; j < HD; ++j) {
                            sd[j] = s_hist[lt][i][j] * wt[j];
                            vp += sd[j] * kt[j];
                        }
                        float diff = vt[i] - vp;
                        float delta = bt[i] * diff;

                        float ds_next[HD];
                        float d_delta = 0.0f;
                        for (int32_t j = 0; j < HD; ++j) {
                            float dsn = dS[i][j] + dyt[i] * rt[j];
                            ds_next[j] = dsn;
                            d_delta += dsn * kt[j];
                        }
                        dbeta[off + i] = d_delta * diff;
                        dv[off + i] = d_delta * bt[i];
                        float dvp = -d_delta * bt[i];

                        for (int32_t j = 0; j < HD; ++j) {
                            float s_next_j = sd[j] + delta * kt[j];
                            float d_sd_j = ds_next[j] + dvp * kt[j];
                            dr_t[j] += s_next_j * dyt[i];
                            dk_t[j] += ds_next[j] * delta + dvp * sd[j];
                            dw_t[j] += d_sd_j * s_hist[lt][i][j];
                            dS[i][j] = is_bos ? 0.0f : (d_sd_j * wt[j]);
                        }
                    }
                    memcpy(dr + off, dr_t, sizeof(dr_t));
                    memcpy(dk_hat + off, dk_t, sizeof(dk_t));
                    memcpy(dw_dec + off, dw_t, sizeof(dw_t));
                }
            }
        }
    }
}
