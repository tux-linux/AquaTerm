#import "AQTSession.h"
#import "AQTCompat.h"
#import "AQTConfig.h"
#import <util.h>
#import <sys/ioctl.h>
#import <sys/select.h>
#import <sys/wait.h>
#import <unistd.h>
#import <fcntl.h>
#import <signal.h>
#import <errno.h>
#import <termios.h>
#import <stdlib.h>
#import <string.h>
#include <stdio.h>
#import <sys/sysctl.h>

@interface AQTSession (Private)
- (void)noteTitle:(NSString *)t;
- (void)handleData:(NSData *)d;
- (void)handleExit:(id)unused;
- (void)readThread:(id)unused;
- (NSString *)processTitle;
@end

static const char *b64_decode(const char *in, int *outLen);

#define AQT_DEFAULT_PATH "/usr/bin:/bin:/usr/sbin:/sbin"

/* Prepend the app's bundled command directory (Contents/Resources/bin) to
   PATH for the shell and everything it starts.  Returns a malloc'd string,
   or NULL when this app has no bundled bin directory (for example an
   embedding host that opens sessions without shipping OpenSSH).  On success
   optionally also returns a malloc'd copy of the bin directory itself. */
static char *bundle_path_with_prepended_bin(char **binPathOut)
{
    NSString *resources = [[NSBundle mainBundle] resourcePath];
    NSString *bin;
    NSString *ssh;
    const char *binC;
    const char *oldPath;
    char *result;
    size_t len;

    if (binPathOut) *binPathOut = NULL;
    if (!resources || ![resources length]) return NULL;
    bin = [resources stringByAppendingPathComponent:@"bin"];
    if (!bin || ![bin length]) return NULL;
    ssh = [bin stringByAppendingPathComponent:@"ssh"];
    if (!ssh || access([ssh fileSystemRepresentation], X_OK) != 0)
        return NULL;
    oldPath = getenv("PATH");
    if (!oldPath || !*oldPath) oldPath = AQT_DEFAULT_PATH;
    binC = [bin fileSystemRepresentation];
    if (binPathOut) {
        *binPathOut = strdup(binC);
        if (!*binPathOut) return NULL;
    }
    len = strlen(binC) + 1 + strlen(oldPath) + 1;
    result = (char *)malloc(len);
    if (!result) {
        if (binPathOut) { free(*binPathOut); *binPathOut = NULL; }
        return NULL;
    }
    snprintf(result, len, "%s:%s", binC, oldPath);
    return result;
}

static void cb_write(void *ctx, const char *data, int len)
{
    [(AQTSession *)ctx writeBytes:data length:len];
}

static void cb_title(void *ctx, const char *title)
{
    [(AQTSession *)ctx noteTitle:
        [NSString stringWithUTF8String:(title ? title : "")]];
}

static void cb_bell(void *ctx)
{
    (void)ctx;
    NSBeep();
}

static void cb_clipboard(void *ctx, const char *b64, int selection)
{
    const char *raw;
    int len = 0;
    NSString *str;
    NSPasteboard *pb;
    (void)ctx; (void)selection;
    if (![[AQTUserDefaults() objectForKey:@"AQTAllowOSC52"] boolValue])
        return;
    raw = b64_decode(b64, &len);
    if (!raw) return;
    str = [[[NSString alloc] initWithData:
        [NSData dataWithBytes:raw length:(unsigned)len]
        encoding:NSUTF8StringEncoding] autorelease];
    free((void *)raw);
    if (!str) return;
    pb = [NSPasteboard generalPasteboard];
    [pb declareTypes:[NSArray arrayWithObject:NSStringPboardType] owner:nil];
    [pb setString:str forType:NSStringPboardType];
}

static int b64_value(unsigned char c)
{
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

static const char *b64_decode(const char *in, int *outLen)
{
    int len = (int)strlen(in);
    char *out = (char *)malloc((size_t)len + 4);
    int i, v = 0, bits = 0, n = 0;
    *outLen = 0;
    if (!out) return NULL;
    for (i = 0; i < len; i++) {
        int c = b64_value((unsigned char)in[i]);
        if (c < 0) continue;
        v = (v << 6) | c;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out[n++] = (char)((v >> bits) & 0xFF);
        }
    }
    out[n] = 0;
    *outLen = n;
    return out;
}


#ifdef AQT_PUMA
/* Read the foreground command line without spawning /bin/ps on every
   busy tick.  Puma's KERN_PROCARGS returns the argument/environment block
   at the tail of the requested buffer. */
