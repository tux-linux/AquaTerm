#ifndef AQT_PUMA_MONOTIME_H
#define AQT_PUMA_MONOTIME_H
/* Mac OS X 10.1 has no clock_gettime(), and OpenSSH's fallback monotime_ts()
   uses gettimeofday().  A VM whose clock is before 1970 returns a negative
   time_t; OpenSSH uses 0.0 as an unset monotime deadline, so every channel
   looked like it had a deadline ~11 years in the future and its select()
   timeout became invalid (EINVAL).  Use mach_absolute_time(), which is
   monotonic and always non-negative. */
#include <sys/time.h>
#include <stdint.h>
#include <mach/mach_time.h>

static void
aqt_puma_monotime_ts(struct timespec *ts)
{
    static mach_timebase_info_data_t tb;
    static int have_tb = 0;
    uint64_t ticks, ns;

    if (!have_tb) {
        if (mach_timebase_info(&tb) != 0 || tb.denom == 0) {
            tb.numer = 1;
            tb.denom = 1;
        }
        have_tb = 1;
    }
    ticks = (uint64_t)mach_absolute_time();
    ns = (ticks / (uint64_t)tb.denom) * (uint64_t)tb.numer +
         ((ticks % (uint64_t)tb.denom) * (uint64_t)tb.numer) /
         (uint64_t)tb.denom;
    ts->tv_sec = (time_t)(ns / 1000000000ULL);
    ts->tv_nsec = (long)(ns % 1000000000ULL);
}
#endif
