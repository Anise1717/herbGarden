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
focus_system :: proc(app: ^App, x: int, y: int) {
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
	if ed.edit_location == app.singleton {return}
	editor_sync_to_text(app, ed.edit_location)
	clear(&ed.pre_cursor)
	clear(&ed.post_cursor)
}

// Binds the editor's gap buffer to widget w, flushing whatever it was
// previously bound to first. Caret starts at the beginning of w's existing
// text: a textbox's Text is always padded out to area.length*area.height by
// textbox_resize, so there's no well-defined "end of typed content" short of
// scanning for trailing blanks — starting at 0 keeps the caret inside the
// grid instead of one cell past its last row.
// Pass app.singleton (the singleton entity) to indicate "nothing focused" —
// the editor_buffer's edit_location reads as app.singleton whenever no
// widget holds the caret.
editor_focus :: proc(app: ^App, w: WidgetId) {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == w {return}
	editor_flush(app)
	ed.edit_location = w
	if w == app.singleton {return}
	text := app_get(app, w, Text)
	if text == nil {return}
	append(&ed.post_cursor, ..text.text[:])
}

// Total runes the editor's gap buffer may hold for the bound widget: the
// fixed cell count of its grid (Area.length * Area.height). 0 when nothing
// is focused or the widget has no Area.
editor_capacity :: proc(app: ^App) -> int {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == app.singleton {return 0}
	area := app_get(app, ed.edit_location, Area)
	if area == nil {return 0}
	return area.length * area.height
}

// Moves the terminal cursor to the caret's screen position inside widget w,
// wrapping by the widget's Area width like a terminal grid. Clamped to the
// grid's last cell so a caret sitting at the very end of a full buffer never
// resolves to the row just past it.
editor_place_cursor :: proc(app: ^App, w: WidgetId) {
	ed := singleton_get(app, editor_buffer)
	pos := app_get(app, w, Position)
	area := app_get(app, w, Area)
	if pos == nil || area == nil || area.length == 0 {return}
	cur := singleton_get(app, Cursor)
	caret := len(ed.pre_cursor)
	cap := area.length * area.height
	if cap > 0 && caret >= cap {caret = cap - 1}
	cur.x = pos.x + caret % area.length
	cur.y = pos.y + caret / area.length
}

// Inserts a rune at the caret and advances the caret past it. The bound
// widget's grid is fixed-size, so once the buffer is full this evicts the
// cell at the very end to make room instead of growing past what
// draw_text_box ever reads.
editor_insert_char :: proc(app: ^App, ch: rune) {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == app.singleton {return}
	cap := editor_capacity(app)
	if cap > 0 && len(ed.pre_cursor) + len(ed.post_cursor) >= cap {
		if len(ed.post_cursor) == 0 {return}
		pop(&ed.post_cursor)
	}
	append(&ed.pre_cursor, ch)
}

// Deletes the rune immediately before the caret, if any (Backspace).
editor_backspace :: proc(app: ^App) {
	ed := singleton_get(app, editor_buffer)
	if len(ed.pre_cursor) == 0 {return}
	pop(&ed.pre_cursor)
}

// Deletes the rune immediately after the caret, if any (Delete).
editor_delete_forward :: proc(app: ^App) {
	ed := singleton_get(app, editor_buffer)
	if len(ed.post_cursor) == 0 {return}
	pop_front(&ed.post_cursor)
}

// Row width of the widget currently bound to the editor. Up/Down/Home/End
// are defined against this, the same grid the widget is drawn and wrapped in.
editor_line_width :: proc(app: ^App) -> int {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == app.singleton {return 0}
	area := app_get(app, ed.edit_location, Area)
	if area == nil {return 0}
	return area.length
}

// Moves the caret to an absolute index into the combined buffer, shuffling
// runes between pre_cursor and post_cursor as needed. Index is clamped to
// the buffer's bounds.
editor_set_caret :: proc(app: ^App, index: int) {
	ed := singleton_get(app, editor_buffer)
	total := len(ed.pre_cursor) + len(ed.post_cursor)
	idx := clamp(index, 0, total)
	for len(ed.pre_cursor) > idx {
		inject_at(&ed.post_cursor, 0, pop(&ed.pre_cursor))
	}
	for len(ed.pre_cursor) < idx {
		append(&ed.pre_cursor, pop_front(&ed.post_cursor))
	}
}

