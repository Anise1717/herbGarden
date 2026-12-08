package sprouts
import "../seeds/"
import "core:fmt"
make_text_box :: proc(
	app: ^App,
	x_pos: f32,
	y_pos: f32,
	length: f32,
	height: f32,
	layer: Layer = {1},
	fg: seeds.Color = {},
	bg: seeds.Color = {},
) -> Widget_Id {
	fg := fg
	bg := bg
	id := app_spawn(app)
	sscale := Size_Scale{height, length}
	pscale := Postion_Scale{x_pos, y_pos}
	nfg := Fg_Color {
		color = make([dynamic]seeds.Color, 1, app.allocator),
	}
	if fg == {} {
		fg = seeds.get_term_color(seeds.FG_QUERY)
	}
	if bg == {} {
		bg = seeds.get_term_color(seeds.BG_QUERY)
	}
	nfg.color[0] = fg
	nbg := Bg_Color {
		color = make([dynamic]seeds.Color, 1, app.allocator),
	}
	nbg.color[0] = bg
	fmt.eprintln(bg)
	text := Text {
		text = make([dynamic]rune, app.allocator),
	}
	app_add(app, id, sscale, pscale, text, Position{}, layer, Area{}, nfg, nbg)
	return id
}
register_text_box :: proc(app: ^App) {
	sig := make_signature(Position, Text, Size_Scale, Postion_Scale, Area, Fg_Color, Bg_Color)

	deduped(&sig)

	app_ensure_registered(app, Text, text_destroy)
	app_ensure_registered(app, Bg_Color, bg_destroy)
	app_ensure_registered(app, Fg_Color, fg_destroy)
	app_register_resize(app, textbox_resize)
	app_register_draw(app, sig, draw_text_box)

}

// The cursor is a singleton: there is exactly one terminal cursor, so it
// lives as a Cursor component on app.singleton rather than its own entity.
register_cursor :: proc(app: ^App) {
	app_ensure_registered(app, Cursor)
}
make_cursor :: proc(app: ^App) -> Widget_Id {
	if !archetype_has(app.locations[app.singleton].arch, Cursor) {
		singleton_add(app, Cursor{})
	}
	return app.singleton
}
make_list :: proc(app: ^App, parent: Widget_Id, num_elements: int) -> Widget_Id {
	scale := 1 / f32(num_elements)

	for n in 0 ..< num_elements {
		tmp_id := app_spawn(app)

		app_add(
			app,
			tmp_id,
			Area{},
			Position{},
			Size_Scale{height = scale, width = 1},
			Postion_Scale{x = 0, y = f32(n) * scale},
		)
		app_set_parent(app, tmp_id, parent)
	}

	layout_invalidate(app)
	return parent
}
