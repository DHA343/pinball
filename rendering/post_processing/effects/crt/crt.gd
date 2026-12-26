@tool
class_name CRT
extends PostProcessEffect

enum Pass {
	IMAGE_OFFSETS,
	CORE,
	PHOSPHOR_CELLS,
	TEXTURE,
	OPTICAL_SPREAD,
	PHOSPHOR_BLOOM,
}

enum ChromaticMode {
	FIXED,
	RADIAL,
}

enum MaskModel {
	REDISTRIBUTION,
	CELL_EMISSION,
}

enum MaskPattern {
	STAGGERED_RGB,
	RGB_STRIPES,
	GREEN_MAGENTA_STRIPES,
}

const EFFECT_SHADER: Shader = preload("./crt.gdshader")
const OFFSETS_SHADER: Shader = preload("./crt_image_offsets.gdshader")
const CELL_SHADER: Shader = preload("./crt_phosphor_cells.gdshader")
const SPREAD_SHADER: Shader = preload("./crt_optical_spread.gdshader")
const BLOOM_SHADER: Shader = preload("./crt_phosphor_bloom.gdshader")
const TEXTURE_SHADER: Shader = preload("./crt_texture.gdshader")

@export_group("Chromatic Aberration", "rgb_")
@export_enum("Fixed:0", "Radial:1") var rgb_mode: int = ChromaticMode.FIXED:
	set(value):
		if value not in ChromaticMode.values() or rgb_mode == value:
			return

		rgb_mode = value
		notify_property_list_changed()
		emit_changed()

## 表示される赤の画像のずれを出力ピクセルで指定する。X の正方向は右、Y の正方向は下。
@export_custom(PROPERTY_HINT_RANGE, "-8,8,0.1,suffix:px")
var rgb_red_offset: Vector2 = Vector2(-2.0, 0.5):
	set(value):
		if rgb_red_offset.is_equal_approx(value):
			return

		rgb_red_offset = value
		emit_changed()

## 表示される青の画像の、緑を基準としたずれ。緑は元の位置に保つ。
@export_custom(PROPERTY_HINT_RANGE, "-8,8,0.1,suffix:px")
var rgb_blue_offset: Vector2 = Vector2(2.0, -0.5):
	set(value):
		if rgb_blue_offset.is_equal_approx(value):
			return

		rgb_blue_offset = value
		emit_changed()

## 画面の四隅における赤の画像の変位。正の値で拡大し、負の値で縮小する。
@export_range(-8.0, 8.0, 0.1, "suffix:px") var rgb_red_radial: float = -2.0:
	set(value):
		if is_equal_approx(rgb_red_radial, value):
			return

		rgb_red_radial = value
		emit_changed()

## 画面の四隅における青の画像の変位。緑は元の位置に保つ。
@export_range(-8.0, 8.0, 0.1, "suffix:px") var rgb_blue_radial: float = 2.0:
	set(value):
		if is_equal_approx(rgb_blue_radial, value):
			return

		rgb_blue_radial = value
		emit_changed()

## 元の画像の重みを 1 としたときの、RGB を分離した画像の重み。0 で分離を無効にする。
@export_range(0.0, 1.0, 0.01) var rgb_strength: float = 0.3:
	set(value):
		if is_equal_approx(rgb_strength, value):
			return

		rgb_strength = value
		emit_changed()

@export_group("Signal Reconstruction")
@export var signal_enabled: bool = true:
	set(value):
		if signal_enabled == value:
			return

		signal_enabled = value
		emit_changed()

@export_range(180, 720, 1, "suffix:lines") var scanline_count: int = 360:
	set(value):
		if scanline_count == value:
			return

		scanline_count = value
		emit_changed()

## 再構成前に、各信号サンプルが覆う入力ピクセルの領域を平均化する。
## 無効にすると、従来の点サンプリングによる信号と比較できる。
@export var signal_prefilter_enabled: bool = true:
	set(value):
		if signal_prefilter_enabled == value:
			return

		signal_prefilter_enabled = value
		emit_changed()

