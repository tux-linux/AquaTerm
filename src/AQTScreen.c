/* AQTScreen.c - cell grid, ring scrollback, cursor/erase operations. */
#include "AQTCore.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

static AQTLine *line_raw(AQTScreen *s, int i)
{
    int idx = s->head + i;
    if (idx >= s->cap) idx -= s->cap;
    return &s->lines[idx];
}

AQTLine *aqt_screen_line_at(AQTScreen *s, int index)
{
    if (index < 0 || index >= s->count) return NULL;
    return line_raw(s, index);
}

AQTLine *aqt_screen_visible_line(AQTScreen *s, int scrollOffset, int row)
{
    int index = s->count - s->rows - scrollOffset + row;
    if (index < 0 || index >= s->count) return NULL;
    return line_raw(s, index);
}

static void line_alloc(AQTScreen *s, AQTLine *line)
{
    if (!line->cells)
        line->cells = (AQTCell *)calloc((size_t)s->cols, sizeof(AQTCell));
}

static void cell_blank(AQTCell *c, uint32_t fg, uint32_t bg, uint16_t attrs)
{
    c->ch[0] = 0; c->ch[1] = 0;
    c->len = 0; c->width = 1;
    c->attrs = attrs; c->fg = fg; c->bg = bg; c->link = 0;
}

static void line_clear(AQTScreen *s, AQTLine *line, uint32_t fg, uint32_t bg,
                       uint16_t attrs)
{
    int i;
    line_alloc(s, line);
    for (i = 0; i < s->cols; i++)
        cell_blank(&line->cells[i], fg, bg, attrs);
    line->wrapped = 0;
    line->dirty = 1;
}

static void line_blank_new(AQTScreen *s, AQTLine *line)
{
    line_clear(s, line, AQT_COLOR_DEFAULT, AQT_COLOR_DEFAULT, 0);
    line->seq = s->nextSeq++;
}

static void line_touch(AQTScreen *s, AQTLine *line)
{
    if (line) line->dirty = 1;
    s->dirty = 1;
}

void aqt_screen_init(AQTScreen *s, int cols, int rows, int scrollback)
{
    memset(s, 0, sizeof(*s));
    if (cols < 1) cols = 1;
    if (rows < 1) rows = 1;
    if (scrollback < 0) scrollback = 0;
    s->cols = cols;
    s->rows = rows;
    s->scrollback = scrollback;
    s->cap = rows + scrollback;
    if (s->cap < rows) s->cap = rows;
    s->lines = (AQTLine *)calloc((size_t)s->cap, sizeof(AQTLine));
    s->tabs = (uint8_t *)calloc((size_t)cols, 1);
    aqt_screen_reset(s);
}

void aqt_screen_free(AQTScreen *s)
{
    int i;
    if (!s) return;
    if (s->lines) {
        for (i = 0; i < s->cap; i++)
            free(s->lines[i].cells);
        free(s->lines);
    }
    free(s->tabs);
    memset(s, 0, sizeof(*s));
}

void aqt_screen_reset(AQTScreen *s)
{
    int i;
    s->head = 0;
    s->count = s->rows;
    s->nextSeq = 1;
    s->appended = 0;
    s->cursorRow = 0;
    s->cursorCol = 0;
    s->top = 0;
    s->bottom = s->rows - 1;
    s->originMode = 0;
    s->autowrap = 1;
    s->insertMode = 0;
    s->wrapPending = 0;
    s->fg = AQT_COLOR_DEFAULT;
    s->bg = AQT_COLOR_DEFAULT;
    s->attrs = 0;
    s->link = 0;
    s->savedRow = 0; s->savedCol = 0;
    s->savedOrigin = 0; s->savedWrapPending = 0;
    s->savedFg = AQT_COLOR_DEFAULT; s->savedBg = AQT_COLOR_DEFAULT;
    s->savedAttrs = 0;
    s->savedAutowrap = 1;
    memset(s->tabs, 0, (size_t)s->cols);
    for (i = 0; i < s->cols; i += 8)
        s->tabs[i] = 1;
    for (i = 0; i < s->rows; i++) {
        AQTLine *line = &s->lines[i];
        line_blank_new(s, line);
    }
    s->dirty = 1;
}

