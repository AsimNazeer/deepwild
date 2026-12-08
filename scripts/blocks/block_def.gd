class_name BlockDef
extends RefCounted
## Immutable description of one block type. Loaded from data/blocks.json.

enum Render { NONE, CUBE, CUTOUT, LIQUID, CROSS, SHAPE }
enum Tint { NONE, GRASS, FOLIAGE }

var id: int = 0
var key: String = ""
var display_name: String = ""
var render: int = Render.CUBE
## BlockShapes.Shape for Render.SHAPE blocks.
var shape: int = 0
## Collides with entities.
var solid: bool = true
## Fully hides neighbouring faces and contributes to ambient occlusion.
var opaque: bool = true
## Cutout/liquid blocks hide faces shared with the same block (glass, leaves, water).
var cull_self: bool = false
## Can be hit by the player's targeting ray.
var targetable: bool = true
## Placing a block into this one simply overwrites it (air, water, plants).
var replaceable: bool = false
## Base hardness. Break time by hand = hardness * 1.5 s. Negative = unbreakable.
var hardness: float = 1.0
## Preferred tool category: "", "pickaxe", "axe", "shovel", "hoe".
var tool: String = ""
## Minimum tool tier needed to get drops (0 = hand). Enforced from Phase 4.
var min_tier: int = 0
## Item key dropped when broken. "" = the block's own item, "none" = nothing.
var drop: String = ""
var drop_count: int = 1
## Light emitted 0..15 (used by the lighting engine in Phase 5).
var light: int = 0
## Sound group for footsteps/breaking (Phase 7).
var sound: String = "stone"
## Biome colour applied to the texture (grass tops, leaves, tall grass).
var tint: int = Tint.NONE
## Mesh surface: 0 opaque, 1 cutout, 2 water, 3 lava.
var surface: int = 0
## Lives under water (Phase 20 sea plants): the cell counts as water for
## swimming, breathing and drawing, and turns back into water when broken.
var wet: bool = false
## Whether an inventory item is registered for this block.
var has_item: bool = true
## Texture names per face, resolved to texture-array layers by the registry.
var tex_names: PackedStringArray = PackedStringArray(["", "", "", "", "", ""])
var tex_layers: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0, 0])


func is_air() -> bool:
	return render == Render.NONE
