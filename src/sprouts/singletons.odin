package sprouts
import "../seeds/"
MAX_INPUT_BUFFER :: #config(MAX_INPUT_BUFFER, 32)

// Singletons are components that live on app.singleton, the one entity every
// App spawns in app_init. They hold engine-wide state (screen buffers, window
// size, terminal cursor) as ordinary components instead of plain App fields,
// so they're read and written through the same app_get/app_add API as
// everything else.

Screen_Buffers :: struct {
	front:       []Screen_Buffer,
	back:        []Screen_Buffer,
	cursor_sent: Cursor, // cursor state last flushed to the terminal
}
Layout_State :: struct {
	areas:   [dynamic]Area,
	poss:    [dynamic]Position,
	invalid: bool,
}
screen_buffers_destroy :: proc(sb: ^Screen_Buffers) {
	delete(sb.front)
	delete(sb.back)
}
layout_invalidate :: proc(app: ^App) {
	singleton_get(app, Layout_State).invalid = true
}
Hierarchy :: struct {
	children: map[Widget_Id][dynamic]Widget_Id,
}

Window_Size :: struct {
	columns: int,
	rows:    int,
}

Cursor :: struct {
	x:       int,
	y:       int,
	visible: bool,
}
Input_Buffer :: struct {
	input: [dynamic; MAX_INPUT_BUFFER]seeds.Key,
}
Editor_Buffer :: struct {
	// Widget_Id of the widget currently holding the caret. Reads as
	// app.singleton (the singleton entity, never a real widget) when
	// nothing is focused.
	edit_location: Widget_Id,
	pre_cursor:    [dynamic]rune,
	post_cursor:   [dynamic]rune,
}
editor_buffer_destroy :: proc(ed: ^Editor_Buffer) {
	delete(ed.pre_cursor)
	delete(ed.post_cursor)
}
// Caret motions the editor understands, mirroring the arrow/home/end keys.
Caret_Direction :: enum {
	Left,
	Right,
	Up,
	Down,
	Home,
	End,
}
// Draw and resize callbacks, registered by features like text boxes. Lives
// on app.singleton rather than as plain App fields, same as the other
// engine-wide state above.
Registry :: struct {
	drawers:  [dynamic]Drawer,
	resizers: [dynamic]Resize_Proc,
}
registry_destroy :: proc(r: ^Registry) {
	delete(r.drawers)
	delete(r.resizers)
}

// Registers and attaches the core engine singletons. Called once from app_init.
register_singletons :: proc(app: ^App) {
	app_ensure_registered(app, Screen_Buffers, screen_buffers_destroy)
	app_ensure_registered(app, Window_Size)
	app_ensure_registered(app, Cursor)
	app_ensure_registered(app, Registry, registry_destroy)
	app_ensure_registered(app, Input_Buffer)
	app_ensure_registered(app, Editor_Buffer, editor_buffer_destroy)
	app_add(
		app,
		app.singleton,
		Screen_Buffers{},
		Window_Size{},
		Cursor{visible = true},
		Input_Buffer{},
		Registry {
			drawers = make([dynamic]Drawer, app.allocator),
			resizers = make([dynamic]Resize_Proc, app.allocator),
		},
		Editor_Buffer {
			edit_location = app.singleton,
			pre_cursor = make([dynamic]rune, app.allocator),
			post_cursor = make([dynamic]rune, app.allocator),
		},
	)
	app_add(
		app,
		app.singleton,
		Layout_State {
			areas = make([dynamic]Area, 0, 16, app.allocator),
			poss = make([dynamic]Position, 0, 16),
			invalid = true,
		},
	)
	app_add(
		app,
		app.singleton,
		Hierarchy{children = make(map[Widget_Id][dynamic]Widget_Id, app.allocator)},
	)
}

// Lets a user hide or re-show the terminal cursor, e.g. for apps that draw
// their own cursor indicator and don't want the hardware one visible too.
cursor_set_visible :: proc(app: ^App, visible: bool) {
	singleton_get(app, Cursor).visible = visible
}

singleton_get :: proc(app: ^App, $T: typeid) -> ^T {
	return app_get(app, app.singleton, T)
}

singleton_add :: proc(app: ^App, values: ..any) {
	app_add(app, app.singleton, ..values)
}
