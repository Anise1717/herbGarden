package sprouts
import "../seeds"
import "base:intrinsics"
import "core:slice"
import "core:time"

write_text :: proc(app: ^App, box: Widget_Id, row: int, col: int, content: string) -> bool {
	tb := app_get(app, box, Text)
	area := app_get(app, box, Area)
	idx, ok := get_idx(area^, row, col)
	if !ok {

		return false
	}
	for char in content {
		tb.text[idx] = char
		idx += 1
	}
	return true

}


get_idx :: #force_inline proc(box: Area, row: int, col: int) -> (int, bool) {
	if row >= box.height || col >= box.length {
		return -1, false
	}
	return row * box.length + col, true
}
cascade_layout :: proc(app: ^App) {
	st := singleton_get(app, Layout_State)
	resize(&st.areas, len(app.locations))
	resize(&st.poss, len(app.locations))
	root_query := make_signature(Position, Area, allocator = context.temp_allocator)
	deduped(&root_query)
	for arch in app_matching_archetypes(app, root_query[:]) {
		pos := archetype_data(arch, Position)
		area := archetype_data(arch, Area)
		for i in 0 ..< len(pos) {
			w := arch.widgets[i]
			st.areas[w] = area[i]
			st.poss[w] = pos[i]
		}
	}

	query := make_signature(
		Parent,
		Depth,
		Size_Scale,
		Postion_Scale,
		Position,
		Area,
		allocator = context.temp_allocator,
	)
	deduped(&query)
	archs := app_matching_archetypes(app, query[:])
	max_depth := 0
	for arch in archs {
		for d in archetype_data(arch, Depth) {
			max_depth = max(max_depth, d.level)
		}
	}
	for level in 1 ..= max_depth {
		for arch in archs {
			parent := archetype_data(arch, Parent)
			depth := archetype_data(arch, Depth)
			ascale := archetype_data(arch, Size_Scale)
			pscale := archetype_data(arch, Postion_Scale)
			pos := archetype_data(arch, Position)
			area := archetype_data(arch, Area)
			for i in 0 ..< len(parent) {
				if depth[i].level != level {continue}
				a := st.areas[parent[i].parent]

				p := st.poss[parent[i].parent]
				pos[i].x = p.x + int(f32(a.length) * pscale[i].x)

				pos[i].y = p.y + int(f32(a.height) * pscale[i].y)
				area[i].length = int(f32(a.length) * ascale[i].width)

				area[i].height = int(f32(a.height) * ascale[i].height)
				st.areas[arch.widgets[i]] = Area{area[i].length, area[i].height}

				st.poss[arch.widgets[i]] = Position{pos[i].x, pos[i].y}
			}
		}
	}
}

win_resize :: proc(app: ^App) {


	flag := intrinsics.atomic_exchange(&g_window_resized, false)
	st := singleton_get(app, Layout_State)

	if !flag && !st.invalid {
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

	ws := singleton_get(app, Window_Size)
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

	query := make_signature(Position, Area, Size_Scale, Postion_Scale)
	archs := app_matching_archetypes(app, query[:])
	for arch in archs {
		sscale := archetype_data(arch, Size_Scale)
		pscale := archetype_data(arch, Postion_Scale)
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
	cascade_layout(app)
	app_run_resize(app)
	singleton_get(app, Layout_State).invalid = false
}
