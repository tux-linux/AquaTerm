#include "../src/AQTCore.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static int fails = 0;
#define CHECK(c, m) do { if (!(c)) { printf("FAIL: %s\n", m); fails++; } } while (0)

static void feed(AQTVT *vt, const char *s) { aqt_vt_feed(vt, (const unsigned char *)s, (int)strlen(s)); }
static AQTCell *cell(AQTVT *vt, int row, int col) {
    AQTScreen *s = aqt_vt_screen(vt);
    AQTLine *l = aqt_screen_line_at(s, s->count - s->rows + row);
    return l ? &l->cells[col] : NULL;
}

static char reply[256];
static void on_write(void *ctx, const char *d, int n) { (void)ctx; strncat(reply, d, (size_t)n); }
static char title[256];
static void on_title(void *ctx, const char *t) { (void)ctx; strcpy(title, t); }

int main(void) {
    AQTVT vt;
    AQTCell *c;

    aqt_vt_init(&vt, 20, 5, 10);
    vt.writeProc = on_write;
    vt.titleProc = on_title;

    feed(&vt, "hello");
    c = cell(&vt, 0, 0); CHECK(c && c->ch[0] == 'h', "plain text");
    CHECK(vt.scr->cursorCol == 5, "cursor advance");

    feed(&vt, "\033[31;1mX\033[0m");
    c = cell(&vt, 0, 5); CHECK(c && c->fg == 1 && (c->attrs & AQT_ATTR_BOLD), "SGR color/bold");

    feed(&vt, "\033[38;2;1;2;3mY");
    c = cell(&vt, 0, 6); CHECK(c && AQT_IS_RGB(c->fg) && (c->fg & 0xFF) == 3, "truecolor");

    feed(&vt, "\033[2;3HZ");
    c = cell(&vt, 1, 2); CHECK(c && c->ch[0] == 'Z', "CUP");

    feed(&vt, "\033[44m\033[2K");
    c = cell(&vt, 1, 0); CHECK(c && c->bg == 4 && c->len == 0, "erase line + BCE");

    feed(&vt, "\033]0;My Title\a");
    CHECK(strcmp(title, "My Title") == 0, "OSC title");

    feed(&vt, "\033[6n");
    CHECK(strstr(reply, "\033[2;4R") != NULL, "DSR cursor report");

    feed(&vt, "\033(0q\033(B");
    c = cell(&vt, 1, 3); CHECK(c && c->ch[0] == 0x2500, "DEC graphics");

    feed(&vt, "\033[?1049h\033[HALT");
    CHECK(aqt_vt_screen(&vt) == &vt.alt, "enter alt screen");
    c = cell(&vt, 0, 0); CHECK(c && c->ch[0] == 'A', "alt screen write");
    feed(&vt, "\033[?1049l");
    CHECK(aqt_vt_screen(&vt) == &vt.main, "leave alt screen");

    {
        AQTVT v2;
        aqt_vt_init(&v2, 8, 3, 10);
        feed(&v2, "\033[38;2;1;2;3mX");
        c = cell(&v2, 0, 0);
        CHECK(c && AQT_IS_RGB(c->fg), "rgb second vt");
        aqt_vt_free(&v2);
    }

    {
        AQTVT v3;
        aqt_vt_init(&v3, 10, 3, 20);
        feed(&v3, "a\r\nb\r\nc\r\nd");
        CHECK(v3.scr->appended == 1, "scrollback appended");
        feed(&v3, "\033[999;1H");
        CHECK(v3.scr->cursorRow == 2, "cursor clamp");
        aqt_vt_free(&v3);
    }

    {
        AQTVT v4;
        aqt_vt_init(&v4, 10, 3, 5);
        feed(&v4, "\xc3\xa9");
        c = cell(&v4, 0, 0); CHECK(c && c->ch[0] == 0xE9, "utf8 e-acute");
        feed(&v4, "\xe4\xb8\xad");
        c = cell(&v4, 0, 1); CHECK(c && c->ch[0] == 0x4E2D && c->width == 2, "wide char");
        c = cell(&v4, 0, 2); CHECK(c && c->width == 0, "wide continuation");
        aqt_vt_free(&v4);
    }

    {
        AQTVT v5;
        aqt_vt_init(&v5, 6, 3, 5);
        feed(&v5, "abcdef");
        CHECK(v5.scr->wrapPending == 1, "pending wrap");
        feed(&v5, "g");
        c = cell(&v5, 1, 0); CHECK(c && c->ch[0] == 'g', "wrap to next line");
        aqt_vt_free(&v5);
    }

    {
        AQTVT v6;
        aqt_vt_init(&v6, 6, 3, 5);
        feed(&v6, "abc\r\n\033[1;1H\033[1;1r\033[2;1H\033MX");
        c = cell(&v6, 0, 0);
        CHECK(c && c->ch[0] == 'X', "reverse index at top margin");
        aqt_vt_free(&v6);
    }

    {
        AQTVT v7;
        aqt_vt_init(&v7, 10, 3, 5);
        feed(&v7, "hello");
        v7.scr->cursorCol = 2;
        {
            AQTScreen *s = aqt_vt_screen(&v7);
            char *sel = aqt_screen_copy_selection(s, 1, 0, 1, 4);
            CHECK(sel && strcmp(sel, "hello") == 0, "selection copy");
            free(sel);
        }
        aqt_vt_free(&v7);
    }

    {
        AQTVT v8;
        AQTScreen *s;
        int r;
        aqt_vt_init(&v8, 10, 3, 20);
        feed(&v8, "L0\r\nL1\r\nL2\r\nL3\r\nL4\r\nL5\r\nL6\r\nL7\r\nL8\r\nL9");
        aqt_vt_resize(&v8, 13, 4);
        s = aqt_vt_screen(&v8);
        for (r = 0; r < 3; r++) {
            AQTLine *l = aqt_screen_visible_line(s, 0, r);
            char want = (char)('7' + r);
            CHECK(l && l->cells && l->cells[1].ch[0] == want,
                  "resize keeps visible rows in place");
        }
        for (r = 0; r < 4; r++) {
            AQTLine *l = aqt_screen_visible_line(s, 0, r);
            AQTCell *nc = (l && l->cells) ? &l->cells[12] : NULL;
            CHECK(nc && nc->len == 0 && nc->width == 1 &&
                  nc->bg == AQT_COLOR_DEFAULT,
                  "resize initializes newly exposed columns");
        }
        aqt_vt_free(&v8);
    }

    aqt_vt_free(&vt);
    if (fails == 0) { printf("ALL TESTS PASSED\n"); return 0; }
    printf("%d FAILURES\n", fails);
    return 1;
}
