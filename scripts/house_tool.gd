extends Node3D
## Placing and shaping houses (house_builder.gd), as things to take hold
## of rather than paint.
##
## A click on bare ground sets down a house there, its front to the camera.
## A click on a house picks it: handles appear, and a drag on one shapes it.
## The red one on its side makes it wider, the blue one deeper (a round
## house has only the red: its width), the green one over the roof taller
## (a storey for about every 2.4 m), and the white one at its foot moves it.
## Dragging the house itself moves it too. Q and E turn the picked house,
## Delete takes it away. Every change is one step of undo.

const HouseBuilder := preload("res://scripts/house_builder.gd")

const SIZES := {"square": Vector2(4.0, 3.2), "round": Vector2(3.2, 3.2)}
const HEIGHT := 2.6
const HANDLE_OUT := 0.6      # handles stand this far out from the walls
const HANDLE_REACH := 22.0   # pixels: how near the pointer must be to take one
const MIN_SIZE := 1.8
const MAX_SIZE := 12.0
const MIN_HEIGHT := 1.6
const MAX_HEIGHT := 10.0

var brush
var ruins
var camera: Camera3D
## The shape and roof new houses get (the panel's buttons).
var shape := "square"
var roof := "tile"
var selected := {}

var _handles := {}          # name -> MeshInstance3D
var _drag := ""             # the handle being dragged, "" if none
var _from := {}             # the record as it was when the drag began
var _hit0 := Vector3.ZERO
var _bounds0 := Rect2()
var _since := 0.0
var _hover := ""


func setup(brush_node, ruin_layer, cam: Camera3D) -> void:
	brush = brush_node
	ruins = ruin_layer
	camera = cam
	for spec in [["move", Color(1.0, 0.98, 0.92)], ["width", Color(0.86, 0.36, 0.28)], ["depth", Color(0.32, 0.5, 0.86)], ["height", Color(0.42, 0.7, 0.32)]]:
		var mi := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.32
		ball.height = 0.64
		ball.radial_segments = 16
		ball.rings = 8
		if spec[0] == "move":
			var disc := CylinderMesh.new()
			disc.top_radius = 0.5
			disc.bottom_radius = 0.5
			disc.height = 0.08
			mi.mesh = disc
		else:
			mi.mesh = ball
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = spec[1]
		mat.no_depth_test = true
		mat.render_priority = 10
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_handles[spec[0]] = mi


func active() -> bool:
	return brush.tool == brush.Tool.HOUSE


# ---------------------------------------------------------------- input

## The left button went down at `screen`.
func press(screen: Vector2) -> void:
	_check_selected()
	var name := _handle_at(screen)
	if name != "":
		_begin(name, screen)
		return
	var o := camera.project_ray_origin(screen)
	var d := camera.project_ray_normal(screen)
	var hit: Dictionary = ruins.pick_piece(o, d, 300.0)
	if not hit.is_empty() and hit.record.kind == "house":
		selected = hit.record
		_begin("move", screen)
		return
	var ground: Dictionary = brush.pick(screen)
	if ground.is_empty() or not ground.get("land", false):
		selected = {}
		return
	brush.push_undo()
	var p: Vector3 = ground.pos
	var to_cam := Vector2(camera.global_position.x - p.x, camera.global_position.z - p.z).normalized()
	var rot := atan2(-to_cam.x, to_cam.y)
	selected = ruins.add_house(shape, Vector2(p.x, p.z), SIZES[shape], HEIGHT, rot, roof, randi())


func release() -> void:
	if _drag == "":
		return
	_drag = ""
	ruins.change_house(selected, _bounds0)


## A key while the tool is out; returns whether it was used.
func key(k: InputEventKey) -> bool:
	_check_selected()
	if selected.is_empty() or k.ctrl_pressed:
		return false
	if k.keycode == KEY_Q or k.keycode == KEY_E:
		brush.push_undo()
		var before: Rect2 = ruins._bounds(selected)
		selected.rot = float(selected.rot) + deg_to_rad(15.0 if k.keycode == KEY_E else -15.0)
		ruins.change_house(selected, before)
		return true
	if k.keycode == KEY_DELETE or k.keycode == KEY_BACKSPACE:
		brush.push_undo()
		ruins.remove_house(selected)
		selected = {}
		return true
	return false


## A roof for new houses, and for the picked one.
func set_roof(kind: String) -> void:
	roof = kind
	_check_selected()
	if not selected.is_empty() and selected.roof != kind:
		brush.push_undo()
		selected.roof = kind
		ruins.change_house(selected, ruins._bounds(selected))


func set_shape(kind: String) -> void:
	shape = kind