static NSString *puma_process_command(pid_t pid)
{
    int mib[3];
    char *buf;
    size_t len = 8192;
    size_t i, j;
    NSMutableString *s;
    buf = (char *)malloc(len);
    if (!buf) return nil;
    memset(buf, 0, len);
    mib[0] = CTL_KERN;
    mib[1] = KERN_PROCARGS;
    mib[2] = (int)pid;
    if (sysctl(mib, 3, buf, &len, NULL, 0) < 0) {
        free(buf);
        return nil;
    }
    i = 0;
    while (i < len) {
        if (buf[i] == '/' && (i == 0 || buf[i - 1] == 0)) {
            j = i + 1;
            while (j < len && buf[j] != 0 &&
                   (unsigned char)buf[j] >= 32 &&
                   (unsigned char)buf[j] < 127)
                j++;
            if (j < len && buf[j] == 0 && j > i + 1) break;
        }
        i++;
    }
    if (i >= len) {
        free(buf);
        return nil;
    }
    s = [NSMutableString string];
    while (i < len && buf[i] != 0) i++;
    while (i < len) {
        int env = 0;
        while (i < len && buf[i] == 0) i++;
        if (i >= len) break;
        j = i;
        while (j < len && buf[j] != 0) {
            unsigned char c = (unsigned char)buf[j];
            if (c < 32 || c >= 127) break;
            if (c == '=') env = 1;
            j++;
        }
        if (j >= len || buf[j] != 0 || env) break;
        if ([s length]) [s appendString:@" "];
        [s appendString:[NSString stringWithUTF8String:buf + i]];
        i = j + 1;
    }
    free(buf);
    if (![s length]) return nil;
    return s;
}
#endif

@implementation AQTSession

- (id)initWithShell:(NSString *)shell cols:(int)c rows:(int)r
           scrollback:(int)sb
{
    return [self initWithShell:shell cols:c rows:r scrollback:sb
              workingDirectory:nil];
}

