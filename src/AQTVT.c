/* AQTVT.c - VT100/xterm escape sequence parser. */
#include "AQTCore.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <stdarg.h>

enum {
    ST_GROUND, ST_ESC, ST_ESC_INT, ST_CSI, ST_CSI_INT,
    ST_OSC, ST_OSC_ESC, ST_DCS, ST_DCS_ESC, ST_CHARSET
};

static const uint16_t dec_map[32] = {
    0x25C6, 0x2592, 0x2409, 0x240C, 0x240D, 0x240A, 0x00B0, 0x00B1,
    0x2424, 0x240B, 0x2518, 0x2510, 0x250C, 0x2514, 0x253C, 0x23BA,
    0x23BB, 0x2500, 0x23BC, 0x23BD, 0x251C, 0x2524, 0x2534, 0x252C,
    0x2502, 0x2264, 0x2265, 0x03C0, 0x2260, 0x00A3, 0x00B7, 0x0000
};

static void vt_write(AQTVT *vt, const char *s)
{
    if (vt->writeProc && s && *s)
        vt->writeProc(vt->ctx, s, (int)strlen(s));
}

static void vt_writef(AQTVT *vt, const char *fmt, ...)
{
    char buf[160];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    vt_write(vt, buf);
}

static void vt_clear_links(AQTVT *vt)
{
    int i;
    for (i = 0; i < vt->linkCount; i++) free(vt->links[i]);
    vt->linkCount = 0;
    vt->currentLink = 0;
}

static uint32_t vt_link_add(AQTVT *vt, const char *url)
{
    int i;
    if (!url || !*url) return 0;
    for (i = 0; i < vt->linkCount; i++)
        if (strcmp(vt->links[i], url) == 0) return (uint32_t)(i + 1);
    if (vt->linkCount >= 128) return 0;
    vt->links[vt->linkCount] = strdup(url);
    vt->linkCount++;
    return (uint32_t)vt->linkCount;
}

static void vt_set_title(AQTVT *vt, const char *title)
{
    int i;
    if (!title) title = "";
    strncpy(vt->title, title, sizeof(vt->title) - 1);
    vt->title[sizeof(vt->title) - 1] = 0;
    for (i = 0; vt->title[i]; i++)
        if ((unsigned char)vt->title[i] < 32) vt->title[i] = ' ';
    vt->titleDirty = 1;
    if (vt->titleProc) vt->titleProc(vt->ctx, vt->title);
}

void aqt_vt_init(AQTVT *vt, int cols, int rows, int scrollback)
{
    memset(vt, 0, sizeof(*vt));
    aqt_screen_init(&vt->main, cols, rows, scrollback);
    aqt_screen_init(&vt->alt, cols, rows, 0);
    vt->scr = &vt->main;
    vt->cursorVisible = 1;
    vt->cursorBlink = 1;
    vt->cursorStyle = 0;
    vt->gl = 0;
    vt->state = ST_GROUND;
    vt->nparams = 0;
    vt->title[0] = 0;
}

void aqt_vt_free(AQTVT *vt)
{
    aqt_screen_free(&vt->main);
    aqt_screen_free(&vt->alt);
    vt_clear_links(vt);
}

void aqt_vt_reset(AQTVT *vt)
{
    int i;
    aqt_screen_reset(&vt->main);
    aqt_screen_reset(&vt->alt);
    vt->scr = &vt->main;
    vt->mouseMode = 0;
    vt->mouseEncoding = 0;
    vt->bracketedPaste = 0;
    vt->appCursor = 0;
    vt->appKeypad = 0;
    vt->focusEvents = 0;
    vt->cursorVisible = 1;
    vt->cursorBlink = 1;
    vt->cursorStyle = 0;
    for (i = 0; i < 4; i++) vt->charset[i] = 0;
    vt->gl = 0;
    vt->state = ST_GROUND;
    vt->nparams = 0;
    vt->oscLen = 0;
    vt->u8need = 0;
    vt->lastCp = 0;
    vt_clear_links(vt);
    vt->titleDirty = 1;
}

void aqt_vt_resize(AQTVT *vt, int cols, int rows)
{
    aqt_screen_resize(&vt->main, cols, rows);
    aqt_screen_resize(&vt->alt, cols, rows);
    vt->state = ST_GROUND;
    vt->u8need = 0;
}

AQTScreen *aqt_vt_screen(AQTVT *vt)
{
    return vt->scr;
}

