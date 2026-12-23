#ifndef AQT_TIGER_COMPAT_H
#define AQT_TIGER_COMPAT_H
/* OpenSSH configure detects modern POSIX/Linux functions provided by
   MacPorts' libMacportsLegacySupport.a on 10.4, but the 10.4 SDK headers
   do not declare them.  Provide the prototypes and AT_* constants. */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdio.h>
#include <time.h>
#include <stddef.h>

#ifndef AT_FDCWD
#define AT_FDCWD -2
#endif
#ifndef AT_EACCESS
#define AT_EACCESS 0x0010
#endif
#ifndef AT_SYMLINK_NOFOLLOW
#define AT_SYMLINK_NOFOLLOW 0x0020
#endif
#ifndef AT_SYMLINK_FOLLOW
#define AT_SYMLINK_FOLLOW 0x0040
#endif
#ifndef AT_REMOVEDIR
#define AT_REMOVEDIR 0x0080
#endif
#ifndef CLOCK_REALTIME
#define CLOCK_REALTIME 0
#endif

typedef int clockid_t;

int openat(int, const char *, int, ...);
int mkdirat(int, const char *, mode_t);
int fstatat(int, const char *, struct stat *, int);
int unlinkat(int, const char *, int);
int utimensat(int, const char *, const struct timespec [2], int);
int clock_gettime(clockid_t, struct timespec *);
int getentropy(void *, size_t);
ssize_t getline(char **, size_t *, FILE *);
char *strndup(const char *, size_t);
#endif