# ---------------------------------------------------------------- dragging

func _begin(name: String, screen: Vector2) -> void:
	brush.push_undo()
	_drag = name
	_from = selected.duplicate(true)
	_bounds0 = ruins._bounds(selected)
	_hit0 = _on_plane(name, screen)
	_since = 0.0


## Where the pointer meets the plane a handle moves in: the level of the
## house's foot (moving), of the handle (width, depth), or upright through
## the house facing the camera (height).
func _on_plane(name: String, screen: Vector2) -> Vector3:
	var o := camera.project_ray_origin(screen)
	var d := camera.project_ray_normal(screen)
	var at: Vector3 = _handles[name].global_position if _handles[name].visible else _foot()
	var plane: Plane
	if name == "height":
		var n := camera.global_basis.z
		n.y = 0.0
		plane = Plane(n.normalized(), at)
	else:
		plane = Plane(Vector3.UP, at)
	var hit = plane.intersects_ray(o, d)
	return hit if hit != null else at


func _drag_to(screen: Vector2) -> void:
	var hit := _on_plane(_drag, screen)
	var r := selected
	var c := Vector2(_from.at[0], _from.at[1])
	var rot := float(_from.rot)
	match _drag:
		"move":
			var moved := c + Vector2(hit.x - _hit0.x, hit.z - _hit0.z)
			r.at = [moved.x, moved.y]
		"width", "depth":
			var local := (Vector2(hit.x, hit.z) - c).rotated(-rot)
			if r.shape == "round":
				var dia := clampf((local.length() - HANDLE_OUT) * 2.0, MIN_SIZE, MAX_SIZE)
				r.size = [dia, dia]
			elif _drag == "width":
				r.size = [clampf((absf(local.x) - HANDLE_OUT) * 2.0, MIN_SIZE, MAX_SIZE), r.size[1]]
			else:
				r.size = [r.size[0], clampf((absf(local.y) - HANDLE_OUT) * 2.0, MIN_SIZE, MAX_SIZE)]
		"height":
			r.height = clampf(float(_from.height) + hit.y - _hit0.y, MIN_HEIGHT, MAX_HEIGHT)


func _process(delta: float) -> void:
	_check_selected()
	var show := active() and not selected.is_empty()
	if _drag != "":
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			release()
		else:
			_drag_to(brush._mouse)
			# walls are not cheap: rebuilt a few times a second while dragging
			_since += delta
			if _since > 0.09:
				_since = 0.0
				ruins._rebuild(selected)
	if not show:
		for h in _handles.values():
			h.visible = false
		return
	_place_handles()
	_hover = _handle_at(brush._mouse) if _drag == "" else _drag
	for name in _handles:
		(_handles[name] as Node3D).scale = Vector3.ONE * (1.35 if name == _hover else 1.0)


func _foot() -> Vector3:
	var r := selected
	return Vector3(r.at[0], ruins.data.sample_height(r.at[0], r.at[1]), r.at[1])


func _place_handles() -> void:
	var r := selected
	var foot := _foot()
	var rot := float(r.rot)
	var ux := Vector3(cos(rot), 0.0, sin(rot))
	var uz := Vector3(-sin(rot), 0.0, cos(rot))
	var mid := foot + Vector3(0.0, float(r.height) * 0.5, 0.0)
	var round: bool = r.shape == "round"
	_handles.move.position = foot + Vector3(0.0, 0.08, 0.0)
	_handles.move.visible = true
	_handles.width.position = mid + ux * (float(r.size[0]) * 0.5 + HANDLE_OUT)
	_handles.width.visible = true
	_handles.depth.position = mid + uz * (float(r.size[1]) * 0.5 + HANDLE_OUT)
	_handles.depth.visible = not round
	_handles.height.position = Vector3(foot.x, HouseBuilder.ridge_height(ruins.data, r) + 0.6, foot.z)
	_handles.height.visible = true


## The handle under the pointer, or "".
func _handle_at(screen: Vector2) -> String:
	if selected.is_empty() or not active():
		return ""
	_place_handles()
	var best := ""
	var best_d := HANDLE_REACH
	for name in _handles:
		var h: Node3D = _handles[name]
		if not h.visible or camera.is_position_behind(h.global_position):
			continue
		var d := camera.unproject_position(h.global_position).distance_to(screen)
		if d < best_d:
			best_d = d
			best = name
	return best


## Undo and redo put back copies of the records: find the picked house
## again among them by its id, or let it go.
func _check_selected() -> void:
	if selected.is_empty():
		return
	var id = selected.get("id", -1)
	for r in ruins.records:
		if r.id == id:
			if not is_same(r, selected):
				selected = r
			return
	selected = {}