static void vt_put(AQTVT *vt, uint32_t cp)
{
    if (cp >= 0x20 && cp <= 0x7E) {
        if (vt->charset[vt->gl] == 1 && cp >= 0x60 && cp <= 0x7E)
            cp = dec_map[cp - 0x60];
    }
    vt->lastCp = cp;
    aqt_screen_put(vt->scr, cp);
}

static void vt_control(AQTVT *vt, unsigned char b)
{
    switch (b) {
    case 0x07:
        if (vt->bellProc) vt->bellProc(vt->ctx);
        break;
    case 0x08: aqt_screen_backspace(vt->scr); break;
    case 0x09: aqt_screen_tab(vt->scr, 1, 0); break;
    case 0x0A: case 0x0B: case 0x0C: aqt_screen_newline(vt->scr); break;
    case 0x0D: aqt_screen_carriage_return(vt->scr); break;
    case 0x0E: vt->gl = 1; break;
    case 0x0F: vt->gl = 0; break;
    default: break;
    }
}


static void vt_mark_screen_dirty(AQTScreen *s)
{
    int i;
    for (i = 0; i < s->count; i++) {
        AQTLine *line = aqt_screen_line_at(s, i);
        if (line) line->dirty = 1;
    }
    s->dirty = 1;
}

static void vt_set_alt(AQTVT *vt, int on)
{
    if (on && vt->scr == &vt->main) {
        vt->scr = &vt->alt;
        aqt_screen_clear(&vt->alt);
        vt->alt.cursorRow = 0;
        vt->alt.cursorCol = 0;
        vt_mark_screen_dirty(&vt->alt);
    } else if (!on && vt->scr == &vt->alt) {
        vt->scr = &vt->main;
        /* Restore the main screen fully: rows are otherwise clean and the
           view will keep showing the alternate screen's pixels. */
        vt_mark_screen_dirty(&vt->main);
    }
}

static void vt_set_mode(AQTVT *vt, int mode, int on)
{
    switch (mode) {
    case 1: vt->appCursor = on; break;
    case 4: vt->scr->insertMode = on; break;
    case 6: vt->scr->originMode = on; break;
    case 7: vt->scr->autowrap = on; break;
    case 12: vt->cursorBlink = on; break;
    case 25: vt->cursorVisible = on; break;
    case 47:
    case 1047:
        vt_set_alt(vt, on);
        break;
    case 1048:
        if (on) aqt_screen_save_cursor(vt->scr);
        else aqt_screen_restore_cursor(vt->scr);
        break;
    case 1049:
        if (on) {
            aqt_screen_save_cursor(&vt->main);
            vt_set_alt(vt, 1);
        } else {
            vt_set_alt(vt, 0);
            aqt_screen_restore_cursor(&vt->main);
        }
        break;
    case 9:
        if (on) vt->mouseMode = 1;
        else if (vt->mouseMode == 1) vt->mouseMode = 0;
        break;
    case 1000:
        if (on) vt->mouseMode = 2;
        else if (vt->mouseMode == 2) vt->mouseMode = 0;
        break;
    case 1002:
        if (on) vt->mouseMode = 3;
        else if (vt->mouseMode == 3) vt->mouseMode = 0;
        break;
    case 1003:
        if (on) vt->mouseMode = 4;
        else if (vt->mouseMode == 4) vt->mouseMode = 0;
        break;
    case 1005: vt->mouseEncoding = on ? 2 : 0; break;
    case 1006: vt->mouseEncoding = on ? 1 : 0; break;
    case 1015: vt->mouseEncoding = on ? 3 : 0; break;
    case 1004: vt->focusEvents = on; break;
    case 2004: vt->bracketedPaste = on; break;
    default: break;
    }
}