- (id)initWithShell:(NSString *)shell cols:(int)c rows:(int)r
           scrollback:(int)sb workingDirectory:(NSString *)dir
{
    self = [super init];
    if (!self) return nil;
    if (!shell || ![shell length]) shell = @"/bin/bash";
    shellPath = [shell copy];
    workingDirectory = dir ? [dir copy] : nil;
    cols = c; rows = r;
    aqt_vt_init(&vt, c, r, sb);
    vt.ctx = self;
    vt.writeProc = cb_write;
    vt.titleProc = cb_title;
    vt.clipboardProc = cb_clipboard;
    vt.bellProc = cb_bell;
    title = [[[shellPath lastPathComponent] stringByDeletingPathExtension] copy];
    writeLock = [[NSLock alloc] init];
    pending = [[NSMutableData alloc] init];
    masterFD = wakeRead = wakeWrite = -1;
    stopping = 0;
    alive = NO;

    {
        struct winsize ws;
        char *shellC = strdup([shellPath fileSystemRepresentation]);
        char *cwdC = workingDirectory ? strdup([workingDirectory fileSystemRepresentation]) : NULL;
        char *binPathC = NULL;
        char *pathC = bundle_path_with_prepended_bin(&binPathC);
        ws.ws_row = (unsigned short)r;
        ws.ws_col = (unsigned short)c;
        ws.ws_xpixel = 0;
        ws.ws_ypixel = 0;
        childPID = forkpty(&masterFD, NULL, NULL, &ws);
        if (childPID == 0) {
            char login[512];
            const char *base;
            const char *home = getenv("HOME");
            int fd, is_fish;
            base = strrchr(shellC, '/');
            base = base ? base + 1 : shellC;
            is_fish = (strcmp(base, "fish") == 0 ||
                       strcmp(base, "fish-orig") == 0);
            /* tcsh/csh login scripts (e.g. /etc/csh.login on 10.1) replace
               PATH, discarding the bundled bin directory.  Start them as
               non-login interactive shells so the inherited PATH survives;
               they still read /etc/csh.cshrc and ~/.tcshrc. */
            if (strcmp(base, "tcsh") == 0 || strcmp(base, "csh") == 0)
                snprintf(login, sizeof(login), "%s", base);
            else
                snprintf(login, sizeof(login), "-%s", base);
            for (fd = 3; fd < 256; fd++) close(fd);
            signal(SIGINT, SIG_DFL);
            signal(SIGQUIT, SIG_DFL);
            signal(SIGTERM, SIG_DFL);
            signal(SIGPIPE, SIG_DFL);
            signal(SIGCHLD, SIG_DFL);
            signal(SIGTSTP, SIG_DFL);
#ifdef AQT_PUMA
            setenv("TERM", "xterm", 1);
#else
            setenv("TERM", "xterm-256color", 1);
#endif
            setenv("COLORTERM", "truecolor", 1);
            setenv("TERM_PROGRAM", "AquaTerm", 1);
            setenv("TERM_PROGRAM_VERSION", "1.0", 1);
            if (pathC) setenv("PATH", pathC, 1);
            if (is_fish && binPathC)
                setenv("AQT_BUNDLED_BIN", binPathC, 1);
            if (!getenv("LANG") && !getenv("LC_ALL") && !getenv("LC_CTYPE"))
                setenv("LANG", "en_US.UTF-8", 1);
            if (cwdC && cwdC[0]) {
                if (chdir(cwdC) != 0 && home) chdir(home);
            } else if (home) {
                chdir(home);
            }
            {
                char *argv[4];
                argv[0] = login;
                if (is_fish && binPathC) {
                    /* fish applies fish_user_paths/config.fish during startup;
                       re-prepend the bundled bin after that so it wins over
                       /usr/bin and /opt/local/bin on Tiger. */
                    argv[1] = "--init-command";
                    argv[2] = "set -gx PATH \"$AQT_BUNDLED_BIN\" $PATH; "
                              "set -e AQT_BUNDLED_BIN";
                    argv[3] = NULL;
                } else {
                    argv[1] = NULL;
                }
                execv(shellC, argv);
            }
            _exit(127);
        }
        free(shellC);
        if (cwdC) free(cwdC);
        if (binPathC) free(binPathC);
        if (pathC) free(pathC);
        if (childPID < 0) {
            aqt_vt_free(&vt);
            [writeLock release];
            [pending release];
            [title release];
            [shellPath release];
            [self release];
            return nil;
        }
    }

    fcntl(masterFD, F_SETFL, fcntl(masterFD, F_GETFL) | O_NONBLOCK);
    {
        int p[2];
        if (pipe(p) != 0) {
            close(masterFD);
            kill(childPID, SIGHUP);
            aqt_vt_free(&vt);
            [writeLock release];
            [pending release];
            [title release];
            [shellPath release];
            [self release];
            return nil;
        }
        wakeRead = p[0];
        wakeWrite = p[1];
        fcntl(wakeRead, F_SETFL, fcntl(wakeRead, F_GETFL) | O_NONBLOCK);
        fcntl(wakeWrite, F_SETFL, fcntl(wakeWrite, F_GETFL) | O_NONBLOCK);
    }

    alive = YES;
#ifdef AQT_PUMA
    AQTPrepareMainThreadDispatcher();
#endif
    [self retain];
    [NSThread detachNewThreadSelector:@selector(readThread:)
                             toTarget:self
                           withObject:nil];
    return self;
}

- (void)readThread:(id)unused
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    unsigned char *buf = (unsigned char *)malloc(32768);
    NSMutableData *local = [[NSMutableData alloc] init];
    int maxfd = (masterFD > wakeRead ? masterFD : wakeRead) + 1;
    (void)unused;

    while (!stopping) {
        fd_set rfds, wfds;
        int has, r;
        struct timeval tv;
        FD_ZERO(&rfds);
        FD_ZERO(&wfds);
        FD_SET(masterFD, &rfds);
        FD_SET(wakeRead, &rfds);
        has = [local length] > 0;
        if (has) FD_SET(masterFD, &wfds);
        tv.tv_sec = 0;
        tv.tv_usec = 500000;
        r = select(maxfd, &rfds, has ? &wfds : NULL, NULL, &tv);
        if (r < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (r == 0) continue;

        if (FD_ISSET(wakeRead, &rfds)) {
            char tmp[512];
            while (read(wakeRead, tmp, sizeof(tmp)) > 0) {}
            [writeLock lock];
            if ([pending length] > 0) {
                [local appendData:pending];
                [pending setLength:0];
            }
            localPending = [local length] > 0;
            [writeLock unlock];
            continue;
        }

        if (FD_ISSET(masterFD, &rfds)) {
            ssize_t n = read(masterFD, buf, 32768);
            if (n > 0) {
                NSData *d = [[NSData alloc] initWithBytes:buf length:(unsigned)n];
                [self performSelectorOnMainThread:@selector(handleData:)
                                       withObject:d
                                    waitUntilDone:NO];
                [d release];
            } else if (n == 0) {
                break;
            } else if (errno != EAGAIN && errno != EINTR) {
                break;
            }
        }

        if (has && FD_ISSET(masterFD, &wfds)) {
            unsigned total;
            unsigned left;
            const char *p;
            [writeLock lock];
            total = (unsigned)[local length];
            left = total;
            p = (const char *)[local bytes];
            while (left > 0) {
                ssize_t n = write(masterFD, p, left);
                if (n > 0) { p += n; left -= (unsigned)n; }
                else if (errno == EINTR) continue;
                else break;
            }
            if (left < total)
                [local setData:[local subdataWithRange:
                    NSMakeRange(total - left, left)]];
            localPending = left > 0;
            [writeLock unlock];
        }
    }

    {
        int status = 0;
        int tries = 0;
        while (waitpid(childPID, &status, WNOHANG) == 0) {
            if (tries++ > 20) {
                kill(childPID, SIGKILL);
                waitpid(childPID, &status, 0);
                break;
            }
            usleep(50000);
        }
    }
    {
        int m = masterFD, wr = wakeRead, ww = wakeWrite;
        masterFD = wakeRead = wakeWrite = -1;
        if (m >= 0) close(m);
        if (wr >= 0) close(wr);
        if (ww >= 0) close(ww);
    }
    alive = NO;
    stopping = 1;
    [self performSelectorOnMainThread:@selector(handleExit:)
                           withObject:nil
                        waitUntilDone:NO];
    free(buf);
    [local release];
    [pool release];
    [self release];
}