void aqt_screen_clear(AQTScreen *s)
{
    int i;
    for (i = 0; i < s->count; i++)
        line_clear(s, line_raw(s, i), AQT_COLOR_DEFAULT, AQT_COLOR_DEFAULT, 0);
    s->dirty = 1;
}

void aqt_screen_mark_clean(AQTScreen *s)
{
    int i;
    for (i = 0; i < s->count; i++)
        line_raw(s, i)->dirty = 0;
    s->dirty = 0;
}


void aqt_screen_resize(AQTScreen *s, int cols, int rows)
{
    AQTScreen n;
    int i, j, keepScroll, oldScroll, visibleStart, copy;
    if (cols < 1) cols = 1;
    if (rows < 1) rows = 1;
    if (cols == s->cols && rows == s->rows) return;

    aqt_screen_init(&n, cols, rows, s->scrollback);
    oldScroll = s->count - s->rows;
    visibleStart = s->count - s->rows;
    keepScroll = oldScroll < n.scrollback ? oldScroll : n.scrollback;
    if (keepScroll < 0) keepScroll = 0;
    n.head = 0;
    n.count = keepScroll + rows;
    /* Blank rows exposed by growing the screen must get sequence numbers
       after all existing lines; otherwise they collide with copied lines
       and selection seq lookups stop being monotonic. */
    n.nextSeq = s->nextSeq;
    for (i = 0; i < n.count; i++) {
        AQTLine *nl = &n.lines[i];
        int src = visibleStart - keepScroll + i;
        nl->seq = n.nextSeq++;
        line_alloc(&n, nl);
        copy = 0;
        if (src >= 0 && src < s->count) {
            AQTLine *ol = line_raw(s, src);
            copy = s->cols < cols ? s->cols : cols;
            for (j = 0; j < copy; j++)
                nl->cells[j] = ol->cells[j];
            nl->wrapped = ol->wrapped;
            nl->seq = ol->seq;
        }
        /* Newly exposed columns (and blank lines) must start out as normal
           default-background cells, not zeroed calloc memory (colour 0 is
           the black palette entry). */
        for (j = copy; j < cols; j++) {
            AQTCell *nc = &nl->cells[j];
            nc->ch[0] = 0; nc->ch[1] = 0;
            nc->len = 0; nc->width = 1;
            nc->attrs = 0;
            nc->fg = AQT_COLOR_DEFAULT;
            nc->bg = AQT_COLOR_DEFAULT;
            nc->link = 0;
        }
    }
    n.cursorRow = s->cursorRow < 0 ? 0 : (s->cursorRow >= rows ? rows - 1 : s->cursorRow);
    n.cursorCol = s->cursorCol < 0 ? 0 : (s->cursorCol >= cols ? cols - 1 : s->cursorCol);
    n.fg = s->fg; n.bg = s->bg; n.attrs = s->attrs; n.link = s->link;
    n.originMode = s->originMode;
    n.autowrap = s->autowrap;
    n.insertMode = s->insertMode;
    n.nextSeq = s->nextSeq > n.nextSeq ? s->nextSeq : n.nextSeq;
    n.appended = s->appended;
    n.savedAutowrap = s->savedAutowrap;
    for (j = 0; j < cols; j++)
        n.tabs[j] = (j < s->cols) ? s->tabs[j] : ((j % 8) == 0);
    aqt_screen_free(s);
    *s = n;
    s->dirty = 1;
}

