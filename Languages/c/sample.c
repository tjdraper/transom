/*
 * A sample of C, for the tests.
 */
#include <stdio.h>
#include <stdlib.h>
#include "orders.h"

#ifndef ORDERS_MAX
#define ORDERS_MAX 64
#endif

#define SQUARE(x) ((x) * (x)) // a macro with a parameter
#define order_log(fmt, ...) fprintf(stderr, fmt "\n", __VA_ARGS__)
#define SWAP(a, b) \
    do { int tmp = (a); (a) = (b); (b) = tmp; } while (0)

#if defined(ORDERS_DEBUG) && ORDERS_MAX > 8
#pragma message("debugging")
#elif __STDC_VERSION__ >= 201112L
_Static_assert(sizeof(long) >= 4, "long is too short");
#else
#error "C11 is needed"
#endif

typedef unsigned long long order_id;
typedef int (*compare_fn)(const void *, const void *);

enum state { STATE_OPEN, STATE_PAID = 1 << 2, STATE_SHIPPED };

struct order {
    order_id id;
    double total;
    const char *note;
    char code[8];
    unsigned int flags : 3;
    enum state state;
    union { int cents; float ratio; } extra;
};

static const struct order empty_order = { .id = 0, .note = NULL };
extern volatile size_t order_count;

[[nodiscard]] static inline bool is_open(const struct order *order)
{
    return order->state == STATE_OPEN && !(order->flags & 0x1u);
}

static int by_total(const void *left, const void *right)
{
    const struct order *a = left, *b = (const struct order *)right;
    return (a->total > b->total) - (a->total < b->total);
}

__attribute__((unused, format(printf, 1, 2)))
static void report(const char *format, ...);

int main(int argc, char **argv)
{
    struct order orders[ORDERS_MAX] = { [0] = { .id = 1, .total = 9.5e1 } };
    char initial = 'A', newline = '\n';
    const char *text = "Total:\t%5.2f \x41 \u00e9" " and more";
    float rate = .25f;
    long big = 1'000'000L + 0b1010 + 017 + 0xFFull;
    int *cursor = &argc, i;

    for (i = 0; i < argc; ++i) {
        orders[i].total += argv[i][0] * rate;
        if (orders[i].total >= 100) continue;
        else if (is_open(&orders[i])) break;
    }

    qsort(orders, ORDERS_MAX, sizeof orders[0], by_total);
    while (*cursor > 0) *cursor >>= 1;
    do { i--; } while (i > 0 || false);

    switch (orders[0].state) {
    case STATE_OPEN:
        printf(text, orders[0].total);
        goto done;
    default:
        i = argc > 1 ? atoi(argv[1]) : -1;
    }

    compare_fn compare = by_total;
    struct order *copy = malloc(sizeof(*copy));
    if (copy == nullptr)
        return EXIT_FAILURE;
    *copy = (struct order){ .id = 2, .extra.cents = 50 };
    free(copy);

done:
    return compare(&orders[0], &orders[1]) != 0 ? 1 : EXIT_SUCCESS;
}
