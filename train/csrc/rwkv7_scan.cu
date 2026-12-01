#include <cuda_runtime.h>
#include <stdint.h>

#define HD 32
#define CKP 16

__global__ void juxu_rwkv7_delta_fwd_kernel(
    const float* __restrict__ r,
    const float* __restrict__ k_hat,
    const float* __restrict__ v,
    const float* __restrict__ w_dec,
    const float* __restrict__ beta,
    const float* __restrict__ bos,
    float* __restrict__ y,
    float* __restrict__ s_ckp,
    int B, int T, int H, int num_ckp
) {
    int bh = blockIdx.x;
    int i = threadIdx.x; // 0..31
    int b = bh / H;
    int h = bh % H;

    float s[HD];
    #pragma unroll
    for (int j = 0; j < HD; ++j) s[j] = 0.0f;

    __shared__ float sh_r[HD];
    __shared__ float sh_k[HD];
    __shared__ float sh_w[HD];

    for (int t = 0; t < T; ++t) {
        if ((t % CKP) == 0) {
            int c_idx = t / CKP;
            int base_ckp = (((b * num_ckp + c_idx) * H + h) * HD + i) * HD;
            #pragma unroll
            for (int j = 0; j < HD; ++j) s_ckp[base_ckp + j] = s[j];
        }
        if (bos[b * T + t] > 0.5f) {
            #pragma unroll
            for (int j = 0; j < HD; ++j) s[j] = 0.0f;
        }
        int off = ((b * T + t) * H + h) * HD;
        sh_r[i] = r[off + i];
        sh_k[i] = k_hat[off + i];
        sh_w[i] = w_dec[off + i];
        __syncwarp();

        float vi = v[off + i];
        float bi = beta[off + i];

        float v_pred = 0.0f;
        #pragma unroll
        for (int j = 0; j < HD; ++j) {
            float sj = s[j] * sh_w[j];
            s[j] = sj;
            v_pred += sj * sh_k[j];
        }
        float delta = bi * (vi - v_pred);
        float out = 0.0f;
        #pragma unroll
        for (int j = 0; j < HD; ++j) {
            float ns = s[j] + delta * sh_k[j];
            s[j] = ns;
            out += ns * sh_r[j];
        }
        y[off + i] = out;
        __syncwarp();
    }
}

