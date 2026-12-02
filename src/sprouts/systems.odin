package sprouts
import "../seeds"
import "base:intrinsics"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:sys/posix"
import "core:time"

write_text :: proc(app: ^App, box: WidgetId, row: int, col: int, content: string) -> bool {
	tb := app_get(app, box, Text)
	area := app_get(app, box, Area)
	idx, ok := get_idx(area, row, col)
	if !ok {

		return false
	}
	for char in content {
		tb.text[idx] = char
		idx += 1
	}
	return true

}


get_idx :: #force_inline proc(box: ^Area, row: int, col: int) -> (int, bool) {
	if row > box.height || col > box.length {
		return -1, false
	}
	return row * box.length + col, true
}

win_resize :: proc(app: ^App) {

	flag := intrinsics.atomic_exchange(&g_window_resized, false)

	if !flag {
		return
	}

	for {
		time.sleep(50 * time.Millisecond)
		if !intrinsics.atomic_exchange(&g_window_resized, false) {break}
	}

	ok, _ := seeds.size()
	if !ok {
		return
	}

	ws := singleton_get(app, Window_size)
	ws.columns = int(seeds.ws.column)
	ws.rows = int(seeds.ws.row)

	sb := singleton_get(app, Screen_Buffers)
	delete(sb.front)
	delete(sb.back)
	screenspace := ws.columns * ws.rows
	sb.front = make([]Screen_Buffer, screenspace)

	sb.back = make([]Screen_Buffer, screenspace)
	slice.fill(sb.front, Screen_Buffer{char = -1})
	slice.fill(sb.back, Screen_Buffer{char = ' '})

	query := make_signature(Position, Area, Size_Scale, Postion_scale)
	archs := app_matching_archetypes(app, query[:])
	for arch in archs {
		sscale := archetype_data(arch, Size_Scale)
		pscale := archetype_data(arch, Postion_scale)
		text := archetype_data(arch, Area)
		pos := archetype_data(arch, Position)

		for i in 0 ..< len(sscale) {
			text[i].height = int(f32(ws.rows) * sscale[i].height)
			text[i].length = int(f32(ws.columns) * sscale[i].width)
		}
		for i in 0 ..< len(pscale) {
			pos[i].y = int(f32(ws.rows) * pscale[i].y)
			pos[i].x = int(f32(ws.columns) * pscale[i].x)
		}
	}
	app_run_resize(app)
}
capture_input :: proc(app: ^App) {

	fds := [1]posix.pollfd{{fd = 0, events = {.IN}}}
	for {
		n := posix.poll(&fds[0], 1, 1)
		if n <= 0 || .IN not_in fds[0].revents {
			return
		}
		key := seeds.keypress(os.stdin)
		buf := singleton_get(app, Input_Buffer)
		append(&buf.input, key)

	}
}
button_system :: proc(app: ^App, x: int, y: int) {
	sig := make_signature(Position, Area, clickable)
	deduped(&sig)
	arch := app_matching_archetypes(app, sig[:])
	for arc in arch {
		a := archetype_data(arc, Area)
		p := archetype_data(arc, Position)
		c := archetype_data(arc, clickable)

		for i in 0 ..< len(p) {
			c[i].is_clicked =collision_detector(a[i],p[i],x,y)
		}
	}
}
collision_detector :: proc(area: Area, pos: Position, x: int, y: int) -> bool {
	return x >= pos.x && x < pos.x + area.length && y >= pos.y && y < pos.y + area.height

}
resize_filled :: proc(arr: ^[dynamic]seeds.color, n: int) {
	old := len(arr)
	if old == n do return
	fill := arr[0] if old > 0 else seeds.color{}
	resize(arr, n)
	for i in old ..< n do arr[i] = fill
}
is_focused :: proc(app: ^App, x: int, y: int) {
	query:=make_signature(Area,Position,focus)
	deduped(&query)
	archs:=app_matching_archetypes(app,query[:])
	for arch in archs{
		a:=archetype_data(arch,Area)
		p:=archetype_data(arch,Position)
		f:=archetype_data(arch,focus)
		for i in 0..< len(a){
			if collision_detector(a[i],p[i],x,y) {
				f[i].is_focused=true
			}else{
				f[i].is_focused=false
			}
		}
	}

}
// Writes the editor's gap buffer (pre_cursor/post_cursor) through to the
// widget's Text component, so rendering always reflects live edits.
editor_sync_to_text :: proc(app: ^App, w: WidgetId) {
	ed := singleton_get(app, editor_buffer)
	text := app_get(app, w, Text)
	if text == nil {return}
	n := len(ed.pre_cursor) + len(ed.post_cursor)
	resize(&text.text, n)
	copy(text.text[:len(ed.pre_cursor)], ed.pre_cursor[:])
	copy(text.text[len(ed.pre_cursor):], ed.post_cursor[:])
}

