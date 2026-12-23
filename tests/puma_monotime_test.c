/* Test the Puma mach_absolute_time() monotime helper.  Runs on any macOS
   host (including the 10.1 VMs) because it only uses mach_timebase_info and
   mach_absolute_time.  Regression: OpenSSH's gettimeofday() fallback goes
   negative when the clock is before 1970, which broke ssh poll timeouts. */
#include <sys/time.h>
#include <stdio.h>
#include <unistd.h>

/* If the helper ever falls back to gettimeofday(), make it return a
   pre-1970 negative wall clock like the Puma VM that exposed the bug. */
static int aqt_fake_gettimeofday(struct timeval *tv, struct timezone *tz)
{
    (void)tz;
    tv->tv_sec = -349495725;
    tv->tv_usec = 194985;
    return 0;
}
#define gettimeofday aqt_fake_gettimeofday
#include "../tools/openssh/puma/puma-monotime.h"
#undef gettimeofday

static int fails = 0;
#define CHECK(c, m) do { if (!(c)) { printf("FAIL: %s\n", m); fails++; } } while (0)

int main(void)
{
    struct timespec a, b;

    (void)aqt_fake_gettimeofday;
    aqt_puma_monotime_ts(&a);
    CHECK(a.tv_sec >= 0, "monotime seconds non-negative");
    CHECK(a.tv_nsec >= 0 && a.tv_nsec < 1000000000L,
          "monotime nanoseconds normalized");

    usleep(25000);
    aqt_puma_monotime_ts(&b);
    CHECK(b.tv_sec > a.tv_sec ||
          (b.tv_sec == a.tv_sec && b.tv_nsec > a.tv_nsec),
          "monotime advances");
    CHECK(b.tv_sec >= 0, "monotime stays non-negative");

    if (fails == 0) { printf("ALL TESTS PASSED\n"); return 0; }
    printf("%d FAILURES\n", fails);
    return 1;
}
