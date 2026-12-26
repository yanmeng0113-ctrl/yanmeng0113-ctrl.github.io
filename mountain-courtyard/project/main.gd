extends Node3D

# Mountain Courtyard
# A deterministic, entirely procedural, 36-second cinematic camera tour.

const TOUR_DURATION: float = 36.0
const GROUND_Y: float = -0.64
const PATH_X: float = -2.90

const HOUSE_GLB: PackedScene = preload("res://assets/SM_House.glb")
const PINE_GLB: PackedScene = preload("res://assets/SM_Pine.glb")

const STONE := Color("8a8474")
const STONE_LIGHT := Color("b0a487")
const STONE_DARK := Color("696e69")
const WOOD := Color("80432b")
const WOOD_LIGHT := Color("ae6740")
const WOOD_DARK := Color("45281f")
const WOOD_RED := Color("78382a")
const ROOF := Color("354652")
const ROOF_EDGE := Color("263640")
const ROOF_RIDGE := Color("475b64")
const BRASS := Color("bd8950")

const CAMERA_POSITIONS: Array[Vector3] = [
	Vector3(-11.35, 5.30, 15.40),
	Vector3(-5.25, 2.95, 9.50),
	Vector3(-2.70, 1.92, 3.35),
	Vector3(3.35, 1.60, 6.08),
	Vector3(9.10, 4.20, 8.90),
	Vector3(10.30, 10.50, 7.20),
	Vector3(1.90, 13.40, 5.80),
	Vector3(-8.40, 10.30, 9.60),
]

const CAMERA_TARGETS: Array[Vector3] = [
	Vector3(-0.45, 1.50, -2.40),
	Vector3(-2.10, 1.48, -3.15),
	Vector3(-2.20, 1.72, -3.25),
	Vector3(3.65, 1.12, -3.15),
	Vector3(2.00, 1.18, -1.48),
	Vector3(-0.25, 0.55, -0.55),
	Vector3(-0.80, 0.48, -0.65),
	Vector3(-1.50, 1.00, -2.00),
]

var _rng := RandomNumberGenerator.new()
# Dedicated stream for per-pine foliage tinting, so adding the colour draw
# does not shift any other procedural placement in the scene.
var _pine_rng := RandomNumberGenerator.new()
var _materials: Dictionary = {}

var _camera: Camera3D
var _elapsed: float = 0.0
var _still: int = -1

var _window_glow: StandardMaterial3D
var _lantern_glow: StandardMaterial3D
var _paper_glow: StandardMaterial3D
var _water_material: StandardMaterial3D


func _ready() -> void:
	_rng.seed = 20261226
	_pine_rng.seed = 20261227

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--still="):
			_still = int(arg.trim_prefix("--still="))

	_prepare_materials()
	_build_environment()
	_build_landscape()
	_build_terrace()
	_build_house()
	_build_pavilion()
	_build_pond()
	_build_fence()
	_build_stone_lanterns()
	_build_pines()
	_build_bushes()
	_build_camera()

	print("SCENE_READY nodes=", get_tree().get_node_count())


# ---------------------------------------------------------------------------
# Materials and primitive geometry
# ---------------------------------------------------------------------------