static void vt_sgr(AQTVT *vt)
{
    AQTScreen *s = vt->scr;
    int i;
    if (vt->nparams == 0) {
        s->fg = AQT_COLOR_DEFAULT;
        s->bg = AQT_COLOR_DEFAULT;
        s->attrs = 0;
        return;
    }
    for (i = 0; i < vt->nparams; i++) {
        int v = vt->params[i];
        if (v == 0) {
            s->fg = AQT_COLOR_DEFAULT;
            s->bg = AQT_COLOR_DEFAULT;
            s->attrs = 0;
        } else if (v == 1) s->attrs |= AQT_ATTR_BOLD;
        else if (v == 2) s->attrs |= AQT_ATTR_DIM;
        else if (v == 3) s->attrs |= AQT_ATTR_ITALIC;
        else if (v == 4) s->attrs |= AQT_ATTR_UNDERLINE;
        else if (v == 5) s->attrs |= AQT_ATTR_BLINK;
        else if (v == 7) s->attrs |= AQT_ATTR_REVERSE;
        else if (v == 8) s->attrs |= AQT_ATTR_INVISIBLE;
        else if (v == 9) s->attrs |= AQT_ATTR_STRIKE;
        else if (v == 21) s->attrs |= AQT_ATTR_UNDERLINE;
        else if (v == 22) s->attrs &= (uint16_t)~(AQT_ATTR_BOLD | AQT_ATTR_DIM);
        else if (v == 23) s->attrs &= (uint16_t)~AQT_ATTR_ITALIC;
        else if (v == 24) s->attrs &= (uint16_t)~AQT_ATTR_UNDERLINE;
        else if (v == 25) s->attrs &= (uint16_t)~AQT_ATTR_BLINK;
        else if (v == 27) s->attrs &= (uint16_t)~AQT_ATTR_REVERSE;
        else if (v == 28) s->attrs &= (uint16_t)~AQT_ATTR_INVISIBLE;
        else if (v == 29) s->attrs &= (uint16_t)~AQT_ATTR_STRIKE;
        else if (v >= 30 && v <= 37) s->fg = (uint32_t)(v - 30);
        else if (v == 38 || v == 48) {
            uint32_t color = AQT_COLOR_DEFAULT;
            int ok = 0;
            if (i + 2 < vt->nparams && vt->params[i + 1] == 5) {
                color = (uint32_t)(vt->params[i + 2] & 0xFF);
                i += 2; ok = 1;
            } else if (i + 4 < vt->nparams && vt->params[i + 1] == 2) {
                color = AQT_RGB(vt->params[i + 2] & 0xFF,
                                vt->params[i + 3] & 0xFF,
                                vt->params[i + 4] & 0xFF);
                i += 4; ok = 1;
            }
            if (ok) {
                if (v == 38) s->fg = color; else s->bg = color;
            }
        }
        else if (v == 39) s->fg = AQT_COLOR_DEFAULT;
        else if (v >= 40 && v <= 47) s->bg = (uint32_t)(v - 40);
        else if (v == 49) s->bg = AQT_COLOR_DEFAULT;
        else if (v >= 90 && v <= 97) s->fg = (uint32_t)(v - 90 + 8);
        else if (v >= 100 && v <= 107) s->bg = (uint32_t)(v - 100 + 8);
    }
}

static int pv(AQTVT *vt, int i)
{
    return (i >= 0 && i < vt->nparams) ? vt->params[i] : 0;
}

static int pv1(AQTVT *vt, int i)
{
    int n = pv(vt, i);
    return n < 1 ? 1 : n;
}

static void vt_erase_chars(AQTVT *vt, int n)
{
    AQTScreen *s = vt->scr;
    AQTLine *line = aqt_screen_line_at(s, s->count - s->rows + s->cursorRow);
    int i;
    if (!line || !line->cells) return;
    if (n < 1) n = 1;
    if (n > s->cols - s->cursorCol) n = s->cols - s->cursorCol;
    for (i = 0; i < n; i++) {
        line->cells[s->cursorCol + i].ch[0] = 0;
        line->cells[s->cursorCol + i].ch[1] = 0;
        line->cells[s->cursorCol + i].len = 0;
        line->cells[s->cursorCol + i].width = 1;
        line->cells[s->cursorCol + i].attrs = 0;
        line->cells[s->cursorCol + i].fg = AQT_COLOR_DEFAULT;
        line->cells[s->cursorCol + i].bg = s->bg;
        line->cells[s->cursorCol + i].link = 0;
    }
    line->dirty = 1;
    s->dirty = 1;
}