int aqt_wcwidth(uint32_t cp)
{
    if (cp == 0) return 0;
    if (cp < 32) return 0;
    if (cp >= 0x0300 && cp <= 0x036F) return 0;
    if (cp >= 0x0483 && cp <= 0x0489) return 0;
    if (cp >= 0x0591 && cp <= 0x05BD) return 0;
    if (cp >= 0x0610 && cp <= 0x061A) return 0;
    if (cp >= 0x064B && cp <= 0x065F) return 0;
    if (cp >= 0x0670 && cp <= 0x0670) return 0;
    if (cp >= 0x06D6 && cp <= 0x06DC) return 0;
    if (cp >= 0x0E31 && cp <= 0x0E31) return 0;
    if (cp >= 0x0E34 && cp <= 0x0E3A) return 0;
    if (cp >= 0x0E47 && cp <= 0x0E4E) return 0;
    if (cp >= 0x1AB0 && cp <= 0x1AFF) return 0;
    if (cp >= 0x1DC0 && cp <= 0x1DFF) return 0;
    if (cp >= 0x200B && cp <= 0x200F) return 0;
    if (cp >= 0x202A && cp <= 0x202E) return 0;
    if (cp >= 0x2060 && cp <= 0x206F) return 0;
    if (cp >= 0x20D0 && cp <= 0x20FF) return 0;
    if (cp >= 0xFE00 && cp <= 0xFE0F) return 0;
    if (cp >= 0xFE20 && cp <= 0xFE2F) return 0;
    if (cp >= 0xFEFF && cp <= 0xFEFF) return 0;
    if (cp >= 0x1160 && cp <= 0x11FF) return 0;
    if (cp >= 0xE0100 && cp <= 0xE01EF) return 0;

    if (cp >= 0x1100 && cp <= 0x115F) return 2;
    if (cp >= 0x2E80 && cp <= 0x303E) return 2;
    if (cp >= 0x3041 && cp <= 0x33FF) return 2;
    if (cp >= 0x3400 && cp <= 0x4DBF) return 2;
    if (cp >= 0x4E00 && cp <= 0x9FFF) return 2;
    if (cp >= 0xA000 && cp <= 0xA4CF) return 2;
    if (cp >= 0xAC00 && cp <= 0xD7A3) return 2;
    if (cp >= 0xF900 && cp <= 0xFAFF) return 2;
    if (cp >= 0xFE30 && cp <= 0xFE4F) return 2;
    if (cp >= 0xFF00 && cp <= 0xFF60) return 2;
    if (cp >= 0xFFE0 && cp <= 0xFFE6) return 2;
    if (cp >= 0x1F300 && cp <= 0x1F64F) return 2;
    if (cp >= 0x1F900 && cp <= 0x1F9FF) return 2;
    if (cp >= 0x20000 && cp <= 0x3FFFD) return 2;
    return 1;
}

