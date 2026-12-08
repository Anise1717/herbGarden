package seeds
import "core:fmt"
import "core:os"
import "core:strings"
import "core:unicode/utf8"
/// Starts a synchronized update.
SYNC_BEGIN :: "\x1b[?2026h"

/// Ends a synchronized update.
SYNC_END :: "\x1b[?2026l"

/// Shared buffer that flush builds each frame in.
frame_buffer: strings.Builder

/// Selects the foreground or background Color of a Cell.
Color_Area :: enum {
	FG,
	BG,
}
Text_Style::bit_set[enum u8{
	Bold,
	Italic,
	Underline,
	Reverse,
};u8]

/// The six strings used to draw a border.
Border_Glyphs :: struct {
	top_left, top_right:       string,
	bottom_left, bottom_right: string,
	horizontal, vertical:      string,
}

/// Box-drawing border.
BORDER_LINE :: Border_Glyphs{"┌", "┐", "└", "┘", "─", "│"}

/// Blank border, used to erase one.
BORDER_CLEAR :: Border_Glyphs{" ", " ", " ", " ", " ", " "}


/// Returns the array index of the Cell at (x, y). No bounds checking.
get_cell_index :: #force_inline proc(window: Cell, x: u16, y: u16) -> int {
	if window.packed_verticle {
		return int(window.height * x + y)
	}
	return int(window.width * y + x)
}
append_cursor_move :: proc(buf: ^[dynamic]byte, x, y: int) {
	append(buf, 0x1b, '[')
	append_int(buf, y + 1)
	append(buf, ';')
	append_int(buf, x + 1)
	append(buf, 'H')
}
append_int :: proc(buf: ^[dynamic]byte, v: int) {
	tmp: [20]byte
	i := len(tmp)
	n := v
	if n == 0 {
		append(buf, '0')
		return
	}
	for n > 0 {
		i -= 1
		tmp[i] = byte('0' + n % 10)
		n /= 10
	}
	append(buf, ..tmp[i:])
}
append_color :: #force_inline proc(buf: ^[dynamic]byte, is_bg: bool, c: Color) {
	tmp: [20]byte
	n := 0
	tmp[n] = 0x1b; n += 1
	tmp[n] = '['; n += 1
	tmp[n] = is_bg ? '4' : '3'; n += 1
	tmp[n] = '8'; n += 1
	tmp[n] = ';'; n += 1
	tmp[n] = '2'; n += 1
	tmp[n] = ';'; n += 1
	n += put_u8(tmp[n:], c.r); tmp[n] = ';'; n += 1
	n += put_u8(tmp[n:], c.g); tmp[n] = ';'; n += 1
	n += put_u8(tmp[n:], c.b); tmp[n] = 'm'; n += 1
	append(buf, ..tmp[:n])
}

put_u8 :: #force_inline proc(dst: []byte, v: u8) -> int {
	if v >= 100 {
		dst[0] = '0' + v / 100
		dst[1] = '0' + (v / 10) % 10
		dst[2] = '0' + v % 10
		return 3
	} else if v >= 10 {
		dst[0] = '0' + v / 10
		dst[1] = '0' + v % 10
		return 2
	}
	dst[0] = '0' + v
	return 1
}
append_rune :: #force_inline proc(buf: ^[dynamic]byte, r: rune) {
	if r < 0x80 {
		append(buf, byte(r))
		return
	}
	enc, n := utf8.encode_rune(r)
	append(buf, ..enc[:n])
}
/// Adds a cursor move to frame_buffer. Cells are 0 indexed, 1 is added for ANSI.
move_cursor :: #force_inline proc(window: Cell, x: u16, y: u16) {
	fmt.sbprintf(&frame_buffer, "\e[%d;%dH", window.origin_y + y + 1, window.origin_x + x + 1)
}

/// Adds one colored character to frame_buffer.
hprint :: #force_inline proc(char: rune, fg: Color, bg: Color) {
	fmt.sbprintf(
		&frame_buffer,
		"\e[38;2;%d;%d;%dm\e[48;2;%d;%d;%dm%c\e[0m",
		fg.r, fg.g, fg.b,
		bg.r, bg.g, bg.b,
		char,
	)
}

/// Draws all dirty cells in one synchronized write. Does nothing if none are dirty.
flush :: proc(window: ^Cell) -> bool {
	strings.builder_reset(&frame_buffer)
	strings.write_string(&frame_buffer, SYNC_BEGIN)

	for x, index in window.x {
		y := window.y[index]
		if x >= window.width || y >= window.height || !window.dirty[index] {
			continue
		}
		move_cursor(window^, x, y)
		hprint(window.character[index], window.foreground[index], window.background[index])
		window.dirty[index] = false
	}

	if strings.builder_len(frame_buffer) == len(SYNC_BEGIN) {
		return true
	}

	strings.write_string(&frame_buffer, SYNC_END)
	os.write_string(os.stdout, strings.to_string(frame_buffer))
	return true
}


/// Writes text starting at (start_x, start_y). Clips at the right edge.
/// Returns false if the start is outside the window.
write :: proc(window: ^Cell, start_x: u16, start_y: u16, content: string) -> bool {
	if start_x >= window.width || start_y >= window.height do return false

	x := start_x
	for char in content {
		if x >= window.width do break
		index := get_cell_index(window^, x, start_y)
		window.character[index] = char
		window.dirty[index] = true
		x += 1
	}
	return true
}