@export_range(0.5, 1.0, 0.01) var sharpness: float = 0.67:
	set(value):
		if is_equal_approx(sharpness, value):
			return

		sharpness = value
		emit_changed()

@export_range(0.5, 3.0, 0.1, "suffix:px") var signal_pitch: float = 1.5:
	set(value):
		if is_equal_approx(signal_pitch, value):
			return

		signal_pitch = value
		emit_changed()

## 水平方向のみ再構成した信号と、垂直方向にも再構成した信号を混合する。
## 0 では垂直方向の細部を保ち、1 では走査線の行方向の再構成を完全に適用する。
@export_range(0.0, 1.0, 0.01) var vertical_blur: float = 1.0:
	set(value):
		if is_equal_approx(vertical_blur, value):
			return

		vertical_blur = value
		emit_changed()

@export_group("Scanline")
## 信号の再構成とは独立して、各行の輝度を変調する。0 で無効にする。
@export_range(0.0, 1.0, 0.01) var scanline_strength: float = 0.15:
	set(value):
		if is_equal_approx(scanline_strength, value):
			return

		scanline_strength = value
		emit_changed()

## 走査線の発光プロファイルの半値全幅を、行間隔に対する比で指定する。
## 垂直方向の再構成を変えずに、走査線のパターンを変更する。
@export_range(0.75, 1.25, 0.01, "suffix:lines") var beam_width: float = 0.9:
	set(value):
		if is_equal_approx(beam_width, value):
			return

		beam_width = value
		emit_changed()

@export_group("Mask")
## 輝度に応じて色を再分配する方式と、開口部から HDR で発光する方式を選ぶ。
@export_enum("Mask Redistribution:0", "Cell Emission:1")
var mask_model: int = MaskModel.REDISTRIBUTION:
	set(value):
		if value not in MaskModel.values() or mask_model == value:
			return

		mask_model = value
		emit_changed()

## Staggered RGB は帯ごとに半周期ずれ、ストライプはずれない。どちらのモデルも全パターンに対応する。
@export_enum("Staggered RGB:0", "RGB Stripes:1", "Green / Magenta Stripes:2")
var mask_pattern: int = MaskPattern.STAGGERED_RGB:
	set(value):
		if value not in MaskPattern.values() or mask_pattern == value:
			return

		mask_pattern = value
		notify_property_list_changed()
		emit_changed()

## マスクの出力と再構成した信号を混合する。0 ではマスクを適用しない。
@export_range(0.0, 1.0, 0.01) var mask_strength: float = 0.5:
	set(value):
		if is_equal_approx(mask_strength, value):
			return

		mask_strength = value
		emit_changed()

## 水平方向の1周期の幅を出力ピクセルで指定する。RGB の3色1組、または G / M の1組に相当する。
@export_range(2, 6, 1, "suffix:px") var mask_pitch: int = 3:
	set(value):
		if mask_pitch == value:
			return

		mask_pitch = value
		emit_changed()

## Staggered RGB で位相が交互にずれる各帯の高さ。ストライプには適用しない。
@export_range(1, 8, 1, "suffix:px") var row_height: int = 3:
	set(value):
		if row_height == value:
			return

		row_height = value
		emit_changed()

@export_group("Texture", "texture_")
@export var texture_enabled: bool = true:
	set(value):
		if texture_enabled == value:
			return

		texture_enabled = value
		emit_changed()

## Optical Spread と Bloom の前、マスクの後に適用する固定の輝度むら。
## RGB 全チャンネルに 1 - Strength から 1 + Strength までの同じ倍率を適用する。0 でパスを無効にする。
@export_range(0.0, 0.5, 0.01) var texture_strength: float = 0.2:
	set(value):
		if is_equal_approx(texture_strength, value):
			return

		texture_strength = value
		emit_changed()

## 固定の輝度パターンの間隔を出力ピクセルで指定する。マスクの配置には依存しない。
@export_range(1.0, 4.0, 0.1, "suffix:px") var texture_size: float = 1.5:
	set(value):
		if is_equal_approx(texture_size, value):
			return

		texture_size = value
		emit_changed()

