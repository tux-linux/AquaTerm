/*
 * AQTCore.h - terminal screen buffer and VT parser core for AquaTerm.
 *
 * Plain C on purpose: the hot path (PTY bytes -> cell grid) avoids ObjC
 * message dispatch.  Mac OS X 10.4 / PowerPC friendly.
 */
#ifndef AQT_CORE_H
#define AQT_CORE_H

#include <stdint.h>
#include <stddef.h>

#define AQT_COLOR_DEFAULT 0xFFFFFFFFu
#define AQT_COLOR_RGB_FLAG 0x01000000u
#define AQT_IS_RGB(c) (((c) & 0xFF000000u) == AQT_COLOR_RGB_FLAG)
#define AQT_RGB(r, g, b) (AQT_COLOR_RGB_FLAG | (((uint32_t)(r)) << 16) | \
                          (((uint32_t)(g)) << 8) | ((uint32_t)(b)))

enum {
    AQT_ATTR_BOLD      = 1 << 0,
    AQT_ATTR_DIM       = 1 << 1,
    AQT_ATTR_ITALIC    = 1 << 2,
    AQT_ATTR_UNDERLINE = 1 << 3,
    AQT_ATTR_BLINK     = 1 << 4,
    AQT_ATTR_REVERSE   = 1 << 5,
    AQT_ATTR_INVISIBLE = 1 << 6,
    AQT_ATTR_STRIKE    = 1 << 7
};

/* A single character cell.  ch[] holds UTF-16 (surrogate pair when needed);
 * width == 0 marks the trailing half of a wide character. */
typedef struct {
    uint16_t ch[2];
    uint8_t  len;      /* 0 = blank, 1 or 2 code units */
    uint8_t  width;    /* 0 = continuation, 1 = narrow, 2 = wide */
    uint16_t attrs;
    uint32_t fg;       /* palette index, AQT_RGB(), or AQT_COLOR_DEFAULT */
    uint32_t bg;
    uint32_t link;     /* OSC 8 hyperlink id, 0 = none */
} AQTCell;

typedef struct {
    AQTCell *cells;
    uint8_t  wrapped;
    uint8_t  dirty;
    uint16_t pad;
    uint64_t seq;      /* stable line id, used by the selection */
} AQTLine;

typedef struct {
    int cols, rows;
    int scrollback;
    int cap, head, count;
    AQTLine *lines;

    int cursorRow, cursorCol;
    int top, bottom;   /* scroll region, inclusive, viewport coordinates */
    int originMode, autowrap, insertMode, wrapPending;

    uint32_t fg, bg;
    uint16_t attrs;
    uint32_t link;

    uint64_t nextSeq;
    uint64_t appended; /* total lines ever pushed into scrollback */

    int dirty;
    uint8_t *tabs;

    int savedRow, savedCol, savedOrigin, savedWrapPending;
    int savedAutowrap;
    uint32_t savedFg, savedBg;
    uint16_t savedAttrs;
} AQTScreen;

/* Parser callbacks (all invoked on the feed/thread that calls aqt_vt_feed) */
typedef void (*AQTWriteProc)(void *ctx, const char *data, int len);
typedef void (*AQTTitleProc)(void *ctx, const char *title);
typedef void (*AQTClipboardProc)(void *ctx, const char *b64, int selection);
typedef void (*AQTBellProc)(void *ctx);

typedef struct {
    AQTScreen main, alt;
    AQTScreen *scr;

    int mouseMode;       /* 0 off, 1 X10, 2 press/release, 3 drag, 4 any */
    int mouseEncoding;   /* 0 X10, 1 SGR, 2 UTF-8, 3 urxvt */
    int bracketedPaste;
    int appCursor;
    int appKeypad;
    int focusEvents;
    int cursorVisible;
    int cursorBlink;
    int cursorStyle;     /* 0 block, 3/4 underline, 5/6 bar */

    int charset[4];      /* 0 ASCII, 1 DEC special graphics */
    int gl;
    int savedCharset[4], savedGl;

    int state, params[32], nparams, paramStarted, privateMark, intermediate;
    int charsetTarget;
    int u8need;
    uint32_t u8cp, u8min, lastCp;
    char osc[8192];
    int oscLen;

    char title[512];
    int titleDirty;

    char *links[128];
    int linkCount;
    uint32_t currentLink;

    void *ctx;
    AQTWriteProc writeProc;
    AQTTitleProc titleProc;
    AQTClipboardProc clipboardProc;
    AQTBellProc bellProc;

    uint64_t bytes;
} AQTVT;

/* screen */
void aqt_screen_init(AQTScreen *s, int cols, int rows, int scrollback);
void aqt_screen_free(AQTScreen *s);
void aqt_screen_reset(AQTScreen *s);
void aqt_screen_resize(AQTScreen *s, int cols, int rows);
void aqt_screen_clear(AQTScreen *s);
void aqt_screen_mark_clean(AQTScreen *s);
AQTLine *aqt_screen_line_at(AQTScreen *s, int index);
AQTLine *aqt_screen_visible_line(AQTScreen *s, int scrollOffset, int row);
int aqt_screen_find_seq(AQTScreen *s, uint64_t seq);
char *aqt_screen_copy_selection(AQTScreen *s, uint64_t aSeq, int aCol,
                                uint64_t bSeq, int bCol);

void aqt_screen_put(AQTScreen *s, uint32_t cp);
void aqt_screen_newline(AQTScreen *s);
void aqt_screen_reverse_index(AQTScreen *s);
void aqt_screen_carriage_return(AQTScreen *s);
void aqt_screen_backspace(AQTScreen *s);
void aqt_screen_tab(AQTScreen *s, int n, int back);
void aqt_screen_move_to(AQTScreen *s, int row, int col);
void aqt_screen_move_relative(AQTScreen *s, int dRow, int dCol);
void aqt_screen_erase_display(AQTScreen *s, int mode);
void aqt_screen_erase_line(AQTScreen *s, int mode);
void aqt_screen_insert_chars(AQTScreen *s, int n);
void aqt_screen_delete_chars(AQTScreen *s, int n);
void aqt_screen_insert_lines(AQTScreen *s, int n);
void aqt_screen_delete_lines(AQTScreen *s, int n);
void aqt_screen_scroll_up(AQTScreen *s, int n);
void aqt_screen_scroll_down(AQTScreen *s, int n);
void aqt_screen_set_scroll_region(AQTScreen *s, int top, int bottom);
void aqt_screen_save_cursor(AQTScreen *s);
void aqt_screen_restore_cursor(AQTScreen *s);
void aqt_screen_clear_tabs(AQTScreen *s);
void aqt_screen_set_tab(AQTScreen *s);
void aqt_screen_tab_clear(AQTScreen *s, int mode);

/* parser */
void aqt_vt_init(AQTVT *vt, int cols, int rows, int scrollback);
void aqt_vt_free(AQTVT *vt);
void aqt_vt_reset(AQTVT *vt);
void aqt_vt_resize(AQTVT *vt, int cols, int rows);
void aqt_vt_feed(AQTVT *vt, const unsigned char *data, int len);
AQTScreen *aqt_vt_screen(AQTVT *vt);

int aqt_wcwidth(uint32_t cp);

#endif

