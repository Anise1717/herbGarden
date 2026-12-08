package sprouts
import "../seeds"
import "core:fmt"

// Writes the editor's gap buffer (pre_cursor/post_cursor) through to the
// widget's Text component, so rendering always reflects live edits.
editor_sync_to_text :: proc(app: ^App, w: Widget_Id) {
	ed := singleton_get(app, Editor_Buffer)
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
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == app.singleton {return}
	editor_sync_to_text(app, ed.edit_location)
	clear(&ed.pre_cursor)
	clear(&ed.post_cursor)
}

// Binds the editor's gap buffer to widget w, flushing whatever it was
// previously bound to first. Caret starts at the terminal cursor's current
// cell within w, if it falls inside w's grid (e.g. the click or Enter that
// focused w left the cursor sitting right where the caret should begin) —
// otherwise it starts at the beginning of w's existing text: a textbox's
// Text is always padded out to area.length*area.height by textbox_resize,
// so there's no well-defined "end of typed content" short of scanning for
// trailing blanks, and 0 keeps the caret inside the grid instead of one
// cell past its last row.
// Pass app.singleton (the singleton entity) to indicate "nothing focused" —
// the Editor_Buffer's edit_location reads as app.singleton whenever no
// widget holds the caret.
editor_focus :: proc(app: ^App, w: Widget_Id) {
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == w {return}
	editor_flush(app)
	ed.edit_location = w
	if w == app.singleton {return}
	text := app_get(app, w, Text)
	if text == nil {return}
	append(&ed.post_cursor, ..text.text[:])

	pos := app_get(app, w, Position)
	area := app_get(app, w, Area)
	if pos == nil || area == nil || area.length == 0 {return}
	cur := singleton_get(app, Cursor)
	col := cur.x - pos.x
	row := cur.y - pos.y
	if col < 0 || col >= area.length || row < 0 || row >= area.height {return}
	editor_set_caret(app, row * area.length + col)
}

// Total runes the editor's gap buffer may hold for the bound widget: the
// fixed cell count of its grid (Area.length * Area.height). 0 when nothing
// is focused or the widget has no Area.
editor_capacity :: proc(app: ^App) -> int {
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == app.singleton {return 0}
	area := app_get(app, ed.edit_location, Area)
	if area == nil {return 0}
	return area.length * area.height
}

// Moves the terminal cursor to the caret's screen position inside widget w,
// wrapping by the widget's Area width like a terminal grid. Clamped to the
// grid's last cell so a caret sitting at the very end of a full buffer never
// resolves to the row just past it.
editor_place_cursor :: proc(app: ^App, w: Widget_Id) {
	ed := singleton_get(app, Editor_Buffer)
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
// widget's grid is fixed-size, so once the buffer is full, making room means
// evicting the cell at the very end. That's only safe when the evicted cell
// is blank — evicting a real character would silently push it off the edge
// of the box, so in that case the insert is refused instead.
editor_insert_char :: proc(app: ^App, ch: rune) {
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == app.singleton {return}
	cap := editor_capacity(app)
	if cap > 0 && len(ed.pre_cursor) + len(ed.post_cursor) >= cap {
		if len(ed.post_cursor) == 0 {return}
		last := ed.post_cursor[len(ed.post_cursor) - 1]
		if last != ' ' && last != 0 {return}
		pop(&ed.post_cursor)
	}
	append(&ed.pre_cursor, ch)
}

// Deletes the rune immediately before the caret, if any (Backspace). The
// bound widget's grid is fixed-size (see editor_insert_char), so removing a
// rune from the buffer has to be balanced by padding a blank back onto the
// end of post_cursor — otherwise the gap buffer's total falls below the
// grid's cell count, editor_sync_to_text shrinks Text below Area's capacity,
// and the next draw indexes past the end of it.
editor_backspace :: proc(app: ^App) {
	ed := singleton_get(app, Editor_Buffer)
	if len(ed.pre_cursor) == 0 {return}
	pop(&ed.pre_cursor)
	if editor_capacity(app) > 0 {append(&ed.post_cursor, rune(0))}
}

// Deletes the rune immediately after the caret, if any (Delete). See
// editor_backspace for why the buffer is re-padded back to capacity.
editor_delete_forward :: proc(app: ^App) {
	ed := singleton_get(app, Editor_Buffer)
	if len(ed.post_cursor) == 0 {return}
	pop_front(&ed.post_cursor)
	if editor_capacity(app) > 0 {append(&ed.post_cursor, rune(0))}
}

// Row width of the widget currently bound to the editor. Up/Down/Home/End
// are defined against this, the same grid the widget is drawn and wrapped in.
editor_line_width :: proc(app: ^App) -> int {
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == app.singleton {return 0}
	area := app_get(app, ed.edit_location, Area)
	if area == nil {return 0}
	return area.length
}

// Moves the caret to an absolute index into the combined buffer, shuffling
// runes between pre_cursor and post_cursor as needed. Index is clamped to
// the buffer's bounds.
editor_set_caret :: proc(app: ^App, index: int) {
	ed := singleton_get(app, Editor_Buffer)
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
	ed := singleton_get(app, Editor_Buffer)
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
// Home/End move the caret, Escape clears the bound widget's Focus and drops
// the binding back to app.singleton, and Ctrl+C requests a quit (a belt and
// suspenders exit, independent of Escape, in case nothing else frees Focus).
// handled is false (leaving the buffer untouched) when no widget is
// focused, so callers can fall back to their own key handling, e.g.
// handle_input, for cursor movement, mouse clicks, etc.
editor_input :: proc(app: ^App) -> (handled: bool) {
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == app.singleton {return false}
	fmt.eprintln("newip")

	buf := &singleton_get(app, Input_Buffer).input
	for key in buf {
		event, ok := key.(seeds.Key_Event)
		if !ok {continue}
		#partial switch event.code {

		case .Char:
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
			// editor_system re-derives its binding from Focus.is_focused every
			// frame, so unbinding alone isn't enough: leave that flag set and
			// it rebinds right back on the very next frame.
			if f := app_get(app, ed.edit_location, Focus); f != nil {
				f.is_focused = false
			}
			editor_focus(app, app.singleton)
		}
	}
	clear(buf)
	return true
}

// Finds the focused Writable text widget, binds the editor to it (flushing
// whatever it was previously bound to), and keeps that widget's Text
// component and the terminal cursor in sync with the live edit. Call this
// once per frame; it does not read input itself, callers drive the editor
// through editor_insert_char / editor_backspace / editor_delete_forward /
// editor_move_caret before this runs.
editor_system :: proc(app: ^App) {
	query := make_signature(Text, Writable, Focus)
	deduped(&query)
	archs := app_matching_archetypes(app, query[:])

	target := app.singleton
	find_focused: for arch in archs {
		f := archetype_data(arch, Focus)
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
	ed := singleton_get(app, Editor_Buffer)
	if ed.edit_location == app.singleton {return}

	editor_sync_to_text(app, ed.edit_location)
	editor_place_cursor(app, ed.edit_location)
}
