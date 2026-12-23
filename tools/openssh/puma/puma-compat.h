#ifndef AQT_PUMA_COMPAT_H
#define AQT_PUMA_COMPAT_H
/* Mac OS X 10.1 (Puma) system headers lack socklen_t, which is used by
   OpenSSH and its compatibility code. */
#include <sys/types.h>
/* 10.1's <sys/mount.h> uses CIRCLEQ_* without including <sys/queue.h>.
   Include the system queue header explicitly: OpenSSH's compatibility
   <sys/queue.h> intentionally drops CIRCLEQ. */
#include "/usr/include/sys/queue.h"

typedef unsigned int socklen_t;

/* 10.1's <ctype.h> only provides function-like macros and declares no real
   functions.  OpenSSH's charclass.h takes the addresses of these functions,
   and libSystem does export them, so expose the real functions. */
#include <ctype.h>
#undef isalnum
#undef isalpha
#undef isblank
#undef iscntrl
#undef isdigit
#undef isgraph
#undef islower
#undef isprint
#undef ispunct
#undef isspace
#undef isupper
#undef isxdigit
int isalnum(int);
int isalpha(int);
int isblank(int);
int iscntrl(int);
int isdigit(int);
int isgraph(int);
int islower(int);
int isprint(int);
int ispunct(int);
int isspace(int);
int isupper(int);
int isxdigit(int);

/* Puma's <sys/signal.h> defines NSIG but not the BSD _NSIG alias used by
   OpenSSH's pselect() compatibility code. */
#ifndef _NSIG
#define _NSIG NSIG
#endif
#endif
