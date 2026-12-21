// Copyright (C) 2026 Lubos Dolezel
// Detects the race only with an assert-enabled (non-NDEBUG) libobjc, where the second setFixedUp() aborts.
// i386 (legacy runtime) has no protocol fix-up path, so the test passes there trivially.
// Guest test: the first lookups of a protocol's methods may come from several threads at once. Each protocol is
// queried by 8 threads released together, through protocol_copyMethodDescriptionList() and
// protocol_getMethodDescription(); none of them may crash or abort, and every thread must see the protocol's two
// required instance methods. Runs on both architectures (x86_64 uses the modern runtime, i386 the legacy one).
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#define THREADS 8

#define DECLARE(n) \
	@protocol FixupProtocol##n \
	- (void)first:(int)value; \
	- (id)second:(id)object other:(id)other; \
	@optional \
	- (void)third; \
	@end
#define DECLARE8(n) DECLARE(n##0) DECLARE(n##1) DECLARE(n##2) DECLARE(n##3) \
	DECLARE(n##4) DECLARE(n##5) DECLARE(n##6) DECLARE(n##7)
DECLARE8(1) DECLARE8(2) DECLARE8(3) DECLARE8(4) DECLARE8(5) DECLARE8(6) DECLARE8(7) DECLARE8(8)

#define REF(n) @protocol(FixupProtocol##n),
#define REF8(n) REF(n##0) REF(n##1) REF(n##2) REF(n##3) REF(n##4) REF(n##5) REF(n##6) REF(n##7)

static int ready, go;
static Protocol *current;
static unsigned int seen[THREADS];
static BOOL found[THREADS];

static void *worker(void *arg)
{
	long t = (long)arg;
	__atomic_add_fetch(&ready, 1, __ATOMIC_SEQ_CST);
	while (!__atomic_load_n(&go, __ATOMIC_SEQ_CST)) {
	}
	unsigned int count = 0;
	struct objc_method_description *list = protocol_copyMethodDescriptionList(current, YES, YES, &count);
	free(list);
	seen[t] = count;
	found[t] = protocol_getMethodDescription(current, @selector(second:other:), YES, YES).name != NULL;
	return NULL;
}

int main(void)
{
	Protocol *protocols[] = { REF8(1) REF8(2) REF8(3) REF8(4) REF8(5) REF8(6) REF8(7) REF8(8) };
	int total = (int)(sizeof(protocols) / sizeof(protocols[0]));

	for (int i = 0; i < total; i++) {
		pthread_t threads[THREADS];
		current = protocols[i];
		__atomic_store_n(&ready, 0, __ATOMIC_SEQ_CST);
		__atomic_store_n(&go, 0, __ATOMIC_SEQ_CST);
		for (long t = 0; t < THREADS; t++)
			pthread_create(&threads[t], NULL, worker, (void *)t);
		while (__atomic_load_n(&ready, __ATOMIC_SEQ_CST) < THREADS) {
		}
		__atomic_store_n(&go, 1, __ATOMIC_SEQ_CST);
		for (int t = 0; t < THREADS; t++)
			pthread_join(threads[t], NULL);
		for (int t = 0; t < THREADS; t++) {
			if (seen[t] != 2 || !found[t]) {
				printf("FAIL: %s, thread %d: %u required methods, second:other: %s\n",
				       protocol_getName(current), t, seen[t], found[t] ? "found" : "missing");
				return 1;
			}
		}
	}
	printf("PASS: %d protocols x %d threads\n", total, THREADS);
	return 0;
}
