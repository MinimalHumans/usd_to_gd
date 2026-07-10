@tool
extends Node3D
class_name ScatterImporter

## Reads a scatter manifest produced by usd_to_godot_scatter.py and builds one
## MultiMeshInstance3D per prototype per instancer (GPU instancing), or instances
## a PackedScene per point when a scene is assigned instead of a mesh.
##
## Fill the `bindings` list to map each prototype tag to a Mesh or PackedScene.
## Use "Sync From Manifest" to auto-create a labelled slot for every tag.
## Rebinding trees -> lamp posts is just changing a binding here; no Maya re-cache.

@export_file("*.json") var manifest_path: String = ""

## One entry per prototype tag. Tick "Sync From Manifest" to populate.
@export var bindings: Array[ScatterPrototype] = []

## Read the manifest and add a slot for any tag not already listed (keeps existing).
@export var sync_from_manifest: bool = false:
	set(value):
		if value:
			_sync()
		sync_from_manifest = false

## Show coloured placeholder boxes for any tag with no mesh/scene assigned.
@export var use_placeholder_boxes: bool = true
@export var placeholder_size: float = 0.2

## Build automatically at runtime. Set false if you bake children into the scene.
@export var build_at_runtime: bool = true

@export var rebuild: bool = false:
	set(value):
		if value:
			build()
		rebuild = false

@export var clear_children: bool = false:
	set(value):
		if value:
			_clear()
		clear_children = false


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if build_at_runtime and get_child_count() == 0:
		build()


func _sync() -> void:
	if manifest_path.is_empty():
		push_warning("ScatterImporter: manifest_path is empty")
		return
	var manifest = _read_json(manifest_path)
	if manifest == null:
		push_error("ScatterImporter: could not read manifest '%s'" % manifest_path)
		return

	var have := {}
	for b in bindings:
		if b != null and not b.tag.is_empty():
			have[b.tag] = true

	var added := 0
	for entry in manifest.get("instancers", []):
		for tag in entry.get("prototypes", []):
			var t := str(tag)
			if not have.has(t):
				var b := ScatterPrototype.new()
				b.tag = t
				bindings.append(b)
				have[t] = true
				added += 1

	notify_property_list_changed()
	print("ScatterImporter: synced from manifest (%d new slot(s), %d total)" % [added, bindings.size()])


func build() -> void:
	_clear()
	if manifest_path.is_empty():
		push_warning("ScatterImporter: manifest_path is empty")
		return
	var manifest = _read_json(manifest_path)
	if manifest == null:
		push_error("ScatterImporter: could not read manifest '%s'" % manifest_path)
		return

	var base_dir: String = manifest_path.get_base_dir()
	var owner_root: Node = _owner_root()
	var by_tag: Dictionary = _binding_map()

	for entry in manifest.get("instancers", []):
		var file_path: String = base_dir.path_join(entry["file"])
		var data = _read_json(file_path)
		if data == null:
			push_warning("ScatterImporter: skipping unreadable '%s'" % file_path)
			continue
		_build_instancer(data, owner_root, by_tag)


func _build_instancer(data: Dictionary, owner_root: Node, by_tag: Dictionary) -> void:
	var tags: Array = data.get("prototypes", [])
	var instances: Array = data.get("instances", [])

	var group := Node3D.new()
	group.name = str(data.get("instancer", "instancer"))
	group.transform = _trs(data.get("instancer_transform", {}))
	add_child(group)
	_own(group, owner_root)

	# Bucket instance transforms by prototype index, applying any y_offset.
	var buckets: Dictionary = {}
	for inst in instances:
		var pi: int = int(inst.get("proto", 0))
		var tag: String = str(tags[pi]) if pi < tags.size() else "proto_%d" % pi
		var x := _trs(inst)
		var b = by_tag.get(tag, null)
		if b != null and b.y_offset != 0.0:
			x.origin.y += b.y_offset
		if not buckets.has(pi):
			buckets[pi] = []
		buckets[pi].append(x)

	for pi in buckets.keys():
		var tag: String = str(tags[pi]) if pi < tags.size() else "proto_%d" % pi
		var b = by_tag.get(tag, null)
		var xforms: Array = buckets[pi]

		var scene: PackedScene = b.scene if b != null else null
		var mesh: Mesh = b.mesh if b != null else null

		if scene != null:
			for x in xforms:
				var node = scene.instantiate()
				group.add_child(node)
				if node is Node3D:
					node.transform = x
				_own(node, owner_root)
		else:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh if mesh != null else _placeholder_mesh(tag)
			mm.instance_count = xforms.size()
			for i in xforms.size():
				mm.set_instance_transform(i, xforms[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s__%s" % [group.name, tag]
			mmi.multimesh = mm
			group.add_child(mmi)
			_own(mmi, owner_root)


func _placeholder_mesh(tag: String) -> Mesh:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * placeholder_size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _tag_color(tag)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = mat
	return bm


func _binding_map() -> Dictionary:
	var m := {}
	for b in bindings:
		if b != null and not b.tag.is_empty():
			m[b.tag] = b
	return m


func _trs(d: Dictionary) -> Transform3D:
	var p: Array = d.get("p", [0.0, 0.0, 0.0])
	var q: Array = d.get("q", [0.0, 0.0, 0.0, 1.0])
	var s: Array = d.get("s", [1.0, 1.0, 1.0])
	var basis := Basis(Quaternion(q[0], q[1], q[2], q[3])) * Basis.from_scale(Vector3(s[0], s[1], s[2]))
	return Transform3D(basis, Vector3(p[0], p[1], p[2]))


func _tag_color(tag: String) -> Color:
	return Color.from_hsv(float(abs(hash(tag)) % 1000) / 1000.0, 0.6, 0.9)


func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	return JSON.parse_string(f.get_as_text())


func _clear() -> void:
	for c in get_children():
		remove_child(c)
		c.free()


func _owner_root() -> Node:
	return get_tree().edited_scene_root if Engine.is_editor_hint() else null


func _own(node: Node, owner_root: Node) -> void:
	if owner_root != null and node != owner_root:
		node.owner = owner_root
