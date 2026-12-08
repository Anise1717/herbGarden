package sprouts
import "../seeds"
import "core:os"
import "core:sys/posix"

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
button_system :: proc(app: ^App, x: int, y: int){
	sig := make_signature(Position, Area, Clickable, Layer)


	deduped(&sig)
	arch := app_matching_archetypes(app, sig[:])
	for arc in arch {
		a := archetype_data(arc, Area)
		p := archetype_data(arc, Position)
		f:=archetype_data(arc,Focus)
		c:=archetype_data(arc,Clickable)

		for i in 0 ..< len(p) {
			if collision_detector(a[i], p[i], x, y)&& f[i].is_focused {
				c[i].is_clicked=true
			}
		}
	}
}
collision_detector :: proc(area: Area, pos: Position, x: int, y: int) -> bool {
	return x >= pos.x && x < pos.x + area.length && y >= pos.y && y < pos.y + area.height

}
focus_system :: proc(app: ^App, x: int, y: int)->Widget_Id{
	query := make_signature(Area, Position, Focus)
	deduped(&query)
	max_z := 0
	max_id: uint = 0

	archs := app_matching_archetypes(app, query[:])
	for arch in archs {
		a := archetype_data(arch, Area)
		p := archetype_data(arch, Position)
		f := archetype_data(arch, Focus)

		z := archetype_data(arch, Layer)
		for i in 0 ..< len(a) {
			if collision_detector(a[i], p[i], x, y) {
				if z[i].z > max_z {
					max_z = z[i].z
					max_id = archetype_widget_at(arch, i)
				}
			}
			f[i].is_focused = false

		}
	}
	if max_id != 0 {
		app_get(app, max_id, Focus).is_focused = true
	}
	return max_id

}
