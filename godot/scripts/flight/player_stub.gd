# player_stub.gd — P1b 玩家桩：位置占位 + flight_model.gd 接线演示（无视觉模型）。
# P1 飞控/姿态与 P2 HUD 将把本桩替换为真实玩家控制器；此处仅演示静态积分器调用
# 与占位前进（机头 -Z，与 index.html 约定一致）。headless 安全：无渲染依赖。
extends Node3D

const FlightModel := preload("res://scripts/flight/flight_model.gd")

var speed := 320.0                   # index.html startGame 初速（player.speed = 320）
var sm_key := "rec"                  # 与 index.html updatePlayer 的推力平滑键一致

func _ready() -> void:
	position = Vector3(0, 10500, 0)   # index.html startGame：超高空侦察层 player.y = 10500
	step(1.0 / 60.0, false)
	print("[player_stub] flight_model step: v=", speed, " sm=", FlightModel.thr_sm_state.get(sm_key))

func step(dt: float, boost: bool) -> void:
	# P1 将接入输入/姿态四元数；这里只做静态积分器调用 + 占位位移
	var r: Dictionary = FlightModel.integrate_flight_speed(dt, boost, speed, {"smKey": sm_key, "engineOn": true})
	speed = float(r.get("v"))
	position += Vector3(0, 0, -speed * dt)
