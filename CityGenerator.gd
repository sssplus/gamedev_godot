extends Node3D
## CityGenerator
##
## Reads the compact OSM JSON produced by scripts/download_osm.py and
## procedurally builds the city block: extruded building volumes plus flat
## road ribbons. Geographic coordinates (lat/lon) are projected to a local
## metric plane centred on the data's bounding box, so the player starts
## near world origin.

@export var city_data_path: String = "res://data/city_block.json"
## Vertical scale applied to building heights for a more dramatic skyline.
@export var height_scale: float = 1.0
## Fallback height (metres) when a building record has no usable height.
@export var default_building_height: float = 12.0
@export var build_roads: bool = true

const EARTH_RADIUS_M := 6378137.0

var _origin_lat: float = 0.0
var _origin_lon: float = 0.0
var _cos_lat: float = 1.0

var _building_material: StandardMaterial3D
var _road_material: StandardMaterial3D


func _ready() -> void:
	_build_materials()
	var data := _load_city_data(city_data_path)
	if data.is_empty():
		push_warning("CityGenerator: no city data loaded. Run scripts/download_osm.py first.")
		_spawn_placeholder_block()
		return
	_init_projection(data)
	_generate_buildings(data.get("buildings", []))
	if build_roads:
		_generate_roads(data.get("roads", []))
	print("CityGenerator: built %d buildings, %d roads." % [
		data.get("buildings", []).size(),
		data.get("roads", []).size(),
	])


func _build_materials() -> void:
	_building_material = StandardMaterial3D.new()
	_building_material.albedo_color = Color(0.16, 0.17, 0.22)
	_building_material.roughness = 0.9
	# Keep pixel-art textures crisp once they are assigned later.
	_building_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST

	_road_material = StandardMaterial3D.new()
	_road_material.albedo_color = Color(0.08, 0.08, 0.1)
	_road_material.roughness = 1.0
	_road_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST


func _load_city_data(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("CityGenerator: %s not found." % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("CityGenerator: %s is not valid JSON object." % path)
		return {}
	return parsed


func _init_projection(data: Dictionary) -> void:
	var center: Dictionary = data.get("meta", {}).get("center", {})
	_origin_lat = center.get("lat", 0.0)
	_origin_lon = center.get("lon", 0.0)
	_cos_lat = cos(deg_to_rad(_origin_lat))


## Project a [lat, lon] pair to a local 2D point in metres (x east, y south).
func _project(lat: float, lon: float) -> Vector2:
	var x := deg_to_rad(lon - _origin_lon) * _cos_lat * EARTH_RADIUS_M
	var y := deg_to_rad(lat - _origin_lat) * EARTH_RADIUS_M
	# Negate y so increasing latitude (north) maps to world -Z (forward).
	return Vector2(x, -y)


func _generate_buildings(buildings: Array) -> void:
	var container := Node3D.new()
	container.name = "Buildings"
	add_child(container)

	for record in buildings:
		var footprint: Array = record.get("footprint", [])
		if footprint.size() < 3:
			continue

		var poly := PackedVector2Array()
		for point in footprint:
			var projected := _project(point[0], point[1])
			# CSGPolygon3D extrudes its 2D polygon (local XY) along +Z. We
			# rotate the node so that extrusion becomes world-up, so the
			# polygon's Y stores world Z (the horizontal ground axis).
			poly.append(Vector2(projected.x, projected.y))

		var height: float = record.get("height", default_building_height)
		height = max(height, 2.0) * height_scale

		var csg := CSGPolygon3D.new()
		csg.polygon = poly
		csg.mode = CSGPolygon3D.MODE_DEPTH
		csg.depth = height
		csg.material = _building_material
		# Stand the extruded footprint upright: local +Z (extrusion) -> world +Y.
		csg.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		csg.name = "Building_%s" % str(record.get("id", "x"))
		container.add_child(csg)


func _generate_roads(roads: Array) -> void:
	var container := Node3D.new()
	container.name = "Roads"
	add_child(container)

	for record in roads:
		var path: Array = record.get("path", [])
		if path.size() < 2:
			continue
		var width := _road_width(record.get("highway", "residential"))
		for i in range(path.size() - 1):
			var a := _project(path[i][0], path[i][1])
			var b := _project(path[i + 1][0], path[i + 1][1])
			_add_road_segment(container, a, b, width)


func _add_road_segment(parent: Node3D, a: Vector2, b: Vector2, width: float) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 0.01:
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(length, 0.1, width)
	mesh.material = _road_material

	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var mid := (a + b) * 0.5
	instance.position = Vector3(mid.x, 0.05, mid.y)
	instance.rotation.y = -atan2(delta.y, delta.x)
	parent.add_child(instance)


func _road_width(highway: String) -> float:
	match highway:
		"motorway", "trunk", "primary":
			return 12.0
		"secondary":
			return 9.0
		"tertiary":
			return 7.0
		"residential", "unclassified":
			return 6.0
		_:
			return 4.0


## When no data is present we still want something on screen so the scene
## is not empty when first opened in the editor.
func _spawn_placeholder_block() -> void:
	for i in range(5):
		for j in range(5):
			var csg := CSGBox3D.new()
			var h := 10.0 + float((i * 7 + j * 3) % 6) * 6.0
			csg.size = Vector3(8, h, 8)
			csg.material = _building_material
			csg.position = Vector3(i * 16 - 32, h * 0.5, j * 16 - 32)
			add_child(csg)