@export_group("Optical Spread", "optical_spread_")
## Mask の光を隣接ピクセルに再分配する。0 でパスを無効にする。
@export_range(0.0, 1.0, 0.01) var optical_spread_strength: float = 0.5:
	set(value):
		if is_equal_approx(optical_spread_strength, value):
			return

		optical_spread_strength = value
		emit_changed()

## 4点サンプリングの範囲の幅を出力ピクセルで指定する。0 でパスを無効にする。
@export_range(0.0, 1.0, 0.05, "suffix:px") var optical_spread_width: float = 0.75:
	set(value):
		if is_equal_approx(optical_spread_width, value):
			return

		optical_spread_width = value
		emit_changed()

@export_group("Phosphor Bloom", "phosphor_bloom_")
@export var phosphor_bloom_enabled: bool = true:
	set(value):
		if phosphor_bloom_enabled == value:
			return

		phosphor_bloom_enabled = value
		emit_changed()

@export_range(0.5, 8.0, 0.1, "suffix:px @1080p") var phosphor_bloom_near_width: float = 4.0:
	set(value):
		if is_equal_approx(phosphor_bloom_near_width, value):
			return

		phosphor_bloom_near_width = value
		emit_changed()

@export_range(4.0, 64.0, 0.1, "suffix:px @1080p") var phosphor_bloom_far_width: float = 32.0:
	set(value):
		if is_equal_approx(phosphor_bloom_far_width, value):
			return

		phosphor_bloom_far_width = value
		emit_changed()

@export_range(0.0, 0.25, 0.01) var phosphor_bloom_near_strength: float = 0.1:
	set(value):
		if is_equal_approx(phosphor_bloom_near_strength, value):
			return

		phosphor_bloom_near_strength = value
		emit_changed()

@export_range(0.0, 0.1, 0.001) var phosphor_bloom_far_strength: float = 0.05:
	set(value):
		if is_equal_approx(phosphor_bloom_far_strength, value):
			return

		phosphor_bloom_far_strength = value
		emit_changed()

## Core の出力を圧縮せず、Bloom の入力強度を制限する。
@export_range(1.0, 32.0, 0.1) var phosphor_bloom_hdr_limit: float = 16.0:
	set(value):
		if is_equal_approx(phosphor_bloom_hdr_limit, value):
			return

		phosphor_bloom_hdr_limit = value
		emit_changed()


func _validate_property(property: Dictionary) -> void:
	if property.name in ["rgb_red_offset", "rgb_blue_offset"] and rgb_mode != ChromaticMode.FIXED:
		property.usage &= ~PROPERTY_USAGE_EDITOR
	elif (
		property.name in ["rgb_red_radial", "rgb_blue_radial"] and rgb_mode != ChromaticMode.RADIAL
	):
		property.usage &= ~PROPERTY_USAGE_EDITOR
	elif property.name == "row_height" and mask_pattern != MaskPattern.STAGGERED_RGB:
		property.usage |= PROPERTY_USAGE_READ_ONLY


func get_pass_count() -> int:
	return Pass.size()


func get_pass_shader(pass_index: int) -> Shader:
	match pass_index:
		Pass.IMAGE_OFFSETS:
			return OFFSETS_SHADER
		Pass.CORE:
			return EFFECT_SHADER
		Pass.PHOSPHOR_CELLS:
			return CELL_SHADER
		Pass.TEXTURE:
			return TEXTURE_SHADER
		Pass.OPTICAL_SPREAD:
			return SPREAD_SHADER
		Pass.PHOSPHOR_BLOOM:
			return BLOOM_SHADER
		_:
			return null


