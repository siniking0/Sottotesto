#include "rete.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#if __has_include(<onnxruntime/onnxruntime_c_api.h>)
#include <onnxruntime/onnxruntime_c_api.h>
#else
#include <onnxruntime_c_api.h>
#endif
#ifdef __APPLE__
extern OrtStatusPtr OrtSessionOptionsAppendExecutionProvider_CoreML(OrtSessionOptions *options, uint32_t flags);
#endif

struct Rete { const OrtApi *g; OrtEnv *env; OrtSessionOptions *opt; OrtSession *s; OrtMemoryInfo *mem; };

static int bad(const OrtApi *g, OrtStatus *st, char *why, size_t n) {
    if (!st) return 0;
    if (why && n) snprintf(why, n, "%s", g->GetErrorMessage(st));
    g->ReleaseStatus(st);
    return 1;
}

void rete_chiudi(Rete *r) {
    if (!r) return;
    if (r->mem) r->g->ReleaseMemoryInfo(r->mem);
    if (r->s) r->g->ReleaseSession(r->s);
    if (r->opt) r->g->ReleaseSessionOptions(r->opt);
    if (r->env) r->g->ReleaseEnv(r->env);
    free(r);
}

Rete *rete_apri(const char *path, int threads, int chip, char *why, size_t n) {
    const OrtApi *g = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (!g) return NULL;
    Rete *r = calloc(1, sizeof(Rete));
    if (!r) return NULL;
    r->g = g;
    if (bad(g, g->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "unr", &r->env), why, n)) goto no;
    if (bad(g, g->CreateSessionOptions(&r->opt), why, n)) goto no;
    if (bad(g, g->SetIntraOpNumThreads(r->opt, threads), why, n)) goto no;
    if (bad(g, g->SetSessionGraphOptimizationLevel(r->opt, ORT_ENABLE_ALL), why, n)) goto no;
#ifdef __APPLE__
    if (chip && bad(g, OrtSessionOptionsAppendExecutionProvider_CoreML(r->opt, 0), why, n)) goto no;
#else
    (void)chip;
#endif
    if (bad(g, g->CreateSession(r->env, path, r->opt, &r->s), why, n)) goto no;
    if (bad(g, g->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &r->mem), why, n)) goto no;
    return r;
no:
    rete_chiudi(r);
    return NULL;
}

float *rete_usa(Rete *r, const char *input, const float *x, const int64_t *shape, size_t dims,
                const char *lenInput, int64_t len, const char *output, size_t *count, char *why, size_t n) {
    const OrtApi *g = r->g;
    OrtValue *in[2] = {NULL, NULL}, *out = NULL;
    OrtTensorTypeAndShapeInfo *info = NULL;
    float *res = NULL, *p = NULL;
    size_t total = 1, k = 0, want = lenInput ? 2 : 1;
    int64_t one = 1;
    const char *names[2] = {input, lenInput};
    for (size_t i = 0; i < dims; i++) total *= (size_t)shape[i];
    *count = 0;
    if (bad(g, g->CreateTensorWithDataAsOrtValue(r->mem, (void *)x, total * sizeof(float), shape, dims, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &in[0]), why, n)) goto end;
    if (want == 2 && bad(g, g->CreateTensorWithDataAsOrtValue(r->mem, &len, sizeof(len), &one, 1, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &in[1]), why, n)) goto end;
    if (bad(g, g->Run(r->s, NULL, names, (const OrtValue *const *)in, want, &output, 1, &out), why, n)) goto end;
    if (bad(g, g->GetTensorTypeAndShape(out, &info), why, n)) goto end;
    if (bad(g, g->GetTensorShapeElementCount(info, &k), why, n)) goto end;
    if (bad(g, g->GetTensorMutableData(out, (void **)&p), why, n)) goto end;
    res = malloc(k * sizeof(float));
    if (res) { memcpy(res, p, k * sizeof(float)); *count = k; }
end:
    if (info) g->ReleaseTensorTypeAndShapeInfo(info);
    if (in[0]) g->ReleaseValue(in[0]);
    if (in[1]) g->ReleaseValue(in[1]);
    if (out) g->ReleaseValue(out);
    return res;
}
