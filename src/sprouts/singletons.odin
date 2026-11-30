package sprouts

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
screen_buffers_destroy :: proc(sb: ^Screen_Buffers) {
	delete(sb.front)
	delete(sb.back)
}

Window_size :: struct {
	columns: int,
	rows:    int,
}

Cursor :: struct {
	x:       int,
	y:       int,
	visible: bool,
}

// Draw and resize callbacks, registered by features like text boxes. Lives
// on app.singleton rather than as plain App fields, same as the other
// engine-wide state above.
Registry :: struct {
	drawers:  [dynamic]Drawer,
	resizers: [dynamic]Resize_proc,
}
registry_destroy :: proc(r: ^Registry) {
	delete(r.drawers)
	delete(r.resizers)
}

// Registers and attaches the core engine singletons. Called once from app_init.
register_singletons :: proc(app: ^App) {
	app_ensure_registered(app, Screen_Buffers, screen_buffers_destroy)
	app_ensure_registered(app, Window_size)
	app_ensure_registered(app, Cursor)
	app_ensure_registered(app, Registry, registry_destroy)
	app_add(
		app,
		app.singleton,
		Screen_Buffers{},
		Window_size{},
		Cursor{visible = true},
		Registry{drawers = make([dynamic]Drawer, app.allocator), resizers = make([dynamic]Resize_proc, app.allocator)},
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
