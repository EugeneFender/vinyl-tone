#pragma once
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
struct pw_core;
struct Router;
struct Router *router_new(struct pw_core *core);
void router_destroy(struct Router *router);
int router_apply(struct Router *router, const char *choice, uint32_t sink, uint32_t output, char *labels, int size);
#ifdef __cplusplus
}
#endif
