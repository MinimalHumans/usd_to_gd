@tool
class_name ScatterPrototype
extends Resource

## One binding: a scatter tag (from the manifest) -> what Godot places for it.

## The tag, matching a prototype name in the manifest (e.g. "cube"). Setting it
## relabels this slot in the Inspector so you can see which one you're filling.
@export var tag: String = "":
	set(value):
		tag = value
		resource_name = value

## Assign a Mesh for GPU-instanced MultiMesh (fast, no collision) ...
@export var mesh: Mesh

## ... or a PackedScene to instance once per point (collision / scripts / LOD).
## If both are set, the scene wins.
@export var scene: PackedScene

## Raise (+) / lower (-) every instance of this prototype along the tile's up
## axis, in metres. Convenience for meshes whose pivot isn't at the base — the
## proper fix is authoring the origin at the base, but this saves a Maya trip.
@export var y_offset: float = 0.0