func mat(
	color: Color,
	roughness: float = 0.85,
	metallic: float = 0.0,
	emission: Variant = null
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic

	if emission is Color:
		material.emission_enabled = true
		material.emission = emission
		material.emission_energy_multiplier = 1.65

	return material


func _prepare_materials() -> void:
	_window_glow = mat(
		Color("ffc16a"), 0.62, 0.0, Color("ff983e")
	)
	_window_glow.emission_energy_multiplier = 1.35

	_lantern_glow = mat(
		Color("ffe3a0"), 0.70, 0.0, Color("ffb64e")
	)
	_lantern_glow.emission_energy_multiplier = 2.10

	_paper_glow = mat(
		Color("d9532b"), 0.78, 0.0, Color("ff541c")
	)
	_paper_glow.emission_energy_multiplier = 1.05

	_water_material = mat(Color("245064"), 0.14, 0.28)


func _surface(color: Variant) -> StandardMaterial3D:
	if color is StandardMaterial3D:
		return color

	if not _materials.has(color):
		_materials[color] = mat(color, 0.86)

	return _materials[color]


func _piece(
	primitive: PrimitiveMesh,
	pos: Vector3,
	color: Variant,
	rot_y: float = 0.0
) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = primitive
	instance.material_override = _surface(color)
	instance.position = pos
	instance.rotation.y = rot_y
	add_child(instance)
	return instance


func box(
	size: Vector3,
	pos: Vector3,
	color: Variant,
	rot_y: float = 0.0
) -> MeshInstance3D:
	var primitive := BoxMesh.new()
	primitive.size = size
	return _piece(primitive, pos, color, rot_y)


func cyl(
	radius: float,
	height: float,
	pos: Vector3,
	color: Variant,
	sides: int = 16,
	top_radius: float = -1.0,
	rot_y: float = 0.0
) -> MeshInstance3D:
	var primitive := CylinderMesh.new()
	primitive.bottom_radius = radius
	primitive.top_radius = radius if top_radius < 0.0 else top_radius
	primitive.height = height
	primitive.radial_segments = sides
	primitive.rings = 1
	return _piece(primitive, pos, color, rot_y)


func cone(
	radius: float,
	height: float,
	pos: Vector3,
	color: Variant,
	sides: int = 12,
	rot_y: float = 0.0
) -> MeshInstance3D:
	return cyl(radius, height, pos, color, sides, 0.0, rot_y)


func ball(
	radii: Vector3,
	pos: Vector3,
	color: Variant,
	rot_y: float = 0.0
) -> MeshInstance3D:
	var primitive := SphereMesh.new()
	primitive.height = 2.0
	primitive.radius = 1.0
	primitive.radial_segments = 16
	primitive.rings = 8

	var instance := _piece(primitive, pos, color, rot_y)
	instance.scale = radii
	return instance


func _beam(
	a: Vector3,
	b: Vector3,
	width: float,
	height: float,
	color: Variant
) -> MeshInstance3D:
	var direction := b - a
	var instance := box(
		Vector3(width, height, direction.length()),
		(a + b) * 0.5,
		color
	)
	instance.basis = Basis.looking_at(direction.normalized(), Vector3.UP)
	return instance


# ---------------------------------------------------------------------------
# Golden-hour lighting and atmosphere
# ---------------------------------------------------------------------------

func _build_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("365e91")
	sky_material.sky_horizon_color = Color("eec79c")
	sky_material.sky_curve = 0.55
	sky_material.ground_bottom_color = Color("555e56")
	sky_material.ground_horizon_color = Color("c9b9a0")
	sky_material.ground_curve = 0.28
	sky_material.sun_angle_max = 12.0
	sky_material.sun_curve = 0.10

	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_energy_multiplier = 0.85

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.ambient_light_color = Color("b2becd")
	env.ambient_light_energy = 0.62

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.92
	env.tonemap_white = 1.0

	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.10

	env.fog_enabled = true
	env.fog_light_color = Color("b9c9d6")
	env.fog_light_energy = 0.7
	env.fog_sun_scatter = 0.12
	env.fog_density = 0.0035
	env.fog_height = 0.0
	env.fog_height_density = 0.0
	env.volumetric_fog_enabled = false

	var world_environment := WorldEnvironment.new()
	world_environment.name = "GoldenHourEnvironment"
	world_environment.environment = env
	add_child(world_environment)

	var sun := DirectionalLight3D.new()
	sun.name = "AfternoonSun"
	sun.light_color = Color(1.0, 0.85, 0.65)
	sun.light_energy = 1.12
	sun.rotation_degrees = Vector3(-38.0, -35.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 65.0
	sun.shadow_bias = 0.045
	sun.shadow_normal_bias = 1.0
	add_child(sun)

	var evening_light := OmniLight3D.new()
	evening_light.name = "PavilionLamplight"
	evening_light.position = Vector3(5.42, 2.22, -3.60)
	evening_light.light_color = Color("ffaf59")
	evening_light.light_energy = 2.35
	evening_light.omni_range = 5.2
	evening_light.omni_attenuation = 1.45
	evening_light.shadow_enabled = false
	add_child(evening_light)


# ---------------------------------------------------------------------------
# Ground and distant mountain silhouettes
# ---------------------------------------------------------------------------

func _build_landscape() -> void:
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(260.0, 260.0)

	var ground := _piece(
		ground_mesh,
		Vector3(0.0, GROUND_Y, 0.0),
		mat(Color("66744e"), 1.0)
	)
	ground.name = "Meadow"

	_mountain(
		Vector3(-49.0, 0.0, -14.0),
		32.0, 22.0, 23.0, -0.055, Color("46586e")
	)
	_mountain(
		Vector3(-31.0, 0.0, -42.0),
		31.0, 23.0, 31.0, 0.065, Color("55697e")
	)
	_mountain(
		Vector3(-7.0, 0.0, -55.0),
		35.0, 26.0, 35.0, -0.060, Color("617487")
	)
	_mountain(
		Vector3(13.0, 0.0, -34.0),
		26.0, 18.0, 22.0, 0.085, Color("3f5064")
	)
	_mountain(
		Vector3(37.0, 0.0, -45.0),
		34.0, 25.0, 32.0, -0.075, Color("52667a")
	)
	_mountain(
		Vector3(52.0, 0.0, -8.0),
		29.0, 24.0, 25.0, 0.055, Color("495d71")
	)


func _mountain(
	center: Vector3,
	radius_x: float,
	radius_z: float,
	height: float,
	lean: float,
	color: Color
) -> void:
	var peak := cone(
		1.0,
		height,
		center + Vector3(0.0, height * 0.5 - 3.5, 0.0),
		color,
		9
	)

	peak.rotation = Vector3(
		0.0,
		_rng.randf_range(-0.45, 0.45),
		lean
	)
	peak.scale = Vector3(radius_x, 1.0, radius_z)
	peak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------------------------------------------------------------------------
# Stone terrace, paving and approach steps
# ---------------------------------------------------------------------------

func _build_terrace() -> void:
	# The two adjoining slabs leave a ground-level garden for the pond.
	box(
		Vector3(20.0, 0.78, 10.0),
		Vector3(0.0, -0.39, -4.0),
		STONE
	)
	box(
		Vector3(10.30, 0.78, 7.0),
		Vector3(-4.85, -0.39, 4.50),
		STONE
	)

	# Pale coping stones around exposed terrace edges.
	box(
		Vector3(20.05, 0.12, 0.23),
		Vector3(0.0, -0.005, -8.92),
		STONE_LIGHT
	)
	box(
		Vector3(0.23, 0.12, 16.95),
		Vector3(-9.92, -0.005, -0.50),
		STONE_LIGHT
	)
	box(
		Vector3(0.23, 0.12, 9.95),
		Vector3(9.92, -0.005, -4.0),
		STONE_LIGHT
	)
	box(
		Vector3(9.72, 0.12, 0.23),
		Vector3(5.15, -0.005, 0.91),
		STONE_LIGHT
	)
	box(
		Vector3(0.23, 0.12, 7.0),
		Vector3(0.20, -0.005, 4.50),
		STONE_LIGHT
	)
	box(
		Vector3(10.30, 0.12, 0.23),
		Vector3(-4.85, -0.005, 7.92),
		STONE_LIGHT
	)

	# Broad central crossing.
	box(
		Vector3(2.14, 0.065, 2.14),
		Vector3(PATH_X, 0.0275, -0.42),
		Color("d0c4aa")
	)

	var paving_colors: Array[Color] = [
		Color("c6bda7"),
		Color("cfc5ae"),
		Color("c4baa3"),
		Color("c9c0a9"),
	]

	# Main approach from the front steps to the house.
	for i in range(6):
		var z := 0.65 + (float(i) + 0.5) * 1.225
		var paving_color: Color = paving_colors[
			_rng.randi_range(0, paving_colors.size() - 1)
		]
		box(
			Vector3(2.14, 0.065, 1.198),
			Vector3(PATH_X, 0.0275, z),
			paving_color
		)

	# West branch leading into the pine garden.
	for i in range(3):
		var x := -3.97 - (float(i) + 0.5) * 1.32
		box(
			Vector3(1.292, 0.065, 2.14),
			Vector3(x, 0.0275, -0.42),
			paving_colors[i]
		)

	# East branch leading to the pavilion.
	for i in range(6):
		var x := -1.83 + (float(i) + 0.5) * 1.22
		box(
			Vector3(1.192, 0.065, 2.14),
			Vector3(x, 0.0275, -0.42),
			paving_colors[(i + 1) % paving_colors.size()]
		)

	# Three increasingly broad approach steps.
	for i in range(3):
		var step_height := 0.21 * float(i + 1)
		box(
			Vector3(3.30 - float(i) * 0.22, step_height, 0.50),
			Vector3(
				PATH_X,
				GROUND_Y + step_height * 0.5,
				9.20 - float(i) * 0.48
			),
			STONE_LIGHT
		)


# ---------------------------------------------------------------------------
# Timber house and tiled pitched roof
# ---------------------------------------------------------------------------

func _build_house() -> void:
	var cx := PATH_X
	var cz := -4.90

	# Stone foundation, timber veranda and entrance step.
	box(
		Vector3(8.62, 0.23, 5.56),
		Vector3(cx, 0.115, -4.68),
		STONE_DARK
	)
	box(
		Vector3(8.48, 0.105, 5.44),
		Vector3(cx, 0.2825, -4.68),
		WOOD_DARK
	)
	box(
		Vector3(8.40, 0.065, 5.36),
		Vector3(cx, 0.3475, -4.68),
		WOOD_LIGHT
	)
	box(
		Vector3(2.70, 0.18, 0.62),
		Vector3(cx, 0.11, -1.68),
		STONE_LIGHT
	)

	# Blender-modeled body: walls + gables + roof arrive as one GLB
	# (replaces the primitive wall box, gable prism and _build_house_roof).
	var house_model := HOUSE_GLB.instantiate()
	house_model.position = Vector3(cx, 0.0, cz)
	add_child(house_model)

	# Horizontal timbers.
	box(
		Vector3(7.82, 0.19, 4.52),
		Vector3(cx, 0.47, cz),
		WOOD_DARK
	)
	box(
		Vector3(7.86, 0.16, 4.54),
		Vector3(cx, 3.13, cz),
		WOOD_DARK
	)
	box(
		Vector3(8.68, 0.24, 0.26),
		Vector3(cx, 3.085, -2.10),
		WOOD_DARK
	)

	# Rear corner timbers.
	for side in [-1.0, 1.0]:
		box(
			Vector3(0.22, 2.88, 0.22),
			Vector3(cx + side * 3.75, 1.79, -7.05),
			WOOD_DARK
		)

	# Veranda columns, footings and carved-looking capitals.
	for offset_x in [-3.93, -1.10, 1.10, 3.93]:
		var px: float = cx + offset_x

		cyl(
			0.125, 2.80,
			Vector3(px, 1.77, -2.10),
			WOOD_RED, 12
		)
		box(
			Vector3(0.36, 0.22, 0.36),
			Vector3(px, 0.49, -2.10),
			STONE_LIGHT
		)
		box(
			Vector3(0.44, 0.16, 0.42),
			Vector3(px, 2.91, -2.10),
			WOOD_LIGHT
		)

	_build_door(Vector3(cx, 0.0, -2.70))

	_build_window(
		Vector3(cx - 2.28, 1.84, -2.70),
		0.0
	)
	_build_window(
		Vector3(cx + 2.28, 1.84, -2.70),
		0.0
	)
	_build_window(
		Vector3(cx + 3.80, 1.84, cz),
		PI * 0.5
	)

	# (roof supplied by SM_House.glb)

	_hanging_lantern(
		Vector3(cx - 3.20, 3.00, -1.96),
		0.82,
		_paper_glow
	)
	_hanging_lantern(
		Vector3(cx + 3.20, 3.00, -1.96),
		0.82,
		_paper_glow
	)


func _build_door(origin: Vector3) -> void:
	box(
		Vector3(1.57, 2.48, 0.095),
		origin + Vector3(0.0, 1.61, 0.047),
		Color("40271e")
	)

	for side in [-1.0, 1.0]:
		box(
			Vector3(0.145, 2.62, 0.18),
			origin + Vector3(side * 0.84, 1.66, 0.10),
			WOOD_DARK
		)

		ball(
			Vector3(0.060, 0.060, 0.045),
			origin + Vector3(side * 0.13, 1.49, 0.137),
			BRASS
		)

	box(
		Vector3(1.96, 0.16, 0.21),
		origin + Vector3(0.0, 2.92, 0.105),
		WOOD_DARK
	)
	box(
		Vector3(0.035, 2.43, 0.045),
		origin + Vector3(0.0, 1.61, 0.108),
		WOOD_LIGHT
	)
	box(
		Vector3(0.85, 0.23, 0.06),
		origin + Vector3(0.0, 3.10, 0.16),
		BRASS
	)


func _build_window(center: Vector3, yaw: float) -> void:
	var facing := Basis(Vector3.UP, yaw)

	box(
		Vector3(2.03, 1.61, 0.13),
		center + facing * Vector3(0.0, 0.0, 0.055),
		WOOD_DARK,
		yaw
	)

	var glass_mesh := QuadMesh.new()
	glass_mesh.size = Vector2(1.79, 1.37)

	var glass := _piece(
		glass_mesh,
		center + facing * Vector3(0.0, 0.0, 0.125),
		_window_glow,
		yaw
	)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Latticework over the illuminated paper panels.
	for offset_x in [-0.45, 0.0, 0.45]:
		box(
			Vector3(0.055, 1.43, 0.065),
			center + facing * Vector3(offset_x, 0.0, 0.158),
			WOOD_DARK,
			yaw
		)

	for offset_y in [-0.34, 0.34]:
		box(
			Vector3(1.85, 0.055, 0.065),
			center + facing * Vector3(0.0, offset_y, 0.158),
			WOOD_DARK,
			yaw
		)

	box(
		Vector3(2.18, 0.105, 0.32),
		center + facing * Vector3(0.0, -0.83, 0.12),
		WOOD_DARK,
		yaw
	)


func _build_house_roof(cx: float, cz: float) -> void:
	var ridge_y := 4.70
	var eave_y := 3.22
	var half_depth := 3.08
	var drop := ridge_y - eave_y
	var slope_length := sqrt(half_depth * half_depth + drop * drop)
	var angle := atan2(drop, half_depth)

	for side in [-1.0, 1.0]:
		var roof_panel := box(
			Vector3(9.24, 0.19, slope_length + 0.09),
			Vector3(
				cx,
				(ridge_y + eave_y) * 0.5,
				cz + side * half_depth * 0.5
			),
			ROOF
		)
		roof_panel.rotation.x = side * angle

		# Deep contrasting eaves with a narrow timber fascia.
		box(
			Vector3(9.38, 0.18, 0.20),
			Vector3(cx, eave_y - 0.025, cz + side * half_depth),
			ROOF_EDGE
		)
		box(
			Vector3(9.18, 0.095, 0.16),
			Vector3(cx, eave_y - 0.15, cz + side * (half_depth - 0.04)),
			WOOD_RED
		)

		# Raised tile courses running down each roof face.
		for i in range(15):
			var px := cx - 4.48 + float(i) * 0.64
			_beam(
				Vector3(px, ridge_y + 0.105, cz),
				Vector3(px, eave_y + 0.105, cz + side * half_depth),
				0.072,
				0.055,
				ROOF_RIDGE
			)

	# Ridge cap and slightly raised ends.
	box(
		Vector3(9.52, 0.20, 0.27),
		Vector3(cx, ridge_y + 0.115, cz),
		ROOF_EDGE
	)

	for side in [-1.0, 1.0]:
		var ridge_end := box(
			Vector3(0.60, 0.16, 0.28),
			Vector3(cx + side * 4.66, ridge_y + 0.20, cz),
			ROOF_RIDGE
		)
		ridge_end.rotation.z = side * 0.32


# ---------------------------------------------------------------------------
# Hexagonal pavilion
# ---------------------------------------------------------------------------

func _build_pavilion() -> void:
	var center := Vector3(5.42, 0.0, -3.60)
	var post_radius := 2.08
	var hex_yaw := PI / 6.0

	cyl(
		2.65, 0.22,
		center + Vector3.UP * 0.11,
		STONE_DARK, 6, -1.0, hex_yaw
	)
	cyl(
		2.56, 0.12,
		center + Vector3.UP * 0.28,
		WOOD_LIGHT, 6, -1.0, hex_yaw
	)
	box(
		Vector3(2.18, 0.17, 0.75),
		center + Vector3(0.0, 0.085, 2.33),
		STONE_LIGHT
	)

	var post_points: Array[Vector3] = []

	for i in range(6):
		var angle := TAU * float(i) / 6.0
		var point := center + Vector3(
			cos(angle) * post_radius,
			0.0,
			sin(angle) * post_radius
		)
		post_points.append(point)

		cyl(
			0.135, 2.75,
			point + Vector3.UP * 1.705,
			WOOD_RED, 12, 0.118
		)
		cyl(
			0.235, 0.24,
			point + Vector3.UP * 0.45,
			STONE_LIGHT, 8
		)
		box(
			Vector3(0.42, 0.20, 0.42),
			point + Vector3.UP * 2.89,
			WOOD_LIGHT,
			-angle
		)

	for i in range(6):
		var a: Vector3 = post_points[i]
		var b: Vector3 = post_points[(i + 1) % 6]

		_beam(
			a + Vector3.UP * 3.015,
			b + Vector3.UP * 3.015,
			0.20, 0.22, WOOD_DARK
		)

		# Leave the front side open as the entrance.
		if i != 1:
			var seat_a := center + (a - center) * 0.89
			var seat_b := center + (b - center) * 0.89

			_beam(
				seat_a + Vector3.UP * 0.79,
				seat_b + Vector3.UP * 0.79,
				0.43, 0.14, WOOD_LIGHT
			)

			box(
				Vector3(0.18, 0.40, 0.22),
				(seat_a + seat_b) * 0.5 + Vector3.UP * 0.53,
				WOOD_DARK
			)

	# Layered tapered roof, with a wide flared lower skirt.
	cyl(
		3.12, 0.13,
		center + Vector3.UP * 3.095,
		WOOD_RED, 6, -1.0, hex_yaw
	)
	cyl(
		3.35, 0.12,
		center + Vector3.UP * 3.19,
		ROOF_EDGE, 6, 3.30, hex_yaw
	)
	cyl(
		3.32, 0.31,
		center + Vector3.UP * 3.385,
		ROOF_RIDGE, 6, 2.43, hex_yaw
	)
	cone(
		2.47, 1.77,
		center + Vector3.UP * 4.405,
		ROOF, 6, hex_yaw
	)

	# Narrow roof ribs converge at the finial.
	for i in range(6):
		var angle := TAU * float(i) / 6.0
		var edge := center + Vector3(
			cos(angle) * 2.45,
			3.55,
			sin(angle) * 2.45
		)
		_beam(
			edge,
			center + Vector3.UP * 5.30,
			0.085, 0.075, ROOF_EDGE
		)

	cyl(
		0.135, 0.30,
		center + Vector3.UP * 5.28,
		ROOF_EDGE, 12, 0.085
	)
	ball(
		Vector3(0.14, 0.18, 0.14),
		center + Vector3.UP * 5.48,
		BRASS
	)

	_hanging_lantern(
		center + Vector3.UP * 3.04,
		1.08,
		_lantern_glow
	)


func _hanging_lantern(
	anchor: Vector3,
	size_factor: float,
	glow: StandardMaterial3D
) -> void:
	var s := size_factor

	cyl(
		0.018 * s, 0.25 * s,
		anchor - Vector3.UP * (0.125 * s),
		WOOD_DARK, 8
	)
	cyl(
		0.18 * s, 0.085 * s,
		anchor - Vector3.UP * (0.285 * s),
		BRASS, 12
	)
	ball(
		Vector3(0.235, 0.295, 0.235) * s,
		anchor - Vector3.UP * (0.56 * s),
		glow
	)
	cyl(
		0.16 * s, 0.085 * s,
		anchor - Vector3.UP * (0.835 * s),
		BRASS, 12
	)
	cyl(
		0.034 * s, 0.155 * s,
		anchor - Vector3.UP * (0.95 * s),
		WOOD_RED, 8, 0.015 * s
	)


# ---------------------------------------------------------------------------
# Pond, shoreline stones and lily pads
# ---------------------------------------------------------------------------

func _build_pond() -> void:
	var center := Vector3(4.48, 0.0, 4.65)

	# A shallow earth-colored bank beneath the water.
	var bank := cyl(
		1.0, 0.115,
		center + Vector3.UP * (GROUND_Y + 0.045),
		Color("77765d"), 64
	)
	bank.scale = Vector3(4.12, 1.0, 3.37)

	var water := cyl(
		1.0, 0.135,
		center + Vector3.UP * (GROUND_Y + 0.098),
		_water_material, 64
	)
	water.name = "StillWater"
	water.scale = Vector3(3.94, 1.0, 3.20)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_rock(Vector3(1.04, -0.36, 3.30), Vector3(0.73, 0.48, 0.56))
	_rock(Vector3(1.52, -0.43, 2.67), Vector3(0.48, 0.34, 0.42))
	_rock(Vector3(2.06, -0.35, 2.02), Vector3(0.69, 0.50, 0.45))

	_rock(Vector3(6.76, -0.43, 1.95), Vector3(0.53, 0.36, 0.42))
	_rock(Vector3(7.46, -0.27, 2.43), Vector3(0.82, 0.62, 0.58))
	_rock(Vector3(8.12, -0.39, 3.18), Vector3(0.63, 0.42, 0.51))

	_rock(Vector3(7.95, -0.38, 6.18), Vector3(0.67, 0.46, 0.54))
	_rock(Vector3(7.22, -0.44, 6.98), Vector3(0.48, 0.32, 0.43))
	_rock(Vector3(2.44, -0.39, 7.39), Vector3(0.70, 0.42, 0.50))

	var lily_positions: Array[Vector2] = [
		Vector2(2.07, 4.12),
		Vector2(2.48, 4.36),
		Vector2(2.18, 4.72),
		Vector2(2.72, 3.91),
		Vector2(6.16, 5.66),
		Vector2(6.62, 5.54),
		Vector2(6.39, 6.04),
		Vector2(5.96, 6.11),
	]

	for i in range(lily_positions.size()):
		var point: Vector2 = lily_positions[i]
		var radius := _rng.randf_range(0.15, 0.245)
		var pad := cyl(
			radius, 0.012,
			Vector3(point.x, -0.466, point.y),
			Color("547947") if i % 2 == 0 else Color("6a8950"),
			12
		)
		pad.scale.z = _rng.randf_range(0.73, 0.95)

		if i == 1 or i == 6:
			ball(
				Vector3(0.09, 0.065, 0.09),
				Vector3(point.x, -0.412, point.y),
				Color("eac0ae")
			)


func _rock(pos: Vector3, radii: Vector3) -> void:
	var rock_colors: Array[Color] = [
		Color("737973"),
		Color("83857b"),
		Color("626c69"),
		Color("8a8b7e"),
	]
	var rock_color: Color = rock_colors[
		_rng.randi_range(0, rock_colors.size() - 1)
	]

	var rock := ball(radii, pos, rock_color)
	rock.rotation = Vector3(
		_rng.randf_range(-0.22, 0.22),
		_rng.randf_range(0.0, TAU),
		_rng.randf_range(-0.24, 0.24)
	)


# ---------------------------------------------------------------------------
# Low timber railing beside the pond
# ---------------------------------------------------------------------------

func _build_fence() -> void:
	var start_z := 1.30
	var end_z := 7.72
	var fence_x := 0.10

	for i in range(6):
		var z := lerpf(start_z, end_z, float(i) / 5.0)

		box(
			Vector3(0.145, 0.88, 0.145),
			Vector3(fence_x, 0.46, z),
			WOOD
		)
		box(
			Vector3(0.22, 0.095, 0.22),
			Vector3(fence_x, 0.935, z),
			WOOD_DARK
		)

	for rail_y in [0.34, 0.75]:
		box(
			Vector3(0.105, 0.105, end_z - start_z + 0.14),
			Vector3(fence_x, rail_y, (start_z + end_z) * 0.5),
			WOOD_LIGHT
		)


# ---------------------------------------------------------------------------
# Stone garden lanterns
# ---------------------------------------------------------------------------

func _build_stone_lanterns() -> void:
	_stone_lantern(Vector3(-4.37, 0.0, 6.56), 1.00)
	_stone_lantern(Vector3(-1.43, 0.0, 5.70), 0.95)
	_stone_lantern(Vector3(-4.37, 0.0, 1.32), 0.94)
	_stone_lantern(Vector3(2.44, 0.0, 0.60), 0.90)


func _stone_lantern(base: Vector3, size_factor: float) -> void:
	var s := size_factor

	box(
		Vector3(0.55, 0.15, 0.55) * s,
		base + Vector3.UP * (0.075 * s),
		STONE_DARK
	)
	cyl(
		0.145 * s, 0.52 * s,
		base + Vector3.UP * (0.40 * s),
		STONE_LIGHT, 8, 0.11 * s
	)
	box(
		Vector3(0.48, 0.105, 0.48) * s,
		base + Vector3.UP * (0.70 * s),
		STONE_DARK
	)
	box(
		Vector3(0.32, 0.35, 0.32) * s,
		base + Vector3.UP * (0.925 * s),
		_lantern_glow
	)

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(
				Vector3(0.045, 0.37, 0.045) * s,
				base + Vector3(sx * 0.165, 0.925, sz * 0.165) * s,
				STONE_DARK
			)

	var cap := cone(
		0.46 * s, 0.25 * s,
		base + Vector3.UP * (1.225 * s),
		STONE_DARK, 4, PI * 0.25
	)
	cap.scale.y = 1.0

	ball(
		Vector3(0.078, 0.105, 0.078) * s,
		base + Vector3.UP * (1.38 * s),
		STONE_LIGHT
	)


# ---------------------------------------------------------------------------
# Pines and low garden vegetation
# ---------------------------------------------------------------------------

func _build_pines() -> void:
	# Pines rooted in the terrace planting areas.
	_pine(Vector3(-8.52, 0.0, 2.55), 4.95)
	_pine(Vector3(-8.74, 0.0, -6.85), 5.65)
	_pine(Vector3(8.78, 0.0, -6.95), 5.30)

	# Near garden perimeter.
	_pine(Vector3(-11.65, GROUND_Y, 6.15), 6.15)
	_pine(Vector3(-12.25, GROUND_Y, 1.25), 5.35)
	_pine(Vector3(-11.65, GROUND_Y, -5.95), 6.75)
	_pine(Vector3(10.85, GROUND_Y, 2.35), 5.75)
	_pine(Vector3(12.35, GROUND_Y, 6.65), 5.15)
	_pine(Vector3(12.30, GROUND_Y, -3.20), 6.60)
	_pine(Vector3(10.90, GROUND_Y, -8.65), 5.85)

	# Staggered backdrop behind the buildings.
	_pine(Vector3(-15.85, GROUND_Y, -11.60), 7.45)
	_pine(Vector3(-11.15, GROUND_Y, -14.80), 6.55)
	_pine(Vector3(-6.95, GROUND_Y, -12.65), 7.35)
	_pine(Vector3(-2.40, GROUND_Y, -15.35), 6.15)
	_pine(Vector3(1.85, GROUND_Y, -11.65), 6.85)
	_pine(Vector3(5.85, GROUND_Y, -14.85), 7.55)
	_pine(Vector3(9.90, GROUND_Y, -13.25), 6.55)
	_pine(Vector3(15.85, GROUND_Y, -11.95), 7.75)

	# More distant trees break up the meadow silhouette.
	_pine(Vector3(-20.45, GROUND_Y, -4.15), 8.00)
	_pine(Vector3(19.75, GROUND_Y, -5.15), 7.40)
	_pine(Vector3(0.65, GROUND_Y, -21.65), 8.35)


func _pine(base: Vector3, tree_height: float) -> void:
	var yaw := _rng.randf_range(0.0, TAU)
	var lean := _rng.randf_range(0.045, 0.135)

	# Blender-modeled pine (built at reference height 5.0, origin at root).
	var tree := PINE_GLB.instantiate()
	tree.position = base
	var s := tree_height / 5.0
	tree.scale = Vector3(s, s, s)
	tree.rotation = Vector3(0.0, yaw, -lean * 0.5)
	add_child(tree)
	_tint_pine(tree)


# Per-tree foliage colour variation, restoring the original GDScript pines:
# each tree picks one of four green families; the GLB tier gradient is kept
# by scaling every foliage surface's albedo by the family/base ratio.
# Godot-side per-instance surface overrides (the shared GLB mesh and its
# materials are never mutated).
func _tint_pine(tree: Node) -> void:
	var families: Array[Color] = [
		Color("1d493b"),
		Color("244e3c"),
		Color("28513e"),
		Color("215043"),
	]
	var base_col: Color = families[0]
	var fam: Color = families[_pine_rng.randi_range(0, families.size() - 1)]
	var tint := Color(
		fam.r / base_col.r,
		fam.g / base_col.g,
		fam.b / base_col.b
	)
	_apply_pine_tint(tree, tint)


func _apply_pine_tint(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s_idx in range(mi.mesh.get_surface_count()):
				var m := mi.mesh.surface_get_material(s_idx)
				if m is StandardMaterial3D:
					var sm := m as StandardMaterial3D
					var c := sm.albedo_color
					# Foliage surfaces are green-dominant; the bark trunk
					# (red-dominant) keeps the shared material untouched.
					if c.g > c.r:
						var dup := sm.duplicate() as StandardMaterial3D
						dup.albedo_color = Color(
							c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a
						)
						mi.set_surface_override_material(s_idx, dup)
	for child in node.get_children():
		_apply_pine_tint(child, tint)


func _build_bushes() -> void:
	_bush(Vector3(-8.03, 0.0, 4.18), Vector3(0.92, 0.52, 0.70))
	_bush(Vector3(-8.73, 0.0, 3.67), Vector3(0.68, 0.43, 0.61))
	_bush(Vector3(-7.86, 0.0, -1.90), Vector3(0.82, 0.48, 0.62))
	_bush(Vector3(-7.97, 0.0, -5.62), Vector3(0.75, 0.55, 0.77))
	_bush(Vector3(1.66, 0.0, -5.70), Vector3(0.88, 0.59, 0.67))
	_bush(Vector3(2.16, 0.0, -6.35), Vector3(0.63, 0.43, 0.57))
	_bush(Vector3(8.50, 0.0, -5.64), Vector3(0.83, 0.51, 0.67))

	_bush(
		Vector3(8.66, GROUND_Y, 2.23),
		Vector3(0.87, 0.58, 0.76)
	)
	_bush(
		Vector3(8.83, GROUND_Y, 6.28),
		Vector3(0.96, 0.60, 0.78)
	)
	_bush(
		Vector3(1.39, GROUND_Y, 7.90),
		Vector3(0.62, 0.39, 0.54)
	)
	_bush(
		Vector3(-7.56, GROUND_Y, 8.74),
		Vector3(1.08, 0.63, 0.78)
	)


func _bush(base: Vector3, radii: Vector3) -> void:
	var bush_colors: Array[Color] = [
		Color("345d39"),
		Color("416b42"),
		Color("3b6037"),
		Color("4b7142"),
	]

	var bush_color: Color = bush_colors[
		_rng.randi_range(0, bush_colors.size() - 1)
	]

	ball(
		radii,
		base + Vector3.UP * (radii.y * 0.63),
		bush_color,
		_rng.randf_range(0.0, TAU)
	)


# ---------------------------------------------------------------------------
# Continuous cinematic camera tour
# ---------------------------------------------------------------------------

func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "CourtyardTourCamera"
	_camera.fov = 60.0
	_camera.near = 0.08
	_camera.far = 240.0
	add_child(_camera)

	_elapsed = 0.0
	_update_camera()
	_camera.current = true


func _process(delta: float) -> void:
	# Engine-provided frame delta also advances correctly when Movie Maker
	# controls the frame rate. No wall-clock or tick-based timing is used.
	_elapsed = fposmod(_elapsed + delta, TOUR_DURATION)
	_update_camera()


func _update_camera() -> void:
	if _still >= 0:
		_camera.position = CAMERA_POSITIONS[_still]
		_camera.look_at(to_global(CAMERA_TARGETS[_still]), Vector3.UP)
		return

	var count := CAMERA_POSITIONS.size()
	var timeline := (_elapsed / TOUR_DURATION) * float(count)
	var segment := floori(timeline)
	var fraction := timeline - float(segment)

	# A small smoothstep contribution softens each transition without
	# bringing the camera to a complete stop at the control points.
	var eased := lerpf(
		fraction,
		smoothstep(0.0, 1.0, fraction),
		0.16
	)

	var camera_pos := _closed_curve(CAMERA_POSITIONS, segment, eased)
	var focus := _closed_curve(CAMERA_TARGETS, segment, eased)

	_camera.position = camera_pos
	_camera.look_at(to_global(focus), Vector3.UP)


func _closed_curve(
	points: Array[Vector3],
	index: int,
	weight: float
) -> Vector3:
	var count := points.size()

	var previous: Vector3 = points[(index + count - 1) % count]
	var current: Vector3 = points[index % count]
	var following: Vector3 = points[(index + 1) % count]
	var after_following: Vector3 = points[(index + 2) % count]

	# Periodic Catmull-Rom interpolation keeps both position and direction
	# continuous across the end of the 36-second loop.
	return current.cubic_interpolate(
		following,
		previous,
		after_following,
		weight
	)