void aqt_screen_put(AQTScreen *s, uint32_t cp)
{
    AQTLine *line;
    AQTCell *c, *prev;
    int width;
    int col;

    if (cp < 32) return;
    if (cp < 0x7F) width = 1;
    else width = aqt_wcwidth(cp);
    line = line_raw(s, s->count - s->rows + s->cursorRow);

    if (width == 0) {
        col = s->cursorCol - 1;
        if (col >= 0 && line->cells && line->cells[col].width == 0) col--;
        if (col >= 0 && line->cells && line->cells[col].len < 2) {
            prev = &line->cells[col];
            if (prev->len == 0) { prev->ch[0] = cp; prev->len = 1; }
            else { prev->ch[1] = (uint16_t)cp; prev->len = 2; }
            line_touch(s, line);
        }
        return;
    }

    if (s->wrapPending && s->autowrap) {
        s->cursorCol = 0;
        s->wrapPending = 0;
        aqt_screen_newline(s);
    }
    s->wrapPending = 0;

    if (width == 2 && s->cursorCol >= s->cols - 1) {
        if (s->autowrap) {
            s->cursorCol = 0;
            aqt_screen_newline(s);
        } else {
            s->cursorCol = s->cols - 2;
        }
    }

    line = line_raw(s, s->count - s->rows + s->cursorRow);

    if (s->insertMode) {
        int n = width;
        if (s->cursorCol + n > s->cols) n = s->cols - s->cursorCol;
        if (n > 0) {
            memmove(&line->cells[s->cursorCol + n], &line->cells[s->cursorCol],
                    (size_t)(s->cols - s->cursorCol - n) * sizeof(AQTCell));
            cell_blank(&line->cells[s->cursorCol], AQT_COLOR_DEFAULT, s->bg, 0);
            if (n > 1)
                cell_blank(&line->cells[s->cursorCol + 1], AQT_COLOR_DEFAULT, s->bg, 0);
        }
    }

    c = &line->cells[s->cursorCol];
    c->ch[0] = (uint16_t)(cp <= 0xFFFF ? cp : 0xD800 + ((cp - 0x10000) >> 10));
    c->ch[1] = (uint16_t)(cp <= 0xFFFF ? 0 : 0xDC00 + ((cp - 0x10000) & 0x3FF));
    c->len = (cp <= 0xFFFF) ? 1 : 2;
    c->width = (uint8_t)width;
    c->attrs = s->attrs;
    c->fg = s->fg;
    c->bg = s->bg;
    c->link = s->link;

    if (width == 2 && s->cursorCol + 1 < s->cols) {
        c = &line->cells[s->cursorCol + 1];
        c->ch[0] = 0; c->ch[1] = 0;
        c->len = 0; c->width = 0;
        c->attrs = s->attrs; c->fg = s->fg; c->bg = s->bg; c->link = s->link;
    }
    line_touch(s, line);

    s->cursorCol += width;
    if (s->cursorCol >= s->cols) {
        s->cursorCol = s->cols - 1;
        s->wrapPending = 1;
    }
}

void aqt_screen_newline(AQTScreen *s)
{
    if (s->cursorRow == s->bottom) {
        aqt_screen_scroll_up(s, 1);
    } else if (s->cursorRow < s->rows - 1) {
        s->cursorRow++;
    }
    s->wrapPending = 0;
}

void aqt_screen_reverse_index(AQTScreen *s)
{
    if (s->cursorRow == s->top) {
        aqt_screen_scroll_down(s, 1);
    } else if (s->cursorRow > 0) {
        s->cursorRow--;
    }
}

void aqt_screen_carriage_return(AQTScreen *s)
{
    s->cursorCol = 0;
    s->wrapPending = 0;
}

void aqt_screen_backspace(AQTScreen *s)
{
    if (s->cursorCol > 0) s->cursorCol--;
    s->wrapPending = 0;
}

void aqt_screen_tab(AQTScreen *s, int n, int back)
{
    int i;
    if (n < 1) n = 1;
    for (i = 0; i < n; i++) {
        if (back) {
            int c = s->cursorCol - 1;
            while (c > 0 && !s->tabs[c]) c--;
            s->cursorCol = c < 0 ? 0 : c;
        } else {
            int c = s->cursorCol + 1;
            while (c < s->cols && !s->tabs[c]) c++;
            s->cursorCol = c >= s->cols ? s->cols - 1 : c;
        }
    }
    s->wrapPending = 0;
}

void aqt_screen_move_to(AQTScreen *s, int row, int col)
{
    if (s->originMode) {
        row += s->top;
        if (row < s->top) row = s->top;
        if (row > s->bottom) row = s->bottom;
    } else {
        if (row < 0) row = 0;
        if (row > s->rows - 1) row = s->rows - 1;
    }
    if (col < 0) col = 0;
    if (col > s->cols - 1) col = s->cols - 1;
    s->cursorRow = row;
    s->cursorCol = col;
    s->wrapPending = 0;
}

void aqt_screen_move_relative(AQTScreen *s, int dRow, int dCol)
{
    int r = s->cursorRow + dRow;
    int c = s->cursorCol + dCol;
    int lo = s->originMode ? s->top : 0;
    int hi = s->originMode ? s->bottom : s->rows - 1;
    if (r < lo) r = lo;
    if (r > hi) r = hi;
    if (c < 0) c = 0;
    if (c > s->cols - 1) c = s->cols - 1;
    s->cursorRow = r;
    s->cursorCol = c;
    s->wrapPending = 0;
}