static void vt_csi_dispatch(AQTVT *vt, unsigned char final)
{
    AQTScreen *s = vt->scr;
    int n, i;

    switch (final) {
    case '@': aqt_screen_insert_chars(s, pv1(vt, 0)); break;
    case 'A': aqt_screen_move_relative(s, -pv1(vt, 0), 0); break;
    case 'B': aqt_screen_move_relative(s, pv1(vt, 0), 0); break;
    case 'C': aqt_screen_move_relative(s, 0, pv1(vt, 0)); break;
    case 'D': aqt_screen_move_relative(s, 0, -pv1(vt, 0)); break;
    case 'E': aqt_screen_move_relative(s, pv1(vt, 0), -s->cursorCol); break;
    case 'F': aqt_screen_move_relative(s, -pv1(vt, 0), -s->cursorCol); break;
    case 'G': case '`':
        aqt_screen_move_to(s, s->cursorRow, pv1(vt, 0) - 1);
        break;
    case 'H': case 'f':
        aqt_screen_move_to(s, pv1(vt, 0) - 1, pv1(vt, 1) - 1);
        break;
    case 'I': aqt_screen_tab(s, pv1(vt, 0), 0); break;
    case 'J': aqt_screen_erase_display(s, pv(vt, 0)); break;
    case 'K': aqt_screen_erase_line(s, pv(vt, 0)); break;
    case 'L': aqt_screen_insert_lines(s, pv1(vt, 0)); break;
    case 'M': aqt_screen_delete_lines(s, pv1(vt, 0)); break;
    case 'P': aqt_screen_delete_chars(s, pv1(vt, 0)); break;
    case 'S': aqt_screen_scroll_up(s, pv1(vt, 0)); break;
    case 'T':
        if (vt->nparams <= 1) aqt_screen_scroll_down(s, pv1(vt, 0));
        break;
    case 'X': vt_erase_chars(vt, pv1(vt, 0)); break;
    case 'Z': aqt_screen_tab(s, pv1(vt, 0), 1); break;
    case 'a':
        aqt_screen_move_to(s, s->cursorRow, s->cursorCol + pv1(vt, 0));
        break;
    case 'b':
        n = pv1(vt, 0);
        for (i = 0; i < n; i++) aqt_screen_put(s, vt->lastCp);
        break;
    case 'c':
        if (vt->privateMark == '>') vt_write(vt, "\033[>0;1;0c");
        else vt_write(vt, "\033[?62;22c");
        break;
    case 'd':
        aqt_screen_move_to(s, pv1(vt, 0) - 1, s->cursorCol);
        break;
    case 'e':
        aqt_screen_move_to(s, s->cursorRow + pv1(vt, 0), s->cursorCol);
        break;
    case 'g': aqt_screen_tab_clear(s, pv(vt, 0)); break;
    case 'h': case 'l': {
        int on = (final == 'h');
        if (vt->privateMark == '?') {
            for (i = 0; i < vt->nparams; i++) vt_set_mode(vt, vt->params[i], on);
        } else {
            for (i = 0; i < vt->nparams; i++) {
                if (vt->params[i] == 4) s->insertMode = on;
                else if (vt->params[i] == 1) vt->appCursor = on;
            }
        }
        break;
    }
    case 'm':
        /* Only plain SGR; e.g. CSI > 4;1 m is xterm modifyOtherKeys and
           must not be parsed as underline+bold. */
        if (vt->privateMark == 0 && vt->intermediate == 0) vt_sgr(vt);
        break;
    case 'n':
        n = pv(vt, 0);
        if (n == 5) vt_write(vt, "\033[0n");
        else if (n == 6)
            vt_writef(vt, "\033[%d;%dR", s->cursorRow + 1, s->cursorCol + 1);
        break;
    case 'q':
        if (vt->intermediate == ' ') {
            n = pv(vt, 0);
            if (n == 0 || n == 1) { vt->cursorStyle = 0; vt->cursorBlink = 1; }
            else if (n == 2) { vt->cursorStyle = 0; vt->cursorBlink = 0; }
            else if (n == 3) { vt->cursorStyle = 1; vt->cursorBlink = 1; }
            else if (n == 4) { vt->cursorStyle = 1; vt->cursorBlink = 0; }
            else if (n == 5) { vt->cursorStyle = 2; vt->cursorBlink = 1; }
            else if (n == 6) { vt->cursorStyle = 2; vt->cursorBlink = 0; }
        }
        break;
    case 'r':
        if (vt->privateMark == 0) {
            int top = pv1(vt, 0) - 1;
            int bottom = (vt->nparams > 1 && vt->params[1] > 0)
                         ? vt->params[1] - 1 : s->rows - 1;
            aqt_screen_set_scroll_region(s, top, bottom);
        } else if (vt->privateMark == '?') {
            /* CSI ? Pm r restores saved DEC private modes; it is not a
               top/bottom scroll-margin reset.  Progress spinners such as
               Homebrew's use ?7s/?7r around a no-wrap progress line. */
            for (i = 0; i < vt->nparams; i++)
                if (vt->params[i] == 7) s->autowrap = s->savedAutowrap;
        }
        break;
    case 's':
        if (vt->privateMark == 0)
            aqt_screen_save_cursor(s);
        else if (vt->privateMark == '?') {
            for (i = 0; i < vt->nparams; i++)
                if (vt->params[i] == 7) s->savedAutowrap = s->autowrap;
        }
        break;
    case 'u':
        /* CSI u restores the cursor; CSI ? u is the Kitty keyboard protocol
           query and must not touch the saved cursor. */
        if (vt->privateMark == 0) aqt_screen_restore_cursor(s);
        break;
    case 't':
        if (pv(vt, 0) == 18)
            vt_writef(vt, "\033[8;%d;%dt", s->rows, s->cols);
        break;
    default:
        break;
    }
}

