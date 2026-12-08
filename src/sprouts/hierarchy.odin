package sprouts
import "core:slice"

hierarchy :: proc(app: ^App) -> ^Hierarchy {
	return singleton_get(app, Hierarchy)
}
hierarchy_link :: proc(app: ^App, parent: Widget_Id, child: Widget_Id) {
	h := hierarchy(app)
	list := h.children[parent]
	if list == nil {list = make([dynamic]Widget_Id, 0, 4, app.allocator)}
	append(&list, child)
	h.children[parent] = list
}
hierarchy_unlink :: proc(app: ^App, parent: Widget_Id, child: Widget_Id) {
	h := hierarchy(app)
	list, ok := h.children[parent]
	if !ok {return}
	if i, found := slice.linear_search(list[:], child); found {

		ordered_remove(&list, i)

	}
	if len(list) == 0 {
		delete(list)
		delete_key(&h.children, parent)
	} else {
		h.children[parent] = list
	}
}
hierarchy_set_depth :: proc(app: ^App, w: Widget_Id, level: int) {
	if d := app_get(app, w, Depth); d != nil {
		d.level = level
	} else {
		app_add(app, w, Depth{level})
	}
	children := hierarchy(app).children[w]
	for child in children {
		hierarchy_set_depth(app, child, level + 1)
	}
}
