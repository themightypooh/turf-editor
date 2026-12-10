## The whole-island 3D map in its own window (tests and gate probes).
## The app itself shows app/map3d_view.gd inside the main window.
extends Window

const IslandMapView := preload("res://app/map3d_view.gd")

var _map: Node3D


func _ready() -> void:
	title = "Leonida — 3D island map"
	size = Vector2i(1280, 880)
	min_size = Vector2i(640, 480)
	close_requested.connect(queue_free)
	var view := IslandMapView.new()
	view.back.connect(queue_free)
	add_child(view)
	_map = view._map
