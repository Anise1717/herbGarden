package sprouts
import "../seeds"
import "core:fmt"
import "core:os"
import "core:time"

same_style :: #force_inline proc(a, b: Screen_Buffer) -> bool {
	return a.fg == b.fg && a.bg == b.bg && a.style == b.style
}
draw_buffer_diff :: proc(app: ^App) {
	sb := singleton_get(app, Screen_Buffers)
	ws := singleton_get(app, Window_Size)
	assert(len(sb.front) == len(sb.back))

	buf := &app.out // [dynamic]byte on App; clear(buf) each frame, keeps its capacity
	curs := singleton_get(app, Cursor)
	clear(buf)
	append_string(buf, seeds.SYNC_BEGIN)

	width := ws.columns
	count := len(sb.back)

	have_fg, have_bg := false, false
	last_fg, last_bg: seeds.Color
	next_pos := -1 // index where the terminal cursor already sits
	changed := curs^ != sb.cursor_sent
	t1 := time.tick_now()
	for i in 0 ..< count {
		cell := sb.back[i]
		if cell == sb.front[i] {continue}
		changed = true

		if i != next_pos || i % width == 0 {
			seeds.append_cursor_move(buf, i % width, i / width)
		}
		if !have_fg || cell.fg != last_fg {
			seeds.append_color(buf, false, cell.fg)
			last_fg, have_fg = cell.fg, true
		}
		if !have_bg || cell.bg != last_bg {
			seeds.append_color(buf, true, cell.bg)
			last_bg, have_bg = cell.bg, true
		}
		seeds.append_rune(buf, cell.char)
		next_pos = i + 1
	}
	if curs.visible {
		append_string(buf, seeds.CURSOR_SHOW)
		seeds.append_cursor_move(buf, curs.x, curs.y)
	} else {
		append_string(buf, seeds.CURSOR_HIDE)
	}
	sb.cursor_sent = curs^
	build := time.tick_since(t1)

	if !changed {return}

	append_string(buf, seeds.SYNC_END)
	t2 := time._tick_now()
	os.write(os.stdout, buf[:])
	write := time.tick_since(t2)
	fmt.eprintln("build: ", build, "write: ", write, "bytes: ", len(buf))
	copy(sb.front, sb.back)
}