func apply_to_pass(material: ShaderMaterial, pass_index: int) -> void:
	match pass_index:
		Pass.IMAGE_OFFSETS:
			material.set_shader_parameter(&"rgb_mode", rgb_mode)
			material.set_shader_parameter(&"rgb_red_offset", rgb_red_offset)
			material.set_shader_parameter(&"rgb_blue_offset", rgb_blue_offset)
			material.set_shader_parameter(&"rgb_red_radial", rgb_red_radial)
			material.set_shader_parameter(&"rgb_blue_radial", rgb_blue_radial)
			material.set_shader_parameter(&"rgb_strength", rgb_strength)
		Pass.CORE:
			material.set_shader_parameter(&"signal_enabled", signal_enabled)
			material.set_shader_parameter(&"signal_prefilter_enabled", signal_prefilter_enabled)
			material.set_shader_parameter(&"scanline_count", scanline_count)
			material.set_shader_parameter(&"sharpness", sharpness)
			material.set_shader_parameter(&"signal_pitch", signal_pitch)
			material.set_shader_parameter(&"vertical_blur", vertical_blur)
			material.set_shader_parameter(&"scanline_strength", scanline_strength)
			material.set_shader_parameter(&"beam_width", beam_width)
			material.set_shader_parameter(&"mask_model", mask_model)
			material.set_shader_parameter(&"mask_pattern", mask_pattern)
			material.set_shader_parameter(&"mask_pitch", float(mask_pitch))
			material.set_shader_parameter(&"row_height", row_height)
			material.set_shader_parameter(&"mask_strength", mask_strength)
		Pass.PHOSPHOR_CELLS:
			material.set_shader_parameter(&"mask_pitch", float(mask_pitch))
			material.set_shader_parameter(&"row_height", row_height)
			material.set_shader_parameter(&"mask_pattern", mask_pattern)
			material.set_shader_parameter(&"mask_strength", mask_strength)
		Pass.TEXTURE:
			material.set_shader_parameter(&"texture_strength", texture_strength)
			material.set_shader_parameter(&"texture_size", texture_size)
		Pass.OPTICAL_SPREAD:
			material.set_shader_parameter(&"spread_strength", optical_spread_strength)
			material.set_shader_parameter(&"spread_width", optical_spread_width)
		Pass.PHOSPHOR_BLOOM:
			material.set_shader_parameter(&"bloom_hdr_limit", phosphor_bloom_hdr_limit)
			material.set_shader_parameter(&"near_strength", phosphor_bloom_near_strength)
			material.set_shader_parameter(&"far_strength", phosphor_bloom_far_strength)


func is_pass_enabled(pass_index: int) -> bool:
	match pass_index:
		Pass.IMAGE_OFFSETS:
			var has_chromatic_offset: bool
			if rgb_mode == ChromaticMode.FIXED:
				has_chromatic_offset = (
					rgb_red_offset != Vector2.ZERO or rgb_blue_offset != Vector2.ZERO
				)
			else:
				has_chromatic_offset = rgb_red_radial != 0.0 or rgb_blue_radial != 0.0
			return rgb_strength > 0.0 and has_chromatic_offset
		Pass.CORE:
			return true
		Pass.PHOSPHOR_CELLS:
			return _is_cell_emission() and mask_strength > 0.0
		Pass.TEXTURE:
			return texture_enabled and texture_strength > 0.0
		Pass.OPTICAL_SPREAD:
			return optical_spread_strength > 0.0 and optical_spread_width > 0.0
		Pass.PHOSPHOR_BLOOM:
			return (
				phosphor_bloom_enabled
				and (phosphor_bloom_near_strength > 0.0 or phosphor_bloom_far_strength > 0.0)
			)
		_:
			return false


func create_pass_source(
	pass_index: int,
	context: PassSourceContext,
	material: ShaderMaterial,
) -> Node:
	if pass_index != Pass.PHOSPHOR_BLOOM:
		return null

	var bloom := CRTPhosphorBloom.new()
	bloom.initialize(context, material)
	return bloom


func update_pass_source(pass_index: int, source: Node) -> void:
	if pass_index != Pass.PHOSPHOR_BLOOM:
		return

	var bloom := source as CRTPhosphorBloom
	(
		bloom
		. set_parameters(
			phosphor_bloom_hdr_limit,
			phosphor_bloom_near_width,
			phosphor_bloom_far_width,
		)
	)
	bloom.sync_state()


func _is_cell_emission() -> bool:
	return mask_model == MaskModel.CELL_EMISSION