/// Sets the Color of one Cell. Sets foreground by default.
/// Returns false if (x, y) is outside the window.
set_color :: proc(
	window: ^Cell,
	x: u16,
	y: u16,
	new_color: Color,
	color_area: Color_Area = .FG,
) -> bool {
	if x >= window.width || y >= window.height do return false

	index := get_cell_index(window^, x, y)
	switch color_area {
	case .BG:
		window.background[index] = new_color
	case .FG:
		window.foreground[index] = new_color
	}
	window.dirty[index] = true
	return true
}

/// Sets the Color of every Cell. Sets background by default.
fill :: proc(window: ^Cell, new_color: Color, color_area: Color_Area = .BG) {
	colors := window.background[:]
	if color_area == .FG {
		colors = window.foreground[:]
	}
	for &c, index in colors {
		c = new_color
		window.dirty[index] = true
	}
}


/// Draws a border with the given glyphs. Needs a window of at least 2x2.
@(private)
write_border :: proc(window: ^Cell, glyphs: Border_Glyphs) {
	if window.width < 2 || window.height < 2 do return

	left, top := u16(0), u16(0)
	right, bottom := window.width - 1, window.height - 1

	write(window, left, top, glyphs.top_left)
	write(window, right, top, glyphs.top_right)
	write(window, left, bottom, glyphs.bottom_left)
	write(window, right, bottom, glyphs.bottom_right)

	for x in left + 1 ..< right {
		write(window, x, top, glyphs.horizontal)
		write(window, x, bottom, glyphs.horizontal)
	}
	for y in top + 1 ..< bottom {
		write(window, left, y, glyphs.vertical)
		write(window, right, y, glyphs.vertical)
	}
}

/// Draws a border around the window and sets has_border.
draw_border :: proc(window: ^Cell) {
	window.has_border = true
	write_border(window, BORDER_LINE)
}

/// Erases the border. Does not change has_border.
clear_border :: proc(window: ^Cell) {
	write_border(window, BORDER_CLEAR)
}


/// Returns true if the Cell at index is on the window's edge.
@(private)
is_border_cell ::#force_inline proc(window: Cell, index: int) -> bool {
	x, y := window.x[index], window.y[index]
	return x == 0 || y == 0 || x == window.width - 1 || y == window.height - 1
}

/// Replaces all text with spaces. Keeps the border if has_border is set.
clear_text :: proc(window: ^Cell) {
	for index in 0 ..< len(window.character) {
		if window.has_border && is_border_cell(window^, index) {
			continue
		}
		window.character[index] = ' '
		window.dirty[index] = true
	}
}

/// Resets every foreground to the terminal's foreground Color.
clear_foreground :: proc(window: ^Cell) {
	term_fg := get_term_color(FG_QUERY)
	for index in 0 ..< len(window.character) {
		window.foreground[index] = term_fg
		window.dirty[index] = true
	}
}

/// Resets every background to a terminal Color.
clear_background :: proc(window: ^Cell) {
	term_color := get_term_color(FG_QUERY)
	for index in 0 ..< len(window.character) {
		window.background[index] = term_color
		window.dirty[index] = true
	}
}

/// Clears the background, foreground and text.
clear_buffer :: proc(window: ^Cell) {
	clear_background(window)
	clear_foreground(window)
	clear_text(window)
}


/// Resizes and moves a window, then flushes it.
/// Cells that still fit keep their contents. Height comes before width.
resize_cells :: proc(window: ^Cell, height, width, origin_y, origin_x: u16) {
	if window.has_border {
		clear_border(window)
	}

	old_w := int(window.width)
	old_h := int(window.height)
	old_count := len(window.character)

	// Snapshot the old contents so they can be remapped into the new layout.
	old_char := make([]rune, old_count, window.alloc)
	old_fg := make([]Color, old_count, window.alloc)
	old_bg := make([]Color, old_count, window.alloc)
	defer delete(old_char, window.alloc)
	defer delete(old_fg, window.alloc)
	defer delete(old_bg, window.alloc)
	copy(old_char, window.character[:])
	copy(old_fg, window.foreground[:])
	copy(old_bg, window.background[:])

	fg, bg := DEFAULT_FG, DEFAULT_BG
	if old_count > 0 {
		fg = old_fg[0]
		bg = old_bg[0]
	}

	window.width = width
	window.height = height
	window.origin_x = origin_x
	window.origin_y = origin_y

	count := int(width) * int(height)
	resize(&window.x, count)
	resize(&window.y, count)
	resize(&window.character, count)
	resize(&window.foreground, count)
	resize(&window.background, count)
	resize(&window.dirty, count)

	for i in 0 ..< count {
		x, y: int
		if window.packed_verticle {
			x = i / int(height)
			y = i % int(height)
		} else {
			x = i % int(width)
			y = i / int(width)
		}

		window.x[i] = u16(x)
		window.y[i] = u16(y)
		window.dirty[i] = true

		if x < old_w && y < old_h {
			old_i := window.packed_verticle ? x * old_h + y : y * old_w + x
			window.character[i] = old_char[old_i]
			window.foreground[i] = old_fg[old_i]
			window.background[i] = old_bg[old_i]
		} else {
			window.character[i] = ' '
			window.foreground[i] = fg
			window.background[i] = bg
		}
	}

	if window.has_border {
		draw_border(window)
	}
	flush(window)
}