// Flushes the editor's gap buffer into whatever widget it's currently bound
// to, then clears it.
editor_flush :: proc(app: ^App) {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == INVALID_WIDGET {return}
	editor_sync_to_text(app, ed.edit_location)
	clear(&ed.pre_cursor)
	clear(&ed.post_cursor)
}

// Binds the editor's gap buffer to widget w, flushing whatever it was
// previously bound to first. Caret starts at the end of w's existing text.
editor_focus :: proc(app: ^App, w: WidgetId) {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == w {return}
	editor_flush(app)
	ed.edit_location = w
	if w == INVALID_WIDGET {return}
	text := app_get(app, w, Text)
	if text == nil {return}
	append(&ed.pre_cursor, ..text.text[:])
}

// Moves the terminal cursor to the caret's screen position inside widget w,
// wrapping by the widget's Area width like a terminal grid.
editor_place_cursor :: proc(app: ^App, w: WidgetId) {
	ed := singleton_get(app, editor_buffer)
	pos := app_get(app, w, Position)
	area := app_get(app, w, Area)
	if pos == nil || area == nil || area.length == 0 {return}
	cur := singleton_get(app, Cursor)
	caret := len(ed.pre_cursor)
	cur.x = pos.x + caret % area.length
	cur.y = pos.y + caret / area.length
}

get_screen_buff_index :: proc {
	get_screen_buff_index_2,
	get_screen_buff_index_3,
}
get_screen_buff_index_3 :: proc(x: int, y: int, pos: Position, ws: ^Window_size) -> int {
	return (pos.y + y) * ws.columns + (pos.x + x)
}
get_screen_buff_index_2 :: proc(x: int, y: int, ws: ^Window_size) -> int {
	return y * ws.columns + x
}
textbox_resize :: proc(app: ^App) {


	query := make_signature(Position, Text, Area, Fg_Color, Bg_Color)
	deduped(&query)
	archs := app_matching_archetypes(app, query[:])
	for arch in archs {

		text := archetype_data(arch, Text)
		area := archetype_data(arch, Area)

		fg := archetype_data(arch, Fg_Color)
		bg := archetype_data(arch, Bg_Color)
		ext := archetype_data(arch, Text)

		for i in 0 ..< len(area) {
			n := area[i].length * area[i].height

			if len(text[i].text) != n {resize(&text[i].text, n)}

			resize_filled(&fg[i].color, n)
			resize_filled(&bg[i].color, n)
		}

	}

}
draw_text_box :: proc(app: ^App, arch: ^Archetype, row: int) {
	text := archetype_data(arch, Text)[row]
	pos := archetype_data(arch, Position)[row]
	area := archetype_data(arch, Area)[row]
	fg := archetype_data(arch, Fg_Color)[row]
	bg := archetype_data(arch, Bg_Color)[row]
	ws := singleton_get(app, Window_size)
	sb := singleton_get(app, Screen_Buffers)
	for row in 0 ..< area.height {
		for col in 0 ..< area.length {
			idx := get_screen_buff_index(col, row, pos, ws)
			inner, _ := get_idx(&area, row, col)
			fc := fg.color[inner]
			bc := bg.color[inner]

			ch := text.text[inner]
			if ch == 0 {ch = ' '}

			sb.back[idx].char = ch
			sb.back[idx].bg = bc
			sb.back[idx].fg = fc
		}
	}
}


same_style :: #force_inline proc(a, b: Screen_Buffer) -> bool {
	return a.fg == b.fg && a.bg == b.bg && a.style == b.style
}
draw_buffer_diff :: proc(app: ^App) {
	sb := singleton_get(app, Screen_Buffers)
	ws := singleton_get(app, Window_size)
	assert(len(sb.front) == len(sb.back))

	buf := &app.out // [dynamic]byte on App; clear(buf) each frame, keeps its capacity
	curs := singleton_get(app, Cursor)
	clear(buf)
	append_string(buf, seeds.SYNC_BEGIN)

	width := ws.columns
	count := len(sb.back)

	have_fg, have_bg := false, false
	last_fg, last_bg: seeds.color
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
