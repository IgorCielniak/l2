/*
 * libl2's contexts used from eight threads at once: each its own context,
 * a shared one, short-lived ones, and evals that fail (an unknown word, a
 * bad address, a throw nothing catches, endless recursion) between good
 * ones; the first thread uses l2_eval_ex too.  Prints how many answers were
 * wrong, each wrong one before it.
 */
#include "l2.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define THREADS 8
#define ROUNDS 250

static atomic_long wrong;
static l2_ctx *shared;

static void want(int ok, long id, const char *what, long got)
{
	if (ok)
		return;
	atomic_fetch_add(&wrong, 1);
	printf("thread %ld: %s: %ld\n", id, what, got);
}

static int eval(l2_ctx *c, const char *text, int64_t *r)
{
	*r = 0;
	return l2_ctx_eval(c, text, (long)strlen(text), r);
}

static void *work(void *arg)
{
	long id = (long)(intptr_t)arg, val = 0;
	unsigned seed = (unsigned)id * 7919 + 1;
	int64_t r;
	char text[128];
	l2_ctx *c = l2_ctx_new();

	want(eval(c, "import stdlib.sl\nimport except.sl\nword val 0 end", &r) == 0, id, "import", r);
	for (int i = 0; i < ROUNDS; i++) {
		seed = seed * 1103515245u + 12345u;
		switch ((seed >> 8) % 10) {
		case 0:
			val = id * 1000000 + i;
			snprintf(text, sizeof text, "word val %ld end", val);
			want(eval(c, text, &r) == 0, id, "definition", r);
			break;
		case 1:
			want(eval(c, "val 3 * 1 +", &r) == 0 && r == val * 3 + 1, id, "value", r);
			break;
		case 2:
			want(eval(c, "val nosuchword", &r) != 0, id, "unknown word", r);
			break;
		case 3:
			want(eval(c, "8 @", &r) != 0, id, "bad address", r);
			break;
		case 4:
			want(eval(c, "7 throw", &r) != 0, id, "uncaught throw", r);
			break;
		case 5:
			want(eval(c, "try val throw catch end", &r) == 0 && r == val, id, "caught throw", r);
			break;
		case 6:
			want(eval(c, "word deeper 1 deeper + end\nnoinline\ndeeper", &r) != 0, id, "recursion", r);
			break;
		case 7: {
			l2_ctx *d = l2_ctx_new();
			want(eval(d, "word val 5 end val", &r) == 0 && r == 5, id, "new context", r);
			l2_ctx_free(d);
			break;
		}
		case 8:
			snprintf(text, sizeof text, "word of%ld %d end of%ld", id, i, id);
			want(eval(shared, text, &r) == 0 && r == i, id, "shared context", r);
			break;
		default:
			if (id != 1)
				break;
			snprintf(text, sizeof text, "word plain %d end plain 1 +", i);
			r = 0;
			want(l2_eval_ex(text, (long)strlen(text), &r) == L2_EVAL_STATUS_OK && r == i + 1, id, "l2_eval_ex", r);
		}
	}
	l2_ctx_free(c);
	return NULL;
}

int main(void)
{
	pthread_t t[THREADS];

	shared = l2_ctx_new();
	for (long i = 0; i < THREADS; i++)
		pthread_create(&t[i], NULL, work, (void *)(intptr_t)(i + 1));
	for (int i = 0; i < THREADS; i++)
		pthread_join(t[i], NULL);
	l2_ctx_free(shared);
	printf("wrong: %ld\n", (long)wrong);
	return wrong != 0;
}