__global__ void juxu_rwkv7_delta_bwd_kernel(
    const float* __restrict__ r,
    const float* __restrict__ k_hat,
    const float* __restrict__ v,
    const float* __restrict__ w_dec,
    const float* __restrict__ beta,
    const float* __restrict__ bos,
    const float* __restrict__ s_ckp,
    const float* __restrict__ dy,
    float* __restrict__ dr,
    float* __restrict__ dk_hat,
    float* __restrict__ dv,
    float* __restrict__ dw_dec,
    float* __restrict__ dbeta,
    int B, int T, int H, int num_ckp
) {
    int bh = blockIdx.x;
    int i = threadIdx.x;
    int b = bh / H;
    int h = bh % H;

    float ds[HD];
    #pragma unroll
    for (int j = 0; j < HD; ++j) ds[j] = 0.0f;

    __shared__ float sh_r[CKP][HD];
    __shared__ float sh_k[CKP][HD];
    __shared__ float sh_w[CKP][HD];

    for (int c_idx = num_ckp - 1; c_idx >= 0; --c_idx) {
        int t_start = c_idx * CKP;
        int len = (T - t_start < CKP) ? (T - t_start) : CKP;

        float s_hist[CKP][HD];
        float s_cur[HD];
        int base_ckp = (((b * num_ckp + c_idx) * H + h) * HD + i) * HD;
        #pragma unroll
        for (int j = 0; j < HD; ++j) s_cur[j] = s_ckp[base_ckp + j];

        for (int lt = 0; lt < len; ++lt) {
            int t = t_start + lt;
            if (bos[b * T + t] > 0.5f) {
                #pragma unroll
                for (int j = 0; j < HD; ++j) s_cur[j] = 0.0f;
            }
            #pragma unroll
            for (int j = 0; j < HD; ++j) s_hist[lt][j] = s_cur[j];

            int off = ((b * T + t) * H + h) * HD;
            sh_r[lt][i] = r[off + i];
            sh_k[lt][i] = k_hat[off + i];
            sh_w[lt][i] = w_dec[off + i];
            __syncwarp();

            float vi = v[off + i];
            float bi = beta[off + i];
            float vp = 0.0f;
            #pragma unroll
            for (int j = 0; j < HD; ++j) {
                s_cur[j] *= sh_w[lt][j];
                vp += s_cur[j] * sh_k[lt][j];
            }
            float dl = bi * (vi - vp);
            #pragma unroll
            for (int j = 0; j < HD; ++j) {
                s_cur[j] += dl * sh_k[lt][j];
            }
            __syncwarp();
        }

        for (int lt = len - 1; lt >= 0; --lt) {
            int t = t_start + lt;
            int off = ((b * T + t) * H + h) * HD;
            float dy_i = dy[off + i];
            float vi = v[off + i];
            float bi = beta[off + i];

            float vp = 0.0f;
            float sd[HD];
            #pragma unroll
            for (int j = 0; j < HD; ++j) {
                sd[j] = s_hist[lt][j] * sh_w[lt][j];
                vp += sd[j] * sh_k[lt][j];
            }
            float diff = vi - vp;
            float delta = bi * diff;

            float d_delta = 0.0f;
            float dr_sum_i = 0.0f;
            float dk_sum_i = 0.0f;
            float dw_sum_i = 0.0f;

            float ds_next[HD];
            #pragma unroll
            for (int j = 0; j < HD; ++j) {
                float dsn = ds[j] + dy_i * sh_r[lt][j];
                ds_next[j] = dsn;
                d_delta += dsn * sh_k[lt][j];
            }

            dbeta[off + i] = d_delta * diff;
            dv[off + i] = d_delta * bi;
            float dvp = -d_delta * bi;
            int is_bos = (bos[b * T + t] > 0.5f);

            #pragma unroll
            for (int j = 0; j < HD; ++j) {
                float s_next_j = sd[j] + delta * sh_k[lt][j];
                float d_sd_j = ds_next[j] + dvp * sh_k[lt][j];

                float c_dr = s_next_j * dy_i;
                float c_dk = ds_next[j] * delta + dvp * sd[j];
                float c_dw = d_sd_j * s_hist[lt][j];

                #pragma unroll
                for (int mask = 16; mask > 0; mask >>= 1) {
                    c_dr += __shfl_xor_sync(0xffffffff, c_dr, mask);
                    c_dk += __shfl_xor_sync(0xffffffff, c_dk, mask);
                    c_dw += __shfl_xor_sync(0xffffffff, c_dw, mask);
                }
                if (i == j) {
                    dr_sum_i = c_dr;
                    dk_sum_i = c_dk;
                    dw_sum_i = c_dw;
                }
                ds[j] = is_bos ? 0.0f : (d_sd_j * sh_w[lt][j]);
            }
            dr[off + i] = dr_sum_i;
            dk_hat[off + i] = dk_sum_i;
            dw_dec[off + i] = dw_sum_i;
            __syncwarp();
        }
    }
}

extern "C" void juxu_rwkv7_scan_fwd_cuda(
    int32_t dev,
    const float *r, const float *k_hat, const float *v,
    const float *w_dec, const float *beta, const float *bos,
    float *y, float *s_ckp,
    int32_t B, int32_t T, int32_t H, int32_t num_ckp
) {
    cudaSetDevice(dev);
    juxu_rwkv7_delta_fwd_kernel<<<B * H, HD>>>(
        r, k_hat, v, w_dec, beta, bos, y, s_ckp, B, T, H, num_ckp
    );
}

extern "C" void juxu_rwkv7_scan_bwd_cuda(
    int32_t dev,
    const float *r, const float *k_hat, const float *v,
    const float *w_dec, const float *beta, const float *bos,
    const float *s_ckp, const float *dy,
    float *dr, float *dk_hat, float *dv, float *dw_dec, float *dbeta,
    int32_t B, int32_t T, int32_t H, int32_t num_ckp
) {
    cudaSetDevice(dev);
    juxu_rwkv7_delta_bwd_kernel<<<B * H, HD>>>(
        r, k_hat, v, w_dec, beta, bos, s_ckp, dy,
        dr, dk_hat, dv, dw_dec, dbeta, B, T, H, num_ckp
    );
}
