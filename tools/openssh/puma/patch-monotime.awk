/^#include "includes.h"/ {
    print
    print "#include \"puma-monotime.h\""
    next
}
/gettimeofday\(&tv, NULL\);/ {
    print "\taqt_puma_monotime_ts(ts);"
    skip = 1
    next
}
skip && /ts->tv_sec = tv\.tv_sec;/ { next }
skip && /ts->tv_nsec = \(long\)tv\.tv_usec \* 1000;/ { skip = 0; next }
{ print }