static void erase_cells(AQTScreen *s, AQTLine *line, int from, int to)
{
    int i;
    if (!line || !line->cells) return;
    if (from < 0) from = 0;
    if (to >= s->cols) to = s->cols - 1;
    if (from > to) return;
    for (i = from; i <= to; i++)
        cell_blank(&line->cells[i], AQT_COLOR_DEFAULT, s->bg, 0);
    line_touch(s, line);
}

static void clear_scrollback(AQTScreen *s)
{
    int vis = s->count - s->rows;
    if (vis > 0) {
        s->head = (s->head + vis) % s->cap;
        s->count = s->rows;
    }
    s->dirty = 1;
}

void aqt_screen_erase_display(AQTScreen *s, int mode)
{
    int r;
    if (mode == 3) {
        clear_scrollback(s);
        return;
    }
    if (mode == 2) {
        for (r = 0; r < s->rows; r++)
            erase_cells(s, line_raw(s, s->count - s->rows + r), 0, s->cols - 1);
    } else if (mode == 1) {
        for (r = 0; r < s->cursorRow; r++)
            erase_cells(s, line_raw(s, s->count - s->rows + r), 0, s->cols - 1);
        erase_cells(s, line_raw(s, s->count - s->rows + s->cursorRow),
                    0, s->cursorCol);
    } else {
        erase_cells(s, line_raw(s, s->count - s->rows + s->cursorRow),
                    s->cursorCol, s->cols - 1);
        for (r = s->cursorRow + 1; r < s->rows; r++)
            erase_cells(s, line_raw(s, s->count - s->rows + r), 0, s->cols - 1);
    }
}

void aqt_screen_erase_line(AQTScreen *s, int mode)
{
    AQTLine *line = line_raw(s, s->count - s->rows + s->cursorRow);
    if (mode == 2)
        erase_cells(s, line, 0, s->cols - 1);
    else if (mode == 1)
        erase_cells(s, line, 0, s->cursorCol);
    else
        erase_cells(s, line, s->cursorCol, s->cols - 1);
}

void aqt_screen_insert_chars(AQTScreen *s, int n)
{
    AQTLine *line = line_raw(s, s->count - s->rows + s->cursorRow);
    int i;
    if (n < 1) n = 1;
    if (n > s->cols - s->cursorCol) n = s->cols - s->cursorCol;
    if (n <= 0 || !line->cells) return;
    memmove(&line->cells[s->cursorCol + n], &line->cells[s->cursorCol],
            (size_t)(s->cols - s->cursorCol - n) * sizeof(AQTCell));
    for (i = 0; i < n; i++)
        cell_blank(&line->cells[s->cursorCol + i], AQT_COLOR_DEFAULT, s->bg, 0);
    line_touch(s, line);
}

void aqt_screen_delete_chars(AQTScreen *s, int n)
{
    AQTLine *line = line_raw(s, s->count - s->rows + s->cursorRow);
    int i;
    if (n < 1) n = 1;
    if (n > s->cols - s->cursorCol) n = s->cols - s->cursorCol;
    if (n <= 0 || !line->cells) return;
    memmove(&line->cells[s->cursorCol], &line->cells[s->cursorCol + n],
            (size_t)(s->cols - s->cursorCol - n) * sizeof(AQTCell));
    for (i = s->cols - n; i < s->cols; i++)
        cell_blank(&line->cells[i], AQT_COLOR_DEFAULT, s->bg, 0);
    line_touch(s, line);
}