- (void)handleData:(NSData *)d
{
    aqt_vt_feed(&vt, (const unsigned char *)[d bytes], (int)[d length]);
    if (delegate) {
        [delegate sessionDidUpdate:self];
        [delegate sessionDidProduceOutput:self];
    }
}

- (void)noteTitle:(NSString *)t
{
    if (!t) return;
    if (title && [title isEqualToString:t]) return;
    [title release];
    title = [t copy];
    if (delegate) [delegate session:self didSetTitle:title];
}

- (void)handleExit:(id)unused
{
    (void)unused;
    if (delegate) [delegate sessionDidExit:self];
}

- (void)stop
{
    if (stopping) return;
    stopping = 1;
    if (alive && childPID > 0) kill(childPID, SIGHUP);
    if (wakeWrite >= 0) {
        char c = 'x';
        write(wakeWrite, &c, 1);
    }
}

- (void)terminateSilently
{
    pid_t fg = -1;
    if (stopping) return;
    stopping = 1;
    if (masterFD >= 0) fg = tcgetpgrp(masterFD);
    if (fg > 0) kill(-fg, SIGKILL);
    if (childPID > 0) {
        if (fg != childPID) kill(-childPID, SIGKILL);
        kill(childPID, SIGKILL);
    }
    if (wakeWrite >= 0) {
        char c = 'x';
        write(wakeWrite, &c, 1);
    }
}

- (void)resizeCols:(int)c rows:(int)r
{
    if (c < 1) c = 1;
    if (r < 1) r = 1;
    if (c == cols && r == rows) return;
    cols = c; rows = r;
    aqt_vt_resize(&vt, c, r);
    if (masterFD >= 0) {
        struct winsize ws;
        ws.ws_row = (unsigned short)r;
        ws.ws_col = (unsigned short)c;
        ws.ws_xpixel = 0;
        ws.ws_ypixel = 0;
        ioctl(masterFD, TIOCSWINSZ, &ws);
        if (alive && childPID > 0) kill(childPID, SIGWINCH);
    }
    if (delegate) [delegate sessionDidUpdate:self];
}

- (void)writeBytes:(const char *)bytes length:(int)len
{
    ssize_t n = 0;
    int needWake = 0;
    if (!alive || len <= 0 || !bytes) return;
    [writeLock lock];
    if (!localPending && masterFD >= 0) {
        n = write(masterFD, bytes, (size_t)len);
        if (n < 0) n = 0;
    }
    if (n < (ssize_t)len) {
        [pending appendBytes:(bytes + n) length:(unsigned)(len - n)];
        needWake = 1;
    }
    [writeLock unlock];
    if (needWake && wakeWrite >= 0) {
        char c = 'x';
        write(wakeWrite, &c, 1);
    }
}

- (void)writeString:(NSString *)s
{
    if (!s) return;
#ifndef AQT_PUMA
    [self writeBytes:[s UTF8String]
              length:(int)[s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]];
#else
    {
        NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
        [self writeBytes:[d bytes] length:(int)[d length]];
    }
#endif
}

- (void)clearScreenAndScrollback
{
    aqt_screen_erase_display(vt.scr, 2);
    if (vt.scr == &vt.main)
        aqt_screen_erase_display(vt.scr, 3);
    aqt_screen_move_to(vt.scr, 0, 0);
    if (delegate) [delegate sessionDidUpdate:self];
}

