#ifndef RETE_H
#define RETE_H
#include <stdint.h>
#include <stddef.h>
/// Il minimo per far girare una rete ONNX da Swift.
typedef struct Rete Rete;
/// Apre una rete. Con "chip" prova Core ML. Se non riesce rende NULL e scrive il motivo.
Rete *rete_apri(const char *path, int threads, int chip, char *why, size_t whyLen);
/// Un ingresso di numeri e, se lunghezza >= 0, uno con la lunghezza. Il risultato si libera con free(). NULL se non riesce.
float *rete_usa(Rete *r, const char *input, const float *x, const int64_t *shape, size_t dims,
                const char *lenInput, int64_t len, const char *output, size_t *count, char *why, size_t whyLen);
void rete_chiudi(Rete *r);
#endif