static void shift_line_range(AQTScreen *s, int top, int bottom, int down, int n)
{
    int k, r;
    for (k = 0; k < n; k++) {
        if (down) {
            AQTLine tmp = *line_raw(s, bottom);
            for (r = bottom; r > top; r--)
                *line_raw(s, r) = *line_raw(s, r - 1);
            *line_raw(s, top) = tmp;
            line_blank_new(s, line_raw(s, top));
        } else {
            AQTLine tmp = *line_raw(s, top);
            for (r = top; r < bottom; r++)
                *line_raw(s, r) = *line_raw(s, r + 1);
            *line_raw(s, bottom) = tmp;
            line_blank_new(s, line_raw(s, bottom));
        }
    }
    for (r = top; r <= bottom; r++)
        line_raw(s, r)->dirty = 1;
    s->dirty = 1;
}

static void append_one_line(AQTScreen *s)
{
    AQTLine *line;
    if (s->count < s->cap) {
        line = line_raw(s, s->count);
        s->count++;
    } else {
        s->head = (s->head + 1) % s->cap;
        line = line_raw(s, s->count - 1);
    }
    line_blank_new(s, line);
    s->appended++;
    s->dirty = 1;
}

void aqt_screen_scroll_up(AQTScreen *s, int n)
{
    if (n < 1) return;
    if (n > s->bottom - s->top + 1) n = s->bottom - s->top + 1;
    if (s->top == 0 && s->bottom == s->rows - 1 && s->scrollback > 0) {
        while (n-- > 0) append_one_line(s);
    } else {
        shift_line_range(s, s->top, s->bottom, 0, n);
    }
}

void aqt_screen_scroll_down(AQTScreen *s, int n)
{
    if (n < 1) return;
    if (n > s->bottom - s->top + 1) n = s->bottom - s->top + 1;
    shift_line_range(s, s->top, s->bottom, 1, n);
}

void aqt_screen_insert_lines(AQTScreen *s, int n)
{
    if (s->cursorRow < s->top || s->cursorRow > s->bottom) return;
    if (n > s->bottom - s->cursorRow + 1) n = s->bottom - s->cursorRow + 1;
    shift_line_range(s, s->cursorRow, s->bottom, 1, n);
    s->cursorCol = 0;
}

void aqt_screen_delete_lines(AQTScreen *s, int n)
{
    if (s->cursorRow < s->top || s->cursorRow > s->bottom) return;
    if (n > s->bottom - s->cursorRow + 1) n = s->bottom - s->cursorRow + 1;
    shift_line_range(s, s->cursorRow, s->bottom, 0, n);
    s->cursorCol = 0;
}

void aqt_screen_set_scroll_region(AQTScreen *s, int top, int bottom)
{
    if (top < 0) top = 0;
    if (bottom > s->rows - 1) bottom = s->rows - 1;
    if (top >= bottom) return;
    s->top = top;
    s->bottom = bottom;
    aqt_screen_move_to(s, 0, 0);
}

void aqt_screen_save_cursor(AQTScreen *s)
{
    s->savedRow = s->cursorRow;
    s->savedCol = s->cursorCol;
    s->savedOrigin = s->originMode;
    s->savedWrapPending = s->wrapPending;
    s->savedFg = s->fg;
    s->savedBg = s->bg;
    s->savedAttrs = s->attrs;
}

void aqt_screen_restore_cursor(AQTScreen *s)
{
    s->cursorRow = s->savedRow;
    s->cursorCol = s->savedCol;
    if (s->cursorRow < 0) s->cursorRow = 0;
    if (s->cursorRow > s->rows - 1) s->cursorRow = s->rows - 1;
    if (s->cursorCol < 0) s->cursorCol = 0;
    if (s->cursorCol > s->cols - 1) s->cursorCol = s->cols - 1;
    s->originMode = s->savedOrigin;
    s->wrapPending = s->savedWrapPending;
    s->fg = s->savedFg;
    s->bg = s->savedBg;
    s->attrs = s->savedAttrs;
}

void aqt_screen_clear_tabs(AQTScreen *s)
{
    memset(s->tabs, 0, (size_t)s->cols);
}

void aqt_screen_set_tab(AQTScreen *s)
{
    if (s->cursorCol >= 0 && s->cursorCol < s->cols)
        s->tabs[s->cursorCol] = 1;
}