// Moves the caret in response to an arrow/home/end key. Left/Right step one
// rune; Up/Down/Home/End are interpreted against the bound widget's row
// width (editor_line_width), consistent with how it's drawn and wrapped.
editor_move_caret :: proc(app: ^App, dir: Caret_Direction) {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == app.singleton {return}
	caret := len(ed.pre_cursor)
	target := caret

	switch dir {
	case .Left:
		target = caret - 1
	case .Right:
		target = caret + 1
	case .Up:
		width := editor_line_width(app)
		if width == 0 {return}
		target = caret - width
	case .Down:
		width := editor_line_width(app)
		if width == 0 {return}
		target = caret + width
	case .Home:
		width := editor_line_width(app)
		if width == 0 {return}
		target = (caret / width) * width
	case .End:
		width := editor_line_width(app)
		if width == 0 {return}
		target = (caret / width) * width + width - 1
	}
	editor_set_caret(app, target)
}

// Drains the queued key events into the editor: printable characters are
// inserted at the caret, Backspace/Delete remove a rune, arrow keys and
// Home/End move the caret, Escape clears the bound widget's focus and drops
// the binding back to app.singleton, and Ctrl+C requests a quit (a belt and
// suspenders exit, independent of Escape, in case nothing else frees focus).
// handled is false (leaving the buffer untouched) when no widget is
// focused, so callers can fall back to their own key handling, e.g.
// handle_input, for cursor movement, mouse clicks, etc.
editor_input :: proc(app: ^App) -> (handled: bool, quit: bool) {
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == app.singleton {return false, false}
	fmt.eprintln("newip")

	buf := &singleton_get(app, Input_Buffer).input
	for key in buf {
		event, ok := key.(seeds.Key_Event)
		if !ok {continue}
		#partial switch event.code {
		
		case .Char:
			if event.char == 3 { // Ctrl+C; raw mode has ISIG off so no SIGINT is raised
				quit = true
				continue
			}
			editor_insert_char(app, event.char)
		case .Backspace:
			editor_backspace(app)
		case .Delete:
			editor_delete_forward(app)
		case .Left:
			editor_move_caret(app, .Left)
		case .Right:
			editor_move_caret(app, .Right)
		case .Up:
			editor_move_caret(app, .Up)
		case .Down:
			editor_move_caret(app, .Down)
		case .Home:
			editor_move_caret(app, .Home)
		case .End:
			editor_move_caret(app, .End)
		case .Escape:
			// editor_system re-derives its binding from focus.is_focused every
			// frame, so unbinding alone isn't enough: leave that flag set and
			// it rebinds right back on the very next frame.
			if f := app_get(app, ed.edit_location, focus); f != nil {
				f.is_focused = false
			}
			editor_focus(app, app.singleton)
		}
	}
	clear(buf)
	return true, quit
}

// Finds the focused writable text widget, binds the editor to it (flushing
// whatever it was previously bound to), and keeps that widget's Text
// component and the terminal cursor in sync with the live edit. Call this
// once per frame; it does not read input itself, callers drive the editor
// through editor_insert_char / editor_backspace / editor_delete_forward /
// editor_move_caret before this runs.
editor_system :: proc(app: ^App) {
	query := make_signature(Text, writable, focus)
	deduped(&query)
	archs := app_matching_archetypes(app, query[:])

	target := app.singleton
	find_focused: for arch in archs {
		f := archetype_data(arch, focus)
		for i in 0 ..< len(f) {
			if f[i].is_focused {
				target = archetype_widget_at(arch, i)
				break find_focused
			}
		}
	}

	editor_focus(app, target)

	// The terminal cursor doubles as the normal-mode navigation cursor
	// (handle_input's arrow keys / click targeting), so it has to stay
	// visible even when nothing is focused for editing.
	ed := singleton_get(app, editor_buffer)
	if ed.edit_location == app.singleton {return}

	editor_sync_to_text(app, ed.edit_location)
	editor_place_cursor(app, ed.edit_location)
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
