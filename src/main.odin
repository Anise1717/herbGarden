#+ feature dynamic-literals
package main
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:time"
import "seeds"
import "sprouts"


main :: proc() {

	app := sprouts.App{}
	sprouts.app_init(&app)
	seeds.enter_alt_screen()
	sprouts.register_text_box(&app)
	tb1 := sprouts.make_text_box(&app, 0, 0, 1, 1)
	fmt.eprintln(tb1)
	sprouts.register_cursor(&app)
	cur := sprouts.make_cursor(&app)
	sprouts.win_resize(&app)
	sprouts.app_run_draw(&app)


	sprouts.write_text(&app, tb1, 2, 2, "foo")


	grad(&app, tb1, 0)
	sprouts.draw_buffer_diff(&app)

	buf: [128]byte
	frame := 0
	fds := [1]posix.pollfd{{fd = 0, events = {.IN}}}

	for {

		cur:=sprouts.singleton_get(&app,sprouts.Cursor)
		fmt.eprintln(cur.x,cur.y)
		lstart := time.now()
		sprouts.win_resize(&app)


		grad(&app, tb1, frame)
		frame += 1
		sprouts.app_run_draw(&app)
		sprouts.draw_buffer_diff(&app)

		n := posix.poll(&fds[0], 1, 1)
		if n <= 0 || .IN not_in fds[0].revents {

			fmt.eprintln(time.since(lstart))
			continue
		}


		key := seeds.keypress(os.stdin)

		if r, ok := key.(rune); ok && r == 'q' {
			seeds.disable_raw()
			break
		} else if r, ok := key.(seeds.Special_Key); ok && r.code == .Right {
			cur.x += 1
		} else if r, ok := key.(seeds.no_input); ok {

			fmt.eprintln(time.since(lstart))
			continue
		}
		fmt.eprintln(time.since(lstart))
		
	}


}
grad :: proc(app: ^sprouts.App, box: sprouts.WidgetId, frame: int) {
	tb := sprouts.app_get(app, box, sprouts.Text)
	area := sprouts.app_get(app, box, sprouts.Area)
	bg := sprouts.app_get(app, box, sprouts.Bg_Color)
	fg := sprouts.app_get(app, box, sprouts.Fg_Color)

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