void aqt_screen_tab_clear(AQTScreen *s, int mode)
{
    if (mode == 3) {
        aqt_screen_clear_tabs(s);
    } else if (s->cursorCol >= 0 && s->cursorCol < s->cols) {
        s->tabs[s->cursorCol] = 0;
    }
}

int aqt_screen_find_seq(AQTScreen *s, uint64_t seq)
{
    int i;
    for (i = 0; i < s->count; i++)
        if (line_raw(s, i)->seq == seq) return i;
    return -1;
}

static int cell_is_blank(const AQTCell *c)
{
    if (c->width == 0) return 1;
    if (c->len == 0) return 1;
    if (c->len == 1 && (c->ch[0] == 0 || c->ch[0] == ' ')) return 1;
    return 0;
}

char *aqt_screen_copy_selection(AQTScreen *s, uint64_t aSeq, int aCol,
                                uint64_t bSeq, int bCol)
{
    int ai, bi, i, j, startCol, endCol, cap;
    uint16_t *buf;
    int n = 0;
    char *out;
    int oi = 0;

    if (aSeq > bSeq || (aSeq == bSeq && aCol > bCol)) {
        uint64_t ts = aSeq; int tc = aCol;
        aSeq = bSeq; aCol = bCol; bSeq = ts; bCol = tc;
    }
    ai = aqt_screen_find_seq(s, aSeq);
    bi = aqt_screen_find_seq(s, bSeq);
    if (ai < 0 || bi < 0 || bi < ai) return NULL;

    /* Every cell may hold a 2-unit surrogate pair, plus one newline. */
    cap = (bi - ai + 1) * (s->cols * 2 + 1) + 1;
    buf = (uint16_t *)malloc((size_t)cap * sizeof(uint16_t));
    if (!buf) return NULL;

    for (i = ai; i <= bi; i++) {
        AQTLine *line = line_raw(s, i);
        if (!line->cells) continue;
        startCol = (i == ai) ? aCol : 0;
        endCol = (i == bi) ? bCol : s->cols - 1;
        if (startCol < 0) startCol = 0;
        if (endCol > s->cols - 1) endCol = s->cols - 1;
        while (endCol >= startCol && cell_is_blank(&line->cells[endCol]))
            endCol--;
        for (j = startCol; j <= endCol && n < cap - 2; j++) {
            AQTCell *c = &line->cells[j];
            if (c->width == 0) continue;
            if (c->len == 0) { buf[n++] = ' '; continue; }
            buf[n++] = c->ch[0];
            if (c->len == 2 && n < cap - 2) buf[n++] = c->ch[1];
        }
        if (i != bi && !line->wrapped && n < cap - 2)
            buf[n++] = '\n';
    }
    buf[n] = 0;

    out = (char *)malloc((size_t)n * 3 + 4);
    if (!out) { free(buf); return NULL; }
    for (i = 0; i < n; i++) {
        uint32_t cp = buf[i];
        if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < n &&
            buf[i + 1] >= 0xDC00 && buf[i + 1] <= 0xDFFF) {
            cp = 0x10000 + ((cp - 0xD800) << 10) + (buf[i + 1] - 0xDC00);
            i++;
        }
        if (cp < 0x80) {
            out[oi++] = (char)cp;
        } else if (cp < 0x800) {
            out[oi++] = (char)(0xC0 | (cp >> 6));
            out[oi++] = (char)(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            out[oi++] = (char)(0xE0 | (cp >> 12));
            out[oi++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            out[oi++] = (char)(0x80 | (cp & 0x3F));
        } else {
            out[oi++] = (char)(0xF0 | (cp >> 18));
            out[oi++] = (char)(0x80 | ((cp >> 12) & 0x3F));
            out[oi++] = (char)(0x80 | ((cp >> 6) & 0x3F));
            out[oi++] = (char)(0x80 | (cp & 0x3F));
        }
    }
    out[oi] = 0;
    free(buf);
    return out;
}
/*__APPEND__*/
