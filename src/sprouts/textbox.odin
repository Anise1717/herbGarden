package sprouts
import "../seeds"

get_screen_buff_index :: proc {
	get_screen_buff_index_2,
	get_screen_buff_index_3,
}
get_screen_buff_index_3 :: proc(x: int, y: int, pos: Position, ws: Window_Size) -> int {
	return (pos.y + y) * ws.columns + (pos.x + x)
}
get_screen_buff_index_2 :: proc(x: int, y: int, ws: Window_Size) -> int {
	return y * ws.columns + x
}
resize_filled :: proc(arr: ^[dynamic]seeds.Color, n: int) {
	old := len(arr)
	if old == n do return
	fill := arr[0] if old > 0 else seeds.Color{}
	resize(arr, n)
	for i in old ..< n do arr[i] = fill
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
	ws := singleton_get(app, Window_Size)
	sb := singleton_get(app, Screen_Buffers)
	for row in 0 ..< area.height {
		for col in 0 ..< area.length {
			idx := get_screen_buff_index(col, row, pos, ws^)
			inner, _ := get_idx(area, row, col)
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