static void vt_osc_done(AQTVT *vt)
{
    char *semi, *arg, *uri;
    int code;
    vt->osc[vt->oscLen] = 0;
    vt->oscLen = 0;
    semi = strchr(vt->osc, ';');
    if (!semi) return;
    code = atoi(vt->osc);
    arg = semi + 1;
    if (code == 0 || code == 2) {
        vt_set_title(vt, arg);
    } else if (code == 52) {
        char *b64 = NULL;
        int sel = 'c';
        if (arg[0]) sel = arg[0];
        b64 = strchr(arg, ';');
        if (b64) b64++;
        if (b64 && *b64 && vt->clipboardProc)
            vt->clipboardProc(vt->ctx, b64, sel);
    } else if (code == 8) {
        char *s2 = strchr(arg, ';');
        uri = s2 ? s2 + 1 : arg;
        if (uri && *uri) vt->currentLink = vt_link_add(vt, uri);
        else vt->currentLink = 0;
    }
}

static void vt_alignment_test(AQTVT *vt)
{
    AQTScreen *s = vt->scr;
    int r, c;
    for (r = 0; r < s->count; r++) {
        AQTLine *line = aqt_screen_line_at(s, r);
        if (!line->cells) continue;
        for (c = 0; c < s->cols; c++) {
            line->cells[c].ch[0] = 'E';
            line->cells[c].ch[1] = 0;
            line->cells[c].len = 1;
            line->cells[c].width = 1;
            line->cells[c].attrs = 0;
            line->cells[c].fg = AQT_COLOR_DEFAULT;
            line->cells[c].bg = AQT_COLOR_DEFAULT;
            line->cells[c].link = 0;
        }
        line->dirty = 1;
    }
    s->dirty = 1;
}

