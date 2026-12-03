#+ feature dynamic-literals
package main
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:time"
import "seeds"
import "sprouts"
gradient::struct{
	is_active:bool,
}
test::proc(app:^sprouts.App){
	query:=sprouts.make_signature(sprouts.clickable,gradient)
	sprouts.deduped(&query)
	arch:=sprouts.app_matching_archetypes(app,query[:])

	for arc in arch{
		c:=sprouts.archetype_data(arc,sprouts.clickable)
		g:=sprouts.archetype_data(arc,gradient)
		for i in 0..<len(g){
		if c[i].is_clicked{
			g[i].is_active= !g[i].is_active
			c[i].is_clicked=false
		}
		
		}
	}
}

main :: proc() {

	app := sprouts.App{}
	sprouts.app_init(&app)
	seeds.enable_mouse()
	seeds.enter_alt_screen()
	sprouts.register_text_box(&app)
	tb1 := sprouts.make_text_box(&app, 0, 0, 1, 1)
	sprouts.app_add(&app,tb1,gradient{false})

	// sprouts.app_add(&app,tb1,sprouts.clickable{true})
	sprouts.app_add(&app,tb1,sprouts.writable{},sprouts.focus{})
	fmt.eprintln(tb1)
	sprouts.register_cursor(&app)
	cur := sprouts.make_cursor(&app)
	sprouts.win_resize(&app)
	sprouts.app_run_draw(&app)


	sprouts.write_text(&app, tb1, 2, 2, "foo")


//	grad(&app, tb1, 0)
	sprouts.draw_buffer_diff(&app)

	buf: [128]byte
	frame := 0
	fds := [1]posix.pollfd{{fd = 0, events = {.IN}}}

	for {

		cur := sprouts.singleton_get(&app, sprouts.Cursor)
		fmt.eprintln(cur.x, cur.y)
		lstart := time.now()
		sprouts.win_resize(&app)

		test(&app)
//		grad(&app, tb1, frame)
		sprouts.editor_system(&app)
		frame += 1
		sprouts.app_run_draw(&app)
		sprouts.draw_buffer_diff(&app)

		sprouts.capture_input(&app)
		edited, quit := sprouts.editor_input(&app)
		if quit || (!edited && handle_input(&app)) {
			seeds.disable_raw()
			return
		}
		fmt.eprintln(time.since(lstart))

	}


}
handle_input :: proc(app: ^sprouts.App) -> bool {
	buf := &sprouts.singleton_get(app, sprouts.Input_Buffer).input
	cur := sprouts.singleton_get(app, sprouts.Cursor)
	ws := sprouts.singleton_get(app, sprouts.Window_size)
	ed:= sprouts.singleton_get(app,sprouts.editor_buffer)
	fmt.eprintln("inputs",len(buf))
	if len(buf) == 0 {
		return false
	}
	fmt.eprintln(len(buf))
	for key in buf {
		#partial switch v in key {
		case seeds.Key_Event:
			#partial switch v.code {
			case .Escape:
				ed.edit_location=app.singleton
				
			case .Up:
				cur.y -= 1
				if cur.y < 0 {
					cur.y = ws.rows - 1
				}
			case .Down:
				cur.y += 1
				if cur.y == ws.rows {
					cur.y = 0
				}
			case .Left:
				cur.x -= 1
				if cur.x < 0 {
					cur.x = ws.columns - 1
				}

			case .Right:
				cur.x += 1
				if cur.x == ws.columns {
					cur.x = 0
				}


			case .Char:
				if v.char =='q'{
					return true
				}
			case .Enter:
				sprouts.focus_system(app, cur.x, cur.y)
			}
			case seeds.Mouse_Event:
				if !v.pressed || v.motion {continue}
				#partial switch v.button
				{
				case .Left:
					already_there := cur.x == v.x - 1 && cur.y == v.y - 1
					if !already_there {
						cur.x = v.x - 1
						cur.y = v.y - 1

					}
					sprouts.button_system(app, cur.x, cur.y)
					if already_there {
						sprouts.focus_system(app, cur.x, cur.y)
					}
				}


		}
	}
	clear(buf)
	return false
}
grad :: proc(app: ^sprouts.App, box: sprouts.WidgetId, frame: int) {
	tb := sprouts.app_get(app, box, sprouts.Text)
	area := sprouts.app_get(app, box, sprouts.Area)
	bg := sprouts.app_get(app, box, sprouts.Bg_Color)
	fg := sprouts.app_get(app, box, sprouts.Fg_Color)
	click:=sprouts.app_get(app,box,gradient)
	if !click.is_active{
		return
	}

	n := area.length * area.height
	if len(bg.color) < n || len(fg.color) < n || len(tb.text) < n {return}

	shift_r := frame * 3
	shift_g := frame * 5
	shift_b := frame * 7

	// Printable ASCII is 0x21..0x7e, which is 94 distinct characters.
	CHAR_FIRST :: 0x21
	CHAR_COUNT :: 94

	for row in 0 ..< area.height {
		for col in 0 ..< area.length {
			idx, ok := sprouts.get_idx(area, row, col)
			if !ok {continue}

			x := col * 255 / max(area.length - 1, 1)
			y := row * 255 / max(area.height - 1, 1)

			// Background: scrolling gradient, as before.
			bg.color[idx].r = u8(x + shift_r)
			bg.color[idx].g = u8(y + shift_g)
			bg.color[idx].b = u8(x / 2 + y / 2 + shift_b)

			// Foreground: the inverse of the background phase, so it stays
			// readable against it and changes every frame.
			fg.color[idx].r = u8(255 - (x + shift_r) & 255)
			fg.color[idx].g = u8(255 - (y + shift_g) & 255)
			fg.color[idx].b = u8(255 - (x / 2 + y / 2 + shift_b) & 255)

			// Character: cycles through printable ASCII, offset by cell and frame,
			// so every cell shows a different glyph each frame.
			tb.text[idx] = rune(CHAR_FIRST + (idx + frame) % CHAR_COUNT)
		}
	}
}