- (AQTVT *)vtPtr { return &vt; }
- (AQTScreen *)screen { return vt.scr; }
- (NSString *)title { return title; }
- (NSString *)displayTitle
{
    NSString *p = [self processTitle];
    if (p) return p;
    return title ? title : @"Terminal";
}
- (NSString *)shellPath { return shellPath; }
- (int)cols { return cols; }
- (int)rows { return rows; }
- (pid_t)childPID { return childPID; }
- (BOOL)isAlive { return alive; }
- (BOOL)isBusy
{
    pid_t fg, sh;
    if (!alive || masterFD < 0) return NO;
    fg = tcgetpgrp(masterFD);
    if (fg <= 0) return NO;
#ifdef AQT_PUMA
    sh = childPID;
#else
    sh = getpgid(childPID);
    if (sh <= 0) sh = childPID;
#endif
    return fg != sh;
}

- (NSString *)processTitle
{
    pid_t fg, sh;
#ifndef AQT_PUMA
    FILE *fp;
    char cmd[128];
    char buf[512];
#endif
    if (!alive || masterFD < 0) {
        [processTitleCache release];
        processTitleCache = nil;
        titlePid = 0;
        return nil;
    }
    fg = tcgetpgrp(masterFD);
    if (fg <= 0) {
        [processTitleCache release];
        processTitleCache = nil;
        titlePid = 0;
        return nil;
    }
#ifdef AQT_PUMA
    sh = childPID;
#else
    sh = getpgid(childPID);
    if (sh <= 0) sh = childPID;
#endif
    if (fg == sh) {
        [processTitleCache release];
        processTitleCache = nil;
        titlePid = 0;
        return nil;
    }
    if (fg == titlePid && processTitleCache) return processTitleCache;

    [processTitleCache release];
    processTitleCache = nil;
    titlePid = fg;

#ifdef AQT_PUMA
    {
        NSString *t = puma_process_command(fg);
        if (t && [t length]) {
            NSRange sp = [t rangeOfString:@" "];
            NSString *first = t;
            NSString *rest = @"";
            if (sp.location != NSNotFound) {
                first = [t substringToIndex:sp.location];
                rest = [t substringFromIndex:sp.location];
            }
            t = [[first lastPathComponent] stringByAppendingString:rest];
            if ([t length] > 80)
                t = [[t substringToIndex:77] stringByAppendingString:@"..."];
            processTitleCache = [t copy];
            return processTitleCache;
        }
    }
#else
    snprintf(cmd, sizeof(cmd), "/bin/ps -ww -p %d -o command=", (int)fg);
    fp = popen(cmd, "r");
    if (fp) {
        NSMutableString *s = [NSMutableString string];
        while (fgets(buf, sizeof(buf), fp)) {
            NSString *line = [NSString stringWithUTF8String:buf];
            if (line) [s appendString:line];
        }
        pclose(fp);
        {
            NSString *t = [s stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([t length]) {
                NSRange sp = [t rangeOfString:@" "];
                NSString *first = t;
                NSString *rest = @"";
                if (sp.location != NSNotFound) {
                    first = [t substringToIndex:sp.location];
                    rest = [t substringFromIndex:sp.location];
                }
                t = [[first lastPathComponent] stringByAppendingString:rest];
                if ([t length] > 80)
                    t = [[t substringToIndex:77] stringByAppendingString:@"..."];
                processTitleCache = [t copy];
                return processTitleCache;
            }
        }
    }
#endif

    {
        struct kinfo_proc kp;
        size_t len = sizeof(kp);
        int pmib[4];
        pmib[0] = CTL_KERN;
        pmib[1] = KERN_PROC;
        pmib[2] = KERN_PROC_PID;
        pmib[3] = (int)fg;
        if (sysctl(pmib, 4, &kp, &len, NULL, 0) == 0) {
            char comm[32];
            strncpy(comm, kp.kp_proc.p_comm, sizeof(comm) - 1);
            comm[sizeof(comm) - 1] = 0;
            if (comm[0]) {
                processTitleCache = [[NSString stringWithUTF8String:comm] copy];
                return processTitleCache;
            }
        }
    }
    return nil;
}
- (void)setDelegate:(id<AQTSessionDelegate>)d { delegate = d; }

- (void)dealloc
{
    [self stop];
    aqt_vt_free(&vt);
    [writeLock release];
    [pending release];
    [title release];
    [shellPath release];
    [workingDirectory release];
    [processTitleCache release];
    [super dealloc];
}

@end
