extends RefCounted

# Варианты берутся по очереди внутри каждого семейства. Они не влияют на RNG боя.
const SWING := [
	preload("res://assets/audio/cut_a.wav"),
	preload("res://assets/audio/cut_b.wav"),
]
const HIT := [
	preload("res://assets/audio/strike_a.wav"),
	preload("res://assets/audio/strike_b.wav"),
]
const ARMOUR := [
	preload("res://assets/audio/armour_a.wav"),
	preload("res://assets/audio/armour_b.wav"),
]
const HEAVY := preload("res://assets/audio/heavy.wav")
const SCUFF := preload("res://assets/audio/scuff.wav")

const BLOCK := preload("res://assets/audio/kenney-impact/impactMetal_light_004.ogg")