void aqt_vt_feed(AQTVT *vt, const unsigned char *data, int len)
{
    int i;
    for (i = 0; i < len; i++) {
        unsigned char b = data[i];
        AQTScreen *s;
        vt->bytes++;
again:
        s = vt->scr;
        switch (vt->state) {
        case ST_GROUND:
            if (vt->u8need) {
                if ((b & 0xC0) == 0x80) {
                    vt->u8cp = (vt->u8cp << 6) | (b & 0x3F);
                    if (--vt->u8need == 0) {
                        uint32_t cp = vt->u8cp;
                        if (cp < vt->u8min || cp > 0x10FFFF ||
                            (cp >= 0xD800 && cp <= 0xDFFF))
                            cp = 0xFFFD;
                        vt_put(vt, cp);
                    }
                    break;
                }
                vt->u8need = 0;
                vt_put(vt, 0xFFFD);
                goto again;
            }
            if (b == 0x1B) { vt->state = ST_ESC; break; }
            if (b < 0x20) { vt_control(vt, b); break; }
            if (b == 0x7F) break;
            if (b < 0x80) { vt_put(vt, b); break; }
            if ((b & 0xE0) == 0xC0) {
                vt->u8need = 1; vt->u8cp = b & 0x1F; vt->u8min = 0x80;
            } else if ((b & 0xF0) == 0xE0) {
                vt->u8need = 2; vt->u8cp = b & 0x0F; vt->u8min = 0x800;
            } else if ((b & 0xF8) == 0xF0) {
                vt->u8need = 3; vt->u8cp = b & 0x07; vt->u8min = 0x10000;
            } else {
                vt_put(vt, 0xFFFD);
            }
            break;

        case ST_ESC:
            switch (b) {
            case '[':
                vt->state = ST_CSI;
                vt->nparams = 0; vt->paramStarted = 0;
                vt->privateMark = 0; vt->intermediate = 0;
                break;
            case ']':
                vt->state = ST_OSC; vt->oscLen = 0;
                break;
            case 'P': case 'X': case '^': case '_':
                vt->state = ST_DCS;
                break;
            case '(': vt->charsetTarget = 0; vt->state = ST_CHARSET; break;
            case ')': vt->charsetTarget = 1; vt->state = ST_CHARSET; break;
            case '*': vt->charsetTarget = 2; vt->state = ST_CHARSET; break;
            case '+': vt->charsetTarget = 3; vt->state = ST_CHARSET; break;
            case '#': case '%':
                vt->intermediate = b; vt->state = ST_ESC_INT;
                break;
            case '7':
                aqt_screen_save_cursor(s);
                vt->savedGl = vt->gl;
                memcpy(vt->savedCharset, vt->charset, sizeof(vt->charset));
                vt->state = ST_GROUND;
                break;
            case '8':
                aqt_screen_restore_cursor(s);
                vt->gl = vt->savedGl;
                memcpy(vt->charset, vt->savedCharset, sizeof(vt->charset));
                vt->state = ST_GROUND;
                break;
            case 'D': aqt_screen_newline(s); vt->state = ST_GROUND; break;
            case 'E':
                aqt_screen_carriage_return(s);
                aqt_screen_newline(s);
                vt->state = ST_GROUND;
                break;
            case 'M': aqt_screen_reverse_index(s); vt->state = ST_GROUND; break;
            case 'H': aqt_screen_set_tab(s); vt->state = ST_GROUND; break;
            case 'c': aqt_vt_reset(vt); vt->state = ST_GROUND; break;
            case '=': vt->appKeypad = 1; vt->state = ST_GROUND; break;
            case '>': vt->appKeypad = 0; vt->state = ST_GROUND; break;
            case '\\': vt->state = ST_GROUND; break;
            default:
                if (b < 0x20) vt_control(vt, b);
                vt->state = ST_GROUND;
                break;
            }
            break;

        case ST_ESC_INT:
            if (vt->intermediate == '#' && b == '8') vt_alignment_test(vt);
            vt->state = ST_GROUND;
            break;

        case ST_CHARSET:
            vt->charset[vt->charsetTarget] = (b == '0') ? 1 : 0;
            vt->state = ST_GROUND;
            break;

        case ST_CSI:
            if (b >= '0' && b <= '9') {
                if (!vt->paramStarted) {
                    if (vt->nparams < 32) vt->params[vt->nparams++] = 0;
                    vt->paramStarted = 1;
                }
                if (vt->nparams > 0 && vt->nparams <= 32)
                    vt->params[vt->nparams - 1] =
                        vt->params[vt->nparams - 1] * 10 + (b - '0');
            } else if (b == ';' || b == ':') {
                if (!vt->paramStarted && vt->nparams < 32)
                    vt->params[vt->nparams++] = 0;
                vt->paramStarted = 0;
            } else if ((b == '?' || b == '>' || b == '<' || b == '=') &&
                       vt->nparams == 0 && !vt->paramStarted) {
                vt->privateMark = b;
            } else if (b >= 0x20 && b <= 0x2F) {
                vt->intermediate = b;
            } else if (b >= 0x40 && b <= 0x7E) {
                vt_csi_dispatch(vt, b);
                vt->state = ST_GROUND;
                vt->nparams = 0;
                vt->paramStarted = 0;
            } else if (b == 0x1B) {
                vt->state = ST_ESC;
            } else if (b < 0x20) {
                vt_control(vt, b);
            }
            break;

        case ST_OSC:
            if (b == 0x07) {
                vt_osc_done(vt);
                vt->state = ST_GROUND;
            } else if (b == 0x1B) {
                vt->state = ST_OSC_ESC;
            } else if (vt->oscLen < (int)sizeof(vt->osc) - 1) {
                vt->osc[vt->oscLen++] = (char)b;
            }
            break;

        case ST_OSC_ESC:
            if (b == '\\') vt_osc_done(vt);
            vt->state = ST_GROUND;
            break;

        case ST_DCS:
            if (b == 0x1B) vt->state = ST_DCS_ESC;
            break;

        case ST_DCS_ESC:
            vt->state = (b == '\\') ? ST_GROUND : ST_DCS;
            break;

        default:
            vt->state = ST_GROUND;
            break;
        }
    }
}
/*__APPEND__*/
